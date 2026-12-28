/* The C API library: objects, classes, numbers, lists, hashes, structs, times, files, threads and memory. */
#include "capi.h"
#include <fcntl.h>
#include <float.h>
#include <math.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

#define INTEGER(v) RB_INTEGER_TYPE_P(v)
struct rb_io *bor_file(VALUE io);

/* ---------- memory ---------- */

void (rb_memerror)(void) { rb_raise(rb_eNoMemError, "failed to allocate memory"); }
static void *got(void *p) { if (!p) rb_memerror(); return p; }
static size_t times(size_t n, size_t size) { size_t r; if (__builtin_mul_overflow(n, size, &r)) rb_raise(rb_eArgError, "malloc: possible integer overflow (%" PRIuSIZE "*%" PRIuSIZE ")", n, size); return r; }
#undef ruby_xmalloc
#undef ruby_xmalloc2
#undef ruby_xcalloc
#undef ruby_xrealloc
#undef ruby_xrealloc2
#undef ruby_xfree
void (ruby_malloc_size_overflow)(size_t n, size_t size) { rb_raise(rb_eArgError, "malloc: possible integer overflow (%" PRIuSIZE "*%" PRIuSIZE ")", n, size); }
void *ruby_xmalloc(size_t n) { if ((ssize_t)n < 0) rb_raise(rb_eNoMemError, "tried to allocate too big memory"); return got(malloc(n ? n : 1)); }
void *ruby_xmalloc2(size_t n, size_t size) { return ruby_xmalloc(times(n, size)); }
void *ruby_xcalloc(size_t n, size_t size) { size_t all = times(n, size); return got(calloc(1, all ? all : 1)); }
void *ruby_xrealloc(void *p, size_t n) { return got(realloc(p, n ? n : 1)); }
void *ruby_xrealloc2(void *p, size_t n, size_t size) { return ruby_xrealloc(p, times(n, size)); }
void ruby_xfree(void *p) { free(p); }
/* The buffer is a C object's, so that it goes with it and what it holds is seen. */
typedef struct { size_t words; VALUE at[]; } Buffer;
static void buffer_mark(void *p) { Buffer *b = p; rb_gc_mark_locations(b->at, b->at + b->words); }
void *(rb_alloc_tmp_buffer_with_count)(volatile VALUE *store, size_t bytes, size_t words) {
  Buffer *b = ruby_xcalloc(1, sizeof *b + bytes + 8);
  b->words = words < bytes / 8 ? words : bytes / 8;
  *store = rb_data_object_wrap(0, b, buffer_mark, RUBY_DEFAULT_FREE);
  return b->at;
}
void *(rb_alloc_tmp_buffer)(volatile VALUE *store, long n) { if (n < 0) rb_raise(rb_eArgError, "negative buffer size (or size too big)"); return rb_alloc_tmp_buffer_with_count(store, (size_t)n, (size_t)n / 8); }
void (rb_free_tmp_buffer)(volatile VALUE *store) {
  VALUE v = *store;
  *store = 0;
  if (v) { ruby_xfree(DATA_PTR(v)); DATA_PTR(v) = 0; }
}
void (rb_mem_clear)(VALUE *p, long n) { while (n-- > 0) *p++ = Qnil; }
void (rb_gc_adjust_memory_usage)(ssize_t n) { if (n > 0) ask1(weigh, n); }
void (rb_gc)(void) { ask0(collect); }
VALUE (rb_gc_start)(void) { ask0(collect); return Qnil; }
VALUE (rb_gc_enable)(void) { return bor_call(rb_mGC, "enable", 0); }
VALUE (rb_gc_disable)(void) { return bor_call(rb_mGC, "disable", 0); }
size_t (rb_gc_count)(void) { return NUM2SIZET(bor_call(rb_mGC, "count", 0)); }
size_t (rb_gc_stat)(VALUE k) { VALUE v = bor_call(rb_mGC, "stat", 1, k); return SYMBOL_P(k) ? NUM2SIZET(v) : 0; }
VALUE (rb_gc_latest_gc_info)(VALUE k) { return bor_call(rb_mGC, "latest_gc_info", 1, k); }
VALUE (rb_define_finalizer)(VALUE v, VALUE f) { return bor_call(bor_path("ObjectSpace"), "define_finalizer", 2, v, f); }
VALUE (rb_undefine_finalizer)(VALUE v) { return bor_call(bor_path("ObjectSpace"), "undefine_finalizer", 1, v); }
int *(rb_errno_ptr)(void) { return &errno; }
int (rb_errno)(void) { return errno; }
void (rb_errno_set)(int n) { errno = n; }

/* ---------- what a value is ---------- */

static int is_data(VALUE v) { return (v & 0xff) == 0x14 && v >> 8 < bor_datas_room && bor_datas[v >> 8]; }
int bor_type(VALUE v) { return is_data(v) ? T_DATA : (int)ask1(type, v); }
#define CLASS(id) ((VALUE)(id) << 8 | 0x18)
/* The class kept with a value, 0 for the plain one of its kind, or -1 when that has to be asked. */
static int64_t own_class(VALUE v) {
  switch (v & 0xff) {
    case BOR_STR: return VIEW(v, BOR_STR) ? U32(STR(v), bor_view.str.cls) : -1;
    case BOR_ARY: return VIEW(v, BOR_ARY) ? U32(ARY(v), bor_view.ary.cls) : -1;
    case BOR_HASH: return VIEW(v, BOR_HASH) ? U32(HASH(v), bor_view.hash.cls) : -1;
    case BOR_OBJ: return VIEW(v, BOR_OBJ) ? U32(OBJ(v), bor_view.obj.cls) : -1;
    default: return -1;
  }
}
static VALUE plain_class(VALUE v) { return (v & 0xff) == BOR_STR ? rb_cString : (v & 0xff) == BOR_ARY ? rb_cArray : rb_cHash; }
VALUE bor_class_of(VALUE v) {
  int64_t c = own_class(v);
  return c < 0 || (c == 0 && (v & 0xff) == BOR_OBJ) ? ask1(class_of, v) : c ? CLASS(c) : plain_class(v);
}
/* Flags of values that have none: those C sets for itself. */
static st_table *extra_flags;
VALUE bor_flags(VALUE v) {
  if (RB_SPECIAL_CONST_P(v)) return 0;
  if (VIEW(v, BOR_STR) && !(extra_flags && extra_flags->num_entries)) {
    char *i = STR(v);
    return T_STRING | RSTRING_NOEMBED | (VALUE)U8(i, bor_view.str.enc) << 22 | (VALUE)U8(i, bor_view.str.state) << 20 | (U8(i, bor_view.str.frozen) ? (VALUE)RUBY_FL_FREEZE : 0);
  }
  VALUE f = (VALUE)rb_type(v), more = 0;
  if (is_data(v)) f |= bor_datas[v >> 8]->basic.flags;
  else if (extra_flags && st_lookup(extra_flags, v, &more)) f |= more;
  if (RTEST(rb_obj_frozen_p(v))) f |= RUBY_FL_FREEZE;
  if (RB_TYPE_P(v, T_STRING)) f |= RSTRING_NOEMBED | (VALUE)ask1(str_enc, v) << 22 | (VALUE)ask1(str_known, v) << 20;
  if (RB_TYPE_P(v, T_CLASS) && (ask1(class_flags, v) & 2)) f |= RUBY_FL_SINGLETON;
  return f;
}
void bor_flags_set(VALUE v, VALUE on, VALUE off) {
  if (RB_SPECIAL_CONST_P(v)) return;
  if (on & RUBY_FL_FREEZE) ask1(freeze, v);
  on &= ~(VALUE)RUBY_FL_FREEZE;
  off &= ~(VALUE)RUBY_FL_FREEZE;
  if (RB_TYPE_P(v, T_STRING)) {
    VALUE enc = (VALUE)127 << 22, state = (VALUE)3 << 20;
    if ((on | off) & enc) ask2(str_set_enc, v, ((bor_flags(v) & enc & ~off) | (on & enc)) >> 22);
    if ((on | off) & state) ask2(str_know, v, (on & state) >> 20);
    on &= ~(enc | state);
    off &= ~(enc | state);
  }
  if (!(on | off)) return;
  if (is_data(v)) { VALUE *f = &bor_datas[v >> 8]->basic.flags; *f = (*f & ~off) | on; return; }
  VALUE was = 0;
  if (!extra_flags) extra_flags = st_init_numtable();
  st_lookup(extra_flags, v, &was);
  was = (was & ~off) | on;
  if (was) st_insert(extra_flags, v, was); else st_delete(extra_flags, &v, 0);
}
/* Copies of what CRuby would show of a value, the last 64 asked for. */
static struct { VALUE v, given; struct RBasic *at; } shown_flags[64];
static unsigned shown_count;
/* C may set flags in what bor_basic gave it, `RBASIC(v)->flags |= FL_FREEZE`. They take effect when it returns. */
void bor_settle_flags(void) {
  unsigned n = shown_count;
  shown_count = 0;
  for (unsigned i = 0; i < n; i++) {
    VALUE now = shown_flags[i].at->flags, was = shown_flags[i].given;
    if (now != was) bor_flags_set(shown_flags[i].v, now & ~was, was & ~now);
  }
}
static struct RBasic *watched(VALUE v, struct RBasic *b) {
  if (shown_count == 64) bor_settle_flags();
  shown_flags[shown_count].v = v;
  shown_flags[shown_count].given = b->flags;
  shown_flags[shown_count++].at = b;
  return b;
}
struct RBasic *bor_basic(VALUE v) {
  static union { struct RBasic basic; struct RString str; struct RArray ary; struct RObject obj; struct RFile file; struct RRegexp re; char room[128]; } ring[64];
  static unsigned at;
  if (is_data(v)) { struct RBasic *b = &bor_datas[v >> 8]->basic; b->flags = bor_flags(v); return watched(v, b); }
  if (RB_SPECIAL_CONST_P(v)) rb_raise(rb_eTypeError, "%+" PRIsVALUE " has no structure", v);
  typeof(&ring[0]) r = &ring[at++ % 64];
  memset(r, 0, sizeof *r);
  r->basic.flags = bor_flags(v);
  *(VALUE *)&r->basic.klass = bor_class_of(v);
  switch (rb_type(v)) {
    case T_STRING: r->str.as.heap.ptr = bor_str_mem(v, &r->str.len); break;
    case T_ARRAY: r->ary.as.heap.len = bor_ary_len(v); *(const VALUE **)&r->ary.as.heap.ptr = bor_ary_ptr(v); break;
    case T_FILE: r->file.fptr = bor_file(v); break;
    case T_REGEXP: *(VALUE *)&r->re.src = bor_call(v, "source", 0); break;
    default: break;
  }
  return watched(v, &r->basic);
}
void (rb_check_type)(VALUE v, int t) {
  /* A typed object is not what someone who asks for T_DATA like this expects. */
  if ((int)rb_type(v) == t && !(t == T_DATA && is_data(v) && RTYPEDDATA_P(v))) return;
  rb_unexpected_type(v, t);
}
static const char *type_name(int t) {
  static const struct { int t; const char *name; } names[] = {{T_NIL, "nil"}, {T_OBJECT, "Object"}, {T_CLASS, "Class"}, {T_MODULE, "Module"}, {T_FLOAT, "Float"}, {T_STRING, "String"}, {T_REGEXP, "Regexp"},
    {T_ARRAY, "Array"}, {T_FIXNUM, "Integer"}, {T_HASH, "Hash"}, {T_STRUCT, "Struct"}, {T_BIGNUM, "Integer"}, {T_FILE, "File"}, {T_RATIONAL, "Rational"}, {T_COMPLEX, "Complex"}, {T_TRUE, "true"}, {T_FALSE, "false"},
    {T_SYMBOL, "Symbol"}, {T_DATA, "Data"}, {T_MATCH, "MatchData"}};
  for (size_t i = 0; i < sizeof names / sizeof *names; i++) if (names[i].t == t) return names[i].name;
  return 0;
}
static const char *shown(VALUE v) { return NIL_P(v) ? "nil" : v == Qtrue ? "true" : v == Qfalse ? "false" : 0; }
void (rb_unexpected_type)(VALUE v, int t) {
  const char *name = type_name(t), *s = shown(v);
  if (!name) rb_bug("unknown type 0x%x", t);
  if (s) rb_raise(rb_eTypeError, "wrong argument type %s (expected %s)", s, name);
  rb_raise(rb_eTypeError, "wrong argument type %" PRIsVALUE " (expected %s)", rb_obj_class(v), name);
}

