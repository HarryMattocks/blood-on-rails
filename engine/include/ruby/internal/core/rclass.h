#ifndef RBIMPL_RCLASS_H
#define RBIMPL_RCLASS_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"
#include "ruby/internal/cast.h"

#define RMODULE_IS_REFINEMENT            RMODULE_IS_REFINEMENT

#define RCLASS(obj)  RBIMPL_CAST((struct RClass *)(obj))

#define RMODULE      RCLASS

#define RCLASS_SUPER rb_class_get_superclass

enum ruby_rmodule_flags {

    RMODULE_IS_REFINEMENT            = RUBY_FL_USER3
};

struct RClass;

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_class_get_superclass(VALUE klass);
RBIMPL_SYMBOL_EXPORT_END()

#endif
