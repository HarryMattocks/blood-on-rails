/* Ruby's hash table, which its regexp parser keeps group names in. */
#include "ruby_shim.h"
#include "regint.h"
#define NOT_RUBY 1
#undef RUBY
#define nlz_intptr(x) ((x) == 0 ? 64 : __builtin_clzl(x))
#include "../vendor/ruby/st.c"
