#ifndef RBIMPL_INTERN_ARRAY_H
#define RBIMPL_INTERN_ARRAY_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/noalias.h"
#include "ruby/internal/attr/noexcept.h"
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/attr/pure.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

RBIMPL_ATTR_NONNULL(())
RBIMPL_ATTR_NOALIAS()

void rb_mem_clear(VALUE *buf, long len)
    RBIMPL_ATTR_NOEXCEPT(true)
    ;

VALUE rb_assoc_new(VALUE car, VALUE cdr);

VALUE rb_check_array_type(VALUE obj);

VALUE rb_ary_new(void);

VALUE rb_ary_new_capa(long capa);

VALUE rb_ary_new_from_args(long n, ...);

VALUE rb_ary_new_from_values(long n, const VALUE *elts);

VALUE rb_ary_hidden_new(long capa);
#define rb_ary_tmp_new rb_ary_hidden_new

void rb_ary_free(VALUE ary);

void rb_ary_modify(VALUE ary);

VALUE rb_ary_freeze(VALUE obj);

RBIMPL_ATTR_PURE()

VALUE rb_ary_shared_with_p(VALUE lhs, VALUE rhs);

VALUE rb_ary_aref(int argc, const VALUE *argv, VALUE ary);

VALUE rb_ary_subseq(VALUE ary, long beg, long len);

void rb_ary_store(VALUE ary, long key, VALUE val);

VALUE rb_ary_dup(VALUE ary);

VALUE rb_ary_resurrect(VALUE ary);

VALUE rb_ary_to_ary(VALUE obj);

VALUE rb_ary_to_s(VALUE ary);

VALUE rb_ary_cat(VALUE ary, const VALUE *train, long len);

VALUE rb_ary_push(VALUE ary, VALUE elem);

VALUE rb_ary_pop(VALUE ary);

VALUE rb_ary_shift(VALUE ary);

VALUE rb_ary_unshift(VALUE ary, VALUE elem);

RBIMPL_ATTR_PURE()

VALUE rb_ary_entry(VALUE ary, long off);

VALUE rb_ary_each(VALUE ary);

VALUE rb_ary_join(VALUE ary, VALUE sep);

VALUE rb_ary_reverse(VALUE ary);

VALUE rb_ary_rotate(VALUE ary, long rot);

VALUE rb_ary_sort(VALUE ary);

VALUE rb_ary_sort_bang(VALUE ary);

VALUE rb_ary_delete(VALUE ary, VALUE elem);

VALUE rb_ary_delete_at(VALUE ary, long pos);

VALUE rb_ary_clear(VALUE ary);

VALUE rb_ary_plus(VALUE lhs, VALUE rhs);

VALUE rb_ary_concat(VALUE lhs, VALUE rhs);

VALUE rb_ary_assoc(VALUE alist, VALUE key);

VALUE rb_ary_rassoc(VALUE alist, VALUE key);

VALUE rb_ary_includes(VALUE ary, VALUE elem);

VALUE rb_ary_cmp(VALUE lhs, VALUE rhs);

VALUE rb_ary_replace(VALUE copy, VALUE orig);

VALUE rb_get_values_at(VALUE obj, long olen, int argc, const VALUE *argv, VALUE (*func)(VALUE obj, long oidx));

VALUE rb_ary_resize(VALUE ary, long len);

#define rb_ary_new2 rb_ary_new_capa
#define rb_ary_new3 rb_ary_new_from_args
#define rb_ary_new4 rb_ary_new_from_values

RBIMPL_SYMBOL_EXPORT_END()

#endif
