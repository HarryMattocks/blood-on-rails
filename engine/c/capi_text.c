/* The C API library: encodings, strings, symbols and regexps. */
#include <limits.h>
#include "capi.h"
#include <stdlib.h>
#include <string.h>

#define UTF8 1
#define ASCII8 0
#define USASCII 2
#define VALID(v) ((VALUE)(v))

/* ---------- encodings ---------- */

/* Copies of the engine's encodings that know their place and name, made when first asked for: C keeps their addresses. */
static OnigEncodingType *encs[256];
#define DUMMY (1 << 24)
rb_encoding *(rb_enc_from_index)(int i) {
  if (i < 0 || i > 255) return 0;
  if (encs[i]) return encs[i];
  VALUE e = ask1(enc_value, i);
  if (NIL_P(e)) return 0;
  OnigEncodingType *t = malloc(sizeof *t);
  if (!t) rb_memerror();
  memcpy(t, bor_host.enc(i), sizeof *t);
  VALUE name = bor_call(e, "name", 0);
  t->name = strndup(RSTRING_PTR(name), (size_t)RSTRING_LEN(name));
  t->ruby_encoding_index = i | (RTEST(bor_call(e, "dummy?", 0)) ? DUMMY : 0);
  return encs[i] = t;
}
int (rb_enc_to_index)(rb_encoding *e) { return e ? e->ruby_encoding_index & 0xffffff : 0; }
int (rb_enc_dummy_p)(rb_encoding *e) { return (e->ruby_encoding_index & DUMMY) != 0; }
int (rb_ascii8bit_encindex)(void) { return ASCII8; }
int (rb_utf8_encindex)(void) { return UTF8; }
int (rb_usascii_encindex)(void) { return USASCII; }
rb_encoding *(rb_ascii8bit_encoding)(void) { return rb_enc_from_index(ASCII8); }
rb_encoding *(rb_utf8_encoding)(void) { return rb_enc_from_index(UTF8); }
rb_encoding *(rb_usascii_encoding)(void) { return rb_enc_from_index(USASCII); }
int (rb_enc_find_index)(const char *name) { return (int)(int64_t)ask2(enc_named, name, strlen(name)); }
rb_encoding *(rb_enc_find)(const char *name) { int i = rb_enc_find_index(name); return i < 0 ? 0 : rb_enc_from_index(i); }
int (rb_locale_encindex)(void) { return rb_enc_find_index("locale"); }
rb_encoding *(rb_locale_encoding)(void) { return rb_enc_from_index(rb_locale_encindex()); }
int (rb_filesystem_encindex)(void) { return rb_enc_find_index("filesystem"); }
rb_encoding *(rb_filesystem_encoding)(void) { return rb_enc_from_index(rb_filesystem_encindex()); }
rb_encoding *(rb_default_external_encoding)(void) { return rb_enc_from_index((int)ask1(enc_default, 0)); }
rb_encoding *(rb_default_internal_encoding)(void) { return rb_enc_from_index((int)(int64_t)ask1(enc_default, 1)); }
VALUE (rb_enc_default_external)(void) { return rb_enc_from_encoding(rb_default_external_encoding()); }
VALUE (rb_enc_default_internal)(void) { return rb_enc_from_encoding(rb_default_internal_encoding()); }
void (rb_enc_set_default_external)(VALUE e) { bor_call(rb_cEncoding, "default_external=", 1, e); }
void (rb_enc_set_default_internal)(VALUE e) { bor_call(rb_cEncoding, "default_internal=", 1, e); }
VALUE (rb_enc_from_encoding)(rb_encoding *e) { return e ? ask1(enc_value, rb_enc_to_index(e)) : Qnil; }
int (rb_to_encoding_index)(VALUE v) {
  if (RTEST(rb_obj_is_kind_of(v, rb_cEncoding))) return (int)(int64_t)ask1(enc_of, v);
  StringValue(v);
  return (int)(int64_t)ask2(enc_named, RSTRING_PTR(v), RSTRING_LEN(v));
}
rb_encoding *(rb_to_encoding)(VALUE v) {
  int i = rb_to_encoding_index(v);
  if (i < 0) rb_raise(rb_eArgError, "unknown encoding name - %" PRIsVALUE, v);
  return rb_enc_from_index(i);
}
int (rb_enc_get_index)(VALUE v) {
  if (VIEW(v, BOR_STR)) return U8(STR(v), bor_view.str.enc);
  if (RB_INTEGER_TYPE_P(v) || NIL_P(v) || v == Qtrue || v == Qfalse || RB_FLOAT_TYPE_P(v)) return -1;
  if (RB_TYPE_P(v, T_FILE)) { VALUE e = bor_call(v, "internal_encoding", 0); if (NIL_P(e)) e = bor_call(v, "external_encoding", 0); return NIL_P(e) ? -1 : rb_to_encoding_index(e); }
  if (RB_TYPE_P(v, T_STRING)) return VIEW(v, BOR_STR) ? U8(STR(v), bor_view.str.enc) : (int)ask1(str_enc, v);
  if (SYMBOL_P(v) || RB_TYPE_P(v, T_REGEXP) || RTEST(rb_obj_is_kind_of(v, rb_cEncoding))) return (int)(int64_t)ask1(enc_of, v);
  return -1;
}
rb_encoding *(rb_enc_get)(VALUE v) { return rb_enc_from_index(rb_enc_get_index(v)); }
VALUE (rb_obj_encoding)(VALUE v) { int i = rb_enc_get_index(v); if (i < 0) rb_raise(rb_eTypeError, "unknown encoding"); return ask1(enc_value, i); }
void (rb_enc_set_index)(VALUE v, int i) { rb_check_frozen(v); rb_enc_associate_index(v, i); }
VALUE (rb_enc_associate_index)(VALUE v, int i) {
  rb_check_frozen(v);
  if (!rb_enc_from_index(i)) rb_raise(rb_eEncodingError, "encoding index out of bound: %d", i);
  if (RB_TYPE_P(v, T_REGEXP)) return ask2(re_set_enc, v, i);
  if (!RB_TYPE_P(v, T_STRING)) rb_raise(rb_eArgError, "cannot set encoding on non-encoding capable object");
  return ask2(str_set_enc, v, i);
}
VALUE (rb_enc_associate)(VALUE v, rb_encoding *e) { return rb_enc_associate_index(v, rb_enc_to_index(e)); }
rb_encoding *(rb_enc_compatible)(VALUE a, VALUE b) {
  VALUE e = bor_core(rb_cEncoding, rb_singleton_class(rb_cEncoding), "compatible?", 2, a, b);
  return NIL_P(e) ? 0 : rb_enc_from_index(rb_to_encoding_index(e));
}
rb_encoding *(rb_enc_check)(VALUE a, VALUE b) {
  rb_encoding *e = rb_enc_compatible(a, b);
  if (!e) rb_raise(rb_eEncCompatError, "incompatible character encodings: %s and %s", rb_enc_name(rb_enc_get(a)), rb_enc_name(rb_enc_get(b)));
  return e;
}
void (rb_enc_copy)(VALUE to, VALUE from) { rb_enc_associate_index(to, rb_enc_get_index(from)); }
int (rb_enc_precise_mbclen)(const char *p, const char *e, rb_encoding *enc) {
  if (e <= p) return ONIGENC_CONSTRUCT_MBCLEN_NEEDMORE(1);
  int n = ONIGENC_PRECISE_MBC_ENC_LEN(enc, (const UChar *)p, (const UChar *)e);
  return e - p < n ? ONIGENC_CONSTRUCT_MBCLEN_NEEDMORE(n - (int)(e - p)) : n;
}
int (rb_enc_mbclen)(const char *p, const char *e, rb_encoding *enc) {
  int n = rb_enc_precise_mbclen(p, e, enc);
  if (MBCLEN_CHARFOUND_P(n) && MBCLEN_CHARFOUND_LEN(n) <= e - p) return MBCLEN_CHARFOUND_LEN(n);
  int min = rb_enc_mbminlen(enc);
  return min <= e - p ? min : (int)(e - p);
}
int (rb_enc_fast_mbclen)(const char *p, const char *e, rb_encoding *enc) { return rb_enc_mbclen(p, e, enc); }
int (rb_enc_ascget)(const char *p, const char *e, int *len, rb_encoding *enc) {
  if (e <= p) return -1;
  int n = rb_enc_precise_mbclen(p, e, enc);
  if (!MBCLEN_CHARFOUND_P(n)) return -1;
  unsigned c = rb_enc_mbc_to_codepoint(p, e, enc);
  if (c > 127) return -1;
  if (len) *len = MBCLEN_CHARFOUND_LEN(n);
  return (int)c;
}
unsigned int (rb_enc_codepoint_len)(const char *p, const char *e, int *len, rb_encoding *enc) {
  if (e <= p) rb_raise(rb_eArgError, "empty string");
  int n = rb_enc_precise_mbclen(p, e, enc);
  if (!MBCLEN_CHARFOUND_P(n)) rb_raise(rb_eArgError, "invalid byte sequence in %s", rb_enc_name(enc));
  if (len) *len = MBCLEN_CHARFOUND_LEN(n);
  return rb_enc_mbc_to_codepoint(p, e, enc);
}
int (rb_enc_codelen)(int c, rb_encoding *enc) {
  int n = ONIGENC_CODE_TO_MBCLEN(enc, (OnigCodePoint)c);
  if (n == 0) rb_raise(rb_eArgError, "invalid codepoint 0x%x in %s", c, rb_enc_name(enc));
  return n;
}
int (rb_enc_toupper)(int c, rb_encoding *e) { return rb_toupper(c); }
int (rb_enc_tolower)(int c, rb_encoding *e) { return rb_tolower(c); }
long (rb_enc_strlen)(const char *p, const char *e, rb_encoding *enc) {
  if (rb_enc_mbmaxlen(enc) == rb_enc_mbminlen(enc)) return (e - p + rb_enc_mbminlen(enc) - 1) / rb_enc_mbminlen(enc);
  long n = 0;
  for (; p < e; n++) p += rb_enc_mbclen(p, e, enc);
  return n;
}
char *(rb_enc_nth)(const char *p, const char *e, long n, rb_encoding *enc) {
  if (rb_enc_mbmaxlen(enc) == rb_enc_mbminlen(enc)) p += n * rb_enc_mbmaxlen(enc);
  else while (p < e && n--) p += rb_enc_mbclen(p, e, enc);
  return (char *)(p > e ? e : p);
}
int (rb_enc_str_coderange)(VALUE s) {
  if (VIEW(s, BOR_STR) && U8(STR(s), bor_view.str.state)) return U8(STR(s), bor_view.str.state) << 20;
  return (int)ask1(str_state, s) << 20; }
