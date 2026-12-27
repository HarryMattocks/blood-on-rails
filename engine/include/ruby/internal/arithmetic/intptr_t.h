#ifndef RBIMPL_ARITHMETIC_INTPTR_T_H
#define RBIMPL_ARITHMETIC_INTPTR_T_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"

#ifdef HAVE_STDINT_H
# include <stdint.h>
#endif

#include "ruby/internal/value.h"
#include "ruby/internal/dllexport.h"

#define rb_int_new  rb_int2inum
#define rb_uint_new rb_uint2inum

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_int2big(intptr_t i);

VALUE rb_int2inum(intptr_t i);

VALUE rb_uint2big(uintptr_t i);

VALUE rb_uint2inum(uintptr_t i);
RBIMPL_SYMBOL_EXPORT_END()

#endif
