#ifndef  RBIMPL_INTERN_COMPAR_H
#define  RBIMPL_INTERN_COMPAR_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/cold.h"
#include "ruby/internal/attr/noreturn.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

int rb_cmpint(VALUE val, VALUE a, VALUE b);

RBIMPL_ATTR_COLD()
RBIMPL_ATTR_NORETURN()

void rb_cmperr(VALUE a, VALUE b);

RBIMPL_SYMBOL_EXPORT_END()

#endif
