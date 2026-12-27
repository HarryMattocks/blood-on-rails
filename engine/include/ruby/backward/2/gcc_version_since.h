#ifndef RUBY_BACKWARD2_GCC_VERSION_SINCE_H
#define RUBY_BACKWARD2_GCC_VERSION_SINCE_H
/**
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/compiler_since.h"

#ifndef GCC_VERSION_SINCE
#define GCC_VERSION_SINCE(x, y, z) RBIMPL_COMPILER_SINCE(GCC, (x), (y), (z))
#endif

#ifndef GCC_VERSION_BEFORE
#define GCC_VERSION_BEFORE(x, y, z) \
     (RBIMPL_COMPILER_BEFORE(GCC, (x), (y), (z)) || \
     (RBIMPL_COMPILER_IS(GCC)                    && \
    ((RBIMPL_COMPILER_VERSION_MAJOR == (x))      && \
    ((RBIMPL_COMPILER_VERSION_MINOR == (y))      && \
     (RBIMPL_COMPILER_VERSION_PATCH == (z))))))
#endif

#endif
