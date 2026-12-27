#ifndef RBIMPL_INTERN_SELECT_LARGESIZE_H
#define RBIMPL_INTERN_SELECT_LARGESIZE_H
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

#define rb_fd_ptr rb_fd_ptr
#define rb_fd_max rb_fd_max

struct timeval;

typedef struct {
    int maxfd;
    fd_set *fdset;
} rb_fdset_t;

RBIMPL_SYMBOL_EXPORT_BEGIN()
RBIMPL_ATTR_NONNULL(())

void rb_fd_init(rb_fdset_t *f);

RBIMPL_ATTR_NONNULL(())

void rb_fd_term(rb_fdset_t *f);

RBIMPL_ATTR_NONNULL(())

void rb_fd_zero(rb_fdset_t *f);

RBIMPL_ATTR_NONNULL(())

void rb_fd_set(int fd, rb_fdset_t *f);

RBIMPL_ATTR_NONNULL(())

void rb_fd_clr(int fd, rb_fdset_t *f);

RBIMPL_ATTR_NONNULL(())
RBIMPL_ATTR_PURE()

int rb_fd_isset(int fd, const rb_fdset_t *f);

void rb_fd_copy(rb_fdset_t *dst, const fd_set *src, int max);

void rb_fd_dup(rb_fdset_t *dst, const rb_fdset_t *src);

int rb_fd_select(int nfds, rb_fdset_t *rfds, rb_fdset_t *wfds, rb_fdset_t *efds, struct timeval *timeout);
RBIMPL_SYMBOL_EXPORT_END()

RBIMPL_ATTR_NONNULL(())
RBIMPL_ATTR_PURE()

static inline fd_set *
rb_fd_ptr(const rb_fdset_t *f)
{
    return f->fdset;
}

RBIMPL_ATTR_NONNULL(())
RBIMPL_ATTR_PURE()

static inline int
rb_fd_max(const rb_fdset_t *f)
{
    return f->maxfd;
}

#endif