int (rb_enc_str_asciionly_p)(VALUE s) { rb_encoding *e = rb_enc_get(s); return rb_enc_asciicompat(e) && rb_enc_str_coderange(s) == ENC_CODERANGE_7BIT; }
long (rb_str_coderange_scan_restartable)(const char *s, const char *e, rb_encoding *enc, int *cr) {
  const char *p = s;
  if (*cr == ENC_CODERANGE_BROKEN) return e - s;
  int state = ENC_CODERANGE_7BIT;
  while (p < e) {
    if (rb_enc_asciicompat(enc) && !(*p & 0x80)) { p++; continue; }
    int n = rb_enc_precise_mbclen(p, e, enc);
    if (!MBCLEN_CHARFOUND_P(n)) { *cr = MBCLEN_INVALID_P(n) ? ENC_CODERANGE_BROKEN : ENC_CODERANGE_UNKNOWN; return p - s; }
    state = ENC_CODERANGE_VALID;
    p += MBCLEN_CHARFOUND_LEN(n);
  }
  if (*cr != ENC_CODERANGE_VALID) *cr = state;
  return e - s;
}
int (rb_enc_unicode_p)(rb_encoding *e) { return ONIGENC_IS_UNICODE(e); }
int (rb_define_dummy_encoding)(const char *name) {
  if (rb_enc_find_index(name) >= 0) rb_raise(rb_eArgError, "encoding %s is already registered", name);
  rb_raise(rb_eNotImpError, "defining encodings from C is not supported");
}
int (rb_enc_alias)(const char *alias, const char *orig) { rb_raise(rb_eNotImpError, "defining encodings from C is not supported"); }
int (rb_uv_to_utf8)(char b[6], unsigned long u) {
  if (u <= 0x7f) { b[0] = (char)u; return 1; }
  int n = u <= 0x7ff ? 2 : u <= 0xffff ? 3 : u <= 0x1fffff ? 4 : u <= 0x3ffffff ? 5 : 6;
  if (u > 0x7fffffff) rb_raise(rb_eRangeError, "pack(U): value out of range");
  for (int i = n - 1; i > 0; i--) { b[i] = (char)(0x80 | (u & 0x3f)); u >>= 6; }
  b[0] = (char)((0xff00 >> n & 0xff) | u);
  return n;
}
int (rb_enc_symname2_p)(const char *s, long n, rb_encoding *e) { VALUE i = rb_inspect(rb_id2sym(rb_intern3(s, n, e))); return RSTRING_PTR(i)[1] != '"'; }
int (rb_enc_symname_p)(const char *s, rb_encoding *e) { return rb_enc_symname2_p(s, (long)strlen(s), e); }
int (rb_symname_p)(const char *s) { return rb_enc_symname_p(s, rb_ascii8bit_encoding()); }

