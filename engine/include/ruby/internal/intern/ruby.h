#ifndef RBIMPL_INTERN_RUBY_H
#define RBIMPL_INTERN_RUBY_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

#define rb_argv rb_get_argv()

RUBY_EXTERN VALUE rb_argv0;

VALUE rb_get_argv(void);

RBIMPL_ATTR_NONNULL(())

void *rb_load_file(const char *file);

void *rb_load_file_str(VALUE file);

RBIMPL_SYMBOL_EXPORT_END()

#endif
