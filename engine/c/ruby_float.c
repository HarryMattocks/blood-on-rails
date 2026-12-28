/* Text to floats and back with the same code CRuby uses, so every digit is the same.
 * Parts adapted from Ruby's numeric.c and object.c. See ../vendor/ruby/COPYING. */
#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void *checked_malloc(size_t n) {
    void *p = malloc(n ? n : 1);
    if (!p) { fputs("[FATAL] failed to allocate memory\n", stderr); abort(); }
    return p;
}

#define SIZEOF_INT __SIZEOF_INT__
#define SIZEOF_LONG __SIZEOF_LONG__
#define SIZEOF_LONG_LONG __SIZEOF_LONG_LONG__
#define SIZEOF_VOIDP __SIZEOF_POINTER__
#define SIZEOF_SIZE_T __SIZEOF_SIZE_T__
#define SIZEOF_PTRDIFF_T __SIZEOF_PTRDIFF_T__
#define HAVE_LONG_LONG 1
#define LONG_LONG long long
#ifndef FALLTHROUGH
#define FALLTHROUGH ((void)0)
#endif
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
#define WORDS_BIGENDIAN 1
#endif

/* ---- dtoa.c ---- lock-free, so any thread may call it. */
static const char bor_hexdigits[] = "0123456789abcdef0123456789ABCDEF";
#define hexdigit bor_hexdigits
#define LIKELY(x) __builtin_expect(!!(x), 1)
#define UNLIKELY(x) __builtin_expect(!!(x), 0)
#define ATOMIC_PTR_CAS(var, old, new) __sync_val_compare_and_swap(&(var), (old), (new))
#undef strtod
#define strtod bor_strtod
#define dtoa bor_dtoa
#define hdtoa bor_hdtoa
#define malloc checked_malloc
double strtod(const char *s00, char **se);
char *dtoa(double d_, int mode, int ndigits, int *decpt, int *sign, char **rve);
char *hdtoa(double d, const char *xdigs, int ndigits, int *decpt, int *sign, char **rve);
#include "../vendor/ruby/dtoa.c"
#undef malloc

/* ---- vsnprintf.c ---- */
#define ATTRIBUTE_NO_ADDRESS_SAFETY_ANALYSIS(x) x
#define MAYBE_UNUSED(x) x __attribute__((unused))
#define FILE bor_printf_buffer
#define __sbuf bor_printf_sbuf
#define __sFILE bor_printf_sfile
#undef feof
#undef ferror
#undef clearerr
#undef fileno
#if SIZEOF_LONG < SIZEOF_LONG_LONG
# if SIZEOF_LONG_LONG == SIZEOF_VOIDP
#  define _HAVE_LLP64_
# endif
# define _HAVE_SANE_QUAD_
# define quad_t LONG_LONG
# define u_quad_t unsigned LONG_LONG
#endif
#define FLOATING_POINT 1
#define BSD__dtoa bor_dtoa
#define BSD__hdtoa bor_hdtoa
#define lower_hexdigits (bor_hexdigits + 0)
#define upper_hexdigits (bor_hexdigits + 16)
#include "../vendor/ruby/vsnprintf.c"

/* Like snprintf: writes at most n bytes with the closing NUL, and returns how many it wanted. */
static int bsd_snprintf(char *str, size_t n, const char *fmt, ...) {
    va_list ap;
    FILE f;
    f._flags = __SWR | __SSTR;
    f._bf._base = f._p = (unsigned char *)str;
    f._bf._size = f._w = n - 1;
    f.vwrite = BSD__sfvwrite;
    f.vextra = 0;
    va_start(ap, fmt);
    int ret = (int)BSD_vfprintf(&f, fmt, ap);
    va_end(ap);
    *f._p = 0;
    return ret;
}

/* Float#to_s. `out` holds at least 32 bytes. */
size_t bor_float_text(double value, char *out, size_t cap) {
    (void)cap;
    char *w = out, *e;
    int sign, decpt;
    if (isinf(value)) { const char *t = value > 0 ? "Infinity" : "-Infinity"; size_t n = strlen(t); memcpy(out, t, n); return n; }
    if (isnan(value)) { memcpy(out, "NaN", 3); return 3; }
    char *p = bor_dtoa(value, 0, 0, &decpt, &sign, &e);
    int digs = (int)(e - p);
    if (sign) *w++ = '-';
    if (decpt > 0 && decpt < digs) {
        memcpy(w, p, decpt); w += decpt;
        *w++ = '.';
        memcpy(w, p + decpt, digs - decpt); w += digs - decpt;
    }
    else if (decpt > 0 && decpt <= DBL_DIG) {
        memcpy(w, p, digs); w += digs;
        memset(w, '0', decpt - digs); w += decpt - digs;
        memcpy(w, ".0", 2); w += 2;
    }
    else if (decpt <= 0 && decpt > -4) {
        memcpy(w, "0.", 2); w += 2;
        memset(w, '0', -decpt); w += -decpt;
        memcpy(w, p, digs); w += digs;
    }
    else {
        *w++ = p[0];
        *w++ = '.';
        if (digs > 1) { memcpy(w, p + 1, digs - 1); w += digs - 1; } else *w++ = '0';
        int x = decpt - 1;
        *w++ = 'e';
        *w++ = x < 0 ? '-' : '+';
        if (x < 0) x = -x;
        if (x >= 100) { *w++ = '0' + x / 100; x %= 100; }
        *w++ = '0' + x / 10;
        *w++ = '0' + x % 10;
    }
    free(p);
    return (size_t)(w - out);
}

