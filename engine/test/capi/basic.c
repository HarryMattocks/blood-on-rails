/* What every extension leans on: values, methods, blocks, errors and C objects. */
#include <ruby.h>
#include <ruby/encoding.h>

static VALUE add(VALUE self, VALUE a, VALUE b) { return LONG2NUM(NUM2LONG(a) + NUM2LONG(b)); }
static VALUE count(int argc, VALUE *argv, VALUE self) { return rb_ary_new_from_values(argc, argv); }
static VALUE all(VALUE self, VALUE args) { return args; }
static VALUE greet(VALUE self, VALUE name) { StringValue(name); return rb_sprintf("hello %" PRIsVALUE ", %+" PRIsVALUE ", %05d, %-4s|", name, name, 42, "ab"); }
static VALUE floats(VALUE self, VALUE x) { double d = NUM2DBL(x); return rb_sprintf("%f|%8.2f|%-8.1e|%+g|%08.1f|% f", d, d, d, d, d, d); }
static VALUE consts(VALUE self) { return rb_ary_new_from_args(9, Qnil, Qtrue, Qfalse, INT2FIX(-7), DBL2NUM(1.5), DBL2NUM(1e300), LONG2NUM(LONG_MAX), ULL2NUM(ULLONG_MAX), ID2SYM(rb_intern("abc"))); }
static VALUE types(VALUE self, VALUE list) {
  VALUE out = rb_ary_new();
  for (long i = 0; i < RARRAY_LEN(list); i++) rb_ary_push(out, INT2FIX(rb_type(RARRAY_AREF(list, i))));
  return out;
}
static VALUE twice(VALUE self) { rb_need_block(); return rb_assoc_new(rb_yield(INT2FIX(1)), rb_yield_values(2, INT2FIX(2), INT2FIX(3))); }
static VALUE bang(VALUE self, VALUE text) { rb_raise(rb_eArgError, "bad: %s", StringValueCStr(text)); }
static VALUE body(VALUE x) { return rb_funcall(x, rb_intern("call"), 0); }
static VALUE saved(VALUE x, VALUE e) { return rb_assoc_new(x, e); }
static VALUE after(VALUE log) { rb_ary_push(log, ID2SYM(rb_intern("after"))); return Qnil; }
static VALUE rescued(VALUE self, VALUE f) { return rb_rescue(body, f, saved, INT2FIX(9)); }
static VALUE ensured(VALUE self, VALUE f, VALUE log) { return rb_ensure(body, f, after, log); }
static VALUE protect(VALUE self, VALUE f) {
  int state;
  VALUE r = rb_protect(body, f, &state);
  if (!state) return r;
  VALUE e = rb_errinfo();
  rb_set_errinfo(Qnil);
  return rb_assoc_new(ID2SYM(rb_intern("failed")), rb_obj_class(e));
}
static VALUE again(VALUE self, VALUE f) { int state; rb_protect(body, f, &state); if (state) rb_jump_tag(state); return Qnil; }
static VALUE first_over(RB_BLOCK_CALL_FUNC_ARGLIST(x, limit)) { if (NUM2LONG(x) > NUM2LONG(limit)) rb_iter_break_value(x); return Qnil; }
static VALUE over(VALUE self, VALUE list, VALUE n) { return rb_block_call(list, rb_intern("each"), 0, 0, first_over, n); }
static VALUE opts(int argc, VALUE *argv, VALUE self) {
  VALUE a, b, rest, last, kw, blk;
  int n = rb_scan_args(argc, argv, "11*1:&", &a, &b, &rest, &last, &kw, &blk);
  return rb_ary_new_from_args(7, INT2FIX(n), a, b, rest, last, kw, rb_obj_is_proc(blk));
}
static VALUE shout(VALUE self, VALUE s) {
  VALUE r = rb_str_dup(s);
  rb_str_modify(r);
  char *p = RSTRING_PTR(r);
  for (long i = 0; i < RSTRING_LEN(r); i++) if (p[i] >= 'a' && p[i] <= 'z') p[i] -= 32;
  return r;
}
static VALUE built(VALUE self) { VALUE s = rb_str_buf_new(4); for (int i = 0; i < 1000; i++) rb_str_cat(s, "xyz", 3); rb_str_set_len(s, 5); return rb_enc_associate(s, rb_utf8_encoding()); }

