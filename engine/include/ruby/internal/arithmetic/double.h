#ifndef RBIMPL_ARITHMETIC_DOUBLE_H
#define RBIMPL_ARITHMETIC_DOUBLE_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/pure.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

#define NUM2DBL      rb_num2dbl
#define RFLOAT_VALUE rb_float_value
#define DBL2NUM      rb_float_new

RBIMPL_SYMBOL_EXPORT_BEGIN()

double rb_num2dbl(VALUE num);

RBIMPL_ATTR_PURE()

double rb_float_value(VALUE num);

VALUE rb_float_new(double d);

VALUE rb_float_new_in_heap(double d);
RBIMPL_SYMBOL_EXPORT_END()

#endif
