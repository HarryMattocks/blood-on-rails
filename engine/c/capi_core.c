/* The C API library: going into C and out of it, errors, names, methods, blocks and objects made in C. */
#include "capi.h"
#include <errno.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

BorHost bor_host;
void bor_globals(void);
void bor_at_end(void);
void bor_settle_flags(void);
void bor_thread_start(void);
int bor_away(void);
uint64_t bor_any_thread(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e);
extern uint64_t (*bor_direct)(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e);

#define C(var, path) VALUE var;
#define N(var) VALUE var;
#include "capi_names.h"
#undef C
#undef N

/* ---------- names ---------- */

static const char ops[] = "+-*/%<>!~^&|`";
static uint64_t op_ids[sizeof ops - 1], op_top;

uint64_t bor_id(ID id) {
  if (id >= 256) return id - 256;
  const char *at = id ? strchr(ops, (int)id) : 0;
  return at ? op_ids[at - ops] : UINT64_MAX;
}
ID bor_from_id(uint64_t n) {
  if (n <= op_top) for (size_t i = 0; i < sizeof ops - 1; i++) if (op_ids[i] == n) return (ID)ops[i];
  return n + 256;
}
ID (rb_intern3)(const char *s, long n, rb_encoding *enc) { return bor_from_id(ask3(intern, s, n, rb_enc_to_index(enc))); }
ID (rb_intern2)(const char *s, long n) { return bor_from_id(ask3(intern, s, n, rb_usascii_encindex())); }
ID (rb_intern)(const char *s) { return rb_intern2(s, (long)strlen(s)); }
ID (rb_intern_str)(VALUE s) { return bor_from_id(ask1(intern_str, s)); }
ID (rb_sym2id)(VALUE sym) { return bor_from_id(sym >> 8); }
VALUE (rb_id2sym)(ID id) { return bor_id(id) << 8 | 4; }
VALUE (rb_id2str)(ID id) { VALUE s = ask1(id_str, bor_id(id)); return NIL_P(s) ? 0 : s; }
VALUE (rb_sym2str)(VALUE sym) { return ask1(id_str, sym >> 8); }
VALUE (rb_str_intern)(VALUE s) { return rb_id2sym(rb_intern_str(s)); }
VALUE (rb_to_symbol)(VALUE v) { return SYMBOL_P(v) ? v : rb_id2sym(bor_from_id(ask1(want_id, v))); }
ID (rb_to_id)(VALUE v) { return bor_from_id(ask1(want_id, v)); }

/* C strings of names live for ever, as CRuby's do for names from C. */
static const char **texts;
static size_t texts_room;
const char *(rb_id2name)(ID id) {
  uint64_t n = bor_id(id);
  if (n < texts_room && texts[n]) return texts[n];
  VALUE s = rb_id2str(id);
  if (!s) return 0;
  if (n >= texts_room) {
    size_t want = texts_room ? texts_room : 1024;
    while (want <= n) want *= 2;
    texts = realloc(texts, want * sizeof *texts);
    if (!texts) abort();
    memset(texts + texts_room, 0, (want - texts_room) * sizeof *texts);
    texts_room = want;
  }
  long len = RSTRING_LEN(s);
  char *t = malloc((size_t)len + 1);
  if (!t) abort();
  memcpy(t, RSTRING_PTR(s), (size_t)len);
  t[len] = 0;
  return texts[n] = t;
}

/* ---------- errors ---------- */

void bor_escape(void) {
  if (bor_away()) { fputs("engine: C that let go of the lock raised an error, or called something that did\n", stderr); abort(); }
  if (!TOP) { fputs("engine: a C extension called Ruby outside of any call\n", stderr); abort(); }
  longjmp(TOP->jump, 1);
}
void bor_go_on(const Pending *why) { raw(go_on, why->w, 0, 0, 0, 0); bor_escape(); }

/* What rb_protect caught last, for rb_errinfo and rb_jump_tag. */
static Pending caught = {{0, Qnil, 0, 0}};

int bor_try(VALUE (*body)(VALUE), VALUE arg, VALUE *result, Pending *why) {
  BorFrame f = *TOP;
  f.prev = TOP;
  if (_setjmp(f.jump)) {
    TOP = f.prev;
    raw(pending, why->w, 0, 0, 0, 0);
    return 1;
  }
  TOP = &f;
  *result = body(arg);
  TOP = f.prev;
  return 0;
}

