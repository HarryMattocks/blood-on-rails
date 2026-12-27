/* Shared by the files of the C API library. */
#ifndef BOR_CAPI_H
#define BOR_CAPI_H
#include <ruby.h>
#include <ruby/encoding.h>
#include <ruby/thread.h>
#include <ruby/io.h>
#include <ruby/re.h>
#include <ruby/st.h>
#include <ruby/util.h>
#undef snprintf
#undef vsnprintf
#undef memcmp
#undef errno
#include <errno.h>
#undef errno
#define errno (*__errno_location())
#if defined(__APPLE__)
#undef errno
#define errno (*__error())
#endif
#include "capi_host.h"
#include "capi_ops.h"

extern BorHost bor_host;
#define TOP (*bor_host.top)

/* An error is on its way: jump to the innermost stay in C, over C frames only. */
__attribute__((noreturn)) void bor_escape(void);
#define raw(op, a, b, c, d, e) bor_host.api(OP_##op, (uint64_t)(a), (uint64_t)(b), (uint64_t)(c), (uint64_t)(d), (uint64_t)(e))
static inline uint64_t bor_checked(uint64_t r) { if (__builtin_expect(r == BOR_FAIL, 0)) bor_escape(); return r; }
#define ask(op, a, b, c, d, e) bor_checked(raw(op, a, b, c, d, e))
#define ask0(op) ask(op, 0, 0, 0, 0, 0)
#define ask1(op, a) ask(op, a, 0, 0, 0, 0)
#define ask2(op, a, b) ask(op, a, b, 0, 0, 0)
#define ask3(op, a, b, c) ask(op, a, b, c, 0, 0)
#define ask4(op, a, b, c, d) ask(op, a, b, c, d, 0)

/* The engine's number for a name, and back. An ID is that plus 256: below, single-character operators are themselves. */
uint64_t bor_id(ID id);
ID bor_from_id(uint64_t n);

/* How a call passes its arguments: their number, and these. */
#define HOW_PUBLIC (1ull << 32)
#define HOW_KW (1ull << 33)
VALUE bor_call(VALUE recv, const char *name, int argc, ...);
/* A call with everything said: `how` is HOW_ flags. Keywords become a hash. */
VALUE bor_call_how(VALUE recv, ID id, uint64_t how, int argc, const VALUE *argv, VALUE blk);
/* The method a core class was born with. */
VALUE bor_core(VALUE recv, VALUE klass, const char *name, int argc, ...);
VALUE bor_vformat(rb_encoding *enc, const char *fmt, va_list ap);
VALUE bor_path(const char *path);
void bor_roots_add(void (*add)(const uint64_t *from, uint64_t n));

/* The conversions CRuby keeps to itself. */
VALUE rb_convert_type_with_id(VALUE v, int type, const char *name, ID method);
VALUE rb_check_convert_type_with_id(VALUE v, int type, const char *name, ID method);

typedef struct { uint64_t w[4]; } Pending;
/* Runs `body`, and says whether it failed; then `why` is what is on its way. */
int bor_try(VALUE (*body)(VALUE), VALUE arg, VALUE *result, Pending *why);
__attribute__((noreturn)) void bor_go_on(const Pending *why);
#endif