/* ---------- converting ---------- */

static VALUE convert(VALUE v, int type, const char *name, ID id, int must) {
  if ((int)rb_type(v) == type) return v;
  VALUE r = rb_check_funcall(v, id, 0, 0);
  const char *s = shown(v), *how = rb_id2name(id);
  int implicit = strncmp(how, "to_str", 7) == 0 || !strcmp(how, "to_ary") || !strcmp(how, "to_int") || !strcmp(how, "to_hash") || !strcmp(how, "to_proc") || !strcmp(how, "to_io") || !strcmp(how, "to_path") || !strcmp(how, "to_sym");
  const char *text = implicit ? "no implicit conversion of" : "can't convert";
  if (r == Qundef) {
    if (!must) return Qnil;
    if (s) rb_raise(rb_eTypeError, "%s %s into %s", text, s, name);
    rb_raise(rb_eTypeError, "%s %" PRIsVALUE " into %s", text, rb_obj_class(v), name);
  }
  if (!must && NIL_P(r)) return Qnil;
  if ((int)rb_type(r) != type && !(type == T_FIXNUM && INTEGER(r)))
    rb_raise(rb_eTypeError, "can't convert %" PRIsVALUE " to %s (%" PRIsVALUE "#%s gives %" PRIsVALUE ")", rb_obj_class(v), name, rb_obj_class(v), how, rb_obj_class(r));
  return r;
}
VALUE rb_convert_type_with_id(VALUE v, int t, const char *name, ID id) { return convert(v, t, name, id, 1); }
VALUE rb_check_convert_type_with_id(VALUE v, int t, const char *name, ID id) { return (int)rb_type(v) == t && t != T_DATA ? v : convert(v, t, name, id, 0); }
VALUE (rb_convert_type)(VALUE v, int t, const char *name, const char *m) { return convert(v, t, name, rb_intern(m), 1); }
VALUE (rb_check_convert_type)(VALUE v, int t, const char *name, const char *m) { return rb_check_convert_type_with_id(v, t, name, rb_intern(m)); }
VALUE (rb_check_to_integer)(VALUE v, const char *m) {
  if (INTEGER(v)) return v;
  VALUE r = rb_check_funcall(v, rb_intern(m), 0, 0);
  return r != Qundef && INTEGER(r) ? r : Qnil;
}
VALUE (rb_to_int)(VALUE v) { return ask1(to_int, v); }
VALUE (rb_Integer)(VALUE v) { return bor_call(rb_mKernel, "Integer", 1, v); }
VALUE (rb_Float)(VALUE v) { return bor_call(rb_mKernel, "Float", 1, v); }
VALUE (rb_Array)(VALUE v) { return bor_call(rb_mKernel, "Array", 1, v); }
VALUE (rb_Hash)(VALUE v) { return bor_call(rb_mKernel, "Hash", 1, v); }
VALUE (rb_to_float)(VALUE v) { return RB_FLOAT_TYPE_P(v) ? v : DBL2NUM(rb_num2dbl(v)); }
VALUE (rb_check_to_float)(VALUE v) { return RTEST(rb_obj_is_kind_of(v, rb_cNumeric)) ? rb_to_float(v) : Qnil; }

/* ---------- numbers ---------- */

VALUE (rb_int2big)(intptr_t n) { return ask2(int_new, n, 0); }
VALUE (rb_uint2big)(uintptr_t n) { return ask2(int_new, n, 1); }
VALUE (rb_int2inum)(intptr_t n) { return ask2(int_new, n, 0); }
VALUE (rb_uint2inum)(uintptr_t n) { return ask2(int_new, n, 1); }
VALUE (rb_ll2inum)(LONG_LONG n) { return ask2(int_new, n, 0); }
VALUE (rb_ull2inum)(unsigned LONG_LONG n) { return ask2(int_new, n, 1); }
/* What Integer conversions in C start with: a float is cut off, and nil has its own words. */
static VALUE integral(VALUE v, double high) {
  if (NIL_P(v)) rb_raise(rb_eTypeError, "no implicit conversion from nil to integer");
  if (RB_FLOAT_TYPE_P(v)) {
    double d = rb_float_value(v);
    if (!(d < high && d > -9223372036854777856.0)) {
      char text[64];
      if (isnan(d) || isinf(d)) strcpy(text, isnan(d) ? "NaN" : d < 0 ? "-Inf" : "Inf"); else snprintf(text, sizeof text, "%-.10g", d);
      rb_raise(rb_eRangeError, "float %s out of range of integer", text);
    }
    return rb_dbl2big(d);
  }
  return INTEGER(v) ? v : rb_to_int(v);
}
static long signed_of(VALUE v, const char *type) {
  if (RB_FIXNUM_P(v)) return RB_FIX2LONG(v);
  VALUE i = integral(v, 9223372036854775808.0);
  if (RB_FIXNUM_P(i)) return RB_FIX2LONG(i);
  uint64_t w = 0, neg = 0;
  if (ask4(big_words, i, &w, 1, &neg) > 1 || (neg ? w > 1ull << 63 : w >> 63)) rb_raise(rb_eRangeError, "bignum too big to convert into `%s'", type);
  return neg ? (long)(0 - w) : (long)w;
}
static unsigned long unsigned_of(VALUE v, const char *type) {
  if (RB_FIXNUM_P(v)) return (unsigned long)RB_FIX2LONG(v);
  VALUE i = integral(v, 18446744073709551616.0);
  if (RB_FIXNUM_P(i)) return (unsigned long)RB_FIX2LONG(i);
  uint64_t w = 0, neg = 0;
  if (ask4(big_words, i, &w, 1, &neg) > 1 || (neg && w > 1ull << 63)) rb_raise(rb_eRangeError, "bignum too big to convert into `%s'", type);
  return neg ? 0 - w : w;
}
long (rb_num2long)(VALUE v) { return signed_of(v, "long"); }
unsigned long (rb_num2ulong)(VALUE v) { return unsigned_of(v, "unsigned long"); }
LONG_LONG (rb_num2ll)(VALUE v) { return signed_of(v, "long long"); }
unsigned LONG_LONG (rb_num2ull)(VALUE v) { return unsigned_of(v, "unsigned long long"); }
long (rb_big2long)(VALUE v) { return signed_of(v, "long"); }
unsigned long (rb_big2ulong)(VALUE v) { return unsigned_of(v, "unsigned long"); }
LONG_LONG (rb_big2ll)(VALUE v) { return signed_of(v, "long long"); }
unsigned LONG_LONG (rb_big2ull)(VALUE v) { return unsigned_of(v, "unsigned long long"); }
void (rb_out_of_int)(SIGNED_VALUE n) { rb_raise(rb_eRangeError, "integer %ld too %s to convert to `int'", (long)n, n < 0 ? "small" : "big"); }
#define RBOOL(x) ((x) ? Qtrue : Qfalse)
#define NARROW(name, type, wide, get, low, high, text) type (name)(VALUE v) { wide n = get(v); \
  if (n < (wide)(low) || n > (wide)(high)) rb_raise(rb_eRangeError, "integer %ld too %s to convert to `" text "'", (long)n, (long)n < 0 ? "small" : "big"); return (type)n; }
