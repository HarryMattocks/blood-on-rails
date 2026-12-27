/* Ripper keeps nodes where values go. An address is far above any value of the engine that is not a number. */
#include "ruby/ruby.h"
#define bor_is_node(v) (((v) & 3) == 0 && (v) >> 40 != 0)
static inline int bor_builtin_type(VALUE v) { return bor_is_node(v) ? RUBY_T_NODE : RB_BUILTIN_TYPE(v); }
static inline int bor_type_p(VALUE v, int t) { return bor_is_node(v) ? t == RUBY_T_NODE : t != RUBY_T_NODE && rb_type_p(v, t); }
#undef BUILTIN_TYPE
#define BUILTIN_TYPE(v) bor_builtin_type((VALUE)(v))
#undef RB_TYPE_P
#define RB_TYPE_P(v, t) bor_type_p((VALUE)(v), t)
