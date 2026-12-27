#ifndef RBIMPL_VARIABLE_H
#define RBIMPL_VARIABLE_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/attr/noreturn.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

typedef VALUE rb_gvar_getter_t(ID id, VALUE *data);

typedef void  rb_gvar_setter_t(VALUE val, ID id, VALUE *data);

typedef void  rb_gvar_marker_t(VALUE *var);

rb_gvar_getter_t rb_gvar_undef_getter;

rb_gvar_setter_t rb_gvar_undef_setter;

rb_gvar_marker_t rb_gvar_undef_marker;

rb_gvar_getter_t rb_gvar_val_getter;

rb_gvar_setter_t rb_gvar_val_setter;

rb_gvar_marker_t rb_gvar_val_marker;

rb_gvar_getter_t rb_gvar_var_getter;

rb_gvar_setter_t rb_gvar_var_setter;

rb_gvar_marker_t rb_gvar_var_marker;

RBIMPL_ATTR_NORETURN()

rb_gvar_setter_t rb_gvar_readonly_setter;

RBIMPL_ATTR_NONNULL(())

void rb_define_variable(const char *name, VALUE *var);

RBIMPL_ATTR_NONNULL((1))

void rb_define_virtual_variable(const char *name, rb_gvar_getter_t *getter, rb_gvar_setter_t *setter);

RBIMPL_ATTR_NONNULL((1))

void rb_define_hooked_variable(const char *name, VALUE *var, rb_gvar_getter_t *getter, rb_gvar_setter_t *setter);

RBIMPL_ATTR_NONNULL(())

void rb_define_readonly_variable(const char *name, const VALUE *var);

RBIMPL_ATTR_NONNULL(())

void rb_define_const(VALUE klass, const char *name, VALUE val);

RBIMPL_ATTR_NONNULL(())

void rb_define_global_const(const char *name, VALUE val);

RBIMPL_ATTR_NONNULL(())

void rb_deprecate_constant(VALUE mod, const char *name);

RBIMPL_ATTR_NONNULL(())

VALUE rb_gv_set(const char *name, VALUE val);

RBIMPL_ATTR_NONNULL(())

VALUE rb_gv_get(const char *name);

RBIMPL_ATTR_NONNULL(())

VALUE rb_iv_get(VALUE obj, const char *name);

RBIMPL_ATTR_NONNULL(())

VALUE rb_iv_set(VALUE obj, const char *name, VALUE val);

RBIMPL_SYMBOL_EXPORT_END()

#endif
