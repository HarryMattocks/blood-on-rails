#ifndef RBIMPL_INTERN_COMPLEX_H
#define RBIMPL_INTERN_COMPLEX_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/deprecated.h"
#include "ruby/internal/attr/pure.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"
#include "ruby/internal/arithmetic/long.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_complex_raw(VALUE real, VALUE imag);

#define rb_complex_raw1(x) rb_complex_raw((x), INT2FIX(0))

#define rb_complex_raw2(x,y) rb_complex_raw((x), (y))

VALUE rb_complex_new(VALUE real, VALUE imag);

#define rb_complex_new1(x) rb_complex_new((x), INT2FIX(0))

#define rb_complex_new2(x,y) rb_complex_new((x), (y))

VALUE rb_complex_new_polar(VALUE abs, VALUE arg);

RBIMPL_ATTR_DEPRECATED(("by: rb_complex_new_polar"))

VALUE rb_complex_polar(VALUE abs, VALUE arg);

RBIMPL_ATTR_PURE()

VALUE rb_complex_real(VALUE z);

RBIMPL_ATTR_PURE()

VALUE rb_complex_imag(VALUE z);

VALUE rb_complex_plus(VALUE x, VALUE y);

VALUE rb_complex_minus(VALUE x, VALUE y);

VALUE rb_complex_mul(VALUE x, VALUE y);

VALUE rb_complex_div(VALUE x, VALUE y);

VALUE rb_complex_uminus(VALUE z);

VALUE rb_complex_conjugate(VALUE z);

VALUE rb_complex_abs(VALUE z);

VALUE rb_complex_arg(VALUE z);

VALUE rb_complex_pow(VALUE base, VALUE exp);

VALUE rb_dbl_complex_new(double real, double imag);

#define rb_complex_add rb_complex_plus

#define rb_complex_sub rb_complex_minus

#define rb_complex_nagate rb_complex_uminus

VALUE rb_Complex(VALUE real, VALUE imag);

#define rb_Complex1(x) rb_Complex((x), INT2FIX(0))

#define rb_Complex2(x,y) rb_Complex((x), (y))

RBIMPL_SYMBOL_EXPORT_END()

#endif
