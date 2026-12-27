/* Converts between encodings with CRuby's own converters. See ../vendor/ruby/COPYING. */
#include "ruby_shim.h"
#include <pthread.h>

typedef void rb_encoding;
#define rb_enc_find(name) ((void)(name))
#define rb_enc_find_index(name) ((void)(name))
#undef rb_raise
#define rb_raise(...) rb_bug("converter defined twice")

typedef enum {
    econv_invalid_byte_sequence, econv_undefined_conversion, econv_destination_buffer_full, econv_source_buffer_empty,
    econv_finished, econv_after_output, econv_incomplete_input
} rb_econv_result_t;
typedef struct rb_econv_t rb_econv_t;

#define ECONV_ERROR_HANDLER_MASK 0x000000ff
#define ECONV_INVALID_MASK 0x0000000f
#define ECONV_INVALID_REPLACE 0x00000002
#define ECONV_UNDEF_MASK 0x000000f0
#define ECONV_UNDEF_REPLACE 0x00000020
#define ECONV_UNDEF_HEX_CHARREF 0x00000030
#define ECONV_NEWLINE_DECORATOR_MASK 0x00007f00
#define ECONV_UNIVERSAL_NEWLINE_DECORATOR 0x00000100
#define ECONV_CRLF_NEWLINE_DECORATOR 0x00001000
#define ECONV_CR_NEWLINE_DECORATOR 0x00002000
#define ECONV_LF_NEWLINE_DECORATOR 0x00004000
#define ECONV_XML_TEXT_DECORATOR 0x00008000
#define ECONV_XML_ATTR_CONTENT_DECORATOR 0x00010000
#define ECONV_XML_ATTR_QUOTE_DECORATOR 0x00100000
#define ECONV_PARTIAL_INPUT 0x00020000
#define ECONV_AFTER_OUTPUT 0x00040000

/* A table from names, in any case, that remembers their order. */
typedef uintptr_t st_data_t;
enum { ST_CONTINUE, ST_STOP };
typedef struct { st_data_t key, val; unsigned hash; int next; } st_entry;
typedef struct { int num_entries, room, bins; st_entry *entries; int *first; } st_table;

static unsigned name_hash(const char *s) {
    unsigned h = 2166136261u;
    for (; *s; s++) h = (h ^ (unsigned char)(*s >= 'A' && *s <= 'Z' ? *s + 32 : *s)) * 16777619u;
    return h;
}

static void st_rebin(st_table *t, int bins) {
    t->bins = bins;
    t->first = xrealloc(t->first, sizeof(int) * bins);
    for (int i = 0; i < bins; i++) t->first[i] = -1;
    for (int i = 0; i < t->num_entries; i++) {
        st_entry *e = &t->entries[i];
        e->next = t->first[e->hash & (bins - 1)];
        t->first[e->hash & (bins - 1)] = i;
    }
}

static st_table *st_init_strcasetable(void) {
    st_table *t = xcalloc(1, sizeof(st_table));
    st_rebin(t, 8);
    return t;
}

static int st_lookup(st_table *t, st_data_t key, st_data_t *val) {
    unsigned h = name_hash((const char *)key);
    for (int i = t->first[h & (t->bins - 1)]; i >= 0; i = t->entries[i].next) {
        if (t->entries[i].hash == h && strcasecmp((const char *)t->entries[i].key, (const char *)key) == 0) {
            if (val) *val = t->entries[i].val;
            return 1;
        }
    }
    return 0;
}

static void st_add_direct(st_table *t, st_data_t key, st_data_t val) {
    if (t->num_entries == t->room) {
        t->room = t->room ? t->room * 2 : 8;
        t->entries = xrealloc(t->entries, sizeof(st_entry) * t->room);
    }
    st_entry *e = &t->entries[t->num_entries++];
    e->key = key; e->val = val; e->hash = name_hash((const char *)key);
    e->next = t->first[e->hash & (t->bins - 1)];
    t->first[e->hash & (t->bins - 1)] = t->num_entries - 1;
    if (t->num_entries > t->bins) st_rebin(t, t->bins * 2);
}

static void st_foreach(st_table *t, int (*f)(st_data_t, st_data_t, st_data_t), st_data_t arg) {
    for (int i = 0; i < t->num_entries; i++) if (f(t->entries[i].key, t->entries[i].val, arg) == ST_STOP) return;
}

static void st_free_table(st_table *t) { free(t->entries); free(t->first); free(t); }

#include "transcode_data.h"
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wunused-parameter"
#pragma GCC diagnostic ignored "-Wsign-compare"
#pragma GCC diagnostic ignored "-Wmacro-redefined"
void rb_econv_close(rb_econv_t *ec);
int rb_econv_insert_output(rb_econv_t *ec, const unsigned char *str, size_t len, const char *str_encoding);
int rb_econv_decorate_at_last(rb_econv_t *ec, const char *decorator_name);
#include "transcode.c"

extern const unsigned char trans_tables[];
#include "trans/all.h"