NARROW(rb_num2int, long, long, rb_num2long, INT_MIN, INT_MAX, "int")
NARROW(rb_fix2int, long, long, rb_num2long, INT_MIN, INT_MAX, "int")
NARROW(rb_num2short, short, long, rb_num2long, SHRT_MIN, SHRT_MAX, "short")
NARROW(rb_fix2short, short, long, rb_num2long, SHRT_MIN, SHRT_MAX, "short")
static unsigned long small_unsigned(VALUE v, unsigned long high, long low, const char *type) {
  long n = (long)rb_num2ulong(v);
  int neg = RB_FIXNUM_P(v) ? RB_FIX2LONG(v) < 0 : n < 0 && RTEST(bor_call(v, "<", 1, INT2FIX(0)));
  if (neg ? n < low : (unsigned long)n > high) rb_raise(rb_eRangeError, "integer %ld too %s to convert to `%s'", n, neg ? "small" : "big", type);
  return (unsigned long)n;
}
unsigned long (rb_num2uint)(VALUE v) { return small_unsigned(v, UINT_MAX, INT_MIN, "unsigned int"); }
unsigned long (rb_fix2uint)(VALUE v) { return rb_num2uint(v); }
unsigned short (rb_num2ushort)(VALUE v) { return (unsigned short)small_unsigned(v, USHRT_MAX, SHRT_MIN, "unsigned short"); }
unsigned short (rb_fix2ushort)(VALUE v) { return rb_num2ushort(v); }
VALUE (rb_num2fix)(VALUE v) { long n = rb_num2long(v); if (!FIXABLE(n)) rb_raise(rb_eRangeError, "integer %ld out of range of fixnum", n); return LONG2FIX(n); }
VALUE (rb_fix2str)(VALUE v, int base) { return bor_core(v, rb_cInteger, "to_s", 1, INT2FIX(base)); }
VALUE (rb_big2str)(VALUE v, int base) { return bor_core(v, rb_cInteger, "to_s", 1, INT2FIX(base)); }
double (rb_big2dbl)(VALUE v) {
  double d = RFLOAT_VALUE(bor_core(v, rb_cInteger, "to_f", 0));
  if (isinf(d)) { rb_warning("out of Float range"); d = d < 0 ? -HUGE_VAL : HUGE_VAL; }
  return d;
}
double (rb_num2dbl)(VALUE v) {
  if ((v & 3) == 2) { /* As in CRuby: the two low bits held the tag, and bit 60 tells them back. */
    uint64_t b = (2 - (v >> 63 & 1)) | (v & ~(uint64_t)3);
    b = b >> 3 | b << 61;
    double d;
    memcpy(&d, &b, 8);
    return d;
  }
  if (RB_FIXNUM_P(v)) return (double)RB_FIX2LONG(v);
  if (!RB_FLOAT_TYPE_P(v) && !INTEGER(v)) {
    const char *s = RB_TYPE_P(v, T_STRING) ? "string" : shown(v);
    if (s) rb_raise(rb_eTypeError, "no implicit conversion to float from %s", s);
    v = rb_convert_type_with_id(v, T_FLOAT, "Float", rb_intern("to_f"));
  }
  uint64_t b;
  ask2(float_bits, v, &b);
  double d;
  memcpy(&d, &b, 8);
  return d;
}
double (rb_float_value)(VALUE v) { return rb_num2dbl(v); }
VALUE (rb_float_new)(double d) {
  uint64_t b;
  memcpy(&b, &d, 8);
  int top = (int)(b >> 60 & 7);
  if ((top == 3 || top == 4) && b != 0x3000000000000000ull) return ((b << 3 | b >> 61) & ~(uint64_t)3) | 2;
  return ask1(float_new, b);
}
VALUE (rb_float_new_in_heap)(double d) { return rb_float_new(d); }
VALUE (rb_flo_div_flo)(VALUE a, VALUE b) { return DBL2NUM(rb_num2dbl(a) / rb_num2dbl(b)); }
VALUE (rb_dbl2big)(double d) {
  if (isinf(d)) rb_raise(rb_eFloatDomainError, d < 0 ? "-Infinity" : "Infinity");
  if (isnan(d)) rb_raise(rb_eFloatDomainError, "NaN");
  return bor_core(rb_float_new(d), rb_cFloat, "to_i", 0);
}
VALUE (rb_cstr_to_inum)(const char *s, int base, int strict) {
  VALUE t = rb_str_new_cstr(s);
  return rb_str_to_inum(t, base, strict);
}
VALUE (rb_cstr2inum)(const char *s, int base) { return rb_cstr_to_inum(s, base, base == 0); }
VALUE (rb_str_to_inum)(VALUE s, int base, int strict) {
  if (strict) return bor_call(rb_mKernel, "Integer", 2, s, INT2FIX(base < 0 ? 0 : base));
  return bor_core(s, rb_cString, "to_i", 1, INT2FIX(base < 0 ? -base : base));
}
VALUE (rb_str2inum)(VALUE s, int base) { return rb_str_to_inum(s, base, base == 0); }
double (rb_str_to_dbl)(VALUE s, int strict) { return rb_num2dbl(strict ? rb_Float(s) : bor_core(s, rb_cString, "to_f", 0)); }
double (rb_cstr_to_dbl)(const char *s, int strict) { return rb_str_to_dbl(rb_str_new_cstr(s), strict); }
#undef strtod
double (ruby_strtod)(const char *s, char **end) { return strtod(s, end); }
VALUE (rb_big_cmp)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "<=>", 1, b); }
VALUE (rb_big_eq)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "==", 1, b); }
VALUE (rb_big_eql)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "eql?", 1, b); }
VALUE (rb_big_plus)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "+", 1, b); }
VALUE (rb_big_minus)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "-", 1, b); }
VALUE (rb_big_mul)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "*", 1, b); }
VALUE (rb_big_div)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "/", 1, b); }
VALUE (rb_big_idiv)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "div", 1, b); }
VALUE (rb_big_modulo)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "%", 1, b); }
VALUE (rb_big_divmod)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "divmod", 1, b); }
VALUE (rb_big_pow)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "**", 1, b); }
VALUE (rb_big_and)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "&", 1, b); }
VALUE (rb_big_or)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "|", 1, b); }
VALUE (rb_big_lshift)(VALUE a, VALUE b) { return bor_core(a, rb_cInteger, "<<", 1, b); }
VALUE (rb_big_hash)(VALUE a) { return bor_core(a, rb_cInteger, "hash", 0); }
VALUE (rb_big_norm)(VALUE a) { return a; }
int (rb_bigzero_p)(VALUE a) { return a == INT2FIX(0); }
int (rb_big_sign)(VALUE a) { return !RTEST(bor_core(a, rb_cInteger, "<", 1, INT2FIX(0))); }
VALUE (rb_int_positive_pow)(long x, unsigned long y) { return bor_core(LONG2NUM(x), rb_cInteger, "**", 1, ULONG2NUM(y)); }
VALUE (rb_int_pair_to_real)(uint32_t a, uint32_t b, int excl) { rb_raise(rb_eNotImpError, "rb_int_pair_to_real is not supported"); }
int (rb_cmpint)(VALUE r, VALUE a, VALUE b) {
  if (NIL_P(r)) rb_cmperr(a, b);
  if (FIXNUM_P(r)) return FIX2LONG(r) < 0 ? -1 : FIX2LONG(r) > 0;
  if (RTEST(bor_call(r, ">", 1, INT2FIX(0)))) return 1;
  return RTEST(bor_call(r, "<", 1, INT2FIX(0))) ? -1 : 0;
}
void (rb_cmperr)(VALUE a, VALUE b) {
  VALUE what = RB_SPECIAL_CONST_P(b) || RB_FLOAT_TYPE_P(b) ? rb_inspect(b) : rb_obj_class(b);
  rb_raise(rb_eArgError, "comparison of %" PRIsVALUE " with %" PRIsVALUE " failed", rb_obj_class(a), what);
}
VALUE (rb_dbl_cmp)(double a, double b) { return isnan(a) || isnan(b) ? Qnil : INT2FIX(a == b ? 0 : a > b ? 1 : -1); }
void (rb_num_zerodiv)(void) { rb_raise(rb_eZeroDivError, "divided by 0"); }
static int coerce(VALUE *a, VALUE *b, int must) {
  VALUE r = rb_check_funcall(*b, rb_intern("coerce"), 1, a);
  if (r == Qundef || (!must && NIL_P(r))) {
    if (!must) return 0;
    const char *s = shown(*b);
    if (s) rb_raise(rb_eTypeError, "%s can't be coerced into %" PRIsVALUE, s, rb_obj_class(*a));
    rb_raise(rb_eTypeError, "%" PRIsVALUE " can't be coerced into %" PRIsVALUE, RB_SPECIAL_CONST_P(*b) || RB_FLOAT_TYPE_P(*b) ? rb_inspect(*b) : rb_obj_class(*b), rb_obj_class(*a));
  }
  if (!RB_TYPE_P(r, T_ARRAY) || RARRAY_LEN(r) != 2) rb_raise(rb_eTypeError, "coerce must return [x, y]");
  *a = rb_ary_entry(r, 0);
  *b = rb_ary_entry(r, 1);
  return 1;
}
VALUE (rb_num_coerce_bin)(VALUE a, VALUE b, ID op) { coerce(&a, &b, 1); return rb_funcallv(a, op, 1, &b); }
VALUE (rb_num_coerce_bit)(VALUE a, VALUE b, ID op) { coerce(&a, &b, 1); return rb_funcallv(a, op, 1, &b); }
VALUE (rb_num_coerce_cmp)(VALUE a, VALUE b, ID op) { return coerce(&a, &b, 0) ? rb_funcallv(a, op, 1, &b) : Qnil; }
VALUE (rb_num_coerce_relop)(VALUE a, VALUE b, ID op) {
  VALUE x = a, y = b, r;
  if (!coerce(&a, &b, 0) || NIL_P(r = rb_funcallv(a, op, 1, &b))) rb_cmperr(x, y);
  return r;
}

