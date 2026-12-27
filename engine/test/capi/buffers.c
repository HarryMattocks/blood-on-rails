/* Writing into strings and arrays from C, also into empty ones, which must not share memory. */
#include <ruby.h>
#include <string.h>
static VALUE fill(VALUE self, VALUE text, VALUE room) {
  VALUE s = rb_str_buf_new(NUM2LONG(room));
  memcpy(RSTRING_PTR(s), StringValuePtr(text), (size_t)RSTRING_LEN(text));
  rb_str_set_len(s, RSTRING_LEN(text));
  return s;
}
static VALUE two(VALUE self) {
  VALUE a = rb_str_buf_new(8), b = rb_str_buf_new(8);
  strcpy(RSTRING_PTR(a), "first");
  strcpy(RSTRING_PTR(b), "next");
  rb_str_set_len(a, 5);
  rb_str_set_len(b, 4);
  return rb_assoc_new(a, b);
}
static VALUE cstr(VALUE self, VALUE s) { return SIZET2NUM(strlen(StringValueCStr(s))); }
static VALUE slow(VALUE self) {
  VALUE s = rb_str_new("a", 1);
  rb_str_modify_expand(s, 100);
  for (int i = 1; i < 60; i++) RSTRING_PTR(s)[i] = (char)('a' + i % 26);
  rb_str_set_len(s, 60);
  return s;
}
static VALUE cut(VALUE self) { VALUE s = rb_str_new_cstr("abcdefgh"); rb_str_modify(s); rb_str_set_len(s, 3); VALUE n = INT2FIX(RSTRING_PTR(s)[3]); rb_str_cat_cstr(s, "XY"); return rb_ary_new_from_args(4, s, n, INT2FIX(RSTRING_PTR(s)[5]), INT2FIX(*RSTRING_END(s))); }
static VALUE sum(VALUE self, VALUE a) { long n = 0; const VALUE *p = RARRAY_CONST_PTR(a); for (long i = 0; i < RARRAY_LEN(a); i++) n += FIX2LONG(p[i]); return LONG2NUM(n); }
static VALUE put(VALUE self, VALUE a) { rb_ary_store(a, 5, ID2SYM(rb_intern("x"))); RARRAY_ASET(a, 0, INT2FIX(9)); return a; }
static VALUE drop(VALUE self, VALUE o) { rb_free_generic_ivar(o); return o; }
static VALUE keep(VALUE self, VALUE n) {
  /* Only this frame's variables hold what was made. */
  VALUE a = rb_ary_new(), s = rb_str_new_cstr("held");
  for (long i = 0; i < NUM2LONG(n); i++) { VALUE t = rb_sprintf("%ld", i); rb_ary_push(a, t); if (i % 7 == 0) rb_gc(); }
  return rb_ary_push(a, s);
}
static VALUE hide(VALUE self, VALUE o) { rb_ivar_set(o, rb_intern("secret"), INT2FIX(5)); rb_iv_set(o, "@seen", INT2FIX(6)); return o; }
static VALUE hidden(VALUE self, VALUE o) { return rb_ivar_get(o, rb_intern("secret")); }
void Init_buffers(void) {
  VALUE m = rb_define_module("Buffers");
  rb_define_singleton_method(m, "fill", fill, 2);
  rb_define_singleton_method(m, "two", two, 0);
  rb_define_singleton_method(m, "cstr", cstr, 1);
  rb_define_singleton_method(m, "slow", slow, 0);
  rb_define_singleton_method(m, "cut", cut, 0);
  rb_define_singleton_method(m, "sum", sum, 1);
  rb_define_singleton_method(m, "put", put, 1);
  rb_define_singleton_method(m, "drop", drop, 1);
  rb_define_singleton_method(m, "hide", hide, 1);
  rb_define_singleton_method(m, "hidden", hidden, 1);
  rb_define_singleton_method(m, "keep", keep, 1);
}
