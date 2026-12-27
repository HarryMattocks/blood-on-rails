#ifndef RBIMPL_ARITHMETIC_UID_T_H
#define RBIMPL_ARITHMETIC_UID_T_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"
#include "ruby/internal/arithmetic/long.h"

#ifndef UIDT2NUM
# define UIDT2NUM RB_LONG2NUM
#endif

#ifndef NUM2UIDT
# define NUM2UIDT RB_NUM2LONG
#endif

#ifndef PRI_UIDT_PREFIX
# define PRI_UIDT_PREFIX PRI_LONG_PREFIX
#endif

#endif