/* Integers as words, after bignum.c. */
size_t (rb_absint_size)(VALUE v, int *spare) {
  uint64_t top = 0;
  size_t words = ask4(big_words, rb_to_int(v), 0, 0, 0);
  if (!words) { if (spare) *spare = 0; return 0; }
  uint64_t *w = ruby_xmalloc2(words, 8);
  ask4(big_words, rb_to_int(v), w, words, 0);
  top = w[words - 1];
  ruby_xfree(w);
  size_t bits = words * 64 - (size_t)__builtin_clzll(top);
  if (spare) *spare = (int)((8 - bits % 8) % 8);
  return (bits + 7) / 8;
}
size_t (rb_absint_numwords)(VALUE v, size_t word_bits, size_t *spare) {
  int in_byte;
  size_t bytes = rb_absint_size(v, &in_byte), bits = bytes * 8 - (size_t)in_byte, n = (bits + word_bits - 1) / word_bits;
  if (spare) *spare = n * word_bits - bits;
  return n;
}
int (rb_absint_singlebit_p)(VALUE v) {
  size_t words = ask4(big_words, v = rb_to_int(v), 0, 0, 0), ones = 0;
  if (!words) return 0;
  uint64_t *w = ruby_xmalloc2(words, 8);
  ask4(big_words, v, w, words, 0);
  for (size_t i = 0; i < words; i++) ones += (size_t)__builtin_popcountll(w[i]);
  ruby_xfree(w);
  return ones == 1;
}
/* The place in memory of byte `k`, counted from the lowest, among `n` words of `size` bytes. */
static size_t place(size_t k, size_t n, size_t size, int flags) {
  size_t word = k / size, in = k % size;
  int big = (flags & INTEGER_PACK_MSBYTE_FIRST) != 0;
#if defined(WORDS_BIGENDIAN)
  if (flags & INTEGER_PACK_NATIVE_BYTE_ORDER) big = 1;
#endif
  if (flags & INTEGER_PACK_MSWORD_FIRST) word = n - 1 - word;
  return word * size + (big ? size - 1 - in : in);
}
static void check_pack(size_t n, size_t size, size_t nails, int flags) {
  int word = flags & (INTEGER_PACK_MSWORD_FIRST | INTEGER_PACK_LSWORD_FIRST), byte = flags & (INTEGER_PACK_MSBYTE_FIRST | INTEGER_PACK_LSBYTE_FIRST | INTEGER_PACK_NATIVE_BYTE_ORDER);
  if (word != INTEGER_PACK_MSWORD_FIRST && word != INTEGER_PACK_LSWORD_FIRST && (word || n > 1)) rb_raise(rb_eArgError, "unexpected word order: %d", word);
  if (byte != INTEGER_PACK_MSBYTE_FIRST && byte != INTEGER_PACK_LSBYTE_FIRST && byte != INTEGER_PACK_NATIVE_BYTE_ORDER) rb_raise(rb_eArgError, "unexpected byte order: %d", byte);
  if (size == 0) rb_raise(rb_eArgError, "invalid wordsize: %" PRIuSIZE, size);
  if (size > SSIZE_MAX) rb_raise(rb_eArgError, "too big wordsize: %" PRIuSIZE, size);
  if (size <= nails / 8) rb_raise(rb_eArgError, "too big nails: %" PRIuSIZE, nails);
  if (n > SIZE_MAX / size) rb_raise(rb_eArgError, "too big numwords * wordsize: %" PRIuSIZE " * %" PRIuSIZE, n, size);
}
int (rb_integer_pack)(VALUE v, void *to, size_t n, size_t size, size_t nails, int flags) {
  v = rb_to_int(v);
  check_pack(n, size, nails, flags);
  uint64_t neg = 0;
  size_t words = ask4(big_words, v, 0, 0, &neg), bits = size * 8 - nails, room = n * bits;
  uint64_t *w = ruby_xcalloc(words + 1, 8);
  if (words) ask4(big_words, v, w, words, 0);
  size_t used = words ? words * 64 - (size_t)__builtin_clzll(w[words - 1]) : 0;
  int over = used > room, ones = 0;
  if (neg && used == room + 1) { /* -2**room is all zeros, and fits as a two's complement of itself. */
    ones = 1;
    for (size_t i = 0; i < room; i++) if (w[i / 64] >> (i % 64) & 1) ones = 0;
  }
  if (neg && (flags & INTEGER_PACK_2COMP)) {
    uint64_t carry = 1;
    for (size_t i = 0; i < words + 1; i++) { uint64_t x = ~w[i] + carry; carry = carry && x == 0; w[i] = x; }
  }
  memset(to, 0, n * size);
  for (size_t i = 0; i < room; i++) {
    int bit = i / 64 < words + 1 ? (int)(w[i / 64] >> (i % 64) & 1) : neg && (flags & INTEGER_PACK_2COMP);
    if (bit) ((unsigned char *)to)[place(i / bits * size + i % bits / 8, n, size, flags)] |= (unsigned char)(1 << (i % bits % 8));
  }
  ruby_xfree(w);
  int sign = !used ? 0 : neg ? -1 : 1;
  if ((flags & INTEGER_PACK_2COMP) && ones) over = 0;
  return over ? sign * 2 : sign;
}
VALUE (rb_integer_unpack)(const void *from, size_t n, size_t size, size_t nails, int flags) {
  check_pack(n, size, nails, flags);
  size_t bits = size * 8 - nails, room = n * bits, words = room / 64 + 1;
  uint64_t *w = ruby_xcalloc(words, 8);
  for (size_t i = 0; i < room; i++)
    if (((const unsigned char *)from)[place(i / bits * size + i % bits / 8, n, size, flags)] >> (i % bits % 8) & 1) w[i / 64] |= 1ull << (i % 64);
  int neg = (flags & INTEGER_PACK_NEGATIVE) != 0;
  if ((flags & INTEGER_PACK_2COMP) && room && (neg || (w[(room - 1) / 64] >> ((room - 1) % 64) & 1))) {
    for (size_t i = room; i < words * 64; i++) w[i / 64] |= 1ull << (i % 64);
    uint64_t carry = 1, any = 0;
    for (size_t i = 0; i < words; i++) { uint64_t x = ~w[i] + carry; carry = carry && x == 0; w[i] = x; any |= x; }
    /* All zeros with the sign said: one more than the words hold. */
    if (neg && !any) { w[room / 64] = 1ull << (room % 64); }
    neg = 1;
  }
  VALUE r = ask3(big_from, w, words, neg);
  ruby_xfree(w);
  return r;
}
void (rb_big_pack)(VALUE v, unsigned long *to, long n) { rb_integer_pack(v, to, (size_t)n, sizeof(long), 0, INTEGER_PACK_LSWORD_FIRST | INTEGER_PACK_NATIVE_BYTE_ORDER | INTEGER_PACK_2COMP); }
VALUE (rb_big_unpack)(unsigned long *from, long n) { return rb_integer_unpack(from, (size_t)n, sizeof(long), 0, INTEGER_PACK_LSWORD_FIRST | INTEGER_PACK_NATIVE_BYTE_ORDER | INTEGER_PACK_2COMP); }

VALUE (rb_rational_raw)(VALUE a, VALUE b) { return rb_Rational(a, b); }
VALUE (rb_rational_new)(VALUE a, VALUE b) { return rb_Rational(a, b); }
VALUE (rb_Rational)(VALUE a, VALUE b) { return bor_call(rb_mKernel, "Rational", 2, a, b); }
VALUE (rb_rational_num)(VALUE v) { return bor_call(v, "numerator", 0); }
VALUE (rb_rational_den)(VALUE v) { return bor_call(v, "denominator", 0); }
VALUE (rb_flt_rationalize)(VALUE v) { return bor_call(v, "rationalize", 0); }
VALUE (rb_flt_rationalize_with_prec)(VALUE v, VALUE p) { return bor_call(v, "rationalize", 1, p); }
VALUE (rb_complex_raw)(VALUE a, VALUE b) { return rb_complex_new(a, b); }
VALUE (rb_complex_new)(VALUE a, VALUE b) { return bor_call(rb_cComplex, "rectangular", 2, a, b); }
VALUE (rb_complex_new_polar)(VALUE a, VALUE b) { return bor_call(rb_cComplex, "polar", 2, a, b); }
VALUE (rb_complex_polar)(VALUE a, VALUE b) { return rb_complex_new_polar(a, b); }
VALUE (rb_Complex)(VALUE a, VALUE b) { return bor_call(rb_mKernel, "Complex", 2, a, b); }
VALUE (rb_dbl_complex_new)(double a, double b) { return rb_complex_new(DBL2NUM(a), DBL2NUM(b)); }
VALUE (rb_complex_real)(VALUE v) { return bor_call(v, "real", 0); }
VALUE (rb_complex_imag)(VALUE v) { return bor_call(v, "imaginary", 0); }
VALUE (rb_complex_abs)(VALUE v) { return bor_call(v, "abs", 0); }
VALUE (rb_complex_arg)(VALUE v) { return bor_call(v, "arg", 0); }

/* ---------- arrays ---------- */