/* ---------- strings: where their bytes are ---------- */

long bor_str_len(VALUE s) { return VIEW(s, BOR_STR) ? (long)VEC(STR(s), bor_view.str.b)->len : (long)ask1(str_len, s); }
char *bor_str_mem(VALUE s, long *n) {
  if (VIEW(s, BOR_STR)) {
    char *i = STR(s);
    /* Once it has been lent and not changed since, it is where it was, with its NUL. */
    if (U8(i, bor_view.str.ended)) { BorVec *b = VEC(i, bor_view.str.b); if (n) *n = (long)b->len; return b->at; }
  }
  return (char *)ask2(str_mem, s, n);
}
char *bor_str_ptr(VALUE s) { return bor_str_mem(s, 0); }
/* The length was set, and a NUL goes after it. */
static VALUE sized(VALUE s) { bor_str_ptr(s); return s; }

static VALUE make(const char *p, long n, int enc) {
  if (n < 0) rb_raise(rb_eArgError, "negative string size (or size too big)");
  return ask3(str_new, p, n, enc);
}
static const char *must(const char *p) { if (!p) rb_raise(rb_eArgError, "NULL pointer given"); return p; }
VALUE (rb_str_new)(const char *p, long n) { return make(p, n, ASCII8); }
VALUE (rb_str_new_cstr)(const char *p) { return make(must(p), (long)strlen(p), ASCII8); }
VALUE (rb_str_new_static)(const char *p, long n) { return make(p, n, ASCII8); }
VALUE (rb_usascii_str_new)(const char *p, long n) { return make(p, n, USASCII); }
VALUE (rb_usascii_str_new_cstr)(const char *p) { return make(must(p), (long)strlen(p), USASCII); }
VALUE (rb_usascii_str_new_static)(const char *p, long n) { return make(p, n, USASCII); }
VALUE (rb_utf8_str_new)(const char *p, long n) { return make(p, n, UTF8); }
VALUE (rb_utf8_str_new_cstr)(const char *p) { return make(must(p), (long)strlen(p), UTF8); }
VALUE (rb_utf8_str_new_static)(const char *p, long n) { return make(p, n, UTF8); }
VALUE (rb_enc_str_new)(const char *p, long n, rb_encoding *e) { return make(p, n, rb_enc_to_index(e)); }
VALUE (rb_enc_str_new_cstr)(const char *p, rb_encoding *e) { must(p); if (rb_enc_mbminlen(e) != 1) rb_raise(rb_eArgError, "wide char encoding given"); return make(p, (long)strlen(p), rb_enc_to_index(e)); }
VALUE (rb_enc_str_new_static)(const char *p, long n, rb_encoding *e) { return make(p, n, rb_enc_to_index(e)); }
VALUE (rb_external_str_new_with_enc)(const char *p, long n, rb_encoding *e) {
  VALUE s = make(p, n, rb_enc_to_index(e));
  rb_encoding *in = rb_default_internal_encoding();
  if (rb_enc_to_index(e) == USASCII && !rb_enc_str_asciionly_p(s)) { rb_enc_associate_index(s, ASCII8); return s; }
  return in ? rb_str_conv_enc(s, e, in) : s;
}
VALUE (rb_external_str_new)(const char *p, long n) { return rb_external_str_new_with_enc(p, n, rb_default_external_encoding()); }
VALUE (rb_external_str_new_cstr)(const char *p) { return rb_external_str_new(p, (long)strlen(p)); }
VALUE (rb_locale_str_new)(const char *p, long n) { return rb_external_str_new_with_enc(p, n, rb_locale_encoding()); }
VALUE (rb_locale_str_new_cstr)(const char *p) { return rb_locale_str_new(p, (long)strlen(p)); }
VALUE (rb_filesystem_str_new)(const char *p, long n) { return rb_external_str_new_with_enc(p, n, rb_filesystem_encoding()); }
VALUE (rb_filesystem_str_new_cstr)(const char *p) { return rb_filesystem_str_new(p, (long)strlen(p)); }
VALUE (rb_str_buf_new)(long room) { return ask2(str_buf, room < 0 ? 0 : room, ASCII8); }
VALUE (rb_str_tmp_new)(long n) { return make(0, n, ASCII8); }
VALUE (rb_str_new_shared)(VALUE s) { return rb_str_dup(s); }
VALUE (rb_str_new_frozen)(VALUE s) { return RTEST(rb_obj_frozen_p(s)) ? s : rb_str_freeze(rb_str_dup(s)); }
VALUE (rb_str_new_with_class)(VALUE like, const char *p, long n) { return ask2(set_class, make(p, n, rb_enc_get_index(like)), rb_obj_class(like)); }
/* An equal string in another encoding is not it. */
static VALUE kept(VALUE s) { VALUE k = ask1(str_kept, s); return rb_enc_get_index(k) == rb_enc_get_index(s) ? k : rb_str_freeze(s); }
VALUE (rb_interned_str)(const char *p, long n) { VALUE s = make(p, n, USASCII); if (!rb_enc_str_asciionly_p(s)) rb_enc_associate_index(s, ASCII8); return kept(s); }
VALUE (rb_interned_str_cstr)(const char *p) { return rb_interned_str(p, (long)strlen(p)); }
VALUE (rb_enc_interned_str)(const char *p, long n, rb_encoding *e) { return kept(make(p, n, e ? rb_enc_to_index(e) : USASCII)); }
VALUE (rb_enc_interned_str_cstr)(const char *p, rb_encoding *e) { return rb_enc_interned_str(p, (long)strlen(p), e); }
VALUE (rb_str_to_interned_str)(VALUE s) { return ask1(str_kept, s); }

