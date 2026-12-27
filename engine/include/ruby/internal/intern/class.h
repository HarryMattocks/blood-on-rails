#ifndef RBIMPL_INTERN_CLASS_H
#define RBIMPL_INTERN_CLASS_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"
#include "ruby/backward/2/stdarg.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_class_new(VALUE super);

VALUE rb_mod_init_copy(VALUE clone, VALUE orig);

void rb_check_inheritable(VALUE super);

VALUE rb_define_class_id(ID id, VALUE super);

VALUE rb_define_class_id_under(VALUE outer, ID id, VALUE super);

VALUE rb_module_new(void);

VALUE rb_refinement_new(void);

VALUE rb_define_module_id(ID id);

VALUE rb_define_module_id_under(VALUE outer, ID id);

VALUE rb_mod_included_modules(VALUE mod);

VALUE rb_mod_include_p(VALUE child, VALUE parent);

VALUE rb_mod_ancestors(VALUE mod);

VALUE rb_class_descendants(VALUE klass);

VALUE rb_class_subclasses(VALUE klass);

VALUE rb_class_attached_object(VALUE klass);

VALUE rb_class_instance_methods(int argc, const VALUE *argv, VALUE mod);

VALUE rb_class_public_instance_methods(int argc, const VALUE *argv, VALUE mod);

VALUE rb_class_protected_instance_methods(int argc, const VALUE *argv, VALUE mod);

VALUE rb_class_private_instance_methods(int argc, const VALUE *argv, VALUE mod);

VALUE rb_obj_singleton_methods(int argc, const VALUE *argv, VALUE obj);

void rb_define_method_id(VALUE klass, ID mid, VALUE (*func)(ANYARGS), int arity);

void rb_undef(VALUE mod, ID mid);

RBIMPL_ATTR_NONNULL(())

void rb_define_protected_method(VALUE klass, const char *mid, VALUE (*func)(ANYARGS), int arity);

RBIMPL_ATTR_NONNULL(())

void rb_define_private_method(VALUE klass, const char *mid, VALUE (*func)(ANYARGS), int arity);

RBIMPL_ATTR_NONNULL(())

void rb_define_singleton_method(VALUE obj, const char *mid, VALUE(*func)(ANYARGS), int arity);

VALUE rb_singleton_class(VALUE obj);

RBIMPL_SYMBOL_EXPORT_END()

#endif
