/* Regexps: Ruby's matcher, and the parts of its re.c that prepare patterns for it and show them. The functions up to
 * `the engine's side` are from re.c, util.c and string.c of Ruby 3.3 with strings replaced by a growing buffer, under the
 * terms in ../vendor/ruby/COPYING. Nothing here is shared between threads except a pattern itself, which one engine owns. */
#include "ruby_shim.h"
#undef rb_raise

/* Warnings are kept for the engine to print. */
void bor_re_warn(const char *s);
#define DEFAULT_WARN_FUNCTION bor_re_warn
#define DEFAULT_VERB_WARN_FUNCTION bor_re_warn
#define rb_warn(fmt, s) bor_re_warn(s)
#define rb_compile_warn(file, line, fmt, s) bor_re_warn(s)
static __thread int bor_verbose;
#define ruby_verbose bor_verbose
#ifndef RTEST
#define RTEST(x) (x)
#endif
#define rb_thread_check_ints() ((void)0)
#define ISALNUM(c) ((unsigned)(((c) | 32) - 'a') < 26 || (unsigned)((c) - '0') < 10)

#include "regint.h"
#include "regparse.h"
bool rb_reg_timeout_p(regex_t *reg, void *end_time);

#include "regparse.c"
#undef JUMP
#include "regcomp.c"
#include "regexec.c"
#include "regerror.c"
#include "regsyntax.c"

#include <time.h>

extern OnigEncoding bor_enc(int index);

/* ---------- a growing buffer for text on its way to the engine ---------- */

typedef struct { char *p; size_t n, cap; } Buf;

static void buf_cat(Buf *b, const char *s, long n) {
    if (n <= 0) return;
    if (b->n + (size_t)n > b->cap) {
        b->cap = (b->n + (size_t)n) * 2 + 64;
        b->p = xrealloc(b->p, b->cap);
    }
    memcpy(b->p + b->n, s, (size_t)n);
    b->n += (size_t)n;
}
static void buf_str(Buf *b, const char *s) { buf_cat(b, s, (long)strlen(s)); }

static __thread Buf result, warned, unescaped;

/* Each warning is kept as its length and its text. */
void bor_re_warn(const char *s) { int32_t n = (int32_t)strlen(s); buf_cat(&warned, (const char *)&n, sizeof n); buf_cat(&warned, s, n); }

/* ---------- encodings by number ---------- */

/* `how`: 1 when ASCII is held as it is, 2 for a dummy, 4 for a form of Unicode. */
typedef struct { OnigEncoding e; int index, how; } Enc;
typedef const Enc rb_encoding;
#define ASCII_COMPAT 1
#define DUMMY 2
#define UNICODE 4

static const Enc enc_binary = { ONIG_ENCODING_ASCII, 0, ASCII_COMPAT };
static __thread Enc enc_usascii, enc_utf8, enc_other;

/* The same encoding always gives the same pointer while one call lasts. */
static rb_encoding *enc_of(int index, int how) {
    if (index == 0) return &enc_binary;
    Enc *e = index == 1 ? &enc_utf8 : index == 2 ? &enc_usascii : &enc_other;
    e->e = bor_enc(index); e->index = index; e->how = how;
    return e;
}
static rb_encoding *us_ascii(void) { return enc_of(2, ASCII_COMPAT); }
static rb_encoding *rb_utf8_encoding(void) { return enc_of(1, ASCII_COMPAT | UNICODE); }

#define rb_enc_asciicompat(e) (((e)->how & ASCII_COMPAT) != 0)
#define rb_enc_unicode_p(e) (((e)->how & UNICODE) != 0)
#define rb_is_usascii_enc(e) ((e)->index == 2)
#define rb_enc_mbmaxlen(x) ONIGENC_MBC_MAXLEN((x)->e)
#define rb_enc_isprint(c, x) ONIGENC_IS_CODE_PRINT((x)->e, (c))
#define rb_enc_isspace(c, x) ONIGENC_IS_CODE_SPACE((x)->e, (c))
#define rb_enc_mbc_to_codepoint(p, q, x) ONIGENC_MBC_TO_CODE((x)->e, (const UChar *)(p), (const UChar *)(q))
#define MBCLEN_CHARFOUND_P(r) ONIGENC_MBCLEN_CHARFOUND_P(r)
#define MBCLEN_CHARFOUND_LEN(r) ONIGENC_MBCLEN_CHARFOUND_LEN(r)
#define MBCLEN_INVALID_P(r) ONIGENC_MBCLEN_INVALID_P(r)
#define MBCLEN_NEEDMORE_P(r) ONIGENC_MBCLEN_NEEDMORE_P(r)
#undef ISPRINT
#undef ISSPACE
#define ISPRINT(c) ((c) >= 0x20 && (c) < 0x7f)
#define ISSPACE(c) ((c) == ' ' || ((c) >= '\t' && (c) <= '\r'))

static int rb_enc_precise_mbclen(const char *p, const char *e, rb_encoding *enc) {
    if (e <= p) return ONIGENC_CONSTRUCT_MBCLEN_NEEDMORE(1);
    int n = ONIGENC_PRECISE_MBC_ENC_LEN(enc->e, (const UChar *)p, (const UChar *)e);
    if (e - p < n) return ONIGENC_CONSTRUCT_MBCLEN_NEEDMORE(n - (int)(e - p));
    return n;
}

/* The length of the character at `p`, whatever is there. */
static int mbclen(const char *p, const char *e, rb_encoding *enc) {
    int n = rb_enc_precise_mbclen(p, e, enc);
    if (MBCLEN_CHARFOUND_P(n) && MBCLEN_CHARFOUND_LEN(n) <= e - p) return MBCLEN_CHARFOUND_LEN(n);
    int min = ONIGENC_MBC_MINLEN(enc->e);
    return min <= e - p ? min : (int)(e - p);
}

