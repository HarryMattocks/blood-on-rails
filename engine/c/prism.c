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
uint64_t bor_prism_parse(const uint8_t *src, size_t n, const uint8_t *opts, size_t on) {
    (void) on;
    if (kept) pm_buffer_free(kept);
    kept = pm_buffer_new();
    if (!kept) return 0;
    /* An empty slice may have no address at all, and Prism wants one. */
    pm_serialize_parse(kept, n ? src : (const uint8_t *) "", n, (const char *) opts);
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
