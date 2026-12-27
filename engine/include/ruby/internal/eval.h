#ifndef RBIMPL_EVAL_H
#define RBIMPL_EVAL_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

RBIMPL_ATTR_NONNULL(())

VALUE rb_eval_string(const char *str);

RBIMPL_ATTR_NONNULL((1))

VALUE rb_eval_string_protect(const char *str, int *state);

RBIMPL_ATTR_NONNULL((1))

VALUE rb_eval_string_wrap(const char *str, int *state);

VALUE rb_funcall(VALUE recv, ID mid, int n, ...);

VALUE rb_funcallv(VALUE recv, ID mid, int argc, const VALUE *argv);

VALUE rb_funcallv_kw(VALUE recv, ID mid, int argc, const VALUE *argv, int kw_splat);

VALUE rb_funcallv_public(VALUE recv, ID mid, int argc, const VALUE *argv);

VALUE rb_funcallv_public_kw(VALUE recv, ID mid, int argc, const VALUE *argv, int kw_splat);

#define rb_funcall2 rb_funcallv

#define rb_funcall3 rb_funcallv_public

VALUE rb_funcall_passing_block(VALUE recv, ID mid, int argc, const VALUE *argv);

VALUE rb_funcall_passing_block_kw(VALUE recv, ID mid, int argc, const VALUE *argv, int kw_splat);

VALUE rb_funcall_with_block(VALUE recv, ID mid, int argc, const VALUE *argv, VALUE procval);

VALUE rb_funcall_with_block_kw(VALUE recv, ID mid, int argc, const VALUE *argv, VALUE procval, int kw_splat);

VALUE rb_call_super(int argc, const VALUE *argv);

VALUE rb_call_super_kw(int argc, const VALUE *argv, int kw_splat);

VALUE rb_current_receiver(void);

RBIMPL_ATTR_NONNULL((2))

int rb_get_kwargs(VALUE keyword_hash, const ID *table, int required, int optional, VALUE *values);

RBIMPL_ATTR_NONNULL(())

VALUE rb_extract_keywords(VALUE *orighash);

RBIMPL_SYMBOL_EXPORT_END()

#endif