static int rb_enc_ascget(const char *p, const char *e, int *len, rb_encoding *enc) {
    unsigned int c;
    int l;
    if (e <= p) return -1;
    if (rb_enc_asciicompat(enc)) {
        c = (unsigned char)*p;
        if (c >= 0x80) return -1;
        if (len) *len = 1;
        return (int)c;
    }
    l = rb_enc_precise_mbclen(p, e, enc);
    if (!MBCLEN_CHARFOUND_P(l)) return -1;
    c = rb_enc_mbc_to_codepoint(p, e, enc);
    if (c >= 0x80) return -1;
    if (len) *len = l;
    return (int)c;
}

/* 0 for ASCII only, 1 for valid and 2 for broken. */
static int text_state(const char *p, const char *e, rb_encoding *enc) {
    int state = rb_enc_asciicompat(enc) ? 0 : 1;
    while (p < e) {
        if (!(*p & 0x80) && rb_enc_asciicompat(enc)) {
            uint64_t eight;
            while (e - p >= 8 && (memcpy(&eight, p, 8), !(eight & UINT64_C(0x8080808080808080)))) p += 8;
            while (p < e && !(*p & 0x80)) p++;
            continue;
        }
        int n = rb_enc_precise_mbclen(p, e, enc);
        if (!MBCLEN_CHARFOUND_P(n)) return 2;
        state = 1;
        p += MBCLEN_CHARFOUND_LEN(n);
    }
    return state;
}

/* ---------- from Ruby's re.c and what it uses ---------- */

typedef char onig_errmsg_buffer[ONIG_MAX_ERROR_MESSAGE_LEN];
#define errcpy(err, msg) snprintf((err), ONIG_MAX_ERROR_MESSAGE_LEN, "%s", (msg))
enum { OPTBUF_SIZE = 4 };
#define CHAR_ESC_LEN 13
#define castchar(c) ((char)(c))

static unsigned long ruby_scan_oct(const char *start, size_t len, size_t *retlen) {
    const char *s = start;
    unsigned long retval = 0;
    for (size_t i = 0; i < len; i++) {
        if (s[0] < '0' || '7' < s[0]) break;
        retval = retval << 3 | (unsigned long)(*s++ - '0');
    }
    *retlen = (size_t)(s - start);
    return retval;
}
static unsigned long ruby_scan_hex(const char *start, size_t len, size_t *retlen) {
    const char *s = start;
    unsigned long retval = 0;
    for (size_t i = 0; i < len; i++, s++) {
        int c = (unsigned char)*s, d;
        if (c >= '0' && c <= '9') d = c - '0';
        else if ((c | 32) >= 'a' && (c | 32) <= 'f') d = (c | 32) - 'a' + 10;
        else break;
        retval = retval << 4 | (unsigned long)d;
    }
    *retlen = (size_t)(s - start);
    return retval;
}
#define scan_oct(p, n, r) (int)ruby_scan_oct((p), (size_t)(n), (r))
#define scan_hex(p, n, r) (int)ruby_scan_hex((p), (size_t)(n), (r))

/* Only called for what check_unicode_range lets through. */
static int rb_uv_to_utf8(char buf[6], unsigned long uv) {
    if (uv <= 0x7ff) {
        buf[0] = castchar(((uv >> 6) & 0xff) | 0xc0);
        buf[1] = castchar((uv & 0x3f) | 0x80);
        return 2;
    }
    if (uv <= 0xffff) {
        buf[0] = castchar(((uv >> 12) & 0xff) | 0xe0);
        buf[1] = castchar(((uv >> 6) & 0x3f) | 0x80);
        buf[2] = castchar((uv & 0x3f) | 0x80);
        return 3;
    }
    buf[0] = castchar(((uv >> 18) & 0xff) | 0xf0);
    buf[1] = castchar(((uv >> 12) & 0x3f) | 0x80);
    buf[2] = castchar(((uv >> 6) & 0x3f) | 0x80);
    buf[3] = castchar((uv & 0x3f) | 0x80);
    return 4;
}

static void cat_escaped_char(Buf *str, unsigned int c, int unicode_p) {
    char buf[CHAR_ESC_LEN + 1];
    if (unicode_p) {
        if (c < 0x7F && ISPRINT(c)) snprintf(buf, CHAR_ESC_LEN, "%c", c);
        else if (c < 0x10000) snprintf(buf, CHAR_ESC_LEN, "\\u%04X", c);
        else snprintf(buf, CHAR_ESC_LEN, "\\u{%X}", c);
    }
    else if (c < 0x100) snprintf(buf, CHAR_ESC_LEN, "\\x%02X", c);
    else snprintf(buf, CHAR_ESC_LEN, "\\x{%X}", c);
    buf_str(str, buf);
}

static int
char_to_option(int c)
{
    int val;

    switch (c) {
      case 'i':
        val = ONIG_OPTION_IGNORECASE;
        break;
      case 'x':
        val = ONIG_OPTION_EXTEND;
        break;
      case 'm':
        val = ONIG_OPTION_MULTILINE;
        break;
      default:
        val = 0;
        break;
    }
    return val;
}

static char *
option_to_str(char str[OPTBUF_SIZE], int options)
{
    char *p = str;
    if (options & ONIG_OPTION_MULTILINE) *p++ = 'm';
    if (options & ONIG_OPTION_IGNORECASE) *p++ = 'i';
    if (options & ONIG_OPTION_EXTEND) *p++ = 'x';
    *p = 0;
    return str;
}

