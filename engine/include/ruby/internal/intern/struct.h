#ifndef RBIMPL_INTERN_STRUCT_H
#define RBIMPL_INTERN_STRUCT_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/intern/vm.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_struct_new(VALUE klass, ...);

VALUE rb_struct_define(const char *name, ...);

RBIMPL_ATTR_NONNULL((2))

VALUE rb_struct_define_under(VALUE space, const char *name, ...);

VALUE rb_struct_alloc(VALUE klass, VALUE values);

VALUE rb_struct_initialize(VALUE self, VALUE values);

VALUE rb_struct_getmember(VALUE self, ID key);

VALUE rb_struct_s_members(VALUE klass);

VALUE rb_struct_members(VALUE self);

VALUE rb_struct_alloc_noinit(VALUE klass);

VALUE rb_struct_define_without_accessor(const char *name, VALUE super, rb_alloc_func_t func, ...);

RBIMPL_ATTR_NONNULL((2))

VALUE rb_struct_define_without_accessor_under(VALUE outer, const char *class_name, VALUE super, rb_alloc_func_t alloc, ...);

VALUE rb_data_define(VALUE super, ...);

RBIMPL_SYMBOL_EXPORT_END()

#endif
