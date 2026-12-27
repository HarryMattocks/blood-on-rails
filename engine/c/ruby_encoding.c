/* What strings ask of an encoding, answered by the code CRuby uses. See ../vendor/ruby/COPYING. */
#include "ruby_shim.h"
#include "regint.h"
#include "encodings.h"
#include <langinfo.h>
#include <locale.h>

#define ENCODINGS ((int)(sizeof(encodings) / sizeof(encodings[0])))

/* An encoding by its place in Encoding.list. */
OnigEncoding bor_enc(int index) {
    return index >= 0 && index < ENCODINGS ? encodings[index] : encodings[0];
}

/* Takes on the locale of the environment and gives the name of its encoding. */
size_t bor_locale(char *out, size_t cap) {
    setlocale(LC_CTYPE, "");
    const char *s = nl_langinfo(CODESET);
    size_t n = strlen(s);
    if (n > cap) n = cap;
    memcpy(out, s, n);
    return n;
}

/* The bytes of the character at `at`: above 0 when whole and valid, -1 when invalid, and -1-n when n more are needed. */
int bor_enc_char(int enc, const UChar *p, size_t len, size_t at) {
    return ONIGENC_PRECISE_MBC_ENC_LEN(bor_enc(enc), p + at, p + len);
}

/* Counts characters as CRuby does, an invalid byte being one. Returns 0 for ASCII only, 1 for valid and 2 for broken. */
int bor_enc_scan(int enc, const UChar *p, size_t len, uint64_t *count) {
    OnigEncoding e = bor_enc(enc);
    const UChar *end = p + len;
    size_t min = e->min_enc_len;
    uint64_t n = 0;
    int state = min == 1 ? 0 : 1;
    while (p < end) {
        int l = ONIGENC_PRECISE_MBC_ENC_LEN(e, p, end);
        if (l > 0) {
            if (*p >= 0x80 && state == 0) state = 1;
            p += l;
        } else {
            state = 2;
            p += (size_t)(end - p) < min ? (size_t)(end - p) : min;
        }
        n++;
    }
    *count = n;
    return state;
}

/* The number of the valid character at `at`. */
uint32_t bor_enc_code(int enc, const UChar *p, size_t len, size_t at) {
    return ONIGENC_MBC_TO_CODE(bor_enc(enc), p + at, p + len);
}

/* The most bytes a character can have. */
int bor_enc_longest(int enc) { return ONIGENC_MBC_MAXLEN(bor_enc(enc)); }

/* Bytes that hold `code`: 0 or less when the encoding has no such character. */
int bor_enc_code_len(int enc, uint32_t code) {
    return ONIGENC_CODE_TO_MBCLEN(bor_enc(enc), code);
}

/* Writes the character into at least 8 bytes. Returns its length, below 0 when there is none. */
int bor_enc_put(int enc, uint32_t code, UChar *out) {
    return ONIGENC_CODE_TO_MBC(bor_enc(enc), code, out);
}

int bor_enc_is(int enc, uint32_t code, int ctype) {
    return ONIGENC_IS_CODE_CTYPE(bor_enc(enc), code, ctype) != 0;
}

/* The start of the character that holds the byte at `at`. */
/* `at` is below `len`. The two-byte forms of Unicode look at two bytes, which half a character at the end does not have. */
size_t bor_enc_head(int enc, const UChar *p, size_t len, size_t at) {
    if (bor_enc(enc)->min_enc_len == 2 && (at & 1) == 0 && at + 1 >= len) return at;
    return (size_t)(onigenc_get_left_adjust_char_head(bor_enc(enc), p, p + at, p + len) - p);
}

/* Maps the case of as many characters from `*at` on as fit in `out`. Returns the bytes written, below 0 when a character is invalid. */
int bor_enc_case(int enc, uint32_t *flags, const UChar *p, size_t len, size_t *at, UChar *out, size_t cap) {
    OnigEncoding e = bor_enc(enc);
    const UChar *q = p + *at;
    OnigCaseFoldType f = *flags;
    int n = (*flags & ONIGENC_CASE_ASCII_ONLY) ? onigenc_ascii_only_case_map(&f, &q, p + len, out, out + cap, e)
                                               : e->case_map(&f, &q, p + len, out, out + cap, e);
    *flags = f;
    *at = (size_t)(q - p);
    return n;
}

/* From regcomp.c, for a build without the matcher: which of a sorted list of ranges holds a character. */
__attribute__((weak)) int onig_is_in_code_range(const UChar *p, OnigCodePoint code) {
    const OnigCodePoint *data = (const OnigCodePoint *)p;
    OnigCodePoint n = *data++, low = 0, high = n;
    while (low < high) {
        OnigCodePoint x = (low + high) >> 1;
        if (code > data[x * 2 + 1]) low = x + 1; else high = x;
    }
    return low < n && code >= data[low * 2];
}