static void
rb_reg_expr_str(Buf *str, const char *s, long len,
                rb_encoding *enc, rb_encoding *resenc, int term)
{
    const char *p, *pend;
    int need_escape = 0;
    int c, clen;

    p = s; pend = p + len;
    if (rb_enc_asciicompat(enc) && text_state(p, pend, enc) != 2) {
        while (p < pend) {
            c = rb_enc_ascget(p, pend, &clen, enc);
            if (c == -1) {
                if (enc == resenc) {
                    p += mbclen(p, pend, enc);
                }
                else {
                    need_escape = 1;
                    break;
                }
            }
            else if (c != term && rb_enc_isprint(c, enc)) {
                p += clen;
            }
            else {
                need_escape = 1;
                break;
            }
        }
    }
    else {
        need_escape = 1;
    }

    if (!need_escape) {
        buf_cat(str, s, len);
    }
    else {
        int unicode_p = rb_enc_unicode_p(enc);
        p = s;
        while (p<pend) {
            c = rb_enc_ascget(p, pend, &clen, enc);
            if (c == '\\' && p+clen < pend) {
                int n = clen + mbclen(p+clen, pend, enc);
                buf_cat(str, p, n);
                p += n;
                continue;
            }
            else if (c == -1) {
                clen = rb_enc_precise_mbclen(p, pend, enc);
                if (!MBCLEN_CHARFOUND_P(clen)) {
                    c = (unsigned char)*p;
                    clen = 1;
                    goto hex;
                }
                if (resenc) {
                    unsigned int c = rb_enc_mbc_to_codepoint(p, pend, enc);
                    cat_escaped_char(str, c, unicode_p);
                }
                else {
                    clen = MBCLEN_CHARFOUND_LEN(clen);
                    buf_cat(str, p, clen);
                }
            }
            else if (c == term) {
                char c = '\\';
                buf_cat(str, &c, 1);
                buf_cat(str, p, clen);
            }
            else if (rb_enc_isprint(c, enc)) {
                buf_cat(str, p, clen);
            }
            else if (!rb_enc_isspace(c, enc)) {
                char b[8];

              hex:
                snprintf(b, sizeof(b), "\\x%02X", c);
                buf_cat(str, b, 4);
            }
            else {
                buf_cat(str, p, clen);
            }
            p += clen;
        }
    }
}

static int
read_escaped_byte(const char **pp, const char *end, onig_errmsg_buffer err)
{
    const char *p = *pp;
    int code;
    int meta_prefix = 0, ctrl_prefix = 0;
    size_t len;

    if (p == end || *p++ != '\\') {
        errcpy(err, "too short escaped multibyte character");
        return -1;
    }

again:
    if (p == end) {
        errcpy(err, "too short escape sequence");
        return -1;
    }
    switch (*p++) {
      case '\\': code = '\\'; break;
      case 'n': code = '\n'; break;
      case 't': code = '\t'; break;
      case 'r': code = '\r'; break;
      case 'f': code = '\f'; break;
      case 'v': code = '\013'; break;
      case 'a': code = '\007'; break;
      case 'e': code = '\033'; break;

      /* \OOO */
      case '0': case '1': case '2': case '3':
      case '4': case '5': case '6': case '7':
        p--;
        code = scan_oct(p, end < p+3 ? end-p : 3, &len);
        p += len;
        break;

      case 'x': /* \xHH */
        code = scan_hex(p, end < p+2 ? end-p : 2, &len);
        if (len < 1) {
            errcpy(err, "invalid hex escape");
            return -1;
        }
        p += len;
        break;

      case 'M': /* \M-X, \M-\C-X, \M-\cX */
        if (meta_prefix) {
            errcpy(err, "duplicate meta escape");
            return -1;
        }
        meta_prefix = 1;
        if (p+1 < end && *p++ == '-' && (*p & 0x80) == 0) {
            if (*p == '\\') {
                p++;
                goto again;
            }
            else {
                code = *p++;
                break;
            }
        }
        errcpy(err, "too short meta escape");
        return -1;

      case 'C': /* \C-X, \C-\M-X */
        if (p == end || *p++ != '-') {
            errcpy(err, "too short control escape");
            return -1;
        }
      case 'c': /* \cX, \c\M-X */
        if (ctrl_prefix) {
            errcpy(err, "duplicate control escape");
            return -1;
        }
        ctrl_prefix = 1;
        if (p < end && (*p & 0x80) == 0) {
            if (*p == '\\') {
                p++;
                goto again;
            }
            else {
                code = *p++;
                break;
            }
        }
        errcpy(err, "too short control escape");
        return -1;

      default:
        errcpy(err, "unexpected escape sequence");
        return -1;
    }
    if (code < 0 || 0xff < code) {
        errcpy(err, "invalid escape code");
        return -1;
    }

    if (ctrl_prefix)
        code &= 0x1f;
    if (meta_prefix)
        code |= 0x80;

    *pp = p;
    return code;
}

static int
unescape_escaped_nonascii(const char **pp, const char *end, rb_encoding *enc,
        Buf *buf, rb_encoding **encp, onig_errmsg_buffer err)
{
    const char *p = *pp;
    int chmaxlen = rb_enc_mbmaxlen(enc);
    unsigned char *area = ALLOCA_N(unsigned char, chmaxlen);
    char *chbuf = (char *)area;
    int chlen = 0;
    int byte;
    int l;

    memset(chbuf, 0, chmaxlen);

    byte = read_escaped_byte(&p, end, err);
    if (byte == -1) {
        return -1;
    }

    area[chlen++] = byte;
    while (chlen < chmaxlen &&
           MBCLEN_NEEDMORE_P(rb_enc_precise_mbclen(chbuf, chbuf+chlen, enc))) {
        byte = read_escaped_byte(&p, end, err);
        if (byte == -1) {
            return -1;
        }
        area[chlen++] = byte;
    }

    l = rb_enc_precise_mbclen(chbuf, chbuf+chlen, enc);
    if (MBCLEN_INVALID_P(l)) {
        errcpy(err, "invalid multibyte escape");
        return -1;
    }
    if (1 < chlen || (area[0] & 0x80)) {
        buf_cat(buf, chbuf, chlen);

        if (*encp == 0)
            *encp = enc;
        else if (*encp != enc) {
            errcpy(err, "escaped non ASCII character in UTF-8 regexp");
            return -1;
        }
    }
    else {
        char escbuf[5];
        snprintf(escbuf, sizeof(escbuf), "\\x%02X", area[0]&0xff);
        buf_cat(buf, escbuf, 4);
    }
    *pp = p;
    return 0;
}

static int
check_unicode_range(unsigned long code, onig_errmsg_buffer err)
{
    if ((0xd800 <= code && code <= 0xdfff) || /* Surrogates */
        0x10ffff < code) {
        errcpy(err, "invalid Unicode range");
        return -1;
    }
    return 0;
}

