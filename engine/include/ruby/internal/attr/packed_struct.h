#ifndef RBIMPL_ATTR_PACKED_STRUCT_H
#define RBIMPL_ATTR_PACKED_STRUCT_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"

#ifndef RBIMPL_ATTR_PACKED_STRUCT_BEGIN
# define RBIMPL_ATTR_PACKED_STRUCT_BEGIN()
#endif
#ifndef RBIMPL_ATTR_PACKED_STRUCT_END
# define RBIMPL_ATTR_PACKED_STRUCT_END()
#endif

#if UNALIGNED_WORD_ACCESS
# define RBIMPL_ATTR_PACKED_STRUCT_UNALIGNED_BEGIN() RBIMPL_ATTR_PACKED_STRUCT_BEGIN()
# define RBIMPL_ATTR_PACKED_STRUCT_UNALIGNED_END() RBIMPL_ATTR_PACKED_STRUCT_END()
#else
# define RBIMPL_ATTR_PACKED_STRUCT_UNALIGNED_BEGIN()
# define RBIMPL_ATTR_PACKED_STRUCT_UNALIGNED_END()
#endif

#endif
