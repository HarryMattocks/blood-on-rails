/* How long what C holds stays good: pointers into strings and arrays over collections, values that only C names,
   locked strings, data objects that point at each other, rb_protect around a raise, and C that sleeps without the lock
   while the process forks or takes a signal. Everything here is use the C API allows. */
#include <ruby.h>
#include <ruby/thread.h>
#include <string.h>
#include <time.h>

static void churn(void) { for (int i = 0; i < 2000; i++) rb_str_new("some text to make garbage", 25); rb_gc(); }

/* A pointer into a string that C keeps alive, read after collections. */
static VALUE held_ptr(VALUE self, VALUE s) {
  const char *p = RSTRING_PTR(s); long n = RSTRING_LEN(s);
  churn(); churn();
  VALUE copy = rb_str_new(p, n);
  RB_GC_GUARD(s);
  return copy;
}
/* Values that only this function's variables name. */
static VALUE only_c(VALUE self) {
  VALUE s = rb_str_new_cstr("only C knows this string"), a = rb_ary_new_from_args(2, rb_str_new_cstr("in"), rb_str_new_cstr("array"));
  VALUE h = rb_hash_new(); rb_hash_aset(h, rb_str_new_cstr("key"), rb_str_new_cstr("value"));
  churn(); churn();
  return rb_ary_new_from_args(3, s, a, h);
}
/* Room asked for, written to, a collection in between, then the length set. */
static VALUE grow_write(VALUE self) {
  VALUE s = rb_str_buf_new(0);
  rb_str_modify_expand(s, 4000);
  char *p = RSTRING_PTR(s);
  for (int i = 0; i < 2000; i++) p[i] = (char)('a' + i % 26);
  churn();
  p = RSTRING_PTR(s);
  for (int i = 2000; i < 4000; i++) p[i] = (char)('A' + i % 26);
  rb_str_set_len(s, 4000);
  rb_str_resize(s, 3000);
  return s;
}
/* A locked string cannot be changed by what C calls meanwhile. */
static VALUE try_change(VALUE s) { return rb_funcall(s, rb_intern("<<"), 1, rb_str_new_cstr("!")); }
static VALUE locked(VALUE self, VALUE s) {
  rb_str_locktmp(s);
  int state = 0;
  rb_protect(try_change, s, &state);
  VALUE err = rb_errinfo(); rb_set_errinfo(Qnil);
  rb_str_unlocktmp(s);
  try_change(s);
  return rb_ary_new_from_args(3, INT2FIX(state != 0), state ? rb_obj_class(err) : Qnil, s);
}
/* A copy shares nothing that the original's change could spoil. */
static VALUE dup_then_change(VALUE self, VALUE s) {
  VALUE d = rb_str_dup(s); const char *p = RSTRING_PTR(d); long n = RSTRING_LEN(d);
  rb_str_cat_cstr(s, " and more, enough to need a larger buffer than before, surely");
  churn();
  VALUE seen = rb_str_new(p, n);
  RB_GC_GUARD(d);
  return rb_ary_new_from_args(3, seen, d, rb_obj_frozen_p(rb_str_freeze(rb_str_dup(s))));
}
/* New objects stored into an old array through the API, then collections. */
static VALUE store_young(VALUE self, VALUE a) {
  churn();
  for (long i = 0; i < 50; i++) rb_ary_store(a, i, rb_sprintf("young %ld", i));
  churn(); churn();
  long ok = 0;
  for (long i = 0; i < 50; i++) { VALUE x = rb_ary_entry(a, i); if (RB_TYPE_P(x, T_STRING) && RSTRING_LEN(x) >= 7) ok++; }
  return LONG2FIX(ok);
}
/* A C variable registered as holding a value. */
static VALUE kept_global = Qnil;
static VALUE register_global(VALUE self) {
  rb_gc_register_address(&kept_global);
  kept_global = rb_str_new_cstr("kept through a registered address");
  churn(); churn();
  VALUE r = rb_str_dup(kept_global);
  rb_gc_unregister_address(&kept_global); kept_global = Qnil;
  return r;
}
/* rb_protect around a raise from Ruby, with something of C's to release after it. */
static VALUE call_block(VALUE x) { return rb_yield(x); }
static VALUE protect(VALUE self, VALUE x) {
  char *mine = ruby_xmalloc(64); strcpy(mine, "released after the raise");
  int state = 0;
  VALUE r = rb_protect(call_block, x, &state);
  VALUE note = rb_str_new_cstr(mine); ruby_xfree(mine);
  if (state) { VALUE err = rb_errinfo(); rb_set_errinfo(Qnil); return rb_ary_new_from_args(3, ID2SYM(rb_intern("raised")), rb_obj_class(err), note); }
  return rb_ary_new_from_args(3, ID2SYM(rb_intern("fine")), r, note);
}
/* Data objects: a child keeps its parent alive by marking it, and each is freed once. */
typedef struct { VALUE parent; int id; } node;
static int freed_nodes;
static void node_mark(void *p) { rb_gc_mark(((node *)p)->parent); }
static void node_free(void *p) { freed_nodes++; ruby_xfree(p); }
static const rb_data_type_t node_type = { "life_node", { node_mark, node_free, 0 }, 0, 0, RUBY_TYPED_FREE_IMMEDIATELY };
static VALUE node_new(VALUE self, VALUE parent, VALUE id) {
  node *n; VALUE v = TypedData_Make_Struct(rb_cObject, node, &node_type, n);
  n->parent = parent; n->id = FIX2INT(id);
  return v;
}
static VALUE node_chain(VALUE self, VALUE v) {
  VALUE ids = rb_ary_new();
  while (!NIL_P(v)) { node *n; TypedData_Get_Struct(v, node, &node_type, n); rb_ary_push(ids, INT2FIX(n->id)); v = n->parent; }
  return ids;
}
static VALUE node_freed(VALUE self) { return INT2FIX(freed_nodes); }
/* Sleeping in C without the lock, so that other threads, fork and signals have their turn. */
static void *nap(void *p) { struct timespec t = { 0, *(long *)p }; while (nanosleep(&t, &t) == -1) {} return 0; }
static VALUE sleep_nogvl(VALUE self, VALUE ms) {
  long ns = NUM2LONG(ms) * 1000000L;
  rb_thread_call_without_gvl(nap, &ns, RUBY_UBF_IO, 0);
  return ms;
}
void Init_lifetime(void) {
  VALUE m = rb_define_module("Lifetime");
  rb_define_module_function(m, "held_ptr", held_ptr, 1);
  rb_define_module_function(m, "only_c", only_c, 0);
  rb_define_module_function(m, "grow_write", grow_write, 0);
  rb_define_module_function(m, "locked", locked, 1);
  rb_define_module_function(m, "dup_then_change", dup_then_change, 1);
  rb_define_module_function(m, "store_young", store_young, 1);
  rb_define_module_function(m, "register_global", register_global, 0);
  rb_define_module_function(m, "protect", protect, 1);
  rb_define_module_function(m, "node", node_new, 2);
  rb_define_module_function(m, "chain", node_chain, 1);
  rb_define_module_function(m, "freed", node_freed, 0);
  rb_define_module_function(m, "sleep_nogvl", sleep_nogvl, 1);
}