static int
append_utf8(unsigned long uv,
        Buf *buf, rb_encoding **encp, onig_errmsg_buffer err)
{
    if (check_unicode_range(uv, err) != 0)
        return -1;
    if (uv < 0x80) {
        char escbuf[5];
        snprintf(escbuf, sizeof(escbuf), "\\x%02X", (int)uv);
        buf_cat(buf, escbuf, 4);
    }
    else {
        int len;
        char utf8buf[6];
        len = rb_uv_to_utf8(utf8buf, uv);
        buf_cat(buf, utf8buf, len);

        if (*encp == 0)
            *encp = rb_utf8_encoding();
        else if (*encp != rb_utf8_encoding()) {
            errcpy(err, "UTF-8 character in non UTF-8 regexp");
            return -1;
        }
    }
    return 0;
}

static int
unescape_unicode_list(const char **pp, const char *end,
        Buf *buf, rb_encoding **encp, onig_errmsg_buffer err)
{
    const char *p = *pp;
    int has_unicode = 0;
    unsigned long code;
    size_t len;

    while (p < end && ISSPACE(*p)) p++;

    while (1) {
        code = ruby_scan_hex(p, end-p, &len);
        if (len == 0)
            break;
        if (6 < len) { /* max 10FFFF */
            errcpy(err, "invalid Unicode range");
            return -1;
        }
        p += len;
        if (append_utf8(code, buf, encp, err) != 0)
            return -1;
        has_unicode = 1;

        while (p < end && ISSPACE(*p)) p++;
    }

    if (has_unicode == 0) {
        errcpy(err, "invalid Unicode list");
        return -1;
    }

    *pp = p;

    return 0;
}

static int
unescape_unicode_bmp(const char **pp, const char *end,
        Buf *buf, rb_encoding **encp, onig_errmsg_buffer err)
{
    const char *p = *pp;
    size_t len;
    unsigned long code;

    if (end < p+4) {
        errcpy(err, "invalid Unicode escape");
        return -1;
    }
    code = ruby_scan_hex(p, 4, &len);
    if (len != 4) {
        errcpy(err, "invalid Unicode escape");
        return -1;
    }
    if (append_utf8(code, buf, encp, err) != 0)
        return -1;
    *pp = p + 4;
    return 0;
}

