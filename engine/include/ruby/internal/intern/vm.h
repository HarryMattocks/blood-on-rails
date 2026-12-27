#ifndef RBIMPL_INTERN_VM_H
#define RBIMPL_INTERN_VM_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/attr/noreturn.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

int rb_sourceline(void);

const char *rb_sourcefile(void);

int rb_frame_method_id_and_class(ID *idp, VALUE *klassp);

VALUE rb_check_funcall(VALUE recv, ID mid, int argc, const VALUE *argv);

VALUE rb_check_funcall_kw(VALUE recv, ID mid, int argc, const VALUE *argv, int kw_splat);

VALUE rb_eval_cmd_kw(VALUE cmd, VALUE arg, int kw_splat);

VALUE rb_apply(VALUE recv, ID mid, VALUE args);

VALUE rb_obj_instance_eval(int argc, const VALUE *argv, VALUE recv);

VALUE rb_obj_instance_exec(int argc, const VALUE *argv, VALUE recv);

VALUE rb_mod_module_eval(int argc, const VALUE *argv, VALUE mod);

VALUE rb_mod_module_exec(int argc, const VALUE *argv, VALUE mod);

#define HAVE_RB_DEFINE_ALLOC_FUNC 1

typedef VALUE (*rb_alloc_func_t)(VALUE klass);

void rb_define_alloc_func(VALUE klass, rb_alloc_func_t func);

void rb_undef_alloc_func(VALUE klass);

rb_alloc_func_t rb_get_alloc_func(VALUE klass);

void rb_clear_constant_cache_for_id(ID id);

void rb_alias(VALUE klass, ID dst, ID src);

void rb_attr(VALUE klass, ID name, int need_reader, int need_writer, int honour_visibility);

RBIMPL_ATTR_NONNULL(())

void rb_remove_method(VALUE klass, const char *name);

void rb_remove_method_id(VALUE klass, ID mid);

int rb_method_boundp(VALUE klass, ID id, int ex);

int rb_method_basic_definition_p(VALUE klass, ID mid);

int rb_obj_respond_to(VALUE obj, ID mid, int private_p);

int rb_respond_to(VALUE obj, ID mid);

RBIMPL_ATTR_NORETURN()

VALUE rb_f_notimplement(int argc, const VALUE *argv, VALUE obj, VALUE marker);
#if !defined(RUBY_EXPORT) && defined(_WIN32)
RUBY_EXTERN VALUE (*const rb_f_notimplement_)(int, const VALUE *, VALUE, VALUE marker);
#define rb_f_notimplement (*rb_f_notimplement_)
#endif

void rb_backtrace(void);

VALUE rb_make_backtrace(void);

RBIMPL_SYMBOL_EXPORT_END()

#endif
