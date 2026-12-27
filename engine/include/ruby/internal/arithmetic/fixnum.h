#ifndef RBIMPL_ARITHMETIC_FIXNUM_H
#define RBIMPL_ARITHMETIC_FIXNUM_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/backward/2/limits.h"

#define FIXABLE    RB_FIXABLE
#define FIXNUM_MAX RUBY_FIXNUM_MAX
#define FIXNUM_MIN RUBY_FIXNUM_MIN
#define NEGFIXABLE RB_NEGFIXABLE
#define POSFIXABLE RB_POSFIXABLE

#define RB_POSFIXABLE(_) ((_) <  RUBY_FIXNUM_MAX + 1)

#define RB_NEGFIXABLE(_) ((_) >= RUBY_FIXNUM_MIN)

#define RB_FIXABLE(_)    (RB_POSFIXABLE(_) && RB_NEGFIXABLE(_))

#define RUBY_FIXNUM_MAX  (LONG_MAX / 2)

#define RUBY_FIXNUM_MIN  (LONG_MIN / 2)

#endif