/* CRuby's tags, which some code compares with 0 only. */
static int tag_of(const Pending *p) {
  static const int tags[] = {6, 2, 3, 1, 4, 5, 7, 8, 8};
  return p->w[0] < 9 ? tags[p->w[0]] : 6;
}
VALUE (rb_protect)(VALUE (*body)(VALUE), VALUE arg, int *state) {
  VALUE r = Qnil;
  Pending why;
  if (bor_try(body, arg, &r, &why)) {
    caught = why;
    if (state) *state = tag_of(&why);
    return Qnil;
  }
  if (state) *state = 0;
  return r;
}
void (rb_jump_tag)(int state) {
  (void)state;
  Pending why = caught;
  caught = (Pending){{0, Qnil, 0, 0}};
  if (why.w[0] == 0 && NIL_P(why.w[1])) rb_raise(rb_eRuntimeError, "rb_jump_tag without an error");
  bor_go_on(&why);
}
VALUE (rb_errinfo)(void) { return caught.w[0] == 0 ? (VALUE)caught.w[1] : Qnil; }
void (rb_set_errinfo)(VALUE err) {
  if (!NIL_P(err) && !RTEST(rb_obj_is_kind_of(err, rb_eException))) rb_raise(rb_eTypeError, "assigning non-exception to $!");
  caught = (Pending){{0, err, 0, 0}};
}
/* Runs a function that deals with an error: until it is done, that is `$!` and rb_errinfo. */
typedef struct { VALUE (*f)(VALUE, VALUE, void *); VALUE arg, err; void *fn; } Handling;
static VALUE handling(VALUE p) { Handling *h = (Handling *)p; return h->f(h->arg, h->err, h->fn); }
static VALUE after_only(VALUE arg, VALUE err, void *fn) { return ((VALUE (*)(VALUE))fn)(arg); }
static VALUE save_with(VALUE arg, VALUE err, void *fn) { return ((VALUE (*)(VALUE, VALUE))fn)(arg, err); }
static VALUE handle(VALUE (*f)(VALUE, VALUE, void *), VALUE arg, const Pending *why, void *fn) {
  VALUE r = Qnil, err = why->w[0] == 0 ? (VALUE)why->w[1] : Qnil;
  Pending was = caught, next;
  Handling h = {f, arg, err, fn};
  caught = (Pending){{0, err, 0, 0}};
  VALUE before = ask1(handling, err);
  int failed = bor_try(handling, (VALUE)&h, &r, &next);
  raw(handling, before, 0, 0, 0, 0);
  caught = was;
  if (failed) bor_go_on(&next);
  return r;
}
VALUE (rb_ensure)(VALUE (*body)(VALUE), VALUE arg, VALUE (*after)(VALUE), VALUE arg2) {
  VALUE r = Qnil;
  Pending why;
  int failed = bor_try(body, arg, &r, &why);
  volatile VALUE keep = failed ? (VALUE)why.w[1] : r;
  if (failed) { handle(after_only, arg2, &why, (void *)after); bor_go_on(&why); }
  after(arg2);
  RB_GC_GUARD(keep);
  return r;
}
VALUE (rb_vrescue2)(VALUE (*body)(VALUE), VALUE arg, VALUE (*save)(VALUE, VALUE), VALUE arg2, va_list classes) {
  VALUE r = Qnil;
  Pending why;
  if (!bor_try(body, arg, &r, &why)) return r;
  int mine = 0;
  if (why.w[0] == 0) for (VALUE c; (c = va_arg(classes, VALUE)) != 0;) if (RTEST(rb_obj_is_kind_of(why.w[1], c))) { mine = 1; break; }
  if (!mine) bor_go_on(&why);
  if (!save) return Qnil;
  return handle(save_with, arg2, &why, (void *)save);
}
VALUE (rb_rescue2)(VALUE (*body)(VALUE), VALUE arg, VALUE (*save)(VALUE, VALUE), VALUE arg2, ...) {
  va_list ap;
  va_start(ap, arg2);
  VALUE r = rb_vrescue2(body, arg, save, arg2, ap);
  va_end(ap);
  return r;
}
VALUE (rb_rescue)(VALUE (*body)(VALUE), VALUE arg, VALUE (*save)(VALUE, VALUE), VALUE arg2) {
  return (rb_rescue2)(body, arg, save, arg2, rb_eStandardError, (VALUE)0);
}

void (rb_exc_raise)(VALUE e) { raw(raise, e, 0, 0, 0, 0); bor_escape(); }
VALUE (rb_exc_new_str)(VALUE klass, VALUE text) { StringValue(text); return rb_class_new_instance(1, &text, klass); }
VALUE (rb_exc_new)(VALUE klass, const char *p, long n) { return rb_exc_new_str(klass, rb_str_new(p, n)); }
VALUE (rb_exc_new_cstr)(VALUE klass, const char *p) { return rb_exc_new(klass, p, (long)strlen(p)); }
void (rb_raise)(VALUE klass, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  VALUE text = bor_vformat(rb_utf8_encoding(), fmt, ap);
  va_end(ap);
  rb_exc_raise(rb_exc_new_str(klass, text));
}
void (rb_enc_raise)(rb_encoding *enc, VALUE klass, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  VALUE text = bor_vformat(enc, fmt, ap);
  va_end(ap);
  rb_exc_raise(rb_exc_new_str(klass, text));
}
void (rb_bug)(const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  fputs("[BUG] ", stderr);
  vfprintf(stderr, fmt, ap);
  fputc('\n', stderr);
  va_end(ap);
  abort();
}
void (rb_error_arity)(int argc, int min, int max) {
  if (min == max) rb_raise(rb_eArgError, "wrong number of arguments (given %d, expected %d)", argc, min);
  if (max == UNLIMITED_ARGUMENTS) rb_raise(rb_eArgError, "wrong number of arguments (given %d, expected %d+)", argc, min);
  rb_raise(rb_eArgError, "wrong number of arguments (given %d, expected %d..%d)", argc, min, max);
}
void (rb_error_frozen_object)(VALUE v) { ask1(frozen_error, v); bor_escape(); }
#undef rb_check_frozen
void rb_check_frozen(VALUE v) { ask1(check_frozen, v); }
void (rb_notimplement)(void) { rb_raise(rb_eNotImpError, "%" PRIsVALUE "() function is unimplemented on this machine", rb_id2str(rb_frame_this_func())); }
VALUE (rb_syserr_new_str)(int n, VALUE text) { return bor_call(rb_eSystemCallError, "new", 2, text, INT2FIX(n)); }
VALUE (rb_syserr_new)(int n, const char *text) { return rb_syserr_new_str(n, text ? rb_str_new_cstr(text) : Qnil); }
void (rb_syserr_fail_str)(int n, VALUE text) { rb_exc_raise(rb_syserr_new_str(n, text)); }
void (rb_syserr_fail)(int n, const char *text) { rb_exc_raise(rb_syserr_new(n, text)); }
void (rb_sys_fail_str)(VALUE text) { int n = errno; if (!n) rb_bug("rb_sys_fail_str() - errno == 0"); rb_syserr_fail_str(n, text); }
void (rb_sys_fail)(const char *text) { int n = errno; if (!n) rb_bug("rb_sys_fail(%s) - errno == 0", text ? text : ""); rb_syserr_fail(n, text); }

/* ---------- text with values in it ---------- */

