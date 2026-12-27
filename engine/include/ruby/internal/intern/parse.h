#ifndef RBIMPL_INTERN_PARSE_H
#define RBIMPL_INTERN_PARSE_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/const.h"
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

ID rb_id_attrset(ID id);

RBIMPL_ATTR_CONST()

int rb_is_const_id(ID id);

RBIMPL_ATTR_CONST()

int rb_is_global_id(ID id);

RBIMPL_ATTR_CONST()

int rb_is_instance_id(ID id);

RBIMPL_ATTR_CONST()

int rb_is_attrset_id(ID id);

RBIMPL_ATTR_CONST()

int rb_is_class_id(ID id);

RBIMPL_ATTR_CONST()

int rb_is_local_id(ID id);

RBIMPL_ATTR_CONST()

int rb_is_junk_id(ID);

RBIMPL_ATTR_NONNULL(())

int rb_symname_p(const char *str);

VALUE rb_backref_get(void);

void rb_backref_set(VALUE md);

VALUE rb_lastline_get(void);

void rb_lastline_set(VALUE str);

VALUE rb_sym_all_symbols(void);

RBIMPL_SYMBOL_EXPORT_END()

#endif
