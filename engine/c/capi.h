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
VALUE bor_call_id(VALUE recv, ID id, int argc, ...);
/* A name written here is looked up once. */
#define NAMED(name) __extension__({ static ID id_; if (__builtin_expect(!id_, 0)) id_ = (rb_intern)(name); id_; })
#define bor_call(recv, name, argc, ...) bor_call_id(recv, NAMED(name), argc __VA_OPT__(,) __VA_ARGS__)
/* A call with everything said: `how` is HOW_ flags. Keywords become a hash. */
VALUE bor_call_how(VALUE recv, ID id, uint64_t how, int argc, const VALUE *argv, VALUE blk);
/* The method a core class was born with. */
VALUE bor_core_id(VALUE recv, VALUE klass, ID id, int argc, ...);
#define bor_core(recv, klass, name, argc, ...) bor_core_id(recv, klass, NAMED(name), argc __VA_OPT__(,) __VA_ARGS__)
VALUE bor_vformat(rb_encoding *enc, const char *fmt, va_list ap);
VALUE bor_path(const char *path);
void bor_roots_add(void (*add)(const uint64_t *from, uint64_t n));

/* The conversions CRuby keeps to itself. */
VALUE rb_convert_type_with_id(VALUE v, int type, const char *name, ID method);
VALUE rb_check_convert_type_with_id(VALUE v, int type, const char *name, ID method);

/* Reading the engine's records without asking it. `ok` once their layout has been found out: before, and on a helper
   thread, where the engine may be moving them, everything is asked. */
typedef struct { char *at; uint64_t len, cap; } BorVec;
typedef struct {
  int ok;
  /* The tables in the Vm. */
  uint32_t strs, arrs, hshs, objs;
  struct { uint32_t size, b, enc, frozen, cls, state, ended; } str;
  struct { uint32_t size, v, frozen, cls; } ary;
  struct { uint32_t size, keys, vals, live, frozen, cls; } hash;
  struct { uint32_t size, frozen, cls; } obj;
} BorView;
extern BorView bor_view;
extern __thread int bor_is_away __attribute__((tls_model("initial-exec")));
#define BOR_STR 0x08
#define BOR_ARY 0x0c
#define BOR_HASH 0x10
#define BOR_OBJ 0x14
#define VIEW(v, k) ((((v) & 0xff) == (k)) && bor_view.ok && !bor_is_away)
static inline char *bor_item(uint32_t table, uint32_t size, VALUE v) { return ((BorVec *)(*bor_host.vm + table))->at + (v >> 8) * size; }
#define STR(v) bor_item(bor_view.strs, bor_view.str.size, v)
#define ARY(v) bor_item(bor_view.arrs, bor_view.ary.size, v)
#define HASH(v) bor_item(bor_view.hshs, bor_view.hash.size, v)
#define OBJ(v) bor_item(bor_view.objs, bor_view.obj.size, v)
#define VEC(item, at) ((BorVec *)((item) + (at)))
#define U8(item, at) (*(uint8_t *)((item) + (at)))
#define U32(item, at) (*(uint32_t *)((item) + (at)))
/* The next pair of a hash at or after place `at`: gives the place after it, 0 at the end. */
static inline uint64_t bor_next(VALUE h, uint64_t at, VALUE *k, VALUE *v) {
  if (!VIEW(h, BOR_HASH)) return ask4(hash_next, h, at, k, v);
  char *i = HASH(h);
  BorVec *keys = VEC(i, bor_view.hash.keys), *vals = VEC(i, bor_view.hash.vals);
  for (; at < keys->len; at++) if (((VALUE *)keys->at)[at] != Qundef) { *k = ((VALUE *)keys->at)[at]; *v = ((VALUE *)vals->at)[at]; return at + 1; }
  return 0;
}

typedef struct { uint64_t w[4]; } Pending;
/* Runs `body`, and says whether it failed; then `why` is what is on its way. */
int bor_try(VALUE (*body)(VALUE), VALUE arg, VALUE *result, Pending *why);
__attribute__((noreturn)) void bor_go_on(const Pending *why);
#endif
