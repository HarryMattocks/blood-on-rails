#ifndef RBIMPL_INTERN_FILE_H
#define RBIMPL_INTERN_FILE_H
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

VALUE rb_file_s_expand_path(int argc, const VALUE *argv);

VALUE rb_file_expand_path(VALUE fname, VALUE dname);

RBIMPL_ATTR_NONNULL(())

VALUE rb_file_s_absolute_path(int argc, const VALUE *argv);

VALUE rb_file_absolute_path(VALUE fname, VALUE dname);

VALUE rb_file_dirname(VALUE fname);

RBIMPL_ATTR_NONNULL(())

int rb_find_file_ext(VALUE *feature, const char *const *exts);

VALUE rb_find_file(VALUE path);

VALUE rb_file_directory_p(VALUE _, VALUE path);

VALUE rb_str_encode_ospath(VALUE path);

RBIMPL_ATTR_NONNULL(())
RBIMPL_ATTR_PURE()

int rb_is_absolute_path(const char *path);

rb_off_t rb_file_size(VALUE file);

RBIMPL_SYMBOL_EXPORT_END()

#endif
