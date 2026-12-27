/* What Ripper asks of CRuby's inside that its parser and node code do not have themselves. */
#include "internal.h"
#include "internal/encoding.h"
#include "internal/imemo.h"
#include "internal/re.h"
#include "node.h"
#include "ruby/encoding.h"
#include "ruby/io.h"
#include "ruby/re.h"
#include <unistd.h>

VALUE rb_mRubyVMFrozenCore;

static size_t
rb_alloc_size(size_t x, size_t y, size_t z)
{
    size_t n;
    if (__builtin_mul_overflow(x, y, &n) || __builtin_add_overflow(n, z, &n)) rb_raise(rb_eArgError, "integer overflow: %zu * %zu + %zu", x, y, z);
    return n;
}

VALUE rb_fstring(VALUE str) { return rb_str_to_interned_str(str); }
VALUE rb_ary_last(int argc, const VALUE *argv, VALUE ary) { return rb_ary_entry(ary, -1); }
VALUE rb_io_gets_internal(VALUE io) { return rb_io_gets(io); }
VALUE rb_suppress_tracing(VALUE (*func)(VALUE), VALUE arg) { return func(arg); }
void *rb_xmalloc_mul_add(size_t x, size_t y, size_t z) { return ruby_xmalloc(rb_alloc_size(x, y, z)); }
int rb_parser_st_locale_insensitive_strcasecmp(const char *a, const char *b) { return st_locale_insensitive_strcasecmp(a, b); }
int rb_parser_st_locale_insensitive_strncasecmp(const char *a, const char *b, size_t n) { return st_locale_insensitive_strncasecmp(a, b, n); }

const char *
rb_builtin_class_name(VALUE x)
{
    return NIL_P(x) ? "nil" : x == Qtrue ? "true" : x == Qfalse ? "false" : NULL;
}

VALUE
bor_message(void)
{
    return rb_check_funcall(rb_errinfo(), rb_intern("message"), 0, NULL);
}

/* ---------- regexps ---------- */

VALUE
bor_regexp_error(VALUE str, const char *err)
{
    return rb_exc_new_str(rb_eRegexpError, rb_enc_sprintf(rb_enc_get(str), "%s: /%"PRIsVALUE"/", err, str));
}

struct pattern { VALUE str; int options; };
static VALUE compile(VALUE p) { return rb_reg_new_str(((struct pattern *)p)->str, ((struct pattern *)p)->options); }

/* The regexp, or nil and what is wrong with it in $!. */
VALUE
rb_reg_compile(VALUE str, int options, const char *file, int line)
{
    struct pattern p = { str ? str : rb_str_new(0, 0), options };
    int state = 0;
    VALUE re = rb_protect(compile, (VALUE)&p, &state);
    return state ? Qnil : re;
}

/* ---------- memory ---------- */

/* CRuby collects these with their parser. Here a parser's own are in a list, freed and marked with it. */
struct block { struct block *next; size_t size; VALUE words[]; };
struct tree { struct tree *next; rb_ast_t ast; };
struct memory { struct memory *next; void *parser; struct block *blocks; };
static struct memory *memories;
static struct tree *trees;

/* An imemo is asked for only as the root of a tree. */
VALUE
rb_imemo_new(enum imemo_type type, VALUE a, VALUE b, VALUE c, VALUE d)
{
    struct tree *t = ruby_xcalloc(1, sizeof *t);
    t->ast.node_buffer = (node_buffer_t *)d;
    t->next = trees;
    trees = t;
    return (VALUE)&t->ast;
}

void
bor_ast_dispose(rb_ast_t *ast)
{
    struct tree **at = &trees;
    while (*at && &(*at)->ast != ast) at = &(*at)->next;
    rb_ast_dispose(ast);
    if (*at) { struct tree *t = *at; *at = t->next; ruby_xfree(t); }
}

void *
bor_parser_malloc(void *parser, size_t size)
{
    struct memory *m = memories;
    struct block *b = ruby_xmalloc(sizeof *b + size);
    while (m && m->parser != parser) m = m->next;
    if (!m) {
        m = ruby_xmalloc(sizeof *m);
        *m = (struct memory){ memories, parser, NULL };
        memories = m;
    }
    b->size = size;
    b->next = m->blocks;
    m->blocks = b;
    return b->words;
}

void
bor_parser_free(void *parser, void *words)
{
    for (struct memory *m = memories; m; m = m->next) {
        if (m->parser != parser) continue;
        for (struct block **at = &m->blocks; *at; at = &(*at)->next) {
            if ((*at)->words == words) { struct block *b = *at; *at = b->next; ruby_xfree(b); return; }
        }
    }
}

/* What is on the parser's stack counts too. */
void
bor_mark_parser(void *parser, rb_ast_t *ast)
{
    if (ast) rb_ast_mark(ast);
    for (struct memory *m = memories; m; m = m->next) {
        if (m->parser != parser) continue;
        for (struct block *b = m->blocks; b; b = b->next) rb_gc_mark_locations(b->words, b->words + b->size / sizeof(VALUE));
    }
}

/* `ast` is a tree that an error left behind, if any. */
void
bor_drop_parser(void *parser, rb_ast_t *ast)
{
    struct memory **at = &memories;
    if (ast) bor_ast_dispose(ast);
    while (*at && (*at)->parser != parser) at = &(*at)->next;
    if (!*at) return;
    struct memory *m = *at;
    for (struct block *b = m->blocks, *next; b; b = next) { next = b->next; ruby_xfree(b); }
    *at = m->next;
    ruby_xfree(m);
}

/* ---------- only CRuby's own parser, which is linked in but never run, asks for these ---------- */

#define NEVER(type, name, args) type name args { rb_bug(#name); }
NEVER(int, rb_dvar_defined, (ID id, const void *iseq))
NEVER(int, rb_local_defined, (ID id, const void *iseq))
NEVER(rb_imemo_tmpbuf_t *, rb_imemo_tmpbuf_parser_heap, (void *buf, rb_imemo_tmpbuf_t *old, size_t cnt))
NEVER(int, rb_iseq_cdhash_cmp, (VALUE a, VALUE b))
NEVER(st_index_t, rb_iseq_cdhash_hash, (VALUE a))
NEVER(VALUE, rb_node_case_when_optimizable_literal, (const NODE *node))
NEVER(int, rb_stderr_tty_p, (void))
NEVER(VALUE, rb_syntax_error_append, (VALUE a, VALUE b, int c, int d, void *e, const char *f, va_list g))
NEVER(void, rb_write_error_str, (VALUE mesg))
NEVER(ID, rb_make_temporary_id, (size_t n))
