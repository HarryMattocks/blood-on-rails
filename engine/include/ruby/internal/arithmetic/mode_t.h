#ifndef RBIMPL_ARITHMETIC_MODE_T_H
#define RBIMPL_ARITHMETIC_MODE_T_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"
#include "ruby/internal/arithmetic/int.h"

#ifndef NUM2MODET
# define NUM2MODET RB_NUM2INT
#endif

#ifndef MODET2NUM
# define MODET2NUM RB_INT2NUM
#endif

#ifndef PRI_MODET_PREFIX
# define PRI_MODET_PREFIX PRI_INT_PREFIX
#endif

#endif