static int
unescape_nonascii0(const char **pp, const char *end, rb_encoding *enc,
        Buf *buf, rb_encoding **encp, int *has_property,
        onig_errmsg_buffer err, int options, int recurse)
{
    const char *p = *pp;
    unsigned char c;
    char smallbuf[2];
    int in_char_class = 0;
    int parens = 1; /* ignored unless recurse is true */
    int extended_mode = options & ONIG_OPTION_EXTEND;

begin_scan:
    while (p < end) {
        int chlen = rb_enc_precise_mbclen(p, end, enc);
        if (!MBCLEN_CHARFOUND_P(chlen)) {
          invalid_multibyte:
            errcpy(err, "invalid multibyte character");
            return -1;
        }
        chlen = MBCLEN_CHARFOUND_LEN(chlen);
        if (1 < chlen || (*p & 0x80)) {
          multibyte:
            buf_cat(buf, p, chlen);
            p += chlen;
            if (*encp == 0)
                *encp = enc;
            else if (*encp != enc) {
                errcpy(err, "non ASCII character in UTF-8 regexp");
                return -1;
            }
            continue;
        }

        switch (c = *p++) {
          case '\\':
            if (p == end) {
                errcpy(err, "too short escape sequence");
                return -1;
            }
            chlen = rb_enc_precise_mbclen(p, end, enc);
            if (!MBCLEN_CHARFOUND_P(chlen)) {
                goto invalid_multibyte;
            }
            if ((chlen = MBCLEN_CHARFOUND_LEN(chlen)) > 1) {
                /* include the previous backslash */
                --p;
                ++chlen;
                goto multibyte;
            }
            switch (c = *p++) {
              case '1': case '2': case '3':
              case '4': case '5': case '6': case '7': /* \O, \OO, \OOO or backref */
                {
                    size_t len = end-(p-1), octlen;
                    if (ruby_scan_oct(p-1, len < 3 ? len : 3, &octlen) <= 0177) {
                        /* backref or 7bit octal.
                           no need to unescape anyway.
                           re-escaping may break backref */
                        goto escape_asis;
                    }
                }
                /* xxx: How about more than 199 subexpressions? */

              case '0': /* \0, \0O, \0OO */

              case 'x': /* \xHH */
              case 'c': /* \cX, \c\M-X */
              case 'C': /* \C-X, \C-\M-X */
              case 'M': /* \M-X, \M-\C-X, \M-\cX */
                p = p-2;
                if (rb_is_usascii_enc(enc)) {
                    const char *pbeg = p;
                    int byte = read_escaped_byte(&p, end, err);
                    if (byte == -1) return -1;
                    c = byte;
                    buf_cat(buf, pbeg, p-pbeg);
                }
                else {
                    if (unescape_escaped_nonascii(&p, end, enc, buf, encp, err) != 0)
                        return -1;
                }
                break;

              case 'u':
                if (p == end) {
                    errcpy(err, "too short escape sequence");
                    return -1;
                }
                if (*p == '{') {
                    /* \u{H HH HHH HHHH HHHHH HHHHHH ...} */
                    p++;
                    if (unescape_unicode_list(&p, end, buf, encp, err) != 0)
                        return -1;
                    if (p == end || *p++ != '}') {
                        errcpy(err, "invalid Unicode list");
                        return -1;
                    }
                    break;
                }
                else {
                    /* \uHHHH */
                    if (unescape_unicode_bmp(&p, end, buf, encp, err) != 0)
                        return -1;
                    break;
                }

              case 'p': /* \p{Hiragana} */
              case 'P':
                if (!*encp) {
                    *has_property = 1;
                }
                goto escape_asis;

              default: /* \n, \\, \d, \9, etc. */
escape_asis:
                smallbuf[0] = '\\';
                smallbuf[1] = c;
                buf_cat(buf, smallbuf, 2);
                break;
            }
            break;

          case '#':
            if (extended_mode && !in_char_class) {
                /* consume and ignore comment in extended regexp */
                while ((p < end) && ((c = *p++) != '\n')) {
                    if ((c & 0x80) && !*encp && enc == rb_utf8_encoding()) {
                        *encp = enc;
                    }
                }
                buf_cat(buf, "(?#)", 4);
                break;
            }
            buf_cat(buf, (char *)&c, 1);
            break;
          case '[':
            in_char_class++;
            buf_cat(buf, (char *)&c, 1);
            break;
          case ']':
            if (in_char_class) {
                in_char_class--;
            }
            buf_cat(buf, (char *)&c, 1);
            break;
          case ')':
            buf_cat(buf, (char *)&c, 1);
            if (!in_char_class && recurse) {
                if (--parens == 0) {
                    *pp = p;
                    return 0;
                }
            }
            break;
          case '(':
            if (!in_char_class && p + 1 < end && *p == '?') {
                if (*(p+1) == '#') {
                    /* (?# is comment inside any regexp, and content inside should be ignored */
                    const char *orig_p = p;
                    int cont = 1;

                    while (cont && (p < end)) {
                        switch (c = *p++) {
                          default:
                            if (!(c & 0x80)) break;
                            if (!*encp && enc == rb_utf8_encoding()) {
                                *encp = enc;
                            }
                            --p;
                            /* fallthrough */
                          case '\\':
                            chlen = rb_enc_precise_mbclen(p, end, enc);
                            if (!MBCLEN_CHARFOUND_P(chlen)) {
                                goto invalid_multibyte;
                            }
                            p += MBCLEN_CHARFOUND_LEN(chlen);
                            break;
                          case ')':
                            cont = 0;
                            break;
                        }
                    }

                    if (cont) {
                        /* unterminated (?#, rewind so it is syntax error */
                        p = orig_p;
                        c = '(';
                        buf_cat(buf, (char *)&c, 1);
                    }
                    else {
                        buf_cat(buf, "(?#)", 4);
                    }
                    break;
                }
                else {
                    /* potential change of extended option */
                    int invert = 0;
                    int local_extend = 0;
                    const char *s;

                    if (recurse) {
                        parens++;
                    }

                    for(s = p+1; s < end; s++) {
                        switch(*s) {
                            case 'x':
                                local_extend = invert ? -1 : 1;
                                break;
                            case '-':
                                invert = 1;
                                break;
                            case ':':
                            case ')':
                                if (local_extend == 0 ||
                                    (local_extend == -1 && !extended_mode) ||
                                    (local_extend == 1 && extended_mode)) {
                                    /* no changes to extended flag */
                                    goto fallthrough;
                                }

                                if (*s == ':') {
                                    /* change extended flag until ')' */
                                    int local_options = options;
                                    if (local_extend == 1) {
                                         local_options |= ONIG_OPTION_EXTEND;
                                    }
                                    else {
                                         local_options &= ~ONIG_OPTION_EXTEND;
                                    }

                                    buf_cat(buf, (char *)&c, 1);
                                    int ret = unescape_nonascii0(&p, end, enc, buf, encp,
                                                                has_property, err,
                                                                local_options, 1);
                                    if (ret < 0) return ret;
                                    goto begin_scan;
                                }
                                else {
                                    /* change extended flag for rest of expression */
                                    extended_mode = local_extend == 1;
                                    goto fallthrough;
                                }
                            case 'i':
                            case 'm':
                            case 'a':
                            case 'd':
                            case 'u':
                                /* other option flags, ignored during scanning */
                                break;
                            default:
                                /* other character, no extended flag change*/
                                goto fallthrough;
                        }
                    }
                }
            }
            else if (!in_char_class && recurse) {
                parens++;
            }
            /* FALLTHROUGH */
          default:
fallthrough:
            buf_cat(buf, (char *)&c, 1);
            break;
        }
    }

    if (recurse) {
        *pp = p;
    }
    return 0;
}

static int
unescape_nonascii(const char *p, const char *end, rb_encoding *enc,
        Buf *buf, rb_encoding **encp, int *has_property,
        onig_errmsg_buffer err, int options)
{
    return unescape_nonascii0(&p, end, enc, buf, encp, has_property,
                              err, options, 0);
}


/* Turns escapes into the characters they stand for, into `unescaped`. Returns -1 with `err` set. */
static int preprocess(const char *p, const char *end, rb_encoding *enc, rb_encoding **fixed_enc, onig_errmsg_buffer err, int options) {
    int has_property = 0;
    unescaped.n = 0;
    *fixed_enc = rb_enc_asciicompat(enc) ? 0 : enc;
    if (unescape_nonascii(p, end, enc, &unescaped, fixed_enc, &has_property, err, options) != 0) return -1;
    if (has_property && !*fixed_enc) *fixed_enc = enc;
    return 0;
}

/* ---------- the engine's side ---------- */

#define OPTIONS (ONIG_OPTION_IGNORECASE | ONIG_OPTION_MULTILINE | ONIG_OPTION_EXTEND)
#define FIXED 16
#define NONE 32
#define VARIANTS 3

/* A pattern compiled for the encodings it has met. `cur` is the one it was last used with. */
typedef struct {
    regex_t *reg[VARIANTS];
    int enc[VARIANTS];
    int n, cur, uses, noisy, how;
} Pattern;

static __thread uint64_t time_limit;
static __thread OnigRegion region;

static uint64_t now_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t)t.tv_sec * 1000000000u + (uint64_t)t.tv_nsec;
}

/* Called now and then while matching. */
bool rb_reg_timeout_p(regex_t *reg, void *end) {
    uint64_t *end_time = end;
    (void)reg;
    if (*end_time == 0) {
        uint64_t now = time_limit ? now_ns() : 0;
        *end_time = time_limit && now + time_limit > now ? now + time_limit : UINT64_MAX;
        return false;
    }
    return *end_time != UINT64_MAX && *end_time < now_ns();
}

