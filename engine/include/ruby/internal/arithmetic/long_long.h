#ifndef RBIMPL_ARITHMETIC_LONG_LONG_H
#define RBIMPL_ARITHMETIC_LONG_LONG_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/value.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/special_consts.h"
#include "ruby/backward/2/long_long.h"

#define RB_LL2NUM  rb_ll2num_inline
#define RB_ULL2NUM rb_ull2num_inline
#define LL2NUM     RB_LL2NUM
#define ULL2NUM    RB_ULL2NUM
#define RB_NUM2LL  rb_num2ll_inline
#define RB_NUM2ULL rb_num2ull_inline
#define NUM2LL     RB_NUM2LL
#define NUM2ULL    RB_NUM2ULL

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_ll2inum(LONG_LONG num);

VALUE rb_ull2inum(unsigned LONG_LONG num);

LONG_LONG rb_num2ll(VALUE num);

unsigned LONG_LONG rb_num2ull(VALUE num);
RBIMPL_SYMBOL_EXPORT_END()

static inline VALUE
rb_ll2num_inline(LONG_LONG n)
{
    if (FIXABLE(n)) return LONG2FIX((long)n);
    return rb_ll2inum(n);
}

static inline VALUE
rb_ull2num_inline(unsigned LONG_LONG n)
{
    if (POSFIXABLE(n)) return LONG2FIX((long)n);
    return rb_ull2inum(n);
}

static inline LONG_LONG
rb_num2ll_inline(VALUE x)
{
    if (RB_FIXNUM_P(x))
        return RB_FIX2LONG(x);
    else
        return rb_num2ll(x);
}

static inline unsigned LONG_LONG
rb_num2ull_inline(VALUE x)
{
    if (RB_FIXNUM_P(x))
        return RB_FIX2LONG(x);
    else
        return rb_num2ull(x);
}

#endif