VALUE (rb_str_to_str)(VALUE v) { return rb_convert_type_with_id(v, T_STRING, "String", rb_intern("to_str")); }
VALUE (rb_string_value)(volatile VALUE *at) { VALUE s = *at; if (!RB_TYPE_P(s, T_STRING)) *at = s = rb_str_to_str(s); return s; }
char *(rb_string_value_ptr)(volatile VALUE *at) { return RSTRING_PTR(rb_string_value(at)); }
char *(rb_string_value_cstr)(volatile VALUE *at) {
  VALUE s = rb_string_value(at);
  long n;
  char *p = bor_str_mem(s, &n);
  rb_encoding *e = rb_enc_get(s);
  int w = rb_enc_mbminlen(e);
  if (w > 1) { for (long i = 0; i + w <= n; i += w) { int zero = 1; for (int k = 0; k < w; k++) if (p[i + k]) zero = 0; if (zero) rb_raise(rb_eArgError, "string contains null char"); } }
  else if (memchr(p, 0, (size_t)n)) rb_raise(rb_eArgError, "string contains null byte");
  return p;
}
void (rb_must_asciicompat)(VALUE s) { rb_encoding *e = rb_enc_get(s); if (!rb_enc_asciicompat(e)) rb_raise(rb_eEncCompatError, "ASCII incompatible encoding: %s", rb_enc_name(e)); }
char *(rb_str2cstr)(VALUE s, long *n) { StringValue(s); return bor_str_mem(s, n); }
char *(rb_str_to_cstr)(VALUE s) { return rb_string_value_cstr(&s); }
VALUE (rb_check_string_type)(VALUE v) { return rb_check_convert_type_with_id(v, T_STRING, "String", rb_intern("to_str")); }
VALUE (rb_String)(VALUE v) { VALUE s = rb_check_string_type(v); return NIL_P(s) ? rb_convert_type_with_id(v, T_STRING, "String", rb_intern("to_s")) : s; }
VALUE (rb_obj_as_string)(VALUE v) {
  if (RB_TYPE_P(v, T_STRING)) return v;
  VALUE s = rb_funcallv(v, rb_intern("to_s"), 0, 0);
  return RB_TYPE_P(s, T_STRING) ? s : rb_any_to_s(v);
}

/* ---------- strings: changing them ---------- */