VALUE bor_vformat(rb_encoding *enc, const char *fmt, va_list from) {
  va_list ap;
  va_copy(ap, from);
  VALUE out = rb_str_buf_new((long)strlen(fmt) + 32);
  if (enc) rb_enc_associate(out, enc);
  for (const char *p = fmt; *p;) {
    const char *q = strchr(p, '%');
    if (!q) { rb_str_cat(out, p, (long)strlen(p)); break; }
    if (q > p) rb_str_cat(out, p, q - p);
    char spec[64];
    size_t n = 0;
    int plus = 0, stars[2], star = 0, longs = 0, size = 0;
    spec[n++] = '%';
    for (p = q + 1; *p && strchr("-+ #0123456789.*'hlLqjzt", *p) && n < sizeof spec - 2; p++) {
      if (*p == '+') plus = 1;
      if (*p == '*' && star < 2) stars[star++] = va_arg(ap, int);
      if (*p == 'l' || *p == 'q') longs++;
      if (*p == 'z' || *p == 't' || *p == 'j') longs = 1;
      if (*p == 'L') size = 1;
      spec[n++] = *p;
    }
    char conv = *p ? *p++ : 0;
    spec[n++] = conv;
    spec[n] = 0;
    if (conv == '%') { rb_str_cat(out, "%", 1); continue; }
    if (conv == 'i' && *p == '\v') {
      p++;
      VALUE v = va_arg(ap, VALUE), s = plus ? rb_inspect(v) : rb_obj_as_string(v);
      long len = RSTRING_LEN(s), width = 0;
      const char *dot = strchr(spec, '.'), *d = spec + 1 + strspn(spec + 1, "-+ #0");
      if (*d == '*') width = stars[0]; else width = strtol(d, 0, 10);
      if (dot) { long most = dot[1] == '*' ? stars[star - 1] : strtol(dot + 1, 0, 10); if (most >= 0 && most < rb_str_strlen(s)) { s = rb_str_substr(s, 0, most); len = RSTRING_LEN(s); } }
      long wide = rb_str_strlen(s), left = strchr(spec, '-') != 0 || width < 0;
      if (width < 0) width = -width;
      if (!left) for (long i = wide; i < width; i++) rb_str_cat(out, " ", 1);
      rb_encoding *both = rb_enc_compatible(out, s);
      rb_str_cat(out, RSTRING_PTR(s), len);
      if (both) rb_enc_associate(out, both);
      if (left) for (long i = wide; i < width; i++) rb_str_cat(out, " ", 1);
      RB_GC_GUARD(s);
      continue;
    }
    char small[256], *text = small;
    int len = 0;
    for (int turn = 0; turn < 2; turn++) {
      size_t room = turn ? (size_t)len + 1 : sizeof small;
      va_list one;
      va_copy(one, ap);
#define PUT(type) do { type x = va_arg(one, type); \
  len = star == 0 ? snprintf(text, room, spec, x) : star == 1 ? snprintf(text, room, spec, stars[0], x) : snprintf(text, room, spec, stars[0], stars[1], x); } while (0)
      if (strchr("diouxXc", conv) && conv) { if (longs > 1) PUT(long long); else if (longs) PUT(long); else PUT(int); }
      else if (strchr("aAeEfFgG", conv) && conv) {
        /* CRuby writes Inf and NaN. */
        va_list look;
        va_copy(look, one);
        double x = size ? (double)va_arg(look, long double) : va_arg(look, double);
        va_end(look);
        if (isfinite(x)) { if (size) PUT(long double); else PUT(double); }
        else {
          const char *flags = spec + 1, *sign = x < 0 ? "-" : plus ? "+" : memchr(flags, ' ', strspn(flags, "-+ #0")) ? " " : "", *word = isnan(x) ? "NaN" : "Inf";
          size_t some = strspn(flags, "-+ #0");
          int width = star ? stars[0] : (int)strtol(flags + some, 0, 10), left = memchr(flags, '-', some) != 0 || width < 0, all = (int)strlen(sign) + 3;
          if (width < 0) width = -width;
          int fill = width > all ? width - all : 0, zeros = !left && memchr(flags, '0', some);
          if (size) (void)va_arg(one, long double); else (void)va_arg(one, double);
          len = snprintf(text, room, "%*s%s%.*s%s%*s", left || zeros ? 0 : fill, "", sign, zeros ? (fill < 64 ? fill : 64) : 0, "0000000000000000000000000000000000000000000000000000000000000000", word, left ? fill : 0, "");
        }
      }
      else if (conv == 's') { const char *x = va_arg(one, const char *); if (!x) x = "(null)";
        len = star == 0 ? snprintf(text, room, spec, x) : star == 1 ? snprintf(text, room, spec, stars[0], x) : snprintf(text, room, spec, stars[0], stars[1], x); }
      else if (conv == 'p') PUT(void *);
      else { va_end(one); va_end(ap); rb_raise(rb_eArgError, "malformed format string - %%%c", conv); }
#undef PUT
      if (turn || (size_t)len < room) { va_end(ap); va_copy(ap, one); va_end(one); break; }
      va_end(one);
      text = malloc((size_t)len + 1);
      if (!text) abort();
    }
    rb_str_cat(out, text, len);
    if (text != small) free(text);
  }
  va_end(ap);
  return out;
}
VALUE (rb_vsprintf)(const char *fmt, va_list ap) { return bor_vformat(0, fmt, ap); }
VALUE (rb_sprintf)(const char *fmt, ...) { va_list ap; va_start(ap, fmt); VALUE s = bor_vformat(0, fmt, ap); va_end(ap); return s; }
VALUE (rb_enc_vsprintf)(rb_encoding *enc, const char *fmt, va_list ap) { return bor_vformat(enc, fmt, ap); }
VALUE (rb_enc_sprintf)(rb_encoding *enc, const char *fmt, ...) { va_list ap; va_start(ap, fmt); VALUE s = bor_vformat(enc, fmt, ap); va_end(ap); return s; }
VALUE (rb_str_vcatf)(VALUE to, const char *fmt, va_list ap) { StringValue(to); return rb_str_append(to, bor_vformat(rb_enc_get(to), fmt, ap)); }
VALUE (rb_str_catf)(VALUE to, const char *fmt, ...) { va_list ap; va_start(ap, fmt); rb_str_vcatf(to, fmt, ap); va_end(ap); return to; }

/* ---------- methods ---------- */

typedef VALUE (*Func)(ANYARGS);
static struct { Func f; int arity; } *fns;
static size_t fns_count, fns_room;

static uint64_t fn_new(Func f, int arity) {
  if (arity < -2 || arity > 15) rb_raise(rb_eArgError, "arity out of range: %d for -2..15", arity);
  /* One function under two names is one method, as Date#ctime and #asctime are. They are defined close together. */
  for (size_t i = fns_count; i > 0 && i + 1024 > fns_count; i--) if (fns[i - 1].f == f && fns[i - 1].arity == arity) return i - 1;
  if (fns_count == fns_room) {
    fns_room = fns_room ? fns_room * 2 : 256;
    fns = realloc(fns, fns_room * sizeof *fns);
    if (!fns) abort();
  }
  fns[fns_count].f = f;
  fns[fns_count].arity = arity;
  return fns_count++;
}
static void add_method(VALUE klass, ID id, Func f, int arity, int vis) {
  if (!f) { ask2(method_undef, klass, bor_id(id)); return; }
  ask(method_add, klass, bor_id(id), fn_new(f, arity), vis, arity);
}
static const VALUE *no_args = (const VALUE[]){0};

