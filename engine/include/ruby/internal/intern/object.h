#ifndef RBIMPL_INTERN_OBJECT_H
#define RBIMPL_INTERN_OBJECT_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/const.h"
#include "ruby/internal/attr/deprecated.h"
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/attr/pure.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

#define RB_OBJ_INIT_COPY(obj, orig) \
    ((obj) != (orig) && (rb_obj_init_copy((obj), (orig)), 1))

#define OBJ_INIT_COPY(obj, orig) RB_OBJ_INIT_COPY(obj, orig)

VALUE rb_class_new_instance_pass_kw(int argc, const VALUE *argv, VALUE klass);

VALUE rb_class_new_instance(int argc, const VALUE *argv, VALUE klass);

VALUE rb_class_new_instance_kw(int argc, const VALUE *argv, VALUE klass, int kw_splat);

int rb_eql(VALUE lhs, VALUE rhs);

VALUE rb_any_to_s(VALUE obj);

VALUE rb_inspect(VALUE obj);

VALUE rb_obj_is_instance_of(VALUE obj, VALUE klass);

VALUE rb_obj_is_kind_of(VALUE obj, VALUE klass);

VALUE rb_obj_alloc(VALUE klass);

VALUE rb_obj_clone(VALUE obj);

VALUE rb_obj_dup(VALUE obj);

VALUE rb_obj_init_copy(VALUE src, VALUE dst);

VALUE rb_obj_freeze(VALUE obj);

RBIMPL_ATTR_PURE()

VALUE rb_obj_frozen_p(VALUE obj);

VALUE rb_obj_id(VALUE obj);

RBIMPL_ATTR_CONST()

VALUE rb_memory_id(VALUE obj);

RBIMPL_ATTR_PURE()

VALUE rb_class_real(VALUE klass);

RBIMPL_ATTR_PURE()

VALUE rb_class_inherited_p(VALUE scion, VALUE ascendant);

RBIMPL_ATTR_PURE()

VALUE rb_class_superclass(VALUE klass);

RBIMPL_ATTR_NONNULL(())

VALUE rb_convert_type(VALUE val, int type, const char *name, const char *mid);

RBIMPL_ATTR_NONNULL(())

VALUE rb_check_convert_type(VALUE val, int type, const char *name, const char *mid);

RBIMPL_ATTR_NONNULL(())

VALUE rb_check_to_integer(VALUE val, const char *mid);

VALUE rb_check_to_float(VALUE val);

VALUE rb_to_int(VALUE val);

VALUE rb_check_to_int(VALUE val);

VALUE rb_Integer(VALUE val);

VALUE rb_to_float(VALUE val);

VALUE rb_Float(VALUE val);

VALUE rb_String(VALUE val);

VALUE rb_Array(VALUE val);

VALUE rb_Hash(VALUE val);

RBIMPL_ATTR_NONNULL(())

double rb_cstr_to_dbl(const char *str, int mode);

double rb_str_to_dbl(VALUE str, int mode);

RBIMPL_SYMBOL_EXPORT_END()

#endif
