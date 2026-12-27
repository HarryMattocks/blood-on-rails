#ifndef RBIMPL_INTERN_RE_H
#define RBIMPL_INTERN_RE_H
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

#define rb_memcmp memcmp

int rb_memcicmp(const void *s1,const void *s2, long n);

void rb_match_busy(VALUE md);

VALUE rb_reg_nth_defined(int n, VALUE md);

VALUE rb_reg_nth_match(int n, VALUE md);

int rb_reg_backref_number(VALUE match, VALUE backref);

VALUE rb_reg_last_match(VALUE md);

VALUE rb_reg_match_pre(VALUE md);

VALUE rb_reg_match_post(VALUE md);

VALUE rb_reg_match_last(VALUE md);

#define HAVE_RB_REG_NEW_STR 1

VALUE rb_reg_new_str(VALUE src, int opts);

RBIMPL_ATTR_NONNULL(())

VALUE rb_reg_new(const char *src, long len, int opts);

VALUE rb_reg_alloc(void);

VALUE rb_reg_init_str(VALUE re, VALUE s, int options);

VALUE rb_reg_match(VALUE re, VALUE str);

VALUE rb_reg_match2(VALUE re);

int rb_reg_options(VALUE re);

RBIMPL_SYMBOL_EXPORT_END()

#endif
