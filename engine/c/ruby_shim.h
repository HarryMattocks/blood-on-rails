/* Stands in for Ruby's own headers, so that its encoding, conversion and regexp code compiles outside Ruby. */
#ifndef BOR_RUBY_SHIM_H
#define BOR_RUBY_SHIM_H 1
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <alloca.h>
#include <ctype.h>
#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/types.h>

#ifndef RUBY
#define RUBY 1
#endif
#define RUBY_DEFINES_H 1
#define RUBY_EXTERN extern
#define RUBY_SYMBOL_EXPORT_BEGIN
#define RUBY_SYMBOL_EXPORT_END

#define SIZEOF_INT __SIZEOF_INT__
#define SIZEOF_LONG __SIZEOF_LONG__
#define SIZEOF_LONG_LONG __SIZEOF_LONG_LONG__
#define SIZEOF_VOIDP __SIZEOF_POINTER__
#define SIZEOF_SIZE_T __SIZEOF_SIZE_T__
#define SIZEOF_PTRDIFF_T __SIZEOF_PTRDIFF_T__
#define HAVE_LONG_LONG 1
#define LONG_LONG long long
#define HAVE_ALLOCA_H 1
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_LIMITS_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_STRINGS_H 1
#if defined(__BYTE_ORDER__) && __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
#error "the converters' tables are packed for little-endian machines"
#endif

typedef uintptr_t VALUE;

#ifndef FALLTHROUGH
#define FALLTHROUGH __attribute__((fallthrough))
#endif
#ifndef PRINTF_ARGS
#define PRINTF_ARGS(decl, a, b) decl __attribute__((format(printf, a, b)))
#endif
#define CONSTFUNC(x) __attribute__((const)) x
#define PUREFUNC(x) __attribute__((pure)) x
#define RBIMPL_ATTR_NONSTRING_ARRAY()
#define RBIMPL_ATTR_NONSTRING()

static inline void *bor_alloc(void *p) {
    if (!p) { fputs("[FATAL] failed to allocate memory\n", stderr); abort(); }
    return p;
}
#define xmalloc(n) bor_alloc(malloc((n) ? (n) : 1))
#define xcalloc(n, s) bor_alloc(calloc((n) ? (n) : 1, (s) ? (s) : 1))
#define xrealloc(p, n) bor_alloc(realloc((p), (n) ? (n) : 1))
#define xfree free
#define ALLOC(t) ((t *)xmalloc(sizeof(t)))
#define ALLOC_N(t, n) ((t *)xmalloc(sizeof(t) * (n)))
#define REALLOC_N(p, t, n) ((p) = (t *)xrealloc((p), sizeof(t) * (n)))
#define ALLOCA_N(t, n) ((t *)alloca(sizeof(t) * (n)))
#define MEMCPY(a, b, t, n) memcpy((a), (b), sizeof(t) * (n))
#define MEMMOVE(a, b, t, n) memmove((a), (b), sizeof(t) * (n))
#define STRCASECMP strcasecmp
#define STRNCASECMP strncasecmp
#define UNREACHABLE_RETURN(x) return (x)
#define LIKELY(x) __builtin_expect(!!(x), 1)
#define UNLIKELY(x) __builtin_expect(!!(x), 0)
#define RB_GNUC_EXTENSION __extension__
#define RB_GNUC_EXTENSION_BLOCK(x) __extension__ ({ x; })
#define NO_SANITIZE(what, function) function
#define rb_bug(...) (fprintf(stderr, "[BUG] " __VA_ARGS__), abort())
/* The one place that raises in the code shared by all is a character outside an encoding: say so by its result. */
#define rb_raise(error, ...) return -400
#endif