typedef struct { VALUE item; long hits; } Box;
static long freed;
static void box_mark(void *p) { rb_gc_mark(((Box *)p)->item); }
static void box_free(void *p) { freed++; xfree(p); }
static size_t box_size(const void *p) { return sizeof(Box); }
static const rb_data_type_t box_type = {"Box", {box_mark, box_free, box_size}, 0, 0, RUBY_TYPED_FREE_IMMEDIATELY};
static VALUE box_alloc(VALUE k) { Box *b; VALUE v = TypedData_Make_Struct(k, Box, &box_type, b); b->item = Qnil; return v; }
static VALUE box_init(VALUE self, VALUE item) { Box *b; TypedData_Get_Struct(self, Box, &box_type, b); RB_OBJ_WRITE(self, &b->item, item); return self; }
static VALUE box_item(VALUE self) { Box *b; TypedData_Get_Struct(self, Box, &box_type, b); b->hits++; return b->item; }
static VALUE box_hits(VALUE self) { Box *b; TypedData_Get_Struct(self, Box, &box_type, b); return LONG2NUM(b->hits); }
static VALUE box_copy(VALUE self, VALUE from) { Box *a, *b; TypedData_Get_Struct(self, Box, &box_type, a); TypedData_Get_Struct(from, Box, &box_type, b); *a = *b; return self; }
static VALUE any_freed(VALUE self) { return freed > 0 ? Qtrue : Qfalse; }
static VALUE kid_hi(int argc, VALUE *argv, VALUE self) { return rb_str_append(rb_str_new_cstr("kid+"), rb_call_super(argc, argv)); }
static int pair(VALUE k, VALUE v, VALUE out) { rb_ary_push(out, rb_assoc_new(v, k)); return ST_CONTINUE; }
static VALUE flip(VALUE self, VALUE h) { VALUE out = rb_ary_new(); rb_hash_foreach(h, pair, out); return out; }

void Init_basic(void) {
  VALUE m = rb_define_module("Basic");
  rb_define_const(m, "LIMIT", INT2FIX(12));
  rb_define_singleton_method(m, "add", add, 2);
  rb_define_singleton_method(m, "count", count, -1);
  rb_define_singleton_method(m, "all", all, -2);
  rb_define_singleton_method(m, "greet", greet, 1);
  rb_define_singleton_method(m, "floats", floats, 1);
  rb_define_singleton_method(m, "consts", consts, 0);
  rb_define_singleton_method(m, "types", types, 1);
  rb_define_singleton_method(m, "twice", twice, 0);
  rb_define_singleton_method(m, "bang", bang, 1);
  rb_define_singleton_method(m, "rescued", rescued, 1);
  rb_define_singleton_method(m, "ensured", ensured, 2);
  rb_define_singleton_method(m, "protect", protect, 1);
  rb_define_singleton_method(m, "again", again, 1);
  rb_define_singleton_method(m, "over", over, 2);
  rb_define_singleton_method(m, "opts", opts, -1);
  rb_define_singleton_method(m, "shout", shout, 1);
  rb_define_singleton_method(m, "built", built, 0);
  rb_define_singleton_method(m, "flip", flip, 1);
  rb_define_singleton_method(m, "any_freed", any_freed, 0);
  VALUE box = rb_define_class_under(m, "Box", rb_cObject);
  rb_define_alloc_func(box, box_alloc);
  rb_define_method(box, "initialize", box_init, 1);
  rb_define_method(box, "initialize_copy", box_copy, 1);
  rb_define_method(box, "item", box_item, 0);
  rb_define_method(box, "hits", box_hits, 0);
  VALUE base = rb_const_get(rb_cObject, rb_intern("CapiBase"));
  VALUE kid = rb_define_class_under(m, "Kid", base);
  rb_define_method(kid, "hi", kid_hi, -1);
}
