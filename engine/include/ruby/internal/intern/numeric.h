#ifndef RBIMPL_INTERN_NUMERIC_H
#define RBIMPL_INTERN_NUMERIC_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/cold.h"
#include "ruby/internal/attr/noreturn.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

#define RB_NUM_COERCE_FUNCS_NEED_OPID 1

RBIMPL_SYMBOL_EXPORT_BEGIN()

RBIMPL_ATTR_NORETURN()
RBIMPL_ATTR_COLD()

void rb_num_zerodiv(void);

VALUE rb_num_coerce_bin(VALUE lhs, VALUE rhs, ID op);

VALUE rb_num_coerce_cmp(VALUE lhs, VALUE rhs, ID op);

VALUE rb_num_coerce_relop(VALUE lhs, VALUE rhs, ID op);

VALUE rb_num_coerce_bit(VALUE lhs, VALUE rhs, ID op);

VALUE rb_num2fix(VALUE val);

VALUE rb_fix2str(VALUE val, int base);

RBIMPL_ATTR_CONST()

VALUE rb_dbl_cmp(double lhs, double rhs);

RUBY_EXTERN VALUE rb_int_positive_pow(long x, unsigned long y);

RBIMPL_SYMBOL_EXPORT_END()

#endif
