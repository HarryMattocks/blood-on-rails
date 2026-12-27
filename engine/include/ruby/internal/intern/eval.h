#ifndef  RBIMPL_INTERN_EVAL_H
#define  RBIMPL_INTERN_EVAL_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/noreturn.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

RBIMPL_ATTR_NORETURN()

void rb_exc_raise(VALUE exc);

RBIMPL_ATTR_NORETURN()

void rb_exc_fatal(VALUE exc);

RBIMPL_ATTR_NORETURN()

VALUE rb_f_exit(int argc, const VALUE *argv);

RBIMPL_ATTR_NORETURN()

VALUE rb_f_abort(int argc, const VALUE *argv);

RBIMPL_ATTR_NORETURN()

void rb_interrupt(void);

ID rb_frame_this_func(void);

RBIMPL_ATTR_NORETURN()

void rb_jump_tag(int state);

void rb_obj_call_init(VALUE obj, int argc, const VALUE *argv);

void rb_obj_call_init_kw(VALUE, int, const VALUE*, int);

ID rb_frame_callee(void);

VALUE rb_make_exception(int argc, const VALUE *argv);

void rb_set_end_proc(void (*func)(VALUE arg), VALUE arg);

RBIMPL_SYMBOL_EXPORT_END()

#endif