/* Filled once, by whichever thread comes first, and only read after that. */
static void start(void) { transcoder_table = st_init_strcasetable(); init_transcoders(); }
static void ready(void) { static pthread_once_t once = PTHREAD_ONCE_INIT; pthread_once(&once, start); }

/* A converter keeps the names it is opened with, so they are kept for good: there are only so many. */
static const char *kept(const unsigned char *s, size_t len) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static st_table *names;
    char *name = xmalloc(len + 1);
    memcpy(name, s, len);
    name[len] = 0;
    pthread_mutex_lock(&lock);
    if (!names) names = st_init_strcasetable();
    st_data_t list = 0;
    const char *found = NULL;
    /* Names that differ in case are chained, for each must be given back as it was written. */
    typedef struct link { struct link *next; const char *name; } link;
    int had = st_lookup(names, (st_data_t)name, &list);
    for (link *l = (link *)list; l; l = l->next) if (strcmp(l->name, name) == 0) found = l->name;
    if (found) free(name);
    else if (had) { link *l = ALLOC(link); link *f = (link *)list; l->name = name; l->next = f->next; f->next = l; found = name; }
    else { link *l = ALLOC(link); l->name = name; l->next = NULL; st_add_direct(names, (st_data_t)name, (st_data_t)l); found = name; }
    pthread_mutex_unlock(&lock);
    return found;
}

#define EC(h) ((rb_econv_t *)(uintptr_t)(h))

/* Opens a converter: 0 when there is no way between the two. */
uint64_t bor_ec_open(const unsigned char *s, size_t sn, const unsigned char *d, size_t dn, int flags) {
    ready();
    return (uintptr_t)rb_econv_open(kept(s, sn), kept(d, dn), flags);
}

/* An empty converter, to be filled by bor_ec_add. */
uint64_t bor_ec_new(void) { ready(); return (uintptr_t)rb_econv_alloc(1); }

void bor_ec_close(uint64_t ec) { if (ec) rb_econv_close(EC(ec)); }

int bor_ec_convert(uint64_t ec, const unsigned char *in, size_t len, size_t *at, unsigned char *out, size_t cap, size_t *put, int flags) {
    const unsigned char *ip = in + *at;
    unsigned char *op = out + *put;
    int r = rb_econv_convert(EC(ec), &ip, in + len, &op, out + cap, flags);
    *at = (size_t)(ip - in);
    *put = (size_t)(op - out);
    return r;
}

static int64_t give(const void *s, size_t n, unsigned char *out, size_t cap) {
    if (!s) return -1;
    memcpy(out, s, n < cap ? n : cap);
    return (int64_t)n;
}
static int64_t give_name(const char *s, unsigned char *out, size_t cap) { return s ? give(s, strlen(s), out, cap) : -1; }

enum { SOURCE, DESTINATION, ERROR_SOURCE, ERROR_DESTINATION, ERROR_BYTES, READAGAIN_BYTES, REPLACEMENT, REPLACEMENT_ENCODING, INSERT_ENCODING };

/* One of the texts a converter holds. Returns its length, or -1 for none; no more than `cap` bytes are written. */
int64_t bor_ec_text(uint64_t h, int what, unsigned char *out, size_t cap) {
    rb_econv_t *ec = EC(h);
    switch (what) {
      case SOURCE: return give_name(ec->source_encoding_name, out, cap);
      case DESTINATION: return give_name(ec->destination_encoding_name, out, cap);
      case ERROR_SOURCE: return give_name(ec->last_error.source_encoding, out, cap);
      case ERROR_DESTINATION: return give_name(ec->last_error.destination_encoding, out, cap);
      case ERROR_BYTES: return give(ec->last_error.error_bytes_start, ec->last_error.error_bytes_len, out, cap);
      case READAGAIN_BYTES:
        if (!ec->last_error.error_bytes_start) return -1;
        return give(ec->last_error.error_bytes_start + ec->last_error.error_bytes_len, ec->last_error.readagain_len, out, cap);
      case REPLACEMENT: make_replacement(ec); return give(ec->replacement_str, ec->replacement_len, out, cap);
      case REPLACEMENT_ENCODING: make_replacement(ec); return give_name(ec->replacement_enc, out, cap);
      case INSERT_ENCODING: return give_name(rb_econv_encoding_to_insert_output(ec), out, cap);
    }
    return -1;
}

enum { STEPS, FLAGS, LAST_RESULT, PUTBACKABLE, MAX_OUTPUT };

int bor_ec_num(uint64_t h, int what) {
    rb_econv_t *ec = EC(h);
    switch (what) {
      case STEPS: return ec->num_trans;
      case FLAGS: return ec->flags;
      case LAST_RESULT: return ec->last_error.result;
      case PUTBACKABLE: return rb_econv_putbackable(ec);
      case MAX_OUTPUT: return ec->last_tc ? ec->last_tc->transcoder->max_output : 1;
    }
    return 0;
}

/* The names of step `i`, as "source\0destination"; a decorator has no source. */
int64_t bor_ec_step(uint64_t h, int i, unsigned char *out, size_t cap) {
    const rb_transcoder *t = EC(h)->elems[i].tc->transcoder;
    return snprintf((char *)out, cap, "%s%c%s", t->src_encoding, 0, t->dst_encoding);
}