long bor_ary_len(VALUE a) { return VIEW(a, BOR_ARY) ? (long)VEC(ARY(a), bor_view.ary.v)->len : (long)ask1(ary_len, a); }
VALUE *bor_ary_ptr(VALUE a) {
  if (VIEW(a, BOR_ARY)) { BorVec *v = VEC(ARY(a), bor_view.ary.v); if (v->len) return (VALUE *)v->at; }
  return (VALUE *)ask1(ary_ptr, a);
}
VALUE *(rb_ary_ptr_use_start)(VALUE a) { return bor_ary_ptr(a); }
void (rb_ary_ptr_use_end)(VALUE a) { (void)a; }
void (rb_ary_detransient)(VALUE a) { (void)a; }
VALUE (rb_ary_new)(void) { return ask3(ary_new, 0, 0, 0); }
VALUE (rb_ary_new_capa)(long n) { if (n < 0) rb_raise(rb_eArgError, "negative array size (or size too big)"); if (n > LONG_MAX / 8) rb_raise(rb_eArgError, "array size too big"); return ask3(ary_new, 0, 0, n); }
VALUE (rb_ary_new_from_values)(long n, const VALUE *v) { return ask3(ary_new, v, n, n); }
#undef rb_ary_new_from_args
VALUE rb_ary_new_from_args(long n, ...) {
  VALUE a[n > 0 ? n : 1];
  va_list ap;
  va_start(ap, n);
  for (long i = 0; i < n; i++) a[i] = va_arg(ap, VALUE);
  va_end(ap);
  return rb_ary_new_from_values(n, a);
}
VALUE (rb_ary_tmp_new)(long n) { return rb_ary_new_capa(n); }
VALUE (rb_assoc_new)(VALUE a, VALUE b) { VALUE v[2] = {a, b}; return rb_ary_new_from_values(2, v); }
void (rb_ary_free)(VALUE a) { (void)a; }
void (rb_ary_modify)(VALUE a) { ask3(ary_cat, a, 0, 0); }
VALUE (rb_ary_freeze)(VALUE a) { return rb_obj_freeze(a); }
VALUE (rb_ary_push)(VALUE a, VALUE v) { return ask2(ary_push, a, v); }
VALUE (rb_ary_cat)(VALUE a, const VALUE *v, long n) { return ask3(ary_cat, a, v, n); }
VALUE (rb_ary_entry)(VALUE a, long i) {
  if (VIEW(a, BOR_ARY)) { BorVec *v = VEC(ARY(a), bor_view.ary.v); long n = (long)v->len; if (i < 0) i += n; return i < 0 || i >= n ? Qnil : ((VALUE *)v->at)[i]; }
  return ask2(ary_entry, a, i); }
void (rb_ary_store)(VALUE a, long i, VALUE v) { ask3(ary_store, a, i, v); }
VALUE (rb_ary_pop)(VALUE a) { return bor_core(a, rb_cArray, "pop", 0); }
VALUE (rb_ary_shift)(VALUE a) { return bor_core(a, rb_cArray, "shift", 0); }
VALUE (rb_ary_unshift)(VALUE a, VALUE v) { return bor_core(a, rb_cArray, "unshift", 1, v); }
VALUE (rb_ary_dup)(VALUE a) { long n = RARRAY_LEN(a); return rb_ary_new_from_values(n, n ? RARRAY_CONST_PTR(a) : 0); }
VALUE (rb_ary_resurrect)(VALUE a) { return rb_ary_dup(a); }
VALUE (rb_ary_shared_with_p)(VALUE a, VALUE b) { return Qfalse; }
VALUE (rb_ary_subseq)(VALUE a, long at, long n) {
  long all = RARRAY_LEN(a);
  if (at > all || at < 0 || n < 0) return Qnil;
  return ask3(ary_part, a, at, n > all - at ? all - at : n);
}
VALUE (rb_ary_aref)(int argc, const VALUE *argv, VALUE a) { return argc == 2 ? bor_core(a, rb_cArray, "[]", 2, argv[0], argv[1]) : (rb_check_arity(argc, 1, 2), bor_core(a, rb_cArray, "[]", 1, argv[0])); }
VALUE (rb_ary_each)(VALUE a) { for (long i = 0; i < RARRAY_LEN(a); i++) rb_yield(rb_ary_entry(a, i)); return a; }
#define ARY0(fn, name) VALUE (fn)(VALUE a) { return bor_core(a, rb_cArray, name, 0); }
#define ARY1(fn, name) VALUE (fn)(VALUE a, VALUE b) { return bor_core(a, rb_cArray, name, 1, b); }
ARY0(rb_ary_clear, "clear") ARY0(rb_ary_reverse, "reverse!") ARY0(rb_ary_sort, "sort") ARY0(rb_ary_sort_bang, "sort!") ARY0(rb_ary_to_s, "to_s")
ARY1(rb_ary_concat, "concat") ARY1(rb_ary_plus, "+") ARY1(rb_ary_includes, "include?") ARY1(rb_ary_join, "join") ARY1(rb_ary_replace, "replace") ARY1(rb_ary_assoc, "assoc") ARY1(rb_ary_rassoc, "rassoc") ARY1(rb_ary_cmp, "<=>")
VALUE (rb_ary_delete)(VALUE a, VALUE v) { return bor_core(a, rb_cArray, "delete", 1, v); }
VALUE (rb_ary_delete_at)(VALUE a, long i) { return bor_core(a, rb_cArray, "delete_at", 1, LONG2NUM(i)); }
VALUE (rb_ary_rotate)(VALUE a, long n) { return bor_core(a, rb_cArray, "rotate!", 1, LONG2NUM(n)); }
VALUE (rb_ary_resize)(VALUE a, long n) {
  long was = RARRAY_LEN(a);
  if (n > was) rb_ary_store(a, n - 1, Qnil); else if (n < was) bor_core(a, rb_cArray, "slice!", 2, LONG2NUM(n), LONG2NUM(was - n)); else rb_ary_modify(a);
  return a;
}
VALUE (rb_ary_to_ary)(VALUE v) { VALUE a = rb_check_array_type(v); return NIL_P(a) ? rb_ary_new_from_values(1, &v) : a; }
VALUE (rb_check_array_type)(VALUE v) { return rb_check_convert_type_with_id(v, T_ARRAY, "Array", rb_intern("to_ary")); }
VALUE (rb_get_values_at)(VALUE v, long n, int argc, const VALUE *argv, VALUE (*f)(VALUE, long)) { return rb_funcallv(v, rb_intern("values_at"), argc, argv); }

/* ---------- hashes ---------- */

VALUE (rb_hash_new)(void) { return ask1(hash_new, 0); }
VALUE (rb_hash_new_capa)(long n) {
  if (n < 0) rb_raise(rb_eRuntimeError, "st_table too big");
  return ask1(hash_new, 0); }
VALUE (rb_ident_hash_new)(void) { return ask1(hash_new, 1); }
VALUE (rb_hash_aset)(VALUE h, VALUE k, VALUE v) { return ask3(hash_aset, h, k, v); }
VALUE (rb_hash_lookup2)(VALUE h, VALUE k, VALUE missing) { return ask3(hash_look, h, k, missing); }
VALUE (rb_hash_lookup)(VALUE h, VALUE k) { return rb_hash_lookup2(h, k, Qnil); }
VALUE (rb_hash_aref)(VALUE h, VALUE k) { VALUE v = rb_hash_lookup2(h, k, Qundef); return v == Qundef ? bor_call(h, "default", 1, k) : v; }
VALUE (rb_hash_fetch)(VALUE h, VALUE k) { return bor_core(h, rb_cHash, "fetch", 1, k); }
VALUE (rb_hash_delete)(VALUE h, VALUE k) { VALUE v = ask2(hash_del, h, k); return v == Qundef ? Qnil : v; }
VALUE (rb_hash_delete_if)(VALUE h) { return rb_funcall_with_block(h, rb_intern("delete_if"), 0, 0, TOP->blk); }
VALUE (rb_hash_clear)(VALUE h) { return bor_core(h, rb_cHash, "clear", 0); }
VALUE (rb_hash_dup)(VALUE h) { return bor_call(h, "dup", 0); }
VALUE (rb_hash_freeze)(VALUE h) { return rb_obj_freeze(h); }
VALUE (rb_hash_size)(VALUE h) { return SIZET2NUM(rb_hash_size_num(h)); }
size_t (rb_hash_size_num)(VALUE h) { if (VIEW(h, BOR_HASH)) return *(uint64_t *)(HASH(h) + bor_view.hash.live); return ask1(hash_size, h); }
VALUE (rb_hash_keys)(VALUE h) { return bor_core(h, rb_cHash, "keys", 0); }
VALUE (rb_hash_values)(VALUE h) { return bor_core(h, rb_cHash, "values", 0); }
VALUE (rb_hash_has_key)(VALUE h, VALUE k) { return RBOOL(rb_hash_lookup2(h, k, Qundef) != Qundef); }
VALUE (rb_hash_update_by)(VALUE h, VALUE o, rb_hash_update_func *f) {
  VALUE k, v, was;
  for (uint64_t at = 0; (at = bor_next(o, at, &k, &v));) rb_hash_aset(h, k, f && (was = rb_hash_lookup2(h, k, Qundef)) != Qundef ? f(k, was, v) : v);
  return h;
}
VALUE (rb_hash_set_ifnone)(VALUE h, VALUE v) { ask3(hash_preset, h, 1, v); return h; }
void (rb_hash_bulk_insert)(long n, const VALUE *v, VALUE h) { for (long i = 0; i + 1 < n; i += 2) rb_hash_aset(h, v[i], v[i + 1]); }
VALUE (rb_check_hash_type)(VALUE v) { return rb_check_convert_type_with_id(v, T_HASH, "Hash", rb_intern("to_hash")); }
typedef int EachPair(VALUE, VALUE, VALUE);
typedef struct { VALUE h; EachPair *f; VALUE arg; } Walk;
static VALUE walk(VALUE p) {
  Walk *w = (Walk *)p;
  VALUE k, v;
  for (uint64_t at = 0; (at = bor_next(w->h, at, &k, &v));) {
    int r = w->f(k, v, w->arg);
    if (r == ST_DELETE) rb_hash_delete(w->h, k);
    else if (r == ST_STOP) break;
    else if (r != ST_CONTINUE && r != ST_CHECK) rb_raise(rb_eArgError, "wrong return value from hash iterator: %d", r);
  }
  return Qnil;
}
static VALUE walked(VALUE h) { return ask2(hash_walk, h, 0); }
#undef rb_hash_foreach
void rb_hash_foreach(VALUE h, EachPair *f, VALUE arg) {
  Check_Type(h, T_HASH);
  Walk w = {h, f, arg};
  ask2(hash_walk, h, 1);
  rb_ensure(walk, (VALUE)&w, walked, h);
}
VALUE (rb_hash)(VALUE v) {
  VALUE h = bor_call(v, "hash", 0);
  if (FIXNUM_P(h)) return h;
  if (!RB_TYPE_P(h, T_BIGNUM)) h = rb_to_int(h);
  uint64_t w = 0, neg = 0;
  if (FIXNUM_P(h)) return h;
  ask4(big_words, h, &w, 1, &neg);
  return LONG2FIX((long)((neg ? 0 - w : w) << 1) >> 1);
}
VALUE (rb_env_clear)(void) { return bor_call(bor_path("ENV"), "clear", 0); }

