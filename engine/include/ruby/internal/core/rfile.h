#ifndef RBIMPL_RFILE_H
#define RBIMPL_RFILE_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/core/rbasic.h"
#include "ruby/internal/cast.h"

struct rb_io;

struct RFile {

    struct RBasic basic;

    struct rb_io *fptr;
};

#define RFILE(obj) RBIMPL_CAST((struct RFile *)bor_basic(RBIMPL_CAST((VALUE)(obj))))
#endif
