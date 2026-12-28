/* Prism as one unit, and the engine's way in to it: parse to its serialised tree, kept here until the caller has made
   room for it. */
#define NDEBUG
#define PRISM_EXCLUDE_JSON
#define PRISM_EXCLUDE_PRETTYPRINT
#include "../vendor/prism/src/arena.c"
#include "../vendor/prism/src/bignum.c"
#include "../vendor/prism/src/buffer.c"
#include "../vendor/prism/src/char.c"
#include "../vendor/prism/src/comments.c"
#include "../vendor/prism/src/constant_pool.c"
#include "../vendor/prism/src/diagnostic.c"
#include "../vendor/prism/src/double.c"
#include "../vendor/prism/src/encoding.c"
#include "../vendor/prism/src/errors_format.c"
#include "../vendor/prism/src/integer.c"
#include "../vendor/prism/src/line_offset_list.c"
#include "../vendor/prism/src/list.c"
#include "../vendor/prism/src/memchr.c"
#include "../vendor/prism/src/memequal.c"
#include "../vendor/prism/src/node.c"
#include "../vendor/prism/src/options.c"
#include "../vendor/prism/src/parser.c"
#include "../vendor/prism/src/regexp.c"
#include "../vendor/prism/src/serialize.c"
/* Both files have a function of this name. */
#define empty_source empty_input
#include "../vendor/prism/src/source.c"
#undef empty_source
#include "../vendor/prism/src/static_literals.c"
#include "../vendor/prism/src/string_query.c"
#include "../vendor/prism/src/stringy.c"
#include "../vendor/prism/src/strncasecmp.c"
#include "../vendor/prism/src/strpbrk.c"
#include "../vendor/prism/src/tokens.c"
#include "../vendor/prism/src/xxh3.c"
#include "../vendor/prism/src/prism.c"

static _Thread_local pm_buffer_t *kept;

/* Parse `src` with Prism's packed options and say how long the result is. */
/* The complaints that CRuby's parser is less quick to make. */
static bool doubtful(const pm_diagnostic_t *d) {
    return d->diag_id == PM_ERR_PARAMETER_CIRCULAR || d->diag_id == PM_ERR_INVALID_RETRY_AFTER_ELSE
        || d->diag_id == PM_ERR_INVALID_RETRY_AFTER_ENSURE || d->diag_id == PM_ERR_INVALID_RETRY_WITHOUT_RESCUE;
}
/* Whether a parameter's default uses the parameter itself, as CRuby's parser tells: it forgets which parameter it is at once a
 * block's or lambda's parameters begin, and looks into no method or class. */
