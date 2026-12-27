#ifndef RBIMPL_HAS_C_ATTRIBUTE_H
#define RBIMPL_HAS_C_ATTRIBUTE_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/

#include "ruby/internal/has/extension.h"
#include "ruby/internal/has/warning.h"

#if defined(__cplusplus)
#
# define RBIMPL_HAS_C_ATTRIBUTE(_) 0

#elif RBIMPL_HAS_EXTENSION(c_attributes)
#
# define RBIMPL_HAS_C_ATTRIBUTE(_) __has_c_attribute(_)

#elif RBIMPL_HAS_WARNING("-Wc2x-extensions")
# define RBIMPL_HAS_C_ATTRIBUTE(_) 0

#elif defined(__has_c_attribute)
# define RBIMPL_HAS_C_ATTRIBUTE(_) __has_c_attribute(_)

#else
#
# define RBIMPL_HAS_C_ATTRIBUTE(_) 0
#endif

#endif