/* ---------- objects ---------- */

VALUE (rb_obj_class)(VALUE v) { return own_class(v) == 0 && (v & 0xff) != BOR_OBJ ? plain_class(v) : ask1(real_class, v); }
VALUE (rb_class_of)(VALUE v);
const char *(rb_obj_classname)(VALUE v) { return rb_class2name(rb_obj_class(v)); }
VALUE (rb_class_real)(VALUE k) { while (k && RTEST(k) && (ask1(class_flags, k) & 2)) k = ask1(class_up, k); return k; }
VALUE (rb_obj_is_kind_of)(VALUE v, VALUE k) { return ask2(is_a, v, k); }
VALUE (rb_obj_is_instance_of)(VALUE v, VALUE k) { return bor_core(v, rb_mKernel, "instance_of?", 1, k); }
VALUE (rb_obj_alloc)(VALUE k) { return ask1(allocate, k); }
VALUE (rb_obj_dup)(VALUE v) { return bor_core(v, rb_mKernel, "dup", 0); }
VALUE (rb_obj_clone)(VALUE v) { return bor_core(v, rb_mKernel, "clone", 0); }
VALUE (rb_obj_init_copy)(VALUE v, VALUE from) {
  if (v == from) return v;
  rb_check_frozen(v);
  if (rb_type(v) != rb_type(from) || rb_obj_class(v) != rb_obj_class(from)) rb_raise(rb_eTypeError, "initialize_copy should take same class object");
  return v;
}
VALUE (rb_obj_freeze)(VALUE v) { return ask1(freeze, v); }
void rb_obj_freeze_inline(VALUE v) { ask1(freeze, v); }
VALUE (rb_obj_frozen_p)(VALUE v) {
  switch (v & 0xff) {
    case BOR_STR: if (VIEW(v, BOR_STR)) return RBOOL(U8(STR(v), bor_view.str.frozen)); break;
    case BOR_ARY: if (VIEW(v, BOR_ARY)) return RBOOL(U8(ARY(v), bor_view.ary.frozen)); break;
    case BOR_HASH: if (VIEW(v, BOR_HASH)) return RBOOL(U8(HASH(v), bor_view.hash.frozen)); break;
    case BOR_OBJ: if (VIEW(v, BOR_OBJ)) return RBOOL(U8(OBJ(v), bor_view.obj.frozen)); break;
  }
  return ask1(frozen, v);
}
VALUE (rb_obj_id)(VALUE v) { return ask1(id_of, v); }
VALUE (rb_memory_id)(VALUE v) { return ask1(id_of, v); }
VALUE (rb_obj_hide)(VALUE v) { return v; }
VALUE (rb_obj_reveal)(VALUE v, VALUE k) { return RB_SPECIAL_CONST_P(v) ? v : ask2(set_class, v, k); }
VALUE (rb_obj_setup)(VALUE v, VALUE k, VALUE type) { return ask2(set_class, v, k); }
VALUE (rb_obj_instance_variables)(VALUE v) { return bor_core(v, rb_mKernel, "instance_variables", 0); }
VALUE (rb_obj_remove_instance_variable)(VALUE v, VALUE n) { return bor_core(v, rb_mKernel, "remove_instance_variable", 1, n); }
VALUE (rb_obj_singleton_methods)(int argc, const VALUE *argv, VALUE v) { return rb_funcallv(v, rb_intern("singleton_methods"), argc, argv); }
VALUE (rb_any_to_s)(VALUE v) { return bor_core(v, rb_mKernel, "to_s", 0); }
VALUE (rb_inspect)(VALUE v) {
  VALUE s = rb_obj_as_string(bor_call(v, "inspect", 0));
  rb_encoding *e = rb_default_internal_encoding();
  if (!e) e = rb_default_external_encoding();
  if (!rb_enc_asciicompat(e)) return rb_enc_str_asciionly_p(s) ? s : bor_core(s, rb_cString, "dump", 0);
  return rb_enc_get(s) == e || rb_enc_str_asciionly_p(s) ? s : bor_core(s, rb_cString, "dump", 0);
}
VALUE (rb_equal)(VALUE a, VALUE b) { return ask2(equal, a, b); }
int (rb_eql)(VALUE a, VALUE b) { return RTEST(ask2(eql, a, b)); }
VALUE (rb_obj_method)(VALUE v, VALUE id) { return bor_core(v, rb_mKernel, "method", 1, id); }
VALUE (rb_method_call)(int argc, const VALUE *argv, VALUE m) { return rb_funcallv(m, rb_intern("call"), argc, argv); }
VALUE (rb_obj_is_method)(VALUE v) { return rb_obj_is_kind_of(v, rb_cMethod); }
int (rb_obj_method_arity)(VALUE v, ID id) { return NUM2INT(bor_call(rb_obj_method(v, ID2SYM(id)), "arity", 0)); }
int (rb_mod_method_arity)(VALUE k, ID id) { return NUM2INT(bor_call(bor_call(k, "instance_method", 1, ID2SYM(id)), "arity", 0)); }
VALUE (rb_obj_instance_eval)(int argc, const VALUE *argv, VALUE v) { return rb_funcall_with_block(v, rb_intern("instance_eval"), argc, argv, TOP->blk); }
VALUE (rb_obj_instance_exec)(int argc, const VALUE *argv, VALUE v) { return rb_funcall_with_block(v, rb_intern("instance_exec"), argc, argv, TOP->blk); }
VALUE (rb_mod_module_eval)(int argc, const VALUE *argv, VALUE v) { return rb_funcall_with_block(v, rb_intern("module_eval"), argc, argv, TOP->blk); }
VALUE (rb_mod_module_exec)(int argc, const VALUE *argv, VALUE v) { return rb_funcall_with_block(v, rb_intern("module_exec"), argc, argv, TOP->blk); }
void (rb_extend_object)(VALUE v, VALUE m) { rb_include_module(rb_singleton_class(v), m); }
void (rb_obj_call_init)(VALUE v, int argc, const VALUE *argv) { rb_obj_call_init_kw(v, argc, argv, RB_NO_KEYWORDS); }
void (rb_obj_call_init_kw)(VALUE v, int argc, const VALUE *argv, int kw) {
  bor_call_how(v, rb_intern("initialize"), kw == RB_PASS_KEYWORDS || (kw == RB_PASS_CALLED_KEYWORDS && rb_keyword_given_p()) ? HOW_KW : 0, argc, argv, TOP->blk);
}
VALUE (rb_class_new_instance_kw)(int argc, const VALUE *argv, VALUE k, int kw) {
  VALUE v = rb_obj_alloc(k);
  bor_call_how(v, rb_intern("initialize"), kw == RB_PASS_KEYWORDS || (kw == RB_PASS_CALLED_KEYWORDS && rb_keyword_given_p()) ? HOW_KW : 0, argc, argv, Qnil);
  return v;
}
VALUE (rb_class_new_instance)(int argc, const VALUE *argv, VALUE k) { return rb_class_new_instance_kw(argc, argv, k, RB_NO_KEYWORDS); }
VALUE (rb_class_new_instance_pass_kw)(int argc, const VALUE *argv, VALUE k) { return rb_class_new_instance_kw(argc, argv, k, RB_PASS_CALLED_KEYWORDS); }

/* ---------- variables ---------- */

