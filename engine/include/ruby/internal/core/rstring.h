#ifndef RBIMPL_RSTRING_H
#define RBIMPL_RSTRING_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"
#include "ruby/internal/arithmetic/long.h"
#include "ruby/internal/attr/artificial.h"
#include "ruby/internal/attr/pure.h"
#include "ruby/internal/cast.h"
#include "ruby/internal/core/rbasic.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/fl_type.h"
#include "ruby/internal/value_type.h"
#include "ruby/internal/warning_push.h"
#include "ruby/assert.h"

#define RSTRING(obj)            RBIMPL_CAST((struct RString *)bor_basic(RBIMPL_CAST((VALUE)(obj))))

#define RSTRING_NOEMBED         RSTRING_NOEMBED
#define RSTRING_FSTR            RSTRING_FSTR
#define RSTRING_LEN       RSTRING_LEN
#define RSTRING_LENINT    RSTRING_LENINT
#define RSTRING_PTR       RSTRING_PTR
#define RSTRING_END       RSTRING_END

#define StringValue(v)     rb_string_value(&(v))

#define StringValuePtr(v)  rb_string_value_ptr(&(v))

#define StringValueCStr(v) rb_string_value_cstr(&(v))

#define SafeStringValue(v) StringValue(v)

#define ExportStringValue(v) do { \
    StringValue(v);               \
    (v) = rb_str_export(v);       \
} while (0)

enum ruby_rstring_flags {

    RSTRING_NOEMBED         = RUBY_FL_USER1,

    RSTRING_FSTR            = RUBY_FL_USER17
};

struct RString {

    struct RBasic basic;

    long len;

    union {

        struct {

            char *ptr;

            union {

                long capa;

                VALUE shared;
            } aux;
        } heap;

        struct {

            char ary[1];
        } embed;
    } as;
};

RBIMPL_SYMBOL_EXPORT_BEGIN()

long bor_str_len(VALUE str);
char *bor_str_ptr(VALUE str);
char *bor_str_mem(VALUE str, long *len);
VALUE rb_str_to_str(VALUE obj);

VALUE rb_string_value(volatile VALUE *ptr);

char *rb_string_value_ptr(volatile VALUE *ptr);

char *rb_string_value_cstr(volatile VALUE *ptr);

VALUE rb_str_export(VALUE obj);

VALUE rb_str_export_locale(VALUE obj);

RBIMPL_ATTR_ERROR(("rb_check_safe_str() and Check_SafeStr() are obsolete; use StringValue() instead"))

void rb_check_safe_str(VALUE);

#define Check_SafeStr(v) rb_check_safe_str(RBIMPL_CAST((VALUE)(v)))

void rb_debug_rstring_null_ptr(const char *func);
RBIMPL_SYMBOL_EXPORT_END()

RBIMPL_ATTR_PURE_UNLESS_DEBUG()
RBIMPL_ATTR_ARTIFICIAL()

static inline long
RSTRING_LEN(VALUE str)
{
    return bor_str_len(str);
}

RBIMPL_ATTR_ARTIFICIAL()

static inline char *
RSTRING_PTR(VALUE str)
{
    return bor_str_ptr(str);
}

RBIMPL_ATTR_ARTIFICIAL()

static inline char *
RSTRING_END(VALUE str)
{
    long len;
    char *ptr = bor_str_mem(str, &len);
    return &ptr[len];
}

RBIMPL_ATTR_ARTIFICIAL()

static inline int
RSTRING_LENINT(VALUE str)
{
    return rb_long2int(RSTRING_LEN(str));
}

# define RSTRING_GETMEM(str, ptrvar, lenvar) \
    ((ptrvar) = RSTRING_PTR(str),           \
     (lenvar) = RSTRING_LEN(str))
#endif
