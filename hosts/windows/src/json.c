// A small JSON reader. Nodes and UTF-16 strings live in one arena per frame.
#include "bor.h"

typedef struct Block Block;
struct Block {
    Block *next;
    size_t used, cap;
    _Alignas(16) char data[];
};
struct Arena {
    Block *top;
};

Arena *arena_new(void) { return calloc(1, sizeof(Arena)); }

void arena_free(Arena *a) {
    if (!a) return;
    for (Block *b = a->top, *n; b; b = n) {
        n = b->next;
        free(b);
    }
    free(a);
}

static void *take(Arena *a, size_t n) {
    n = (n + 15) & ~(size_t)15;
    if (!a->top || a->top->cap - a->top->used < n) {
        size_t cap = n > 65536 ? n : 65536;
        Block *b = malloc(sizeof(Block) + cap);
        if (!b) ExitProcess(3);
        *b = (Block){a->top, 0, cap};
        a->top = b;
    }
    void *p = a->top->data + a->top->used;
    a->top->used += n;
    return memset(p, 0, n);
}

typedef struct {
    Arena *a;
    const char *p, *end;
    int depth;
} Reader;

static void space(Reader *r) {
    while (r->p < r->end && (*r->p == ' ' || *r->p == '\n' || *r->p == '\r' || *r->p == '\t')) r->p++;
}

static int hex4(const char *p) {
    int v = 0;
    for (int i = 0; i < 4; i++) {
        char c = p[i];
        int d = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
        if (d < 0) return -1;
        v = v * 16 + d;
    }
    return v;
}

static wchar_t *string(Reader *r, int *len) {
    if (r->p >= r->end || *r->p != '"') return NULL;
    const char *start = ++r->p;
    while (r->p < r->end && *r->p != '"') r->p += *r->p == '\\' ? 2 : 1;
    if (r->p >= r->end) return NULL;
    const char *stop = r->p++;
    // UTF-16 never needs more units than UTF-8 needs bytes.
    wchar_t *out = take(r->a, (size_t)(stop - start + 1) * 2);
    int n = 0;
    for (const char *p = start; p < stop;) {
        const char *run = p;
        while (p < stop && *p != '\\') p++;
        if (p > run) n += MultiByteToWideChar(CP_UTF8, 0, run, (int)(p - run), out + n, (int)(stop - run));
        if (p >= stop) break;
        char c = p[1];
        p += 2;
        if (c == 'u') {
            int v = stop - p >= 4 ? hex4(p) : -1;
            if (v < 0) return NULL;
            p += 4;
            out[n++] = v ? (wchar_t)v : 0xFFFD;
        } else {
            out[n++] = c == 'n' ? '\n' : c == 't' ? '\t' : c == 'r' ? '\r' : c == 'b' ? '\b' : c == 'f' ? '\f' : c;
        }
    }
    *len = n;
    return out;
}

static J *value(Reader *r) {
    space(r);
    if (r->p >= r->end || r->depth > 200) return NULL;
    J *j = take(r->a, sizeof(J));
    char c = *r->p;
    if (c == '{' || c == '[') {
        char close = c == '{' ? '}' : ']';
        j->kind = c == '{' ? 'o' : 'a';
        r->p++;
        r->depth++;
        J **tail = &j->kids;
        space(r);
        if (r->p < r->end && *r->p == close) {
            r->p++;
            r->depth--;
            return j;
        }
        for (;;) {
            char *key = NULL;
            if (c == '{') {
                space(r);
                const char *from = r->p + 1;
                int n;
                if (!string(r, &n)) return NULL;
                size_t klen = (size_t)(r->p - from - 1);
                key = take(r->a, klen + 1);
                memcpy(key, from, klen); // names in the protocol are plain ASCII
                space(r);
                if (r->p >= r->end || *r->p++ != ':') return NULL;
            }
            J *kid = value(r);
            if (!kid) return NULL;
            kid->key = key;
            *tail = kid;
            tail = &kid->next;
            space(r);
            if (r->p >= r->end) return NULL;
            char d = *r->p++;
            if (d == close) break;
            if (d != ',') return NULL;
        }
        r->depth--;
        return j;
    }
    if (c == '"') {
        j->kind = 's';
        j->s = string(r, &j->len);
        return j->s ? j : NULL;
    }
    static const struct { const char *word; char kind; } words[] = {{"true", 't'}, {"false", 'f'}, {"null", '0'}};
    for (int i = 0; i < 3; i++) {
        size_t n = strlen(words[i].word);
        if ((size_t)(r->end - r->p) >= n && !memcmp(r->p, words[i].word, n)) {
            r->p += n;
            j->kind = words[i].kind;
            return j;
        }
    }
    char buf[64];
    int n = 0;
    while (r->p < r->end && n < 63 && strchr("+-0123456789.eE", *r->p)) buf[n++] = *r->p++;
    buf[n] = 0;
    char *stop;
    j->kind = 'n';
    j->num = strtod(buf, &stop);
    return n && !*stop ? j : NULL;
}

J *json_parse(Arena *a, const char *text, size_t len) {
    Reader r = {a, text, text + len, 0};
    J *j = value(&r);
    space(&r);
    return r.p == r.end ? j : NULL;
}

J *json_get(const J *o, const char *key) {
    if (!o || o->kind != 'o') return NULL;
    for (J *k = o->kids; k; k = k->next)
        if (!strcmp(k->key, key)) return k->kind == '0' ? NULL : k;
    return NULL;
}

const wchar_t *json_str(const J *o, const char *key) {
    J *j = json_get(o, key);
    return j && j->kind == 's' ? j->s : NULL;
}

double json_num(const J *o, const char *key, double fallback) {
    J *j = json_get(o, key);
    return j && j->kind == 'n' ? j->num : fallback;
}

bool json_bool(const J *o, const char *key) {
    J *j = json_get(o, key);
    return j && j->kind == 't';
}

bool json_target(const J *o, const char *key, uint32_t *out) {
    J *j = json_get(o, key);
    if (!j || j->kind != 'n' || j->num < 0 || j->num > 4294967295.0) return false;
    *out = (uint32_t)j->num;
    return true;
}
