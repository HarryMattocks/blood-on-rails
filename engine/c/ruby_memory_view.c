/* Ruby's memory views, which extensions share memory through, as Ruby has them. */
#include <ruby.h>
#include <ruby/st.h>
#define RB_VM_LOCK_ENTER() ((void)0)
#define RB_VM_LOCK_LEAVE() ((void)0)
#define ASSERT_vm_locking() ((void)0)
#define rb_init_identtable st_init_numtable
/* An instance variable, or `none`. */
static VALUE rb_ivar_lookup(VALUE v, ID id, VALUE none) { VALUE got = rb_attr_get(v, id); return NIL_P(got) ? none : got; }
#include "../vendor/ruby/memory_view.c"

