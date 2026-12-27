#ifndef RBIMPL_ARITHMETIC_SHORT_H
#define RBIMPL_ARITHMETIC_SHORT_H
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

#define RB_NUM2SHORT  rb_num2short_inline
#define RB_NUM2USHORT rb_num2ushort
#define NUM2SHORT     RB_NUM2SHORT
#define NUM2USHORT    RB_NUM2USHORT
#define USHORT2NUM    RB_INT2FIX
#define RB_FIX2SHORT  rb_fix2short
#define FIX2SHORT     RB_FIX2SHORT

RBIMPL_SYMBOL_EXPORT_BEGIN()

short rb_num2short(VALUE num);

unsigned short rb_num2ushort(VALUE num);

short rb_fix2short(VALUE num);

unsigned short rb_fix2ushort(VALUE num);
RBIMPL_SYMBOL_EXPORT_END()

static inline short
rb_num2short_inline(VALUE x)
{
    if (RB_FIXNUM_P(x))
        return rb_fix2short(x);
    else
        return rb_num2short(x);
}

#endif
