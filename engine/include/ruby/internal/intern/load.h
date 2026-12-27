#ifndef  RBIMPL_INTERN_LOAD_H
#define  RBIMPL_INTERN_LOAD_H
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

void rb_load(VALUE path, int wrap);

void rb_load_protect(VALUE path, int wrap, int *state);

RBIMPL_ATTR_NONNULL(())

int rb_provided(const char *feature);

RBIMPL_ATTR_NONNULL((1))

int rb_feature_provided(const char *feature, const char **loading);

RBIMPL_ATTR_NONNULL(())

void rb_provide(const char *feature);

VALUE rb_f_require(VALUE self, VALUE feature);

VALUE rb_require_string(VALUE feature);

void *rb_ext_resolve_symbol(const char *feature, const char *symbol);

#define HAVE_RB_EXT_RESOLVE_SYMBOL 1

void rb_ext_ractor_safe(bool flag);

#define RB_EXT_RACTOR_SAFE(f) rb_ext_ractor_safe(f)

#define HAVE_RB_EXT_RACTOR_SAFE 1

RBIMPL_SYMBOL_EXPORT_END()

#endif
