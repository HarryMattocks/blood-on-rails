#ifndef RBIMPL_INTERN_TIME_H
#define RBIMPL_INTERN_TIME_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/config.h"

#ifdef HAVE_TIME_H
# include <time.h>
#endif

#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

struct timespec;
struct timeval;

RBIMPL_ATTR_NONNULL(())

void rb_timespec_now(struct timespec *ts);

VALUE rb_time_new(time_t sec, long usec);

VALUE rb_time_nano_new(time_t sec, long nsec);

RBIMPL_ATTR_NONNULL(())

VALUE rb_time_timespec_new(const struct timespec *ts, int offset);

VALUE rb_time_num_new(VALUE timev, VALUE off);

struct timeval rb_time_interval(VALUE num);

struct timeval rb_time_timeval(VALUE time);

struct timespec rb_time_timespec(VALUE time);

struct timespec rb_time_timespec_interval(VALUE num);

VALUE rb_time_utc_offset(VALUE time);

RBIMPL_SYMBOL_EXPORT_END()

#endif
