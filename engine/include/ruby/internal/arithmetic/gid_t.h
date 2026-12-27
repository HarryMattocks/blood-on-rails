#ifndef RBIMPL_ARITHMETIC_GID_T_H
#define RBIMPL_ARITHMETIC_GID_T_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"
#include "ruby/internal/arithmetic/long.h"

#ifndef GIDT2NUM
# define GIDT2NUM RB_LONG2NUM
#endif

#ifndef NUM2GIDT
# define NUM2GIDT RB_NUM2LONG
#endif

#ifndef PRI_GIDT_PREFIX
# define PRI_GIDT_PREFIX PRI_LONG_PREFIX
#endif

#endif
