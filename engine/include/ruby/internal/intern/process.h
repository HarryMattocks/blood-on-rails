#ifndef RBIMPL_INTERN_PROCESS_H
#define RBIMPL_INTERN_PROCESS_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/attr/nonnull.h"
#include "ruby/internal/attr/noreturn.h"
#include "ruby/internal/config.h"
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

VALUE rb_process_status_wait(rb_pid_t pid, int flags);

void rb_last_status_set(int status, rb_pid_t pid);

VALUE rb_last_status_get(void);

RBIMPL_ATTR_NONNULL(())

int rb_proc_exec(const char *cmd);

RBIMPL_ATTR_NORETURN()

VALUE rb_f_exec(int argc, const VALUE *argv);

rb_pid_t rb_waitpid(rb_pid_t pid, int *status, int flags);

void rb_syswait(rb_pid_t pid);

rb_pid_t rb_spawn(int argc, const VALUE *argv);

rb_pid_t rb_spawn_err(int argc, const VALUE *argv, char *errbuf, size_t buflen);

VALUE rb_proc_times(VALUE _);

VALUE rb_detach_process(rb_pid_t pid);

RBIMPL_SYMBOL_EXPORT_END()

#endif