/* Copies out what the last call left, and returns how much there is. Which: 0 its text, 1 its warnings. */
size_t bor_re_take(int which, char *out, size_t cap) {
    Buf *b = which ? &warned : &result;
    size_t n = b->n;
    if (n <= cap) {
        if (n) memcpy(out, b->p, n);
        b->n = 0;
        if (b->cap > 1 << 16) { free(b->p); b->p = NULL; b->cap = 0; }
    }
    return n;
}

static regex_t *compile(const char *s, size_t len, rb_encoding *enc, int options, onig_errmsg_buffer err) {
    regex_t *reg;
    OnigErrorInfo info;
    int r = onig_new(&reg, (const UChar *)s, (const UChar *)s + len, (OnigOptionType)options, enc->e, OnigDefaultSyntax, &info);
    if (r) {
        onig_error_code_to_str((UChar *)err, r, &info);
        return NULL;
    }
    return reg;
}

static void describe_error(const char *s, size_t len, rb_encoding *enc, int options, rb_encoding *shown, const char *err) {
    char opts[OPTBUF_SIZE];
    result.n = 0;
    buf_str(&result, err);
    buf_str(&result, ": /");
    rb_reg_expr_str(&result, s, (long)len, enc, shown, '/');
    buf_str(&result, "/");
    buf_str(&result, option_to_str(opts, options));
}

void bor_re_free(Pattern *p) {
    if (!p || --p->uses > 0) return;
    for (int i = 0; i < p->n; i++) onig_free(p->reg[i]);
    free(p);
}

/* Compiles a pattern. `info` gets its encoding, FIXED and NONE as they turned out, its groups and its options.
 * Returns NULL with a message to take when it is wrong. */
Pattern *bor_re_new(const char *s, size_t len, int enc_index, int how, int options, int verbose, int32_t *info, size_t info_len) {
    onig_errmsg_buffer err = "";
    rb_encoding *enc = enc_of(enc_index, how), *str_enc = enc, *fixed_enc = 0;
    regex_t *reg = NULL;
    bor_verbose = verbose;
    warned.n = 0;
    if ((options & NONE) && enc != &enc_binary) {
        if (!rb_enc_asciicompat(enc) || text_state(s, s + len, enc) != 0) {
            errcpy(err, "/.../n has a non escaped non ASCII character in non ASCII-8BIT script");
            goto fail;
        }
        enc = &enc_binary;
    }
    if (enc->how & DUMMY) {
        errcpy(err, "can't make regexp with dummy encoding");
        goto fail;
    }
    if (preprocess(s, s + len, enc, &fixed_enc, err, options) != 0) goto fail;
    if (fixed_enc) {
        if ((fixed_enc != enc && (options & FIXED)) || (fixed_enc != &enc_binary && (options & NONE))) {
            errcpy(err, "incompatible character encoding");
            goto fail;
        }
        if (fixed_enc != &enc_binary) {
            options |= FIXED;
            enc = fixed_enc;
        }
    }
    else if (!(options & FIXED)) enc = us_ascii();
    reg = compile(unescaped.p, unescaped.n, enc, options & (int)OPTIONS, err);
    if (!reg) goto fail;

    Pattern *p = xcalloc(1, sizeof(Pattern));
    p->reg[0] = reg;
    p->enc[0] = enc->index;
    p->n = p->uses = 1;
    p->how = enc->how;
    if (info_len >= 4) {
        info[0] = enc->index;
        info[1] = ((options & FIXED) || fixed_enc ? FIXED : 0) | (options & NONE);
        info[2] = reg->num_mem + 1;
        info[3] = (int32_t)reg->options;
    }
    return p;

  fail:
    describe_error(s, len, str_enc, options, rb_utf8_encoding(), err);
    return NULL;
}

/* One more owner of a compiled pattern, for a copy of its Regexp. */
Pattern *bor_re_share(Pattern *p) { p->uses++; return p; }

/* Where character `n` starts, and how many characters are missing when the text is shorter. */
size_t bor_re_byte_at(const char *s, size_t len, int enc_index, int how, uint64_t *n) {
    rb_encoding *enc = enc_of(enc_index, how);
    const char *p = s, *e = s + len;
    while (*n > 0 && p < e) { p += mbclen(p, e, enc); --*n; }
    return (size_t)(p - s);
}


/* The pattern compiled for a string's encoding, as rb_reg_prepare_re finds it. `state` is the string's: 0 ASCII only, 1 valid. */
static regex_t *prepare(Pattern *p, const char *s, size_t len, int enc_index, int how, int state, int fixed, int *failed) {
    int now = p->enc[p->cur];
    if (now == enc_index || (state == 0 && now == 2)) return p->reg[p->cur];
    if (!(how & ASCII_COMPAT) || (fixed && (state != 0 || !(p->how & ASCII_COMPAT)))) { *failed = -3; return NULL; }
    if (fixed) return p->reg[p->cur];
    for (int i = 0; i < p->n; i++) if (p->enc[i] == enc_index && !p->noisy) { p->cur = i; return p->reg[i]; }

    onig_errmsg_buffer err = "";
    rb_encoding *enc = enc_of(enc_index, how), *fixed_enc = 0;
    if (preprocess(s, s + len, enc, &fixed_enc, err, 0) != 0) {
        result.n = 0;
        buf_str(&result, "regexp preprocess failed: ");
        buf_str(&result, err);
        *failed = -6;
        return NULL;
    }
    int options = (int)p->reg[0]->options;
    warned.n = 0;
    regex_t *reg = compile(unescaped.p, unescaped.n, enc, options, err);
    if (!reg) {
        result.n = 0;
        buf_str(&result, err);
        *failed = -5;
        return NULL;
    }
    /* CRuby compiles again whenever the encoding changes, so a pattern with a warning gives it again. */
    if (warned.n) p->noisy = 1;
    int at = p->n < VARIANTS ? p->n++ : (p->cur + 1) % VARIANTS;
    if (p->reg[at]) onig_free(p->reg[at]);
    p->reg[at] = reg;
    p->enc[at] = enc_index;
    p->cur = at;
    return reg;
}