VALUE (rb_attr_get)(VALUE v, ID id) { VALUE x = ask2(iv_get, v, bor_id(id)); return x == Qundef ? Qnil : x; }
VALUE (rb_ivar_get)(VALUE v, ID id) { return rb_attr_get(v, id); }
VALUE (rb_ivar_set)(VALUE v, ID id, VALUE x) { return ask3(iv_set, v, bor_id(id), x); }
VALUE (rb_ivar_defined)(VALUE v, ID id) { return RBOOL((VALUE)ask2(iv_get, v, bor_id(id)) != Qundef); }
VALUE (rb_iv_get)(VALUE v, const char *name) { return rb_ivar_get(v, rb_intern(name)); }
VALUE (rb_iv_set)(VALUE v, const char *name, VALUE x) { return rb_ivar_set(v, rb_intern(name), x); }
st_index_t (rb_ivar_count)(VALUE v) { return (st_index_t)RARRAY_LEN(ask1(iv_names, v)); }
typedef int EachIvar(ID, VALUE, st_data_t);
#undef rb_ivar_foreach
void rb_ivar_foreach(VALUE v, EachIvar *f, st_data_t arg) {
  if (RB_TYPE_P(v, T_CLASS) || RB_TYPE_P(v, T_MODULE)) {
    VALUE own = bor_core(v, rb_cModule, "class_variables", 1, Qfalse);
    for (long i = 0; i < RARRAY_LEN(own); i++) { ID id = SYM2ID(rb_ary_entry(own, i)); if (f(id, rb_cvar_get(v, id), arg) == ST_STOP) return; }
  }
  VALUE names = ask1(iv_names, v);
  for (long i = 0; i < RARRAY_LEN(names); i++) {
    ID id = SYM2ID(rb_ary_entry(names, i));
    VALUE x = ask2(iv_get, v, bor_id(id));
    if (x != Qundef && f(id, x, arg) == ST_STOP) break;
  }
  RB_GC_GUARD(names);
}
void (rb_copy_generic_ivar)(VALUE to, VALUE from) {
  VALUE names = ask1(iv_names, from);
  for (long i = 0; i < RARRAY_LEN(names); i++) { ID id = SYM2ID(rb_ary_entry(names, i)); rb_ivar_set(to, id, rb_ivar_get(from, id)); }
}
void (rb_free_generic_ivar)(VALUE v) {
  VALUE names = ask1(iv_names, v);
  for (long i = 0; i < RARRAY_LEN(names); i++) rb_obj_remove_instance_variable(v, rb_ary_entry(names, i));
}
/* The ways of src/load.blood. */
enum { LOOK = 2, LOOK_FROM = 3, LOOK_AT = 4 };
static VALUE const_get(VALUE k, ID id, int way) { VALUE v = ask3(const_get, k, bor_id(id), way); return v == Qundef ? ask2(const_missing, k, bor_id(id)) : v; }
VALUE (rb_const_get)(VALUE k, ID id) { return const_get(k, id, LOOK); }
VALUE (rb_const_get_at)(VALUE k, ID id) { return const_get(k, id, LOOK_AT); }
VALUE (rb_const_get_from)(VALUE k, ID id) { return const_get(k, id, LOOK_FROM); }
int (rb_const_defined)(VALUE k, ID id) { return RTEST(ask3(const_there, k, bor_id(id), LOOK)); }
int (rb_const_defined_at)(VALUE k, ID id) { return RTEST(ask3(const_there, k, bor_id(id), LOOK_AT)); }
int (rb_const_defined_from)(VALUE k, ID id) { return RTEST(ask3(const_there, k, bor_id(id), LOOK_FROM)); }
void (rb_const_set)(VALUE k, ID id, VALUE v) { ask3(const_set, k, bor_id(id), v); }
VALUE (rb_const_remove)(VALUE k, ID id) { return bor_core(k, rb_cModule, "remove_const", 1, ID2SYM(id)); }
VALUE (rb_const_list)(void *p) { return rb_ary_new(); }
VALUE (rb_mod_constants)(int argc, const VALUE *argv, VALUE m) { return rb_funcallv(m, rb_intern("constants"), argc, argv); }
void (rb_define_const)(VALUE k, const char *name, VALUE v) {
  ID id = rb_intern(name);
  if (!rb_is_const_id(id)) rb_warn("rb_define_const: invalid name `%s' for constant", name);
  if (!RB_SPECIAL_CONST_P(v)) rb_gc_register_mark_object(v);
  rb_const_set(k, id, v);
}
void (rb_define_global_const)(const char *name, VALUE v) { rb_define_const(rb_cObject, name, v); }
void (rb_deprecate_constant)(VALUE k, const char *name) { bor_call(k, "deprecate_constant", 1, ID2SYM(rb_intern(name))); }
VALUE (rb_path_to_class)(VALUE path) {
  VALUE at = rb_cObject;
  StringValue(path);
  long n;
  const char *p = bor_str_mem(path, &n), *e = p + n;
  if (n == 0 || *p == '#') rb_raise(rb_eArgError, "can't retrieve anonymous class %" PRIsVALUE, path);
  for (const char *q = p;;) {
    while (q < e && *q != ':') q++;
    VALUE s = ID2SYM(rb_intern3(p, q - p, rb_enc_get(path)));
    if (!rb_const_defined_at(at, SYM2ID(s)) && !(at == rb_cObject && rb_const_defined(at, SYM2ID(s)))) rb_raise(rb_eArgError, "undefined class/module %" PRIsVALUE, rb_str_subseq(path, 0, q - RSTRING_PTR(path)));
    at = rb_const_get_at(at, SYM2ID(s));
    if (!RB_TYPE_P(at, T_CLASS) && !RB_TYPE_P(at, T_MODULE)) rb_raise(rb_eTypeError, "%" PRIsVALUE " does not refer to class/module", rb_str_subseq(path, 0, q - RSTRING_PTR(path)));
    if (q >= e) return at;
    if (q + 1 >= e || q[1] != ':') rb_raise(rb_eArgError, "undefined class/module %" PRIsVALUE, rb_str_subseq(path, 0, q - RSTRING_PTR(path) + 1));
    p = q = q + 2;
  }
}
VALUE (rb_path2class)(const char *path) { return rb_path_to_class(rb_str_new_cstr(path)); }
VALUE (rb_cvar_defined)(VALUE k, ID id) {
  /* As in CRuby, a class instance variable counts too. */
  if (rb_id2name(id)[1] != '@') { for (; RTEST(k); k = ask1(class_up, k)) if (RTEST(rb_ivar_defined(k, id))) return Qtrue; return Qfalse; }
  return bor_core(k, rb_cModule, "class_variable_defined?", 1, ID2SYM(id)); }
VALUE (rb_cvar_get)(VALUE k, ID id) { return bor_core(k, rb_cModule, "class_variable_get", 1, ID2SYM(id)); }
void (rb_cvar_set)(VALUE k, ID id, VALUE v) { bor_core(k, rb_cModule, "class_variable_set", 2, ID2SYM(id), v); }
VALUE (rb_cv_get)(VALUE k, const char *name) { return rb_cvar_get(k, rb_intern(name)); }
void (rb_cv_set)(VALUE k, const char *name, VALUE v) { rb_cvar_set(k, rb_intern(name), v); }
void (rb_define_class_variable)(VALUE k, const char *name, VALUE v) { rb_cv_set(k, name, v); }
VALUE (rb_mod_class_variables)(int argc, const VALUE *argv, VALUE m) { return rb_funcallv(m, rb_intern("class_variables"), argc, argv); }
VALUE (rb_mod_remove_cvar)(VALUE m, VALUE n) { return bor_core(m, rb_cModule, "remove_class_variable", 1, n); }
static ID global_id(const char *name) { return *name == '$' ? rb_intern(name) : rb_intern_str(rb_sprintf("$%s", name)); }
VALUE (rb_gv_get)(const char *name) { return ask3(global, bor_id(global_id(name)), 0, 0); }
VALUE (rb_gv_set)(const char *name, VALUE v) { return ask3(global, bor_id(global_id(name)), 1, v); }
VALUE (rb_f_global_variables)(void) { return rb_eval_string("global_variables"); }
VALUE (rb_gvar_var_getter)(ID id, VALUE *at) { return at ? *at : Qnil; }
void (rb_gvar_var_setter)(VALUE v, ID id, VALUE *at) { *at = v; }
VALUE (rb_gvar_val_getter)(ID id, VALUE *at) { return (VALUE)at; }
VALUE (rb_gvar_undef_getter)(ID id, VALUE *at) { return Qnil; }
void (rb_gvar_readonly_setter)(VALUE v, ID id, VALUE *at) { rb_raise(rb_eNameError, "%" PRIsVALUE " is a read-only variable", rb_id2str(id)); }
void (rb_define_hooked_variable)(const char *name, VALUE *at, rb_gvar_getter_t *get, rb_gvar_setter_t *set) {
  if (at) rb_gc_register_address(at);
  ask4(global_hook, bor_id(global_id(name)), get ? get : rb_gvar_var_getter, set ? set : rb_gvar_var_setter, at);
}
void (rb_define_variable)(const char *name, VALUE *at) { rb_define_hooked_variable(name, at, 0, 0); }
void (rb_define_readonly_variable)(const char *name, const VALUE *at) { rb_define_hooked_variable(name, (VALUE *)at, 0, rb_gvar_readonly_setter); }
void (rb_define_virtual_variable)(const char *name, rb_gvar_getter_t *get, rb_gvar_setter_t *set) { rb_define_hooked_variable(name, 0, get ? get : rb_gvar_val_getter, set ? set : rb_gvar_readonly_setter); }
void (rb_alias_variable)(ID to, ID from) { rb_eval_string(RSTRING_PTR(rb_sprintf("alias %s %s", rb_id2name(to), rb_id2name(from)))); }

/* ---------- classes ---------- */