void (rb_str_modify)(VALUE s) { ask2(str_modify, s, 0); }
void (rb_str_modify_expand)(VALUE s, long more) {
  if (more < 0) rb_raise(rb_eArgError, "negative expanding string size");
  if (more > LONG_MAX - RSTRING_LEN(s)) rb_raise(rb_eArgError, "argument too big");
  ask2(str_modify, s, more);
}
size_t (rb_str_capacity)(VALUE s) { return ask1(str_room, s); }
void (rb_str_set_len)(VALUE s, long n) {
  ask2(str_modify, s, 0);
  if (n < 0 || n > (long)rb_str_capacity(s)) rb_bug("probable buffer overflow: %ld for %ld", n, (long)rb_str_capacity(s));
  sized(ask2(str_set_len, s, n));
}
VALUE (rb_str_resize)(VALUE s, long n) {
  if (n < 0) rb_raise(rb_eArgError, "negative string size (or size too big)");
  long was = RSTRING_LEN(s);
  if (n == was) { ask2(str_modify, s, 0); return s; }
  if (n > was) ask2(str_modify, s, n - was);
  return sized(ask2(str_set_len, s, n));
}
VALUE (rb_str_cat)(VALUE s, const char *p, long n) {
  if (n < 0) rb_raise(rb_eArgError, "negative string size (or size too big)");
  if (VIEW(s, BOR_STR)) {
    char *i = STR(s);
    if (!U8(i, bor_view.str.frozen)) {
      if (n == 0) { U8(i, bor_view.str.state) = 0; U8(i, bor_view.str.ended) = 0; return s; }
      BorVec *b = VEC(i, bor_view.str.b);
      if (b->len < 256 && b->len + (uint64_t)n < b->cap && !(p >= b->at && p < b->at + b->len)) {
        memcpy(b->at + b->len, p, (size_t)n);
        b->len += (uint64_t)n;
        U8(i, bor_view.str.state) = 0;
        U8(i, bor_view.str.ended) = 0;
        return s;
      }
    }
  }
  return ask3(str_cat, s, p, n);
}
VALUE (rb_str_cat_cstr)(VALUE s, const char *p) { return rb_str_cat(s, must(p), (long)strlen(p)); }
#undef rb_str_cat2
#undef rb_str_buf_cat
#undef rb_str_buf_cat2
#undef rb_str_buf_cat_ascii
VALUE rb_str_cat2(VALUE s, const char *p) { return rb_str_cat_cstr(s, p); }
VALUE rb_str_buf_cat(VALUE s, const char *p, long n) { return rb_str_cat(s, p, n); }
VALUE rb_str_buf_cat2(VALUE s, const char *p) { return rb_str_cat_cstr(s, p); }
VALUE (rb_str_append)(VALUE s, VALUE more) { StringValue(more); return ask2(str_append, s, more); }
VALUE (rb_str_buf_append)(VALUE s, VALUE more) { return ask2(str_append, s, more); }
VALUE (rb_enc_str_buf_cat)(VALUE s, const char *p, long n, rb_encoding *e) {
  if (n >= 0 && e && VIEW(s, BOR_STR)) {
    int se = U8(STR(s), bor_view.str.enc), ee = rb_enc_to_index(e);
    if (se == ee) return rb_str_cat(s, p, n);
    if ((se == UTF8 || se == ASCII8) && ee == USASCII) {
      int ascii = 1;
      for (long k = 0; k < n; k++) if ((unsigned char)p[k] >= 0x80) { ascii = 0; break; }
      if (ascii) return rb_str_cat(s, p, n);
    }
  }
  return ask2(str_append, s, rb_enc_str_new(p, n, e));
}
VALUE rb_str_buf_cat_ascii(VALUE s, const char *p) { return rb_enc_str_buf_cat(s, p, (long)strlen(p), rb_usascii_encoding()); }
VALUE (rb_str_concat)(VALUE s, VALUE more) { return bor_core(s, rb_cString, "<<", 1, more); }
VALUE (rb_str_freeze)(VALUE s) { return rb_obj_freeze(s); }
VALUE (rb_str_locktmp)(VALUE s) { return ask2(str_lock, s, 1); }
VALUE (rb_str_unlocktmp)(VALUE s) { return ask2(str_lock, s, 0); }
void (rb_str_free)(VALUE s) { (void)s; }
VALUE (rb_str_replace)(VALUE s, VALUE t) { return bor_core(s, rb_cString, "replace", 1, t); }
void (rb_str_shared_replace)(VALUE s, VALUE t) { rb_str_replace(s, t); }
void (rb_str_update)(VALUE s, long at, long n, VALUE t) { bor_core(s, rb_cString, "[]=", 3, LONG2NUM(at), LONG2NUM(n), t); }
VALUE (rb_str_drop_bytes)(VALUE s, long n) { ask2(str_modify, s, 0); if (n > RSTRING_LEN(s)) n = RSTRING_LEN(s); long len; char *p = bor_str_mem(s, &len); memmove(p, p + n, (size_t)(len - n)); return sized(ask2(str_set_len, s, len - n)); }

/* ---------- strings: asking and deriving ---------- */