#define V VALUE
static VALUE run(Func g, int arity, VALUE me, int n, const VALUE *a) {
  if (arity == -1) return ((V(*)(int, const V *, V))g)(n, n ? a : no_args, me);
  if (arity == -2) return ((V(*)(V, V))g)(me, rb_ary_new_from_values(n, a));
  if (n != arity) rb_error_arity(n, arity, arity);
  switch (arity) {
    case 0: return ((V(*)(V))g)(me);
    case 1: return ((V(*)(V, V))g)(me, a[0]);
    case 2: return ((V(*)(V, V, V))g)(me, a[0], a[1]);
    case 3: return ((V(*)(V, V, V, V))g)(me, a[0], a[1], a[2]);
    case 4: return ((V(*)(V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3]);
    case 5: return ((V(*)(V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4]);
    case 6: return ((V(*)(V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5]);
    case 7: return ((V(*)(V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
    case 8: return ((V(*)(V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
    case 9: return ((V(*)(V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8]);
    case 10: return ((V(*)(V, V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9]);
    case 11: return ((V(*)(V, V, V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]);
    case 12: return ((V(*)(V, V, V, V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11]);
    case 13: return ((V(*)(V, V, V, V, V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12]);
    case 14: return ((V(*)(V, V, V, V, V, V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13]);
    default: return ((V(*)(V, V, V, V, V, V, V, V, V, V, V, V, V, V, V, V))g)(me, a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], a[13], a[14]);
  }
}
#undef V

#undef rb_define_method
#undef rb_define_method_id
#undef rb_define_private_method
#undef rb_define_protected_method
#undef rb_define_singleton_method
#undef rb_define_module_function
#undef rb_define_global_function
/* A name's visibility as `def` gives it: `initialize` and its like are private. */
static int own_vis(ID id) {
  const char *s = rb_id2name(id);
  return s && (!strcmp(s, "initialize") || !strcmp(s, "initialize_copy") || !strcmp(s, "initialize_clone") || !strcmp(s, "initialize_dup") || !strcmp(s, "respond_to_missing?"));
}
void rb_define_method_id(VALUE k, ID id, Func f, int arity) { add_method(k, id, f, arity, own_vis(id)); }
void rb_define_method(VALUE k, const char *name, Func f, int arity) { rb_define_method_id(k, rb_intern(name), f, arity); }
void rb_define_private_method(VALUE k, const char *name, Func f, int arity) { add_method(k, rb_intern(name), f, arity, 1); }
void rb_define_protected_method(VALUE k, const char *name, Func f, int arity) { add_method(k, rb_intern(name), f, arity, 2); }
void rb_define_singleton_method(VALUE v, const char *name, Func f, int arity) { add_method(rb_singleton_class(v), rb_intern(name), f, arity, 0); }
void rb_define_module_function(VALUE m, const char *name, Func f, int arity) { rb_define_private_method(m, name, f, arity); rb_define_singleton_method(m, name, f, arity); }
void rb_define_global_function(const char *name, Func f, int arity) { rb_define_module_function(rb_mKernel, name, f, arity); }
void (rb_undef)(VALUE k, ID id) { ask2(method_undef, k, bor_id(id)); }
void (rb_undef_method)(VALUE k, const char *name) { rb_undef(k, rb_intern(name)); }
void (rb_alias)(VALUE k, ID to, ID from) { ask3(method_alias, k, bor_id(to), bor_id(from)); }
void (rb_define_alias)(VALUE k, const char *to, const char *from) { rb_alias(k, rb_intern(to), rb_intern(from)); }
void (rb_define_alloc_func)(VALUE k, rb_alloc_func_t f) { ask3(allocator, k, 1, f); }
void (rb_undef_alloc_func)(VALUE k) { ask3(allocator, k, 1, 0); }
static VALUE plain(VALUE k) { return ask1(allocate_plain, k); }
rb_alloc_func_t (rb_get_alloc_func)(VALUE k) { uint64_t f = ask1(allocator, k); return f == UINT64_MAX ? plain : (rb_alloc_func_t)f; }
ID (rb_frame_this_func)(void) { uint64_t n = ask2(method_now, TOP->method, 0); return n == UINT64_MAX ? 0 : bor_from_id(n); }
ID (rb_frame_callee)(void) { return rb_frame_this_func(); }

/* ---------- calls ---------- */

/* Keywords must be a hash. */
static uint64_t kw_how(int splat, int argc, const VALUE *argv) {
  if (splat != RB_PASS_KEYWORDS && !(splat == RB_PASS_CALLED_KEYWORDS && rb_keyword_given_p())) return 0;
  return HOW_KW;
}
/* The arguments, with the last one made a hash if it stands for keywords and is not one. */
#define KEYWORDS(how) VALUE fixed[argc + 1]; if (((how) & HOW_KW) && argc > 0 && !RB_TYPE_P(argv[argc - 1], T_HASH)) { \
  memcpy(fixed, argv, (size_t)argc * sizeof *argv); fixed[argc - 1] = rb_convert_type_with_id(argv[argc - 1], T_HASH, "Hash", rb_intern("to_hash")); argv = fixed; }
/* The block of the running rb_iterate, for the first call in it. */
static VALUE passing;
VALUE bor_call_how(VALUE me, ID id, uint64_t how, int argc, const VALUE *argv, VALUE blk) {
  static ID binding;
  KEYWORDS(how)
  if (!binding) binding = rb_intern("binding");
  if (id == binding && RTEST(ask2(method_core, bor_class_of(me), bor_id(id)))) rb_raise(rb_eRuntimeError, "Cannot create Binding object for non-Ruby caller");
  if (passing && NIL_P(blk)) { blk = passing; passing = 0; }
  return ask(call, me, bor_id(id), how | (uint32_t)argc, argv, blk);
}
static VALUE call(VALUE me, ID id, uint64_t how, int argc, const VALUE *argv, VALUE blk) { return bor_call_how(me, id, how, argc, argv, blk); }
int (rb_keyword_given_p)(void) { return TOP->kw; }
VALUE (rb_funcallv)(VALUE me, ID id, int argc, const VALUE *argv) { return call(me, id, 0, argc, argv, Qnil); }
VALUE (rb_funcallv_kw)(VALUE me, ID id, int argc, const VALUE *argv, int kw) { return call(me, id, kw_how(kw, argc, argv), argc, argv, Qnil); }
VALUE (rb_funcallv_public)(VALUE me, ID id, int argc, const VALUE *argv) { return call(me, id, HOW_PUBLIC, argc, argv, Qnil); }
VALUE (rb_funcallv_public_kw)(VALUE me, ID id, int argc, const VALUE *argv, int kw) { return call(me, id, HOW_PUBLIC | kw_how(kw, argc, argv), argc, argv, Qnil); }
VALUE (rb_funcall_with_block)(VALUE me, ID id, int argc, const VALUE *argv, VALUE blk) { return call(me, id, HOW_PUBLIC, argc, argv, blk); }
VALUE (rb_funcall_with_block_kw)(VALUE me, ID id, int argc, const VALUE *argv, VALUE blk, int kw) { return call(me, id, HOW_PUBLIC | kw_how(kw, argc, argv), argc, argv, blk); }
VALUE (rb_funcall_passing_block)(VALUE me, ID id, int argc, const VALUE *argv) { return call(me, id, HOW_PUBLIC, argc, argv, TOP->blk); }
VALUE (rb_call_super_kw)(int argc, const VALUE *argv, int kw) { uint64_t how = kw_how(kw, argc, argv); KEYWORDS(how) return ask(call_super, TOP->self, TOP->method, how | (uint32_t)argc, argv, TOP->blk); }
VALUE (rb_call_super)(int argc, const VALUE *argv) { return rb_call_super_kw(argc, argv, RB_NO_KEYWORDS); }
VALUE (rb_apply)(VALUE me, ID id, VALUE args) { VALUE r = call(me, id, 0, (int)RARRAY_LEN(args), RARRAY_CONST_PTR(args), Qnil); RB_GC_GUARD(args); return r; }
VALUE (rb_current_receiver)(void) { return TOP->self; }
#undef rb_funcall
VALUE rb_funcall(VALUE me, ID id, int n, ...) {
  VALUE a[n > 0 ? n : 1];
  va_list ap;
  va_start(ap, n);
  for (int i = 0; i < n; i++) a[i] = va_arg(ap, VALUE);
  va_end(ap);
  return call(me, id, 0, n, a, Qnil);
}
VALUE bor_call_id(VALUE me, ID id, int n, ...) {
  VALUE a[n > 0 ? n : 1];
  va_list ap;
  va_start(ap, n);
  for (int i = 0; i < n; i++) a[i] = va_arg(ap, VALUE);
  va_end(ap);
  return call(me, id, 0, n, a, Qnil);
}
VALUE bor_core_id(VALUE me, VALUE klass, ID id, int n, ...) {
  VALUE a[n > 0 ? n : 1];
  va_list ap;
  va_start(ap, n);
  for (int i = 0; i < n; i++) a[i] = va_arg(ap, VALUE);
  va_end(ap);
  return ask(call_core, me, (klass >> 8) << 32 | bor_id(id), (uint32_t)n, a, Qnil);
}
VALUE (rb_check_funcall)(VALUE me, ID id, int argc, const VALUE *argv) {
  if (!RTEST(ask3(responds, me, bor_id(id), 1))) return Qundef;
  return rb_funcallv(me, id, argc, argv);
}
int (rb_respond_to)(VALUE v, ID id) { return RTEST(ask3(responds, v, bor_id(id), 0)); }
int (rb_obj_respond_to)(VALUE v, ID id, int private) { return RTEST(ask3(responds, v, bor_id(id), private)); }
int (rb_method_boundp)(VALUE k, ID id, int ex) {
  uint64_t m = ask2(method_find, k, bor_id(id));
  if (!m) return 0;
  /* 1 leaves private ones out, 2 protected ones as well: vm_method.c's BOUND_ flags. */
  return (ex & ~2) && (m == 2 || ((ex & 2) && m == 3)) ? 0 : 1;
}

/* ---------- blocks ---------- */

int (rb_block_given_p)(void) { return RTEST(TOP->blk); }
void (rb_need_block)(void) { if (!rb_block_given_p()) rb_raise(rb_eLocalJumpError, "no block given"); }
static VALUE yield(VALUE blk, uint64_t how, int argc, const VALUE *argv, VALUE pass) { KEYWORDS(how) return ask4(yield, blk, how | (uint32_t)argc, argv, pass); }
VALUE (rb_yield_values2)(int argc, const VALUE *argv) { return yield(TOP->blk, 0, argc, argv, Qnil); }
VALUE (rb_yield_values_kw)(int argc, const VALUE *argv, int kw) { return yield(TOP->blk, kw_how(kw, argc, argv), argc, argv, Qnil); }
VALUE (rb_yield)(VALUE v) { return v == Qundef ? rb_yield_values2(0, 0) : rb_yield_values2(1, &v); }
VALUE (rb_yield_splat)(VALUE list) {
  VALUE a = rb_check_array_type(list);
  if (NIL_P(a)) rb_raise(rb_eArgError, "not an array");
  VALUE r = rb_yield_values2((int)RARRAY_LEN(a), RARRAY_CONST_PTR(a));
  RB_GC_GUARD(a);
  return r;
}
VALUE (rb_yield_block)(RB_BLOCK_CALL_FUNC_ARGLIST(y, data)) { (void)y; (void)data; return yield(TOP->blk, kw_how(RB_PASS_CALLED_KEYWORDS, argc, argv), argc, argv, blockarg); }
#undef rb_yield_values
VALUE rb_yield_values(int n, ...) {
  VALUE a[n > 0 ? n : 1];
  va_list ap;
  va_start(ap, n);
  for (int i = 0; i < n; i++) a[i] = va_arg(ap, VALUE);
  va_end(ap);
  return rb_yield_values2(n, a);
}
VALUE (rb_block_proc)(void) {
  if (!rb_block_given_p()) rb_raise(rb_eArgError, "tried to create Proc object without a block");
  return TOP->blk;
}
VALUE (rb_block_lambda)(void) { return ask1(block_lambda, rb_block_proc()); }
#undef rb_iterate
VALUE rb_iterate(VALUE (*f)(VALUE), VALUE arg, rb_block_call_func_t blk, VALUE data) {
  passing = blk ? rb_proc_new(blk, data) : TOP->blk;
  VALUE r = f(arg);
  passing = 0;
  return r;
}
VALUE (rb_obj_is_proc)(VALUE v) { return RTEST(rb_obj_is_kind_of(v, rb_cProc)) ? Qtrue : Qfalse; }
VALUE (rb_proc_call)(VALUE p, VALUE args) { VALUE r = yield(p, 0, (int)RARRAY_LEN(args), RARRAY_CONST_PTR(args), Qnil); RB_GC_GUARD(args); return r; }
VALUE (rb_proc_call_kw)(VALUE p, VALUE args, int kw) { VALUE r = yield(p, kw_how(kw, (int)RARRAY_LEN(args), RARRAY_CONST_PTR(args)), (int)RARRAY_LEN(args), RARRAY_CONST_PTR(args), Qnil); RB_GC_GUARD(args); return r; }
VALUE (rb_proc_call_with_block)(VALUE p, int argc, const VALUE *argv, VALUE blk) { return yield(p, 0, argc, argv, blk); }
VALUE (rb_proc_call_with_block_kw)(VALUE p, int argc, const VALUE *argv, VALUE blk, int kw) { return yield(p, kw_how(kw, argc, argv), argc, argv, blk); }
int (rb_proc_arity)(VALUE p) { return NUM2INT(bor_core(p, rb_cProc, "arity", 0)); }

/* Each rb_block_call has a number, which rb_iter_break in its block throws to. */
static uint64_t calls;
#define THROW 6
#undef rb_proc_new
VALUE rb_proc_new(rb_block_call_func_t f, VALUE data) { return ask(block_new, f, data, 0, 0, TOP->blk); }
typedef struct { VALUE me; ID id; int argc; const VALUE *argv; VALUE blk; uint64_t how; } Call;
static VALUE block_body(VALUE p) { Call *c = (Call *)p; return call(c->me, c->id, c->how, c->argc, c->argv, c->blk); }
#undef rb_block_call
#undef rb_block_call_kw
VALUE rb_block_call_kw(VALUE me, ID id, int argc, const VALUE *argv, rb_block_call_func_t f, VALUE data, int kw) {
  uint64_t tag = ++calls;
  Call c = {me, id, argc, argv, f ? (VALUE)ask(block_new, f, data, 0, tag, TOP->blk) : TOP->blk, kw_how(kw, argc, argv)};
  VALUE r = Qnil;
  Pending why;
  if (!bor_try(block_body, (VALUE)&c, &r, &why)) return r;
  if (why.w[0] == THROW && why.w[2] == (1ull << 62 | tag)) return why.w[1];
  bor_go_on(&why);
}
VALUE rb_block_call(VALUE me, ID id, int argc, const VALUE *argv, rb_block_call_func_t f, VALUE data) { return rb_block_call_kw(me, id, argc, argv, f, data, RB_NO_KEYWORDS); }
void (rb_iter_break_value)(VALUE v) {
  /* From a method: out of the Ruby block that called it. */
  if (!(TOP->method >> 63)) { ask1(break, v); bor_escape(); }
  uint64_t tag = TOP->method & ~(1ull << 63);
  Pending why = {{THROW, v, 1ull << 62 | tag, 0}};
  bor_go_on(&why);
}
void (rb_iter_break)(void) { rb_iter_break_value(Qnil); }

/* ---------- objects made in C ---------- */

struct RData **bor_datas;
size_t bor_datas_room;
/* Records whose objects are gone, waiting for their free functions. */
static struct RData **gone;
static size_t gone_count, gone_room;

struct RData *bor_no_data(VALUE v) {
  rb_raise(rb_eTypeError, "wrong argument type %" PRIsVALUE " (expected Data)", rb_obj_class(v));
}
static VALUE data_new(VALUE klass, struct RData *d) {
  if (klass) Check_Type(klass, T_CLASS);
  VALUE v = ask1(object, klass ? klass : rb_cObject);
  size_t i = v >> 8;
  if (i >= bor_datas_room) {
    size_t want = bor_datas_room ? bor_datas_room : 1024;
    while (want <= i) want *= 2;
    struct RData **more = realloc(bor_datas, want * sizeof *more);
    if (!more) abort();
    memset(more + bor_datas_room, 0, (want - bor_datas_room) * sizeof *more);
    bor_datas = more;
    bor_datas_room = want;
  }
  d->basic.flags = T_DATA;
  *(VALUE *)&d->basic.klass = klass;
  bor_datas[i] = d;
  return v;
}
static void *zeroed(size_t n) { void *p = calloc(1, n ? n : 1); if (!p) rb_memerror(); return p; }
#undef rb_data_object_wrap
VALUE rb_data_object_wrap(VALUE klass, void *p, RUBY_DATA_FUNC mark, RUBY_DATA_FUNC free) {
  struct RData *d = zeroed(sizeof *d);
  d->dmark = mark;
  d->dfree = free;
  d->data = p;
  return data_new(klass, d);
}
VALUE (rb_data_object_zalloc)(VALUE klass, size_t size, RUBY_DATA_FUNC mark, RUBY_DATA_FUNC free) {
  VALUE v = rb_data_object_wrap(klass, 0, mark, free);
  bor_datas[v >> 8]->data = ruby_xcalloc(1, size);
  return v;
}
#define HEAD (sizeof(struct RTypedData) - sizeof(void *))
VALUE (rb_data_typed_object_wrap)(VALUE klass, void *p, const rb_data_type_t *type) {
  struct RTypedData *d = zeroed(sizeof *d);
  *(const rb_data_type_t **)&d->type = type;
  *(VALUE *)&d->typed_flag = 1;
  d->data = p;
  return data_new(klass, (struct RData *)d);
}
VALUE (rb_data_typed_object_zalloc)(VALUE klass, size_t size, const rb_data_type_t *type) {
  if (type->flags & RUBY_TYPED_EMBEDDABLE) {
    struct RTypedData *d = zeroed(HEAD + size > sizeof *d ? HEAD + size : sizeof *d);
    *(const rb_data_type_t **)&d->type = type;
    *(VALUE *)&d->typed_flag = 1 | TYPED_DATA_EMBEDDED;
    return data_new(klass, (struct RData *)d);
  }
  VALUE v = rb_data_typed_object_wrap(klass, 0, type);
  bor_datas[v >> 8]->data = ruby_xcalloc(1, size);
  return v;
}
int (rb_typeddata_inherited_p)(const rb_data_type_t *t, const rb_data_type_t *from) {
  for (; t; t = t->parent) if (t == from) return 1;
  return 0;
}
static struct RTypedData *typed(VALUE v) {
  if ((v & 0xff) != 0x14 || v >> 8 >= bor_datas_room || !bor_datas[v >> 8] || !RTYPEDDATA_P(v)) return 0;
  return (struct RTypedData *)bor_datas[v >> 8];
}
int (rb_typeddata_is_kind_of)(VALUE v, const rb_data_type_t *t) { struct RTypedData *d = typed(v); return d && rb_typeddata_inherited_p(d->type, t); }
int (rb_typeddata_is_instance_of)(VALUE v, const rb_data_type_t *t) { struct RTypedData *d = typed(v); return d && d->type == t; }
void *(rb_check_typeddata)(VALUE v, const rb_data_type_t *t) {
  struct RTypedData *d = typed(v);
  if (!d) rb_raise(rb_eTypeError, "wrong argument type %s (expected %s)", NIL_P(v) ? "nil" : v == Qtrue ? "true" : v == Qfalse ? "false" : rb_obj_classname(v), t->wrap_struct_name);
  if (!rb_typeddata_inherited_p(d->type, t)) rb_raise(rb_eTypeError, "wrong argument type %s (expected %s)", d->type->wrap_struct_name, t->wrap_struct_name);
  return RTYPEDDATA_GET_DATA(v);
}

/* ---------- collecting ---------- */

static void (*marking)(const uint64_t *from, uint64_t n);
int (rb_during_gc)(void) { return marking != 0; }
void (rb_gc_mark)(VALUE v) { if (marking) marking(&v, 1); }
void (rb_gc_mark_movable)(VALUE v) { rb_gc_mark(v); }
void (rb_gc_mark_maybe)(VALUE v) { rb_gc_mark(v); }
void (rb_gc_mark_locations)(const VALUE *from, const VALUE *to) { if (marking && to > from) marking(from, (uint64_t)(to - from)); }
VALUE (rb_gc_location)(VALUE v) { return v; }
#undef rb_gc_writebarrier
void rb_gc_writebarrier(VALUE a, VALUE b) { (void)a; (void)b; }
void (rb_gc_writebarrier_unprotect)(VALUE a) { (void)a; }

static VALUE **addresses;
static size_t addresses_count, addresses_room;
void (rb_gc_register_address)(VALUE *at) {
  if (addresses_count == addresses_room) {
    addresses_room = addresses_room ? addresses_room * 2 : 64;
    addresses = realloc(addresses, addresses_room * sizeof *addresses);
    if (!addresses) abort();
  }
  addresses[addresses_count++] = at;
}
void (rb_gc_unregister_address)(VALUE *at) {
  for (size_t i = 0; i < addresses_count; i++) if (addresses[i] == at) { addresses[i] = addresses[--addresses_count]; return; }
}
void (rb_global_variable)(VALUE *at) { rb_gc_register_address(at); }
static VALUE *kept;
static size_t kept_count, kept_room;
void (rb_gc_register_mark_object)(VALUE v) {
  if (kept_count == kept_room) {
    kept_room = kept_room ? kept_room * 2 : 256;
    kept = realloc(kept, kept_room * sizeof *kept);
    if (!kept) abort();
  }
  kept[kept_count++] = v;
}
static void roots(void (*add)(const uint64_t *, uint64_t)) {
  for (size_t i = 0; i < addresses_count; i++) add(addresses[i], 1);
  add(kept, kept_count);
  add(caught.w + 1, 1);
  if (passing) add(&passing, 1);
}
static int has(uint64_t i) { return i < bor_datas_room && bor_datas[i] != 0; }
static void mark(uint64_t i, void (*add)(const uint64_t *, uint64_t)) {
  if (!has(i)) return;
  struct RData *d = bor_datas[i];
  marking = add;
  if (d->basic.flags && ((struct RTypedData *)d)->typed_flag - 1 < 3) {
    struct RTypedData *t = (struct RTypedData *)d;
    void *p = t->typed_flag & TYPED_DATA_EMBEDDED ? (char *)t + HEAD : t->data;
    if (p && t->type->function.dmark) {
      if (t->type->flags & RUBY_TYPED_DECL_MARKING) for (const size_t *at = (const size_t *)t->type->function.dmark; *at != RUBY_REF_END; at++) add((uint64_t *)((char *)p + *at), 1);
      else t->type->function.dmark(p);
    }
  } else if (d->data && d->dmark) d->dmark(d->data);
  marking = 0;
}
static void doom(uint64_t i) {
  if (!has(i)) return;
  if (gone_count == gone_room) {
    gone_room = gone_room ? gone_room * 2 : 256;
    gone = realloc(gone, gone_room * sizeof *gone);
    if (!gone) abort();
  }
  gone[gone_count++] = bor_datas[i];
  bor_datas[i] = 0;
}
static void let_go(struct RData *d) {
  if (((struct RTypedData *)d)->typed_flag - 1 < 3) {
    struct RTypedData *t = (struct RTypedData *)d;
    int in = (t->typed_flag & TYPED_DATA_EMBEDDED) != 0;
    void *p = in ? (char *)t + HEAD : t->data;
    if (p && t->type->function.dfree == RUBY_DEFAULT_FREE) { if (!in) ruby_xfree(p); }
    else if (p && t->type->function.dfree) t->type->function.dfree(p);
  } else if (d->data && d->dfree == RUBY_DEFAULT_FREE) ruby_xfree(d->data);
  else if (d->data && d->dfree) d->dfree(d->data);
  free(d);
}
static uint64_t size(uint64_t i) {
  if (!has(i)) return 0;
  struct RTypedData *t = (struct RTypedData *)bor_datas[i];
  if (t->typed_flag - 1 >= 3 || !t->type->function.dsize) return 0;
  void *p = t->typed_flag & TYPED_DATA_EMBEDDED ? (char *)t + HEAD : t->data;
  return p ? t->type->function.dsize(p) : 0;
}
static void sweep(void) { while (gone_count) let_go(gone[--gone_count]); }

/* ---------- what the engine's records look like ---------- */

BorView bor_view;
__thread int bor_is_away __attribute__((tls_model("initial-exec")));
/* The records shown, by what they are and by step. */
static uint8_t seen[8][10][256];
static uint32_t sizes[8];
static void learn(uint32_t what, uint32_t step, const void *at, uint64_t bytes) {
  if (what >= 8 || step >= 10 || bytes > sizeof seen[0][0]) { sizes[0] = UINT32_MAX; return; }
  memcpy(seen[what][step], at, bytes);
  if (step < 8) sizes[what] = (uint32_t)bytes;
}
/* The one place where a field is: it has `want` in the step that set it and 0 in the others. */
static int field(int what, int step, uint32_t want, uint32_t width, uint32_t *at) {
  int found = 0;
  for (uint32_t i = 0; i + width <= sizes[what]; i += width) {
    uint32_t v = 0;
    memcpy(&v, seen[what][step] + i, width);
    if (v != want) continue;
    int other = 0;
    for (int s = 0; s < 8; s++) if (s != step) { v = 0; memcpy(&v, seen[what][s] + i, width); if (v) other = 1; }
    if (!other) { *at = i; found++; }
  }
  return found == 1;
}
/* The one place in `in` with the three words of a list. */
static int list(const uint8_t *in, uint64_t bytes, const uint8_t *words, uint32_t *at) {
  int found = 0;
  for (uint64_t i = 0; i + 24 <= bytes; i += 8) if (!memcmp(in + i, words, 24)) { *at = (uint32_t)i; found++; }
  return found == 1;
}
static int learned(const char *vm, uint64_t bytes) {
  if (sizes[0] == UINT32_MAX) return 0;
  const uint8_t *all = (const uint8_t *)vm;
  BorView w = {0};
  int ok = list(all, bytes, seen[0][0], &w.strs) && list(all, bytes, seen[1][0], &w.arrs) && list(all, bytes, seen[2][0], &w.hshs) && list(all, bytes, seen[3][0], &w.objs)
    && list(seen[4][0], sizes[4], seen[4][9], &w.str.b) && field(4, 1, 81, 1, &w.str.enc) && field(4, 2, 1, 1, &w.str.frozen) && field(4, 3, 1633837924, 4, &w.str.cls) && field(4, 4, 113, 1, &w.str.state) && field(4, 5, 1, 1, &w.str.ended)
    && list(seen[5][0], sizes[5], seen[5][9], &w.ary.v) && field(5, 2, 1, 1, &w.ary.frozen) && field(5, 3, 1633837924, 4, &w.ary.cls)
    && list(seen[6][0], sizes[6], seen[6][9], &w.hash.keys) && list(seen[6][0], sizes[6], seen[6][8], &w.hash.vals) && field(6, 1, 81, 1, &w.hash.live) && field(6, 2, 1, 1, &w.hash.frozen) && field(6, 3, 1633837924, 4, &w.hash.cls)
    && field(7, 2, 1, 1, &w.obj.frozen) && field(7, 3, 1633837924, 4, &w.obj.cls);
  w.str.size = sizes[4]; w.ary.size = sizes[5]; w.hash.size = sizes[6]; w.obj.size = sizes[7];
  if (getenv("BOR_CAPI_ASK")) ok = 0;
  w.ok = ok;
  bor_view = w;
  return ok;
}

/* ---------- coming in ---------- */

VALUE bor_path(const char *path) {
  VALUE at = 0;
  for (const char *p = path;;) {
    const char *q = strstr(p, "::");
    size_t n = q ? (size_t)(q - p) : strlen(p);
    uint64_t id = raw(intern, p, n, 1, 0, 0);
    at = ask3(const_get, at ? at : raw(real_class, raw(main, 0, 0, 0, 0, 0), 0, 0, 0, 0), id, 2);
    if (at == Qundef) return Qnil;
    if (!q) return at;
    p = q + 2;
  }
}

/* The first stay: finds the operators' numbers and the classes that headers name. */
static void start(void) {
  bor_thread_start();
  for (size_t i = 0; i < sizeof ops - 1; i++) {
    op_ids[i] = ask3(intern, ops + i, 1, 1);
    if (op_ids[i] > op_top) op_top = op_ids[i];
  }
#define C(var, path) var = bor_path(path);
#define N(var)
#include "capi_names.h"
  rb_eFatal = ask2(core_class, "fatal", 5);
}

static uint64_t enter(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, const uint64_t *argv, uint64_t n) {
  VALUE args[n + 1];
  if (n) memcpy(args, argv, n * 8);
  args[n] = 0;
  BorFrame f;
  f.prev = TOP;
  f.self = Qnil;
  f.blk = Qnil;
  f.method = 0;
  f.kw = 0;
  if (_setjmp(f.jump)) { TOP = f.prev; return BOR_FAIL; }
  TOP = &f;
  uint64_t r = Qnil;
  switch (op) {
    case E_CALL:
      f.self = args[0]; f.blk = b; f.kw = (int)(c & 1); f.method = d;
      if (c & 2) bor_globals();
      r = run(fns[a].f, fns[a].arity, args[0], (int)n - 1, args + 1);
      break;
    case E_BLOCK:
      /* The number of the rb_block_call comes with the keyword flag. */
      f.blk = args[0]; f.kw = (int)(d & 1); f.method = d >> 1 ? 1ull << 63 | d >> 1 : 0;
      r = ((rb_block_call_func_t)a)(n > 1 ? args[1] : Qnil, b, (int)n - 1, args + 1, c);
      break;
    case E_INIT:
      bor_globals();
      ((void (*)(void))a)();
      break;
    case E_ALLOC: r = ((rb_alloc_func_t)a)(b); break;
    case E_START: start(); break;
    case E_MARK: mark(a, (void (*)(const uint64_t *, uint64_t))b); break;
    case E_FREE: sweep(); break;
    case E_GET: r = ((rb_gvar_getter_t *)a)(bor_from_id(b >> 8), (VALUE *)c); break;
    case E_SET: ((rb_gvar_setter_t *)a)(d, bor_from_id(b >> 8), (VALUE *)c); break;
    case E_END:
      bor_at_end();
      for (size_t i = 0; i < bor_datas_room; i++) doom(i);
      sweep();
      break;
  }
  bor_settle_flags();
  TOP = f.prev;
  return r;
}

__attribute__((visibility("default"))) void bor_capi_library(const BorHost *host, BorLib *lib) {
  bor_host = *host;
  bor_host.api = bor_any_thread;
  bor_direct = host->api;
  lib->enter = enter;
  lib->roots = roots;
  lib->has = has;
  lib->doom = doom;
  lib->size = size;
  lib->learn = learn;
  lib->learned = learned;
}

__attribute__((noreturn)) void bor_missing(const char *name) { rb_raise(rb_eNotImpError, "engine: the C function %s is not supported yet", name); }