/* What a search is given besides the pattern and the string. */
typedef struct {
    int32_t enc, how, state, fixed;
    /* 0 looks from `from` towards `to`; 1 matches at `from` only. */
    int32_t mode, verbose;
    int64_t from, to;
    uint64_t limit;
} Search;

/* Finds a match. `regs` gets where each group starts and ends, or stays as it is when empty. Returns where the match starts
 * (its length in mode 1), -1 for none, -3 when the encodings do not go together, -4 when time ran out, and -5 or -6 with a
 * message to take. */
int64_t bor_re_search(Pattern *p, const char *src, size_t src_len, const UChar *str, size_t len, const Search *q, int64_t *regs, size_t regs_len) {
    int failed = 0;
    regex_t *was = p->reg[p->cur];
    bor_verbose = q->verbose;
    regex_t *reg = prepare(p, src, src_len, q->enc, q->how, q->state, q->fixed, &failed);
    if (!reg) return failed;
    if (reg != was && warned.n) return -7;
    if (q->from < 0 || q->to < 0 || (size_t)q->from > len || (size_t)q->to > len) return -1;
    time_limit = q->limit;
    OnigRegion *r = regs_len ? &region : NULL;
    OnigPosition at = q->mode
        ? onig_match(reg, str, str + len, str + q->from, r, ONIG_OPTION_NONE)
        : onig_search(reg, str, str + len, str + q->from, str + q->to, r, ONIG_OPTION_NONE);
    if (at >= 0) {
        for (size_t i = 0; i * 2 + 1 < regs_len && i < (size_t)region.num_regs; i++) {
            regs[i * 2] = region.beg[i];
            regs[i * 2 + 1] = region.beg[i] < 0 ? -1 : region.end[i];
        }
        return at;
    }
    if (at == ONIG_MISMATCH) return -1;
    if (at == ONIGERR_TIMEOUT) return -4;
    result.n = 0;
    onig_errmsg_buffer err = "";
    onig_error_code_to_str((UChar *)err, (int)at);
    buf_str(&result, err);
    return -5;
}

/* The length of the grapheme cluster at `from`, or 0 or less when there is none. The text need not be valid. */
int64_t bor_re_cluster(int enc_index, const UChar *str, size_t room, size_t len, size_t from) {
    static __thread regex_t *cluster;
    static __thread int made_for = -1;
    if (made_for != enc_index) {
        OnigEncoding e = bor_enc(enc_index);
        UChar src[8];
        int n = ONIGENC_CODE_TO_MBC(e, '\\', src);
        n += ONIGENC_CODE_TO_MBC(e, 'X', src + n);
        if (cluster) onig_free(cluster);
        cluster = NULL;
        made_for = -1;
        OnigErrorInfo info;
        if (onig_new(&cluster, src, src + n, ONIG_OPTION_DEFAULT, e, OnigDefaultSyntax, &info)) return 0;
        made_for = enc_index;
    }
    (void)room;
    time_limit = 0;
    return onig_match(cluster, str, str + len, str + from, NULL, ONIG_OPTION_NONE);
}

/* The encoding a pattern was last used with, whether \1 in a replacement means a group by number, and whether it runs in linear time. */
int bor_re_enc(const Pattern *p) { return p->enc[p->cur]; }
int bor_re_numbered(const Pattern *p) { return onig_noname_group_capture_is_active(p->reg[p->cur]); }
int bor_re_linear(const Pattern *p) { return onig_check_linear_time(p->reg[p->cur]); }

static int name_iter(const UChar *name, const UChar *end, int n, int *groups, OnigRegex reg, void *arg) {
    (void)reg;
    int32_t head[2] = { (int32_t)(end - name), n };
    buf_cat(arg, (const char *)head, sizeof head);
    buf_cat(arg, (const char *)name, end - name);
    buf_cat(arg, (const char *)groups, (long)sizeof(int) * n);
    return 0;
}

/* Every group name: its length and how many groups have it as int32, its bytes, and the groups as int32. */
size_t bor_re_names(const Pattern *p) {
    result.n = 0;
    if (onig_number_of_names(p->reg[p->cur]) > 0) onig_foreach_name(p->reg[p->cur], name_iter, &result);
    return result.n;
}

/* The group a name stands for: when several have it, the last one that matched. Below 1 when there is none. */
int bor_re_group(const Pattern *p, const UChar *name, size_t len, const int64_t *regs, size_t regs_len) {
    int groups = (int)(regs_len / 2);
    int *list;
    int n = onig_name_to_group_numbers(p->reg[p->cur], name, name + len, &list);
    if (n <= 0) return -1;
    for (int i = n - 1; i >= 0; i--) if (list[i] < groups && regs[list[i] * 2] != -1) return list[i];
    return list[n - 1];
}

static void put_ascii(Buf *b, const char *s, rb_encoding *enc) {
    for (; *s; s++) {
        UChar out[16];
        int n = ONIGENC_CODE_TO_MBC(enc->e, (OnigCodePoint)(unsigned char)*s, out);
        buf_cat(b, (const char *)out, n);
    }
}