VALUE (rb_str_dup)(VALUE s) { return ask1(str_dup, s); }
VALUE (rb_str_resurrect)(VALUE s) { return ask1(str_dup, s); }
VALUE (rb_str_plus)(VALUE a, VALUE b) { return bor_core(a, rb_cString, "+", 1, b); }
VALUE (rb_str_times)(VALUE a, VALUE n) { return bor_core(a, rb_cString, "*", 1, n); }
VALUE (rb_str_length)(VALUE s) { return bor_core(s, rb_cString, "length", 0); }
long (rb_str_strlen)(VALUE s) { return NUM2LONG(rb_str_length(s)); }
long (rb_str_offset)(VALUE s, long at) { long n; char *p = bor_str_mem(s, &n); return rb_enc_nth(p, p + n, at, rb_enc_get(s)) - p; }
long (rb_str_sublen)(VALUE s, long at) { long n; char *p = bor_str_mem(s, &n); return rb_enc_strlen(p, p + (at < n ? at : n), rb_enc_get(s)); }
VALUE (rb_str_substr)(VALUE s, long at, long n) { return bor_core(s, rb_cString, "[]", 2, LONG2NUM(at), LONG2NUM(n)); }
VALUE (rb_str_subseq)(VALUE s, long at, long n) { return ask3(str_part, s, at, n); }
char *(rb_str_subpos)(VALUE s, long at, long *len) {
  long bytes, chars = rb_str_strlen(s), n = *len;
  if (n < 0) return 0;
  if (at < 0) { at += chars; if (at < 0) return 0; }
  if (at > chars) return 0;
  if (n > chars - at) n = chars - at;
  char *p = bor_str_mem(s, &bytes), *e = p + bytes, *from = rb_enc_nth(p, e, at, rb_enc_get(s));
  *len = rb_enc_nth(from, e, n, rb_enc_get(s)) - from;
  return from;
}
VALUE (rb_str_split)(VALUE s, const char *sep) { StringValue(s); return bor_core(s, rb_cString, "split", 1, rb_str_new_cstr(sep)); }
VALUE (rb_str_inspect)(VALUE s) { return bor_core(s, rb_cString, "inspect", 0); }
VALUE (rb_str_dump)(VALUE s) { return bor_core(s, rb_cString, "dump", 0); }
VALUE (rb_str_succ)(VALUE s) { return bor_core(s, rb_cString, "succ", 0); }
VALUE (rb_str_scrub)(VALUE s, VALUE r) { VALUE t = rb_enc_str_coderange(s) == ENC_CODERANGE_BROKEN ? bor_core(s, rb_cString, "scrub", 1, r) : Qnil; return t; }
VALUE (rb_str_ellipsize)(VALUE s, long n) {
  if (n < 0) rb_raise(rb_eIndexError, "negative length %ld", n);
  long all = rb_str_strlen(s);
  if (all <= n) return s;
  if (n <= 3) return rb_enc_str_new("...", n, rb_enc_get(s));
  return rb_str_cat(rb_str_dup(rb_str_substr(s, 0, n - 3)), "...", 3);
}
VALUE (rb_str_equal)(VALUE a, VALUE b) {
  if (a == b) return Qtrue;
  if (!RB_TYPE_P(b, T_STRING)) return bor_core(a, rb_cString, "==", 1, b);
  return ask2(str_same, a, b);
}
int (rb_str_cmp)(VALUE a, VALUE b) { long n = (long)ask2(str_order, a, b); return n < 0 ? -1 : n > 0; }
int (rb_str_comparable)(VALUE a, VALUE b) { return RSTRING_LEN(a) == 0 || RSTRING_LEN(b) == 0 || rb_enc_compatible(a, b) != 0; }
st_index_t (rb_str_hash)(VALUE s) { return ask1(str_code, s); }
int (rb_str_hash_cmp)(VALUE a, VALUE b) { return !RTEST(ask2(str_same, a, b)); }
static VALUE conv(VALUE p) { VALUE *x = (VALUE *)p, t = rb_str_dup(x[0]); rb_enc_associate(t, rb_to_encoding(x[1])); return bor_core(t, rb_cString, "encode", 1, x[2]); }
static VALUE failed(VALUE x, VALUE e) { return x; }
VALUE (rb_str_conv_enc_opts)(VALUE s, rb_encoding *from, rb_encoding *to, int flags, VALUE opts) {
  if (!to) return s;
  if (!from) from = rb_enc_get(s);
  if (from == to) return s;
  if ((rb_enc_asciicompat(to) && rb_enc_str_asciionly_p(s)) || rb_enc_to_index(to) == ASCII8) {
    if (rb_enc_get(s) == to) return s;
    VALUE t = rb_str_dup(s);
    rb_enc_associate(t, to);
    return t;
  }
  VALUE a[3] = {s, rb_enc_from_encoding(from), rb_enc_from_encoding(to)};
  (void)flags; (void)opts;
  return rb_rescue2(conv, (VALUE)a, failed, s, rb_eEncodingError, (VALUE)0);
}
VALUE (rb_str_conv_enc)(VALUE s, rb_encoding *from, rb_encoding *to) { return rb_str_conv_enc_opts(s, from, to, 0, Qnil); }
VALUE (rb_str_encode)(VALUE s, VALUE to, int flags, VALUE opts) {
  VALUE h = NIL_P(opts) ? rb_hash_new() : rb_hash_dup(opts);
  if ((flags & 0x0f) == 0x02) rb_hash_aset(h, ID2SYM(rb_intern("invalid")), ID2SYM(rb_intern("replace")));
  if ((flags & 0xf0) == 0x20) rb_hash_aset(h, ID2SYM(rb_intern("undef")), ID2SYM(rb_intern("replace")));
  VALUE a[2] = {to, h};
  return rb_funcallv_kw(s, rb_intern("encode"), 2, a, RB_PASS_KEYWORDS);
}
VALUE (rb_str_export_to_enc)(VALUE s, rb_encoding *e) { return rb_str_conv_enc(s, rb_enc_get(s), e); }
VALUE (rb_str_export)(VALUE s) { return rb_str_export_to_enc(s, rb_default_external_encoding()); }
VALUE (rb_str_export_locale)(VALUE s) { return rb_str_export_to_enc(s, rb_locale_encoding()); }
VALUE (rb_str_encode_ospath)(VALUE s) { return s; }
VALUE (rb_str_format)(int argc, const VALUE *argv, VALUE fmt) {
  VALUE a[argc + 1];
  a[0] = fmt;
  for (int i = 0; i < argc; i++) a[i + 1] = argv[i];
  return rb_f_sprintf(argc + 1, a);
}
VALUE (rb_f_sprintf)(int argc, const VALUE *argv) { return rb_funcallv(rb_mKernel, rb_intern("format"), argc, argv); }
VALUE (rb_sym_to_s)(VALUE s) { return rb_str_dup(rb_sym2str(s)); }
VALUE (rb_sym_proc)(VALUE s) { return bor_core(s, rb_cSymbol, "to_proc", 0); }
VALUE (rb_sym_all_symbols)(void) { return bor_call(rb_cSymbol, "all_symbols", 0); }
VALUE (rb_check_symbol)(volatile VALUE *at) {
  if (SYMBOL_P(*at)) return *at;
  VALUE s = rb_check_string_type(*at);
  if (NIL_P(s)) rb_raise(rb_eTypeError, "%+" PRIsVALUE " is not a symbol", *at);
  *at = s;
  uint64_t n = ask2(known_id, RSTRING_PTR(s), RSTRING_LEN(s));
  return n == UINT64_MAX ? Qnil : n << 8 | 4;
}
ID (rb_check_id)(volatile VALUE *at) { VALUE s = rb_check_symbol(at); return NIL_P(s) ? 0 : rb_sym2id(s); }
VALUE (rb_check_symbol_cstr)(const char *p, long n, rb_encoding *e) { uint64_t i = ask2(known_id, p, n); return i == UINT64_MAX ? Qnil : i << 8 | 4; }
ID (rb_check_id_cstr)(const char *p, long n, rb_encoding *e) { VALUE s = rb_check_symbol_cstr(p, n, e); return NIL_P(s) ? 0 : rb_sym2id(s); }

