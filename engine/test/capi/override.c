/* Core protocols answered by methods written in C, which the engine must not take for its own. */
#include <ruby.h>
static VALUE missing(int argc, VALUE *argv, VALUE self) {
  if (argv[0] == ID2SYM(rb_intern("magic"))) return rb_ary_new_from_values(argc, argv);
  return rb_call_super(argc, argv);
}
static VALUE answers(VALUE self, VALUE name, VALUE all) { return name == ID2SYM(rb_intern("magic")) ? Qtrue : Qfalse; }
static VALUE same(VALUE self, VALUE o) { return rb_obj_class(self) == rb_obj_class(o) ? Qtrue : Qfalse; }
static VALUE code(VALUE self) { return INT2FIX(42); }
static VALUE text(VALUE self) { return rb_str_new_cstr("text"); }
static VALUE shown(VALUE self) { return rb_str_new_cstr("#<Odd>"); }
static VALUE order(VALUE self, VALUE o) { return INT2FIX(0); }
static VALUE list(VALUE self) { return rb_assoc_new(INT2FIX(1), INT2FIX(2)); }
static VALUE each(VALUE self) { rb_yield(INT2FIX(3)); rb_yield(INT2FIX(4)); return self; }
static VALUE block(VALUE self) { return rb_eval_string("proc { |x| [x, :c] }"); }
static VALUE couple(VALUE self, VALUE o) { return rb_assoc_new(o, INT2FIX(10)); }
static VALUE hook(VALUE self, VALUE k) { rb_ivar_set(self, rb_intern("@last"), rb_class_name(k)); return Qnil; }
static VALUE last(VALUE self) { return rb_iv_get(self, "@last"); }
static VALUE plus(VALUE a, VALUE b) { return ID2SYM(rb_intern("plus")); }
static VALUE keys(VALUE self) { VALUE h = rb_hash_new(); rb_hash_aset(h, ID2SYM(rb_intern("k")), INT2FIX(1)); return h; }
void Init_override(void) {
  VALUE k = rb_define_class("Odd", rb_cObject);
  rb_include_module(k, rb_mComparable);
  rb_include_module(k, rb_mEnumerable);
  rb_define_method(k, "method_missing", missing, -1);
  rb_define_method(k, "respond_to_missing?", answers, 2);
  rb_define_method(k, "eql?", same, 1);
  rb_define_method(k, "hash", code, 0);
  rb_define_method(k, "to_s", text, 0);
  rb_define_method(k, "to_str", text, 0);
  rb_define_method(k, "inspect", shown, 0);
  rb_define_method(k, "<=>", order, 1);
  rb_define_method(k, "to_ary", list, 0);
  rb_define_method(k, "each", each, 0);
  rb_define_method(k, "to_proc", block, 0);
  rb_define_method(k, "coerce", couple, 1);
  rb_define_method(k, "to_int", code, 0);
  rb_define_method(k, "to_hash", keys, 0);
  rb_define_method(k, "===", same, 1);
  rb_define_singleton_method(k, "inherited", hook, 1);
  rb_define_singleton_method(k, "last", last, 0);
  VALUE s = rb_define_class("OddString", rb_cString);
  rb_define_method(s, "+", plus, 1);
  rb_define_method(s, "to_s", text, 0);
  VALUE a = rb_define_class("OddArray", rb_cArray);
  rb_define_method(a, "each", each, 0);
  rb_define_method(a, "[]", plus, 1);
}
