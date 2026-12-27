#ifndef RBIMPL_INTERN_SIGNAL_H
#define RBIMPL_INTERN_SIGNAL_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/attr/pure.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

RBIMPL_ATTR_NONNULL(())

VALUE rb_f_kill(int argc, const VALUE *argv);

RBIMPL_ATTR_PURE()

const char *ruby_signal_name(int signo);

void ruby_default_signal(int sig);

RBIMPL_SYMBOL_EXPORT_END()

#endif
