#ifndef RBIMPL_MODULE_H
#define RBIMPL_MODULE_H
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

RBIMPL_ATTR_NONNULL(())

VALUE rb_define_class(const char *name, VALUE super);

RBIMPL_ATTR_NONNULL(())

VALUE rb_define_module(const char *name);

RBIMPL_ATTR_NONNULL(())

VALUE rb_define_class_under(VALUE outer, const char *name, VALUE super);

RBIMPL_ATTR_NONNULL(())

VALUE rb_define_module_under(VALUE outer, const char *name);

void rb_include_module(VALUE klass, VALUE module);

void rb_extend_object(VALUE obj, VALUE mod);

void rb_prepend_module(VALUE klass, VALUE module);

RBIMPL_SYMBOL_EXPORT_END()

#endif
