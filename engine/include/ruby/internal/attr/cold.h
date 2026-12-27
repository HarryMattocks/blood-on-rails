#ifndef RBIMPL_ATTR_COLD_H
#define RBIMPL_ATTR_COLD_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/compiler_is.h"
#include "ruby/internal/has/attribute.h"

#if RBIMPL_COMPILER_IS(SunPro)
#
#
# define RBIMPL_ATTR_COLD()
#elif RBIMPL_HAS_ATTRIBUTE(cold)
# define RBIMPL_ATTR_COLD() __attribute__((__cold__))
#else
# define RBIMPL_ATTR_COLD()
#endif

#endif