int bor_ec_insert(uint64_t ec, const unsigned char *s, size_t n, const unsigned char *enc, size_t en) {
    return rb_econv_insert_output(EC(ec), s, n, kept(enc, en));
}

int bor_ec_set_replacement(uint64_t ec, const unsigned char *s, size_t n, const unsigned char *enc, size_t en) {
    return rb_econv_set_replacement(EC(ec), s, n, kept(enc, en));
}

void bor_ec_putback(uint64_t ec, unsigned char *out, size_t cap, int n) { if (n > 0 && (size_t)n <= cap) rb_econv_putback(EC(ec), out, n); }

/* Whether two converters are the same at this moment, as Encoding::Converter#== asks. */
int bor_ec_same(uint64_t a, uint64_t b) {
    rb_econv_t *x = EC(a), *y = EC(b);
#define SAME_NAME(p, q) ((p) == (q) || ((p) && (q) && strcmp((p), (q)) == 0))
    if (!SAME_NAME(x->source_encoding_name, y->source_encoding_name)) return 0;
    if (!SAME_NAME(x->destination_encoding_name, y->destination_encoding_name)) return 0;
    if (x->flags != y->flags) return 0;
    if (x->replacement_enc != y->replacement_enc && !SAME_NAME(x->replacement_enc, y->replacement_enc)) return 0;
    if (x->replacement_len != y->replacement_len) return 0;
    if (x->replacement_str != y->replacement_str && memcmp(x->replacement_str, y->replacement_str, x->replacement_len)) return 0;
    if (x->num_trans != y->num_trans) return 0;
    for (int i = 0; i < x->num_trans; i++) if (x->elems[i].tc->transcoder != y->elems[i].tc->transcoder) return 0;
    return 1;
}

typedef struct { unsigned char *out; size_t cap, len; const char *pair[2][64]; } path;
static void path_step(const char *s, const char *d, int depth, void *arg) {
    path *p = arg;
    if (depth < 64) { p->pair[0][depth] = s; p->pair[1][depth] = d; }
}

/* The steps between two encodings, each as "source\0destination\0". Returns the length, or -1 when there is no way. */
int64_t bor_ec_path(const unsigned char *s, size_t sn, const unsigned char *d, size_t dn, unsigned char *out, size_t cap) {
    path p;
    size_t len = 0;
    ready();
    int n = transcode_search_path(kept(s, sn), kept(d, dn), path_step, &p);
    if (n < 0 || n > 64) return -1;
    for (int i = 0; i < n; i++) {
        for (int j = 0; j < 2; j++) {
            size_t l = strlen(p.pair[j][i]) + 1;
            if (len + l <= cap) memcpy(out + len, p.pair[j][i], l);
            len += l;
        }
    }
    return (int64_t)len;
}

/* Adds a conversion, or with no source a decorator, at the end. For Encoding::Converter.new with a list of steps. */
static void add_step(const char *s, const char *d, int depth, void *arg) {
    int *a = ((int **)arg)[1];
    if (a[1] != -1) a[1] = rb_econv_add_converter(((rb_econv_t **)arg)[0], s, d, a[0]);
}
int bor_ec_add(uint64_t h, const unsigned char *s, size_t sn, const unsigned char *d, size_t dn) {
    rb_econv_t *ec = EC(h);
    const char *sname = kept(s, sn), *dname = kept(d, dn);
    int state[2] = {ec->num_trans, 0};
    if (sn == 0) return rb_econv_add_converter(ec, "", dname, ec->num_trans);
    void *arg[2] = {ec, state};
    return transcode_search_path(sname, dname, add_step, arg) == -1 || state[1] == -1 ? -1 : 0;
}

/* Names the ends of a converter built step by step, after the first and last conversions in it. */
void bor_ec_name(uint64_t h) {
    rb_econv_t *ec = EC(h);
    ec->source_encoding_name = ec->destination_encoding_name = "";
    for (int i = 0, first = 1; i < ec->num_trans; i++) {
        const rb_transcoder *t = ec->elems[i].tc->transcoder;
        if (DECORATOR_P(t->src_encoding, t->dst_encoding)) continue;
        if (first) { ec->source_encoding_name = t->src_encoding; first = 0; }
        ec->destination_encoding_name = t->dst_encoding;
    }
}

/* Whether the converter from one to the other turns ASCII into something else: decorators go before it. */
int bor_ec_encodes(const unsigned char *s, size_t sn, const unsigned char *d, size_t dn) {
    ready();
    transcoder_entry_t *e = get_transcoder_entry(kept(s, sn), kept(d, dn));
    if (!e || !e->transcoder) return -1;
    return e->transcoder->asciicompat_type == asciicompat_encoder;
}

int64_t bor_ec_asciicompat(const unsigned char *s, size_t n, unsigned char *out, size_t cap) {
    ready();
    return give_name(rb_econv_asciicompat_encoding(kept(s, n)), out, cap);
}