/* CRuby's rules for what a name is. */
static const char *name_of(ID id) { const char *s = rb_id2name(id); return s ? s : ""; }
static int plain(const char *s) { for (; *s; s++) if (!rb_isalnum(*s) && *s != '_' && !(*s & 0x80)) return 0; return 1; }
int (rb_is_const_id)(ID id) { return RTEST(bor_call(rb_id2str(id), "match?", 1, rb_reg_regcomp(rb_utf8_str_new_cstr("\\A[[:upper:]][[:word:]]*\\z")))); }
int (rb_is_class_id)(ID id) { const char *s = name_of(id); return s[0] == '@' && s[1] == '@' && s[2] && !rb_isdigit(s[2]) && plain(s + 2); }
int (rb_is_instance_id)(ID id) { const char *s = name_of(id); return s[0] == '@' && s[1] != '@' && s[1] && !rb_isdigit(s[1]) && plain(s + 1); }
int (rb_is_local_id)(ID id) { const char *s = name_of(id); return (rb_islower(*s) || *s == '_' || (*s & 0x80)) && plain(s) && !rb_is_const_id(id); }
ID (rb_id_attrset)(ID id) { return rb_intern_str(rb_str_cat_cstr(rb_str_dup(rb_id2str(id)), "=")); }

/* ---------- regexps ---------- */

VALUE (rb_reg_new_str)(VALUE s, int options) { return bor_core(rb_cRegexp, rb_singleton_class(rb_cRegexp), "new", 2, s, INT2FIX(options)); }
VALUE (rb_reg_new)(const char *p, long n, int options) { return rb_reg_new_str(rb_str_new(p, n), options); }
VALUE (rb_enc_reg_new)(const char *p, long n, rb_encoding *e, int options) { return rb_reg_new_str(rb_enc_str_new(p, n, e), options); }
VALUE (rb_reg_regcomp)(VALUE s) { return rb_reg_new_str(s, 0); }
VALUE (rb_reg_quote)(VALUE s) { return bor_call(rb_cRegexp, "escape", 1, s); }
int (rb_reg_options)(VALUE re) { return NUM2INT(bor_core(re, rb_cRegexp, "options", 0)); }
VALUE (rb_reg_match)(VALUE re, VALUE s) { return bor_core(re, rb_cRegexp, "=~", 1, s); }
VALUE (rb_reg_match2)(VALUE re) { return bor_core(re, rb_cRegexp, "~", 0); }
VALUE (rb_reg_nth_match)(int n, VALUE m) { return NIL_P(m) ? Qnil : bor_call(m, "[]", 1, INT2FIX(n)); }
VALUE (rb_reg_nth_defined)(int n, VALUE m) { if (NIL_P(m)) return Qnil; if (n >= NUM2INT(bor_call(m, "size", 0))) return Qnil; return NIL_P(rb_reg_nth_match(n, m)) ? Qfalse : Qtrue; }
VALUE (rb_reg_last_match)(VALUE m) { return rb_reg_nth_match(0, m); }
VALUE (rb_reg_match_pre)(VALUE m) { return NIL_P(m) ? Qnil : bor_call(m, "pre_match", 0); }
VALUE (rb_reg_match_post)(VALUE m) { return NIL_P(m) ? Qnil : bor_call(m, "post_match", 0); }
VALUE (rb_reg_match_last)(VALUE m) { return NIL_P(m) ? Qnil : bor_call(bor_call(bor_call(m, "captures", 0), "compact", 0), "last", 0); }
VALUE (rb_backref_get)(void) { return ask2(last_match, 0, 0); }
void (rb_backref_set)(VALUE m) { ask2(last_match, 1, m); }
long (rb_reg_search)(VALUE re, VALUE s, long at, int back) {
  /* `at` and the answer are bytes. */
  VALUE r = bor_call(s, back ? "byterindex" : "byteindex", 2, re, LONG2NUM(at));
  return NIL_P(r) ? -1 : NUM2LONG(r);
}
int (rb_memcicmp)(const void *a, const void *b, long n) {
  const unsigned char *x = a, *y = b;
  while (n--) { int d = rb_tolower(*x++) - rb_tolower(*y++); if (d) return d; }
  return 0;
}

