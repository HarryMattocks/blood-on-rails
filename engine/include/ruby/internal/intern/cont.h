#ifndef  RBIMPL_INTERN_CONT_H
#define  RBIMPL_INTERN_CONT_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"
#include "ruby/internal/iterator.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_fiber_new(rb_block_call_func_t func, VALUE callback_obj);

VALUE rb_fiber_new_storage(rb_block_call_func_t func, VALUE callback_obj, VALUE storage);

VALUE rb_fiber_current(void);

VALUE rb_fiber_alive_p(VALUE fiber);

VALUE rb_obj_is_fiber(VALUE obj);

VALUE rb_fiber_resume(VALUE fiber, int argc, const VALUE *argv);

VALUE rb_fiber_resume_kw(VALUE fiber, int argc, const VALUE *argv, int kw_splat);

VALUE rb_fiber_yield(int argc, const VALUE *argv);

VALUE rb_fiber_yield_kw(int argc, const VALUE *argv, int kw_splat);

VALUE rb_fiber_transfer(VALUE fiber, int argc, const VALUE *argv);

VALUE rb_fiber_transfer_kw(VALUE fiber, int argc, const VALUE *argv, int kw_splat);

VALUE rb_fiber_raise(VALUE fiber, int argc, const VALUE *argv);

RBIMPL_SYMBOL_EXPORT_END()

#endif
