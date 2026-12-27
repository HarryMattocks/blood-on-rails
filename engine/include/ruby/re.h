#ifndef RUBY_RE_H
#define RUBY_RE_H 1
/**
 * @file
 * @author     $Author$
 * @copyright  Copyright (C) 1993-2007 Yukihiro Matsumoto
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.
 */
#include "ruby/internal/config.h"

#ifdef HAVE_SYS_TYPES_H
# include <sys/types.h>
#endif

#include <stdio.h>

#include "ruby/onigmo.h"
#include "ruby/regex.h"
#include "ruby/internal/core/rmatch.h"
#include "ruby/internal/dllexport.h"

struct re_registers;

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_reg_regcomp(VALUE str);

long rb_reg_search(VALUE re, VALUE str, long pos, int dir);

VALUE rb_reg_regsub(VALUE repl, VALUE src, struct re_registers *regs, VALUE rexp);

long rb_reg_adjust_startpos(VALUE re, VALUE str, long pos, int dir);

VALUE rb_reg_quote(VALUE str);

regex_t *rb_reg_prepare_re(VALUE re, VALUE str);

OnigPosition rb_reg_onig_match(VALUE re, VALUE str,
                               OnigPosition (*match)(regex_t *reg, VALUE str, struct re_registers *regs, void *args),
                               void *args, struct re_registers *regs);

int rb_reg_region_copy(struct re_registers *dst, const struct re_registers *src);

RBIMPL_SYMBOL_EXPORT_END()

#endif