/* Regexp#to_s: the pattern with its options in front. `term` is escaped inside it, unless -1. */
size_t bor_re_embed(const char *s, size_t length, int enc_index, int how, int source_options, int term) {
    rb_encoding *enc = enc_of(enc_index, how);
    const int embeddable = (int)OPTIONS;
    int options = source_options, opt;
    warned.n = 0;
    char optbuf[OPTBUF_SIZE + 1];
    const UChar *ptr = (const UChar *)s;
    long len = (long)length;
    result.n = 0;
  again:
    if (len >= 4 && ptr[0] == '(' && ptr[1] == '?') {
        int err = 1;
        ptr += 2;
        if ((len -= 2) > 0) {
            do {
                opt = char_to_option((int)*ptr);
                if (opt == 0) break;
                options |= opt;
                ++ptr;
            } while (--len > 0);
        }
        if (len > 1 && *ptr == '-') {
            ++ptr;
            --len;
            do {
                opt = char_to_option((int)*ptr);
                if (opt == 0) break;
                options &= ~opt;
                ++ptr;
            } while (--len > 0);
        }
        if (len > 0 && *ptr == ')') {
            --len;
            ++ptr;
            goto again;
        }
        if (len > 0 && *ptr == ':' && ptr[len - 1] == ')') {
            regex_t *rp;
            rb_encoding *fixed_enc = 0;
            onig_errmsg_buffer errmsg = "";
            ++ptr;
            len -= 2;
            if (preprocess((const char *)ptr, (const char *)ptr + len, enc, &fixed_enc, errmsg, options) == 0) {
                bor_verbose = 0;
                err = onig_new(&rp, (const UChar *)unescaped.p, (const UChar *)unescaped.p + unescaped.n, (OnigOptionType)options, enc->e, OnigDefaultSyntax, NULL);
                if (!err) onig_free(rp);
            }
        }
        if (err) {
            options = source_options;
            ptr = (const UChar *)s;
            len = (long)length;
        }
    }
    put_ascii(&result, "(?", enc);
    put_ascii(&result, option_to_str(optbuf, options), enc);
    if ((options & embeddable) != embeddable) {
        optbuf[0] = '-';
        option_to_str(optbuf + 1, ~options);
        put_ascii(&result, optbuf, enc);
    }
    put_ascii(&result, ":", enc);
    rb_reg_expr_str(&result, (const char *)ptr, len, enc, NULL, term);
    put_ascii(&result, ")", enc);
    return result.n;
}

/* Regexp#inspect. `shown` is the encoding it will be printed in: characters stay as they are when it is the pattern's own. */
size_t bor_re_inspect(const char *s, size_t len, int enc_index, int how, int options, int none, int shown_index, int shown_how) {
    char opts[OPTBUF_SIZE];
    rb_encoding *enc = enc_of(enc_index, how);
    Enc other = { NULL, shown_index, shown_how };
    result.n = 0;
    buf_str(&result, "/");
    rb_reg_expr_str(&result, s, (long)len, enc, enc_index == shown_index ? enc : &other, '/');
    buf_str(&result, "/");
    buf_str(&result, option_to_str(opts, options));
    if (none) buf_str(&result, "n");
    return result.n;
}

/* Regexp.escape. */
size_t bor_re_quote(const char *s, size_t len, int enc_index, int how) {
    rb_encoding *enc = enc_of(enc_index, how);
    const char *end = s + len;
    result.n = 0;
    while (s < end) {
        int clen, c = rb_enc_ascget(s, end, &clen, enc);
        char two[3] = "\\?";
        if (c == -1) {
            clen = mbclen(s, end, enc);
            buf_cat(&result, s, clen);
            s += clen;
            continue;
        }
        switch (c) {
          case '[': case ']': case '{': case '}': case '(': case ')': case '|': case '-': case '*': case '.': case '\\':
          case '?': case '+': case '^': case '$': case '#': case ' ': two[1] = (char)c; break;
          case '\t': two[1] = 't'; break;
          case '\n': two[1] = 'n'; break;
          case '\r': two[1] = 'r'; break;
          case '\f': two[1] = 'f'; break;
          case '\v': two[1] = 'v'; break;
          default: two[1] = 0;
        }
        if (two[1]) put_ascii(&result, two, enc);
        else buf_cat(&result, s, clen);
        s += clen;
    }
    return result.n;
}

/* One piece of an interpolated pattern: the encoding it forces, -1 for none, or -2 with a message to take when it is wrong. */
int bor_re_piece(const char *s, size_t len, int enc_index, int how, int options) {
    onig_errmsg_buffer err = "";
    rb_encoding *fixed_enc = 0;
    if (preprocess(s, s + len, enc_of(enc_index, how), &fixed_enc, err, options) != 0) {
        result.n = 0;
        buf_str(&result, err);
        return -2;
    }
    return fixed_enc ? fixed_enc->index : -1;
}

/* Turns byte offsets into character offsets, going over the string once. -1 stays -1. */
typedef struct { int64_t byte; int64_t at; } Place;
static int by_byte(const void *a, const void *b) {
    int64_t x = ((const Place *)a)->byte, y = ((const Place *)b)->byte;
    return x < y ? -1 : x > y;
}
void bor_re_chars(int enc_index, const UChar *str, size_t len, int64_t *regs, size_t n) {
    OnigEncoding e = bor_enc(enc_index);
    Place few[32], *all = n <= 32 ? few : xmalloc(n * sizeof(Place));
    const UChar *p = str, *end = str + len;
    int64_t chars = 0;
    for (size_t i = 0; i < n; i++) { all[i].byte = regs[i]; all[i].at = (int64_t)i; }
    qsort(all, n, sizeof(Place), by_byte);
    for (size_t i = 0; i < n; i++) {
        if (all[i].byte < 0) continue;
        const UChar *to = str + all[i].byte;
        if (e == bor_enc(1)) {
            /* The string is valid, so its characters are the bytes that do not continue one. */
            for (; p < to; p++) chars += (*p & 0xc0) != 0x80;
        }
        else while (p < to && p < end) {
            int l = ONIGENC_PRECISE_MBC_ENC_LEN(e, p, end);
            p += ONIGENC_MBCLEN_CHARFOUND_P(l) ? ONIGENC_MBCLEN_CHARFOUND_LEN(l) : ONIGENC_MBC_MINLEN(e);
            chars++;
        }
        regs[all[i].at] = chars;
    }
    if (all != few) free(all);
}

size_t bor_re_size(const Pattern *p) {
    size_t n = sizeof *p;
    for (int i = 0; i < p->n; i++) n += onig_memsize(p->reg[i]);
    return n;
}

/* Sets how deep a pattern may nest, unless `limit` is UINT32_MAX, and tells what it is. */
uint32_t bor_re_depth(uint32_t limit) {
    if (limit != UINT32_MAX) onig_set_parse_depth_limit(limit);
    return onig_get_parse_depth_limit();
}