/* From CRuby's util.c. */
const signed char ruby_digit36_to_number_table[] = {
    /*     0  1  2  3  4  5  6  7  8  9  a  b  c  d  e  f */
    /*0*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*1*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*2*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*3*/  0, 1, 2, 3, 4, 5, 6, 7, 8, 9,-1,-1,-1,-1,-1,-1,
    /*4*/ -1,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,
    /*5*/ 25,26,27,28,29,30,31,32,33,34,35,-1,-1,-1,-1,-1,
    /*6*/ -1,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,
    /*7*/ 25,26,27,28,29,30,31,32,33,34,35,-1,-1,-1,-1,-1,
    /*8*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*9*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*a*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*b*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*c*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*d*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*e*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
    /*f*/ -1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,
};
unsigned long (ruby_scan_oct)(const char *p, size_t n, size_t *used) {
  const char *s = p;
  unsigned long v = 0;
  for (; n-- && *s >= '0' && *s <= '7'; s++) v = v << 3 | (unsigned long)(*s - '0');
  *used = (size_t)(s - p);
  return v;
}
unsigned long (ruby_scan_hex)(const char *p, size_t n, size_t *used) {
  const char *s = p;
  unsigned long v = 0;
  for (int d; n-- && *s && (d = ruby_digit36_to_number_table[(unsigned char)*s]) >= 0 && d < 16; s++) v = v << 4 | (unsigned long)d;
  *used = (size_t)(s - p);
  return v;
}
#undef ruby_strdup
char *(ruby_strdup)(const char *s) { size_t n = strlen(s) + 1; return memcpy(ruby_xmalloc(n), s, n); }

/* From CRuby's util.c. */
unsigned long
ruby_scan_digits(const char *str, ssize_t len, int base, size_t *retlen, int *overflow)
{
    RBIMPL_ASSERT_OR_ASSUME(base >= 2);
    RBIMPL_ASSERT_OR_ASSUME(base <= 36);

    const char *start = str;
    unsigned long ret = 0, x;
    unsigned long mul_overflow = (~(unsigned long)0) / base;

    *overflow = 0;

    if (!len) {
        *retlen = 0;
        return 0;
    }

    do {
        int d = ruby_digit36_to_number_table[(unsigned char)*str++];
        if (d == -1 || base <= d) {
            --str;
            break;
        }
        if (mul_overflow < ret)
            *overflow = 1;
        ret *= base;
        x = ret;
        ret += d;
        if (ret < x)
            *overflow = 1;
    } while (len < 0 || --len);
    *retlen = str - start;
    return ret;
}

unsigned long
ruby_strtoul(const char *str, char **endptr, int base)
{
    int c, b, overflow;
    int sign = 0;
    size_t len;
    unsigned long ret;
    const char *subject_found = str;

    if (base < 0) {
        errno = EINVAL;
        return 0;
    }

    if (base == 1 || 36 < base) {
        errno = EINVAL;
        return 0;
    }

    while ((c = *str) && ISSPACE(c))
        str++;

    if (c == '+') {
        sign = 1;
        str++;
    }
    else if (c == '-') {
        sign = -1;
        str++;
    }

    if (str[0] == '0') {
        subject_found = str+1;
        if (base == 0 || base == 16) {
            if (str[1] == 'x' || str[1] == 'X') {
                b = 16;
                str += 2;
            }
            else {
                b = base == 0 ? 8 : 16;
                str++;
            }
        }
        else {
            b = base;
            str++;
        }
    }
    else {
        b = base == 0 ? 10 : base;
    }

    ret = ruby_scan_digits(str, -1, b, &len, &overflow);

    if (0 < len)
        subject_found = str+len;

    if (endptr)
        *endptr = (char*)subject_found;

    if (overflow) {
        errno = ERANGE;
        return ULONG_MAX;
    }

    if (sign < 0) {
        ret = (unsigned long)(-(long)ret);
        return ret;
    }
    else {
        return ret;
    }
}
VALUE (rb_enc_uint_chr)(unsigned int c, rb_encoding *e) {
  int n = ONIGENC_CODE_TO_MBCLEN(e, c);
  if (n == ONIGERR_INVALID_CODE_POINT_VALUE) rb_raise(rb_eRangeError, "invalid codepoint 0x%X in %s", c, rb_enc_name(e));
  if (n <= 0) rb_raise(rb_eRangeError, "%u out of char range", c);
  VALUE s = rb_enc_str_new(0, n, e);
  rb_enc_mbcput(c, RSTRING_PTR(s), e);
  if (rb_enc_precise_mbclen(RSTRING_PTR(s), RSTRING_END(s), e) != n) rb_raise(rb_eRangeError, "invalid codepoint 0x%X in %s", c, rb_enc_name(e));
  return s;
}
rb_encoding *(rb_find_encoding)(VALUE v) { int i = rb_to_encoding_index(v); return i < 0 ? 0 : rb_enc_from_index(i); }
/* Every match has its own MatchData here. */
void (rb_match_busy)(VALUE m) { (void)m; }
