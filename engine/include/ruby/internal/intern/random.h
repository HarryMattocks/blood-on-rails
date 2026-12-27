#ifndef RBIMPL_INTERN_RANDOM_H
#define RBIMPL_INTERN_RANDOM_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

unsigned int rb_genrand_int32(void);

double rb_genrand_real(void);

void rb_reset_random_seed(void);

VALUE rb_random_bytes(VALUE rnd, long n);

unsigned int rb_random_int32(VALUE rnd);

double rb_random_real(VALUE rnd);

unsigned long rb_random_ulong_limited(VALUE rnd, unsigned long limit);

unsigned long rb_genrand_ulong_limited(unsigned long i);

RBIMPL_SYMBOL_EXPORT_END()

#endif
