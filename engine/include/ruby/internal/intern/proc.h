#ifndef RBIMPL_INTERN_PROC_H
#define RBIMPL_INTERN_PROC_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/iterator.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_block_proc(void);

VALUE rb_block_lambda(void);

VALUE rb_proc_new(rb_block_call_func_t func, VALUE callback_arg);

VALUE rb_obj_is_proc(VALUE recv);

VALUE rb_proc_call(VALUE recv, VALUE args);

VALUE rb_proc_call_kw(VALUE recv, VALUE args, int kw_splat);

VALUE rb_proc_call_with_block(VALUE recv, int argc, const VALUE *argv, VALUE proc);

VALUE rb_proc_call_with_block_kw(VALUE recv, int argc, const VALUE *argv, VALUE proc, int kw_splat);

int rb_proc_arity(VALUE recv);

VALUE rb_proc_lambda_p(VALUE recv);

VALUE rb_binding_new(void);

VALUE rb_obj_method(VALUE recv, VALUE mid);

VALUE rb_obj_is_method(VALUE recv);

VALUE rb_method_call(int argc, const VALUE *argv, VALUE recv);

VALUE rb_method_call_kw(int argc, const VALUE *argv, VALUE recv, int kw_splat);

VALUE rb_method_call_with_block(int argc, const VALUE *argv, VALUE recv, VALUE proc);

VALUE rb_method_call_with_block_kw(int argc, const VALUE *argv, VALUE recv, VALUE proc, int kw_splat);

int rb_mod_method_arity(VALUE mod, ID mid);

int rb_obj_method_arity(VALUE obj, ID mid);

RBIMPL_ATTR_NONNULL((1))

VALUE rb_protect(VALUE (*func)(VALUE args), VALUE args, int *state);

RBIMPL_SYMBOL_EXPORT_END()

#endif
