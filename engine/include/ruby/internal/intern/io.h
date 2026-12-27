#ifndef RBIMPL_INTERN_IO_H
#define RBIMPL_INTERN_IO_H
/**
 * @file
 * @author     Ruby developers <ruby-core@ruby-lang.org>
 * @copyright  This  file  is   a  part  of  the   programming  language  Ruby.
 *             Permission  is hereby  granted,  to  either redistribute  and/or
 *             modify this file, provided that  the conditions mentioned in the
 *             file COPYING are met.  Consult the file for details.*/
#include "ruby/internal/dllexport.h"
#include "ruby/internal/value.h"

RBIMPL_SYMBOL_EXPORT_BEGIN()

#define rb_defout rb_stdout

RUBY_EXTERN VALUE rb_fs;

RUBY_EXTERN VALUE rb_output_fs;

RUBY_EXTERN VALUE rb_rs;

RUBY_EXTERN VALUE rb_default_rs;

RUBY_EXTERN VALUE rb_output_rs;

VALUE rb_io_write(VALUE io, VALUE str);

VALUE rb_io_gets(VALUE io);

VALUE rb_io_getbyte(VALUE io);

VALUE rb_io_ungetc(VALUE io, VALUE c);

VALUE rb_io_ungetbyte(VALUE io, VALUE b);

VALUE rb_io_close(VALUE io);

VALUE rb_io_flush(VALUE io);

VALUE rb_io_eof(VALUE io);

VALUE rb_io_binmode(VALUE io);

VALUE rb_io_ascii8bit_binmode(VALUE io);

VALUE rb_io_addstr(VALUE io, VALUE str);

VALUE rb_io_printf(int argc, const VALUE *argv, VALUE io);

VALUE rb_io_print(int argc, const VALUE *argv, VALUE io);

VALUE rb_io_puts(int argc, const VALUE *argv, VALUE io);

VALUE rb_io_fdopen(int fd, int flags, const char *path);

RBIMPL_ATTR_NONNULL(())

VALUE rb_file_open(const char *fname, const char *fmode);

RBIMPL_ATTR_NONNULL(())

VALUE rb_file_open_str(VALUE fname, const char *fmode);

VALUE rb_gets(void);

RBIMPL_ATTR_NONNULL(())

void rb_write_error(const char *str);

void rb_write_error2(const char *str, long len);

void rb_close_before_exec(int lowfd, int maxhint, VALUE noclose_fds);

RBIMPL_ATTR_NONNULL(())

int rb_pipe(int *pipes);

int rb_reserved_fd_p(int fd);

#define RB_RESERVED_FD_P(fd) rb_reserved_fd_p(fd)

int rb_cloexec_open(const char *pathname, int flags, mode_t mode);

int rb_cloexec_dup(int oldfd);

int rb_cloexec_dup2(int oldfd, int newfd);

RBIMPL_ATTR_NONNULL(())

int rb_cloexec_pipe(int fildes[2]);

int rb_cloexec_fcntl_dupfd(int fd, int minfd);

void rb_update_max_fd(int fd);

void rb_fd_fix_cloexec(int fd);

RBIMPL_SYMBOL_EXPORT_END()

#endif