/* One finite float through %e, %f, %g or %a. Flags: 1 #, 2 +, 4 -, 8 0, 16 space. Width and precision are -1 for none.
 * Returns the length wanted; `out` is complete when that is less than `cap`. */
int64_t bor_float_format(double value, int32_t conv, int32_t flags, int32_t width, int32_t prec, char *out, size_t cap) {
    char fmt[48], *p = fmt;
    *p++ = '%';
    if (flags & 1) *p++ = '#';
    if (flags & 2) *p++ = '+';
    if (flags & 4) *p++ = '-';
    if (flags & 8) *p++ = '0';
    if (flags & 16) *p++ = ' ';
    if (width >= 0) p += snprintf(p, 12, "%d", width);
    if (prec >= 0) p += snprintf(p, 13, ".%d", prec);
    *p++ = (char)conv;
    *p = 0;
    int ret = bsd_snprintf(out, cap, fmt, value);
    /* It counts wrong past a thousand digits. What it wrote is right, when there was room. */
    size_t n = strlen(out);
    return ret >= 0 && n + 1 < cap ? (int64_t)n : ret;
}

/* ---- rb_cstr_to_dbl ---- */
#define SPACE(c) ((c) == ' ' || ((c) >= '\t' && (c) <= '\r'))
#define DIGIT(c) ((c) >= '0' && (c) <= '9')

static int cstr_to_double(const char *p, int badcheck, double *out, int *range) {
    char *end;
    double d;
    while (SPACE(*p)) p++;
    *out = 0.0;
    if (!badcheck && p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) return 1;
    errno = 0;
    d = bor_strtod(p, &end);
    if (errno == ERANGE) { *range = 1; errno = 0; }
    if (p == end) { *out = d; return !badcheck; }
    if (*end) {
        char buf[DBL_DIG * 4 + 10];
        char *n = buf;
        char *const init_e = buf + DBL_DIG * 4;
        char *e = init_e;
        char prev = 0;
        int dot_seen = 0;

        switch (*p) { case '+': case '-': prev = *n++ = *p++; }
        if (*p == '0') {
            prev = *n++ = '0';
            while (*++p == '0');
        }
        while (p < end && n < e) prev = *n++ = *p++;
        while (*p) {
            if (*p == '_') {
                /* remove an underscore between digits */
                if (n == buf || !DIGIT(prev) || (++p, !DIGIT(*p))) {
                    if (badcheck) return 0;
                    break;
                }
            }
            prev = *p++;
            if (e == init_e && (prev == 'e' || prev == 'E' || prev == 'p' || prev == 'P')) {
                e = buf + sizeof(buf) - 1;
                *n++ = prev;
                switch (*p) { case '+': case '-': prev = *n++ = *p++; }
                if (*p == '0') {
                    prev = *n++ = '0';
                    while (*++p == '0');
                }
                continue;
            }
            else if (SPACE(prev)) {
                while (SPACE(*p)) ++p;
                if (*p) {
                    if (badcheck) return 0;
                    break;
                }
            }
            else if (prev == '.' ? dot_seen++ : !DIGIT(prev)) {
                if (badcheck) return 0;
                break;
            }
            if (n < e) *n++ = prev;
        }
        *n = '\0';
        p = buf;
        if (!badcheck && p[0] == '0' && (p[1] == 'x' || p[1] == 'X')) return 1;
        d = bor_strtod(p, &end);
        if (errno == ERANGE) { *range = 1; errno = 0; }
        if (badcheck) {
            if (!end || p == end) return 0;
            while (*end && SPACE(*end)) end++;
            if (*end) return 0;
        }
    }
    *out = d;
    return 1;
}

/* String#to_f, or with `strict` Float(). Returns 0 for text that is not a float, 1 for one, and 3 when it was out of
 * range. The caller has refused NULs when strict. */
int32_t bor_float_parse(const char *s, size_t len, int32_t strict, double *out) {
    char small[128], *copy = len < sizeof small ? small : checked_malloc(len + 1);
    int range = 0;
    memcpy(copy, s, len);
    copy[len] = 0;
    int ok = cstr_to_double(copy, strict, out, &range);
    if (copy != small) free(copy);
    return ok ? (range ? 3 : 1) : 0;
}