typedef struct { pm_constant_id_t name; bool forgot, used; } default_walk;
static pm_visit_result_t in_default(const pm_node_t *node, void *data) {
    default_walk *w = data;
    switch (PM_NODE_TYPE(node)) {
        case PM_BLOCK_PARAMETERS_NODE: w->forgot = true; return PM_VISIT_SKIP;
        case PM_LOCAL_VARIABLE_READ_NODE: w->used |= !w->forgot && ((const pm_local_variable_read_node_t *) node)->name == w->name; return PM_VISIT_SKIP;
        case PM_LOCAL_VARIABLE_AND_WRITE_NODE: w->used |= !w->forgot && ((const pm_local_variable_and_write_node_t *) node)->name == w->name; return PM_VISIT_DESCEND;
        case PM_LOCAL_VARIABLE_OR_WRITE_NODE: w->used |= !w->forgot && ((const pm_local_variable_or_write_node_t *) node)->name == w->name; return PM_VISIT_DESCEND;
        case PM_LOCAL_VARIABLE_OPERATOR_WRITE_NODE: w->used |= !w->forgot && ((const pm_local_variable_operator_write_node_t *) node)->name == w->name; return PM_VISIT_DESCEND;
        case PM_DEF_NODE: if (((const pm_def_node_t *) node)->receiver) pm_visit_node(((const pm_def_node_t *) node)->receiver, in_default, data); return PM_VISIT_SKIP;
        case PM_CLASS_NODE: if (((const pm_class_node_t *) node)->superclass) pm_visit_node(((const pm_class_node_t *) node)->superclass, in_default, data); return PM_VISIT_SKIP;
        case PM_MODULE_NODE: return PM_VISIT_SKIP;
        case PM_SINGLETON_CLASS_NODE: pm_visit_node(((const pm_singleton_class_node_t *) node)->expression, in_default, data); return PM_VISIT_SKIP;
        default: return PM_VISIT_DESCEND;
    }
}
/* Take back what Prism said of this place. */
static void take_back(pm_list_t *errors, uint32_t start) {
    pm_list_node_t *before = NULL;
    for (pm_list_node_t *at = errors->head; at; before = at, at = at->next) {
        pm_diagnostic_t *d = (pm_diagnostic_t *) at;
        if (!doubtful(d) || d->location.start != start) continue;
        if (before) before->next = at->next;
        else errors->head = at->next;
        if (errors->tail == at) errors->tail = before;
        errors->size--;
        return;
    }
}
/* Prism only counts how often the name is read: take back what it said where CRuby says nothing. */
static pm_visit_result_t judge_default(const pm_node_t *node, void *data) {
    const pm_node_t *value;
    uint32_t start;
    default_walk w = { 0, false, false };
    if (PM_NODE_TYPE_P(node, PM_OPTIONAL_PARAMETER_NODE)) {
        const pm_optional_parameter_node_t *p = (const pm_optional_parameter_node_t *) node;
        w.name = p->name, value = p->value, start = p->name_loc.start;
    } else if (PM_NODE_TYPE_P(node, PM_OPTIONAL_KEYWORD_PARAMETER_NODE)) {
        const pm_optional_keyword_parameter_node_t *p = (const pm_optional_keyword_parameter_node_t *) node;
        w.name = p->name, value = p->value, start = p->name_loc.start;
    } else return PM_VISIT_DESCEND;
    pm_visit_node(value, in_default, &w);
    if (!w.used) take_back(data, start);
    return PM_VISIT_DESCEND;
}
/* The same for `retry`: any rescue clause around it in the same method or class body will do for the parser. */
typedef struct { pm_list_t *errors; bool rescued; } retry_walk;
static pm_visit_result_t judge_retry(const pm_node_t *node, void *data) {
    retry_walk *w = data, inner = *w;
    switch (PM_NODE_TYPE(node)) {
        case PM_RETRY_NODE: if (w->rescued) take_back(w->errors, node->location.start); return PM_VISIT_SKIP;
        case PM_RESCUE_NODE: {
            const pm_rescue_node_t *r = (const pm_rescue_node_t *) node;
            for (size_t i = 0; i < r->exceptions.size; i++) pm_visit_node(r->exceptions.nodes[i], judge_retry, data);
            inner.rescued = true;
            if (r->statements) pm_visit_node((const pm_node_t *) r->statements, judge_retry, &inner);
            if (r->subsequent) pm_visit_node((const pm_node_t *) r->subsequent, judge_retry, data);
            return PM_VISIT_SKIP;
        }
        case PM_RESCUE_MODIFIER_NODE:
            pm_visit_node(((const pm_rescue_modifier_node_t *) node)->expression, judge_retry, data);
            inner.rescued = true;
            pm_visit_node(((const pm_rescue_modifier_node_t *) node)->rescue_expression, judge_retry, &inner);
            return PM_VISIT_SKIP;
        case PM_DEF_NODE: case PM_CLASS_NODE: case PM_MODULE_NODE: case PM_SINGLETON_CLASS_NODE: case PM_PRE_EXECUTION_NODE:
        case PM_POST_EXECUTION_NODE:
            inner.rescued = false;
            pm_visit_child_nodes(node, judge_retry, &inner);
            return PM_VISIT_SKIP;
        default: return PM_VISIT_DESCEND;
    }
}
/* pm_serialize_parse, with that look at the errors. */
static void serialize(pm_buffer_t *buffer, const uint8_t *source, size_t size, const char *data) {
    pm_options_t options = { 0 };
    pm_options_read(&options, data);
    pm_arena_t arena = { 0 };
    pm_parser_t parser;
    pm_parser_init(&arena, &parser, source, size, &options);
    pm_node_t *node = pm_parse(&parser);
    for (pm_list_node_t *at = parser.error_list.head; at; at = at->next) {
        if (!doubtful((pm_diagnostic_t *) at)) continue;
        retry_walk w = { &parser.error_list, false };
        pm_visit_node(node, judge_default, &parser.error_list);
        pm_visit_node(node, judge_retry, &w);
        break;
    }
    pm_serialize_header(buffer);
    pm_serialize_content(&parser, node, buffer);
    pm_buffer_append_byte(buffer, '\0');
    pm_parser_cleanup(&parser);
    pm_arena_cleanup(&arena);
    pm_options_cleanup(&options);
}
uint64_t bor_prism_parse(const uint8_t *src, size_t n, const uint8_t *opts, size_t on) {
    (void) on;
    if (kept) pm_buffer_free(kept);
    kept = pm_buffer_new();
    if (!kept) return 0;
    /* An empty slice may have no address at all, and Prism wants one. */
    serialize(kept, n ? src : (const uint8_t *) "", n, (const char *) opts);
    return pm_buffer_length(kept);
}

/* Copy the result out and let it go. */
void bor_prism_take(uint8_t *out, size_t n) {
    if (!kept) return;
    size_t have = pm_buffer_length(kept);
    memcpy(out, pm_buffer_value(kept), n < have ? n : have);
    pm_buffer_free(kept);
    kept = NULL;
}
