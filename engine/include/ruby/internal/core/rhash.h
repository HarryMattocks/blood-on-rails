#ifndef RBIMPL_RHASH_H
#define RBIMPL_RHASH_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"

#ifdef STDC_HEADERS
# include <stddef.h>
#endif

#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"
#if !defined RUBY_EXPORT && !defined RUBY_NO_OLD_COMPATIBILITY
# include "ruby/backward.h"
#endif

#define RHASH_TBL(h)                rb_hash_tbl(h, __FILE__, __LINE__)

#define RHASH_IFNONE(h)             rb_hash_ifnone(h)

#define RHASH_SIZE(h)               rb_hash_size_num(h)

#define RHASH_EMPTY_P(h)            (RHASH_SIZE(h) == 0)

#define RHASH_SET_IFNONE(h, ifnone) rb_hash_set_ifnone((VALUE)h, ifnone)

struct st_table;

RBIMPL_SYMBOL_EXPORT_BEGIN()

size_t rb_hash_size_num(VALUE hash);

struct st_table *rb_hash_tbl(VALUE hash, const char *file, int line);

VALUE rb_hash_set_ifnone(VALUE hash, VALUE ifnone);
RBIMPL_SYMBOL_EXPORT_END()

#endif