VALUE (rb_singleton_class)(VALUE v) { return ask1(singleton, v); }
VALUE (rb_class_new)(VALUE up) {
  Check_Type(up, T_CLASS);
  if (ask1(class_flags, up) & 2) rb_raise(rb_eTypeError, "can't make subclass of singleton class");
  if (up == rb_cClass) rb_raise(rb_eTypeError, "can't make subclass of Class");
  return ask2(class_make, up, 0);
}
VALUE (rb_class_inherited)(VALUE up, VALUE k) { if (!up) up = rb_cObject; return bor_call(up, "inherited", 1, k); }
VALUE (rb_module_new)(void) { return ask2(class_make, 0, 1); }
static VALUE known(VALUE under, ID id) { return rb_const_defined_at(under, id) ? rb_const_get_at(under, id) : 0; }
static VALUE class_under(VALUE under, ID id, VALUE up, int top) {
  VALUE k = known(under, id);
  if (k) {
    if (!RB_TYPE_P(k, T_CLASS)) rb_raise(rb_eTypeError, "%" PRIsVALUE " is not a class (%" PRIsVALUE ")", top ? rb_id2str(id) : rb_sprintf("%" PRIsVALUE "::%" PRIsVALUE, rb_class_path(under), rb_id2str(id)), rb_obj_class(k));
    if (up && rb_class_real((VALUE)ask1(class_up, k)) != up) rb_raise(rb_eTypeError, "superclass mismatch for class %" PRIsVALUE, top ? rb_id2str(id) : rb_sprintf("%" PRIsVALUE "::%" PRIsVALUE, rb_class_path(under), rb_id2str(id)));
    rb_gc_register_mark_object(k);
    return k;
  }
  if (!up) rb_raise(rb_eArgError, "no super class for `%" PRIsVALUE "'", rb_id2str(id));
  k = rb_class_new(up);
  rb_const_set(under, id, k);
  rb_class_inherited(up, k);
  rb_gc_register_mark_object(k);
  return k;
}
VALUE (rb_define_class)(const char *name, VALUE up) { return class_under(rb_cObject, rb_intern(name), up, 1); }
VALUE (rb_define_class_id_under)(VALUE under, ID id, VALUE up) { return class_under(under, id, up, 0); }
VALUE (rb_define_class_under)(VALUE under, const char *name, VALUE up) { return class_under(under, rb_intern(name), up, 0); }
VALUE (rb_define_class_id)(ID id, VALUE up) { return rb_class_new(up ? up : rb_cObject); }
VALUE (rb_define_module_id_under)(VALUE under, ID id) {
  VALUE m = known(under, id);
  if (m) { if (!RB_TYPE_P(m, T_MODULE)) rb_raise(rb_eTypeError, "%" PRIsVALUE " is not a module (%" PRIsVALUE ")", under == rb_cObject ? rb_id2str(id) : rb_sprintf("%" PRIsVALUE "::%" PRIsVALUE, rb_class_path(under), rb_id2str(id)), rb_obj_class(m)); }
  else rb_const_set(under, id, m = rb_module_new());
  rb_gc_register_mark_object(m);
  return m;
}
VALUE (rb_define_module_under)(VALUE under, const char *name) { return rb_define_module_id_under(under, rb_intern(name)); }
VALUE (rb_define_module_id)(ID id) { return rb_module_new(); }
VALUE (rb_define_module)(const char *name) { return rb_define_module_id_under(rb_cObject, rb_intern(name)); }
void (rb_include_module)(VALUE k, VALUE m) { Check_Type(m, T_MODULE); bor_core(m, rb_cModule, "append_features", 1, k); }
void (rb_prepend_module)(VALUE k, VALUE m) { Check_Type(m, T_MODULE); bor_core(m, rb_cModule, "prepend_features", 1, k); }
VALUE (rb_mod_name)(VALUE m) { return bor_core(m, rb_cModule, "name", 0); }
VALUE (rb_class_path)(VALUE m) { VALUE s = rb_mod_name(m); return NIL_P(s) ? bor_core(m, rb_cModule, "to_s", 0) : s; }
VALUE (rb_class_path_cached)(VALUE m) { return rb_mod_name(m); }
void (rb_set_class_path)(VALUE k, VALUE under, const char *name) { rb_const_set(under, rb_intern(name), k); }
VALUE (rb_class_name)(VALUE k) { return rb_class_path(rb_class_real(k)); }
const char *(rb_class2name)(VALUE k) { return rb_id2name(rb_intern_str(rb_class_name(k))); }
VALUE (rb_mod_ancestors)(VALUE m) { return bor_core(m, rb_cModule, "ancestors", 0); }
VALUE (rb_mod_included_modules)(VALUE m) { return bor_core(m, rb_cModule, "included_modules", 0); }
VALUE (rb_mod_include_p)(VALUE m, VALUE o) { return bor_core(m, rb_cModule, "include?", 1, o); }
VALUE (rb_class_superclass)(VALUE k) { return bor_core(k, rb_cClass, "superclass", 0); }
VALUE (rb_class_get_superclass)(VALUE k) { return ask1(class_up, k); }
VALUE (rb_class_inherited_p)(VALUE k, VALUE o) { return bor_core(k, rb_cModule, "<=", 1, o); }
VALUE (rb_class_subclasses)(VALUE k) { return bor_core(k, rb_cClass, "subclasses", 0); }
VALUE (rb_class_attached_object)(VALUE k) { return bor_core(k, rb_cClass, "attached_object", 0); }
#define METHODS(fn, name) VALUE (fn)(int argc, const VALUE *argv, VALUE m) { return rb_funcallv(m, NAMED(name), argc, argv); }
METHODS(rb_class_instance_methods, "instance_methods") METHODS(rb_class_public_instance_methods, "public_instance_methods")
METHODS(rb_class_private_instance_methods, "private_instance_methods") METHODS(rb_class_protected_instance_methods, "protected_instance_methods")
void (rb_attr)(VALUE k, ID id, int read, int write, int ex) { if (read) bor_call(k, "attr_reader", 1, ID2SYM(id)); if (write) bor_call(k, "attr_writer", 1, ID2SYM(id)); }
void (rb_define_attr)(VALUE k, const char *name, int read, int write) { rb_attr(k, rb_intern(name), read, write, 0); }
VALUE (rb_mod_remove_const)(VALUE m, VALUE n) { return bor_core(m, rb_cModule, "remove_const", 1, n); }
void (rb_remove_method_id)(VALUE k, ID id) { bor_core(k, rb_cModule, "remove_method", 1, ID2SYM(id)); }
void (rb_remove_method)(VALUE k, const char *name) { rb_remove_method_id(k, rb_intern(name)); }
int (rb_method_basic_definition_p)(VALUE k, ID id) { return ask2(method_find, k, bor_id(id)) != 0 && RTEST(ask2(method_core, k, bor_id(id))); }

/* ---------- arguments ---------- */

void (rb_empty_keyword_given)(void) {}
/* `format` after rb_scan_args: required, optional, `*`, required after it, `:` keywords, `&` block. */
static int scan(int kw, int argc, const VALUE *argv, const char *fmt, va_list ap) {
  int lead = 0, opt = 0, trail = 0, rest = 0, hash = 0, blk = 0, n = argc, at = 0;
  const char *p = fmt;
  if (rb_isdigit(*p)) { lead = *p++ - '0'; if (rb_isdigit(*p)) opt = *p++ - '0'; }
  if (*p == '*') { rest = 1; p++; }
  if (rb_isdigit(*p)) trail = *p++ - '0';
  if (*p == ':') { hash = 1; p++; }
  if (*p == '&') { blk = 1; p++; }
  if (*p) rb_fatal("bad scan arg format: %s", fmt);
  VALUE keys = Qnil;
  if (kw && hash && argc > 0) { VALUE last = argv[argc - 1]; if (RB_TYPE_P(last, T_HASH)) { keys = rb_hash_dup(last); n--; } }
  if (n < lead + trail || (!rest && n > lead + opt + trail)) rb_error_arity(n, lead + trail, rest ? UNLIMITED_ARGUMENTS : lead + opt + trail);
#define NEXT(v) do { VALUE *to = va_arg(ap, VALUE *); if (to) *to = (v); } while (0)
  for (int i = 0; i < lead; i++) { NEXT(argv[at]); at++; }
  for (int i = 0; i < opt; i++) { if (at < n - trail) { NEXT(argv[at]); at++; } else NEXT(Qnil); }
  if (rest) { int more = n - at - trail; if (more > 0) { NEXT(rb_ary_new_from_values(more, argv + at)); at += more; } else NEXT(rb_ary_new()); }
  for (int i = 0; i < trail; i++) { NEXT(argv[at]); at++; }
  if (hash) NEXT(keys);
  if (blk) NEXT(rb_block_given_p() ? rb_block_proc() : Qnil);
#undef NEXT
  return n;
}
#undef rb_scan_args
#undef rb_scan_args_kw
int rb_scan_args(int argc, const VALUE *argv, const char *fmt, ...) { va_list ap; va_start(ap, fmt); int n = scan(rb_keyword_given_p(), argc, argv, fmt, ap); va_end(ap); return n; }
int rb_scan_args_kw(int flag, int argc, const VALUE *argv, const char *fmt, ...) {
  int kw = flag == RB_SCAN_ARGS_KEYWORDS || (flag == RB_SCAN_ARGS_PASS_CALLED_KEYWORDS && rb_keyword_given_p()) || (flag == RB_SCAN_ARGS_LAST_HASH_KEYWORDS && argc > 0 && RB_TYPE_P(argv[argc - 1], T_HASH));
  va_list ap;
  va_start(ap, fmt);
  int n = scan(kw, argc, argv, fmt, ap);
  va_end(ap);
  return n;
}
__attribute__((noreturn)) static void keywords_wrong(const char *how, VALUE keys) {
  VALUE text = bor_core(keys, rb_cArray, "inspect", 0);
  rb_raise(rb_eArgError, "%s keyword%s: %" PRIsVALUE, how, RARRAY_LEN(keys) > 1 ? "s" : "", rb_str_subseq(text, 1, RSTRING_LEN(text) - 2));
}
int (rb_get_kwargs)(VALUE h, const ID *table, int required, int optional, VALUE *values) {
  int rest = optional < 0, found = 0;
  VALUE missing = Qnil;
  if (rest) optional = -1 - optional;
  for (int i = 0; i < required + optional; i++) {
    VALUE key = ID2SYM(table[i]), v = NIL_P(h) ? Qundef : rb_hash_lookup2(h, key, Qundef);
    if (values) values[i] = v;
    if (v == Qundef) { if (i < required) { if (NIL_P(missing)) missing = rb_ary_new(); rb_ary_push(missing, key); } continue; }
    if (values) rb_hash_delete(h, key);
    found++;
  }
  if (!NIL_P(missing)) keywords_wrong("missing", missing);
  if (!rest && !NIL_P(h)) {
    long extra = (long)ask1(hash_size, h) - (values ? 0 : found);
    if (extra > 0) {
      VALUE keys = rb_ary_dup(rb_hash_keys(h));
      if (!values) for (int i = 0; i < required + optional; i++) rb_ary_delete(keys, ID2SYM(table[i]));
      keywords_wrong("unknown", keys);
    }
  }
  return found;
}
VALUE (rb_extract_keywords)(VALUE *h) {
  if (NIL_P(*h) || ask1(hash_size, *h) == 0) return 0;
  VALUE keys = rb_hash_new(), others = 0, k, v;
  for (uint64_t at = 0; (at = bor_next(*h, at, &k, &v));) { if (SYMBOL_P(k)) rb_hash_aset(keys, k, v); else rb_hash_aset(others ? others : (others = rb_hash_new()), k, v); }
  *h = others;
  return ask1(hash_size, keys) ? keys : 0;
}
