/* The system calls the engine makes. Results below 0 are -errno. Text comes as a pointer and a length, not NUL-ended. */
#define _GNU_SOURCE
#define _DARWIN_C_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <fnmatch.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#if defined(__linux__)
#include <sys/sendfile.h>
#include <sys/syscall.h>
#include <sys/sysmacros.h>
#endif
#include "os.h"

/* ---------- errors ---------- */

/* Every error CRuby has a name for, and 0 for those this system does not have. */
static const struct { const char *name; int n; } errors[] = {
#ifdef E2BIG
  {"E2BIG", E2BIG},
#else
  {"E2BIG", 0},
#endif
#ifdef EACCES
  {"EACCES", EACCES},
#else
  {"EACCES", 0},
#endif
#ifdef EADDRINUSE
  {"EADDRINUSE", EADDRINUSE},
#else
  {"EADDRINUSE", 0},
#endif
#ifdef EADDRNOTAVAIL
  {"EADDRNOTAVAIL", EADDRNOTAVAIL},
#else
  {"EADDRNOTAVAIL", 0},
#endif
#ifdef EADV
  {"EADV", EADV},
#else
  {"EADV", 0},
#endif
#ifdef EAFNOSUPPORT
  {"EAFNOSUPPORT", EAFNOSUPPORT},
#else
  {"EAFNOSUPPORT", 0},
#endif
#ifdef EAGAIN
  {"EAGAIN", EAGAIN},
#else
  {"EAGAIN", 0},
#endif
#ifdef EALREADY
  {"EALREADY", EALREADY},
#else
  {"EALREADY", 0},
#endif
#ifdef EAUTH
  {"EAUTH", EAUTH},
#else
  {"EAUTH", 0},
#endif
#ifdef EBADARCH
  {"EBADARCH", EBADARCH},
#else
  {"EBADARCH", 0},
#endif
#ifdef EBADE
  {"EBADE", EBADE},
#else
  {"EBADE", 0},
#endif
#ifdef EBADEXEC
  {"EBADEXEC", EBADEXEC},
#else
  {"EBADEXEC", 0},
#endif
#ifdef EBADF
  {"EBADF", EBADF},
#else
  {"EBADF", 0},
#endif
#ifdef EBADFD
  {"EBADFD", EBADFD},
#else
  {"EBADFD", 0},
#endif
#ifdef EBADMACHO
  {"EBADMACHO", EBADMACHO},
#else
  {"EBADMACHO", 0},
#endif
#ifdef EBADMSG
  {"EBADMSG", EBADMSG},
#else
  {"EBADMSG", 0},
#endif
#ifdef EBADR
  {"EBADR", EBADR},
#else
  {"EBADR", 0},
#endif
#ifdef EBADRPC
  {"EBADRPC", EBADRPC},
#else
  {"EBADRPC", 0},
#endif
#ifdef EBADRQC
  {"EBADRQC", EBADRQC},
#else
  {"EBADRQC", 0},
#endif
#ifdef EBADSLT
  {"EBADSLT", EBADSLT},
#else
  {"EBADSLT", 0},
#endif
#ifdef EBFONT
  {"EBFONT", EBFONT},
#else
  {"EBFONT", 0},
#endif
#ifdef EBUSY
  {"EBUSY", EBUSY},
#else
  {"EBUSY", 0},
#endif
#ifdef ECANCELED
  {"ECANCELED", ECANCELED},
#else
  {"ECANCELED", 0},
#endif
#ifdef ECAPMODE
  {"ECAPMODE", ECAPMODE},
#else
  {"ECAPMODE", 0},
#endif
#ifdef ECHILD
  {"ECHILD", ECHILD},
#else
  {"ECHILD", 0},
#endif
#ifdef ECHRNG
  {"ECHRNG", ECHRNG},
#else
  {"ECHRNG", 0},
#endif
#ifdef ECOMM
  {"ECOMM", ECOMM},
#else
  {"ECOMM", 0},
#endif
#ifdef ECONNABORTED
  {"ECONNABORTED", ECONNABORTED},
#else
  {"ECONNABORTED", 0},
#endif
#ifdef ECONNREFUSED
  {"ECONNREFUSED", ECONNREFUSED},
#else
  {"ECONNREFUSED", 0},
#endif
#ifdef ECONNRESET
  {"ECONNRESET", ECONNRESET},
#else
  {"ECONNRESET", 0},
#endif
#ifdef EDEADLK
  {"EDEADLK", EDEADLK},
#else
  {"EDEADLK", 0},
#endif
#ifdef EDEADLOCK
  {"EDEADLOCK", EDEADLOCK},
#else
  {"EDEADLOCK", 0},
#endif
#ifdef EDESTADDRREQ
  {"EDESTADDRREQ", EDESTADDRREQ},
#else
  {"EDESTADDRREQ", 0},
#endif
#ifdef EDEVERR
  {"EDEVERR", EDEVERR},
#else
  {"EDEVERR", 0},
#endif
#ifdef EDOM
  {"EDOM", EDOM},
#else
  {"EDOM", 0},
#endif
#ifdef EDOOFUS
  {"EDOOFUS", EDOOFUS},
#else
  {"EDOOFUS", 0},
#endif
#ifdef EDOTDOT
  {"EDOTDOT", EDOTDOT},
#else
  {"EDOTDOT", 0},
#endif
#ifdef EDQUOT
  {"EDQUOT", EDQUOT},
#else
  {"EDQUOT", 0},
#endif
#ifdef EEXIST
  {"EEXIST", EEXIST},
#else
  {"EEXIST", 0},
#endif
#ifdef EFAULT
  {"EFAULT", EFAULT},
#else
  {"EFAULT", 0},
#endif
#ifdef EFBIG
  {"EFBIG", EFBIG},
#else
  {"EFBIG", 0},
#endif
#ifdef EFTYPE
  {"EFTYPE", EFTYPE},
#else
  {"EFTYPE", 0},
#endif
#ifdef EHOSTDOWN
  {"EHOSTDOWN", EHOSTDOWN},
#else
  {"EHOSTDOWN", 0},
#endif
#ifdef EHOSTUNREACH
  {"EHOSTUNREACH", EHOSTUNREACH},
#else
  {"EHOSTUNREACH", 0},
#endif
#ifdef EHWPOISON
  {"EHWPOISON", EHWPOISON},
#else
  {"EHWPOISON", 0},
#endif
#ifdef EIDRM
  {"EIDRM", EIDRM},
#else
  {"EIDRM", 0},
#endif
#ifdef EILSEQ
  {"EILSEQ", EILSEQ},
#else
  {"EILSEQ", 0},
#endif
#ifdef EINPROGRESS
  {"EINPROGRESS", EINPROGRESS},
#else
  {"EINPROGRESS", 0},
#endif
#ifdef EINTR
  {"EINTR", EINTR},
#else
  {"EINTR", 0},
#endif
#ifdef EINVAL
  {"EINVAL", EINVAL},
#else
  {"EINVAL", 0},
#endif
#ifdef EIO
  {"EIO", EIO},
#else
  {"EIO", 0},
#endif
#ifdef EIPSEC
  {"EIPSEC", EIPSEC},
#else
  {"EIPSEC", 0},
#endif
#ifdef EISCONN
  {"EISCONN", EISCONN},
#else
  {"EISCONN", 0},
#endif
#ifdef EISDIR
  {"EISDIR", EISDIR},
#else
  {"EISDIR", 0},
#endif
#ifdef EISNAM
  {"EISNAM", EISNAM},
#else
  {"EISNAM", 0},
#endif
#ifdef EKEYEXPIRED
  {"EKEYEXPIRED", EKEYEXPIRED},
#else
  {"EKEYEXPIRED", 0},
#endif
#ifdef EKEYREJECTED
  {"EKEYREJECTED", EKEYREJECTED},
#else
  {"EKEYREJECTED", 0},
#endif
#ifdef EKEYREVOKED
  {"EKEYREVOKED", EKEYREVOKED},
#else
  {"EKEYREVOKED", 0},
#endif
#ifdef EL2HLT
  {"EL2HLT", EL2HLT},
#else
  {"EL2HLT", 0},
#endif
#ifdef EL2NSYNC
  {"EL2NSYNC", EL2NSYNC},
#else
  {"EL2NSYNC", 0},
#endif
#ifdef EL3HLT
  {"EL3HLT", EL3HLT},
#else
  {"EL3HLT", 0},
#endif
#ifdef EL3RST
  {"EL3RST", EL3RST},
#else
  {"EL3RST", 0},
#endif
#ifdef ELAST
  {"ELAST", ELAST},
#else
  {"ELAST", 0},
#endif
#ifdef ELIBACC
  {"ELIBACC", ELIBACC},
#else
  {"ELIBACC", 0},
#endif
#ifdef ELIBBAD
  {"ELIBBAD", ELIBBAD},
#else
  {"ELIBBAD", 0},
#endif
#ifdef ELIBEXEC
  {"ELIBEXEC", ELIBEXEC},
#else
  {"ELIBEXEC", 0},
#endif
#ifdef ELIBMAX
  {"ELIBMAX", ELIBMAX},
#else
  {"ELIBMAX", 0},
#endif
#ifdef ELIBSCN
  {"ELIBSCN", ELIBSCN},
#else
  {"ELIBSCN", 0},
#endif
#ifdef ELNRNG
  {"ELNRNG", ELNRNG},
#else
  {"ELNRNG", 0},
#endif
#ifdef ELOOP
  {"ELOOP", ELOOP},
#else
  {"ELOOP", 0},
#endif
#ifdef EMEDIUMTYPE
  {"EMEDIUMTYPE", EMEDIUMTYPE},
#else
  {"EMEDIUMTYPE", 0},
#endif
#ifdef EMFILE
  {"EMFILE", EMFILE},
#else
  {"EMFILE", 0},
#endif
#ifdef EMLINK
  {"EMLINK", EMLINK},
#else
  {"EMLINK", 0},
#endif
#ifdef EMSGSIZE
  {"EMSGSIZE", EMSGSIZE},
#else
  {"EMSGSIZE", 0},
#endif
#ifdef EMULTIHOP
  {"EMULTIHOP", EMULTIHOP},
#else
  {"EMULTIHOP", 0},
#endif
#ifdef ENAMETOOLONG
  {"ENAMETOOLONG", ENAMETOOLONG},
#else
  {"ENAMETOOLONG", 0},
#endif
#ifdef ENAVAIL
  {"ENAVAIL", ENAVAIL},
#else
  {"ENAVAIL", 0},
#endif
#ifdef ENEEDAUTH
  {"ENEEDAUTH", ENEEDAUTH},
#else
  {"ENEEDAUTH", 0},
#endif
#ifdef ENETDOWN
  {"ENETDOWN", ENETDOWN},
#else
  {"ENETDOWN", 0},
#endif
#ifdef ENETRESET
  {"ENETRESET", ENETRESET},
#else
  {"ENETRESET", 0},
#endif
#ifdef ENETUNREACH
  {"ENETUNREACH", ENETUNREACH},
#else
  {"ENETUNREACH", 0},
#endif
#ifdef ENFILE
  {"ENFILE", ENFILE},
#else
  {"ENFILE", 0},
#endif
#ifdef ENOANO
  {"ENOANO", ENOANO},
#else
  {"ENOANO", 0},
#endif
#ifdef ENOATTR
  {"ENOATTR", ENOATTR},
#else
  {"ENOATTR", 0},
#endif
#ifdef ENOBUFS
  {"ENOBUFS", ENOBUFS},
#else
  {"ENOBUFS", 0},
#endif
#ifdef ENOCSI
  {"ENOCSI", ENOCSI},
#else
  {"ENOCSI", 0},
#endif
#ifdef ENODATA
  {"ENODATA", ENODATA},
#else
  {"ENODATA", 0},
#endif
#ifdef ENODEV
  {"ENODEV", ENODEV},
#else
  {"ENODEV", 0},
#endif
#ifdef ENOENT
  {"ENOENT", ENOENT},
#else
  {"ENOENT", 0},
#endif
#ifdef ENOEXEC
  {"ENOEXEC", ENOEXEC},
#else
  {"ENOEXEC", 0},
#endif
#ifdef ENOKEY
  {"ENOKEY", ENOKEY},
#else
  {"ENOKEY", 0},
#endif
#ifdef ENOLCK
  {"ENOLCK", ENOLCK},
#else
  {"ENOLCK", 0},
#endif
#ifdef ENOLINK
  {"ENOLINK", ENOLINK},
#else
  {"ENOLINK", 0},
#endif
#ifdef ENOMEDIUM
  {"ENOMEDIUM", ENOMEDIUM},
#else
  {"ENOMEDIUM", 0},
#endif
#ifdef ENOMEM
  {"ENOMEM", ENOMEM},
#else
  {"ENOMEM", 0},
#endif
#ifdef ENOMSG
  {"ENOMSG", ENOMSG},
#else
  {"ENOMSG", 0},
#endif
#ifdef ENONET
  {"ENONET", ENONET},
#else
  {"ENONET", 0},
#endif
#ifdef ENOPKG
  {"ENOPKG", ENOPKG},
#else
  {"ENOPKG", 0},
#endif
#ifdef ENOPOLICY
  {"ENOPOLICY", ENOPOLICY},
#else
  {"ENOPOLICY", 0},
#endif
#ifdef ENOPROTOOPT
  {"ENOPROTOOPT", ENOPROTOOPT},
#else
  {"ENOPROTOOPT", 0},
#endif
#ifdef ENOSPC
  {"ENOSPC", ENOSPC},
#else
  {"ENOSPC", 0},
#endif
#ifdef ENOSR
  {"ENOSR", ENOSR},
#else
  {"ENOSR", 0},
#endif
#ifdef ENOSTR
  {"ENOSTR", ENOSTR},
#else
  {"ENOSTR", 0},
#endif
#ifdef ENOSYS
  {"ENOSYS", ENOSYS},
#else
  {"ENOSYS", 0},
#endif
#ifdef ENOTBLK
  {"ENOTBLK", ENOTBLK},
#else
  {"ENOTBLK", 0},
#endif
#ifdef ENOTCAPABLE
  {"ENOTCAPABLE", ENOTCAPABLE},
#else
  {"ENOTCAPABLE", 0},
#endif
#ifdef ENOTCONN
  {"ENOTCONN", ENOTCONN},
#else
  {"ENOTCONN", 0},
#endif
#ifdef ENOTDIR
  {"ENOTDIR", ENOTDIR},
#else
  {"ENOTDIR", 0},
#endif
#ifdef ENOTEMPTY
  {"ENOTEMPTY", ENOTEMPTY},
#else
  {"ENOTEMPTY", 0},
#endif
#ifdef ENOTNAM
  {"ENOTNAM", ENOTNAM},
#else
  {"ENOTNAM", 0},
#endif
#ifdef ENOTRECOVERABLE
  {"ENOTRECOVERABLE", ENOTRECOVERABLE},
#else
  {"ENOTRECOVERABLE", 0},
#endif
#ifdef ENOTSOCK
  {"ENOTSOCK", ENOTSOCK},
#else
  {"ENOTSOCK", 0},
#endif
#ifdef ENOTSUP
  {"ENOTSUP", ENOTSUP},
#else
  {"ENOTSUP", 0},
#endif
#ifdef ENOTTY
  {"ENOTTY", ENOTTY},
#else
  {"ENOTTY", 0},
#endif
#ifdef ENOTUNIQ
  {"ENOTUNIQ", ENOTUNIQ},
#else
  {"ENOTUNIQ", 0},
#endif
#ifdef ENXIO
  {"ENXIO", ENXIO},
#else
  {"ENXIO", 0},
#endif
#ifdef EOPNOTSUPP
  {"EOPNOTSUPP", EOPNOTSUPP},
#else
  {"EOPNOTSUPP", 0},
#endif
#ifdef EOVERFLOW
  {"EOVERFLOW", EOVERFLOW},
#else
  {"EOVERFLOW", 0},
#endif
#ifdef EOWNERDEAD
  {"EOWNERDEAD", EOWNERDEAD},
#else
  {"EOWNERDEAD", 0},
#endif
#ifdef EPERM
  {"EPERM", EPERM},
#else
  {"EPERM", 0},
#endif
#ifdef EPFNOSUPPORT
  {"EPFNOSUPPORT", EPFNOSUPPORT},
#else
  {"EPFNOSUPPORT", 0},
#endif
#ifdef EPIPE
  {"EPIPE", EPIPE},
#else
  {"EPIPE", 0},
#endif
#ifdef EPROCLIM
  {"EPROCLIM", EPROCLIM},
#else
  {"EPROCLIM", 0},
#endif
#ifdef EPROCUNAVAIL
  {"EPROCUNAVAIL", EPROCUNAVAIL},
#else
  {"EPROCUNAVAIL", 0},
#endif
#ifdef EPROGMISMATCH
  {"EPROGMISMATCH", EPROGMISMATCH},
#else
  {"EPROGMISMATCH", 0},
#endif
#ifdef EPROGUNAVAIL
  {"EPROGUNAVAIL", EPROGUNAVAIL},
#else
  {"EPROGUNAVAIL", 0},
#endif
#ifdef EPROTO
  {"EPROTO", EPROTO},
#else
  {"EPROTO", 0},
#endif
#ifdef EPROTONOSUPPORT
  {"EPROTONOSUPPORT", EPROTONOSUPPORT},
#else
  {"EPROTONOSUPPORT", 0},
#endif
#ifdef EPROTOTYPE
  {"EPROTOTYPE", EPROTOTYPE},
#else
  {"EPROTOTYPE", 0},
#endif
#ifdef EPWROFF
  {"EPWROFF", EPWROFF},
#else
  {"EPWROFF", 0},
#endif
#ifdef EQFULL
  {"EQFULL", EQFULL},
#else
  {"EQFULL", 0},
#endif
#ifdef ERANGE
  {"ERANGE", ERANGE},
#else
  {"ERANGE", 0},
#endif
#ifdef EREMCHG
  {"EREMCHG", EREMCHG},
#else
  {"EREMCHG", 0},
#endif
#ifdef EREMOTE
  {"EREMOTE", EREMOTE},
#else
  {"EREMOTE", 0},
#endif
#ifdef EREMOTEIO
  {"EREMOTEIO", EREMOTEIO},
#else
  {"EREMOTEIO", 0},
#endif
#ifdef ERESTART
  {"ERESTART", ERESTART},
#else
  {"ERESTART", 0},
#endif
#ifdef ERFKILL
  {"ERFKILL", ERFKILL},
#else
  {"ERFKILL", 0},
#endif
#ifdef EROFS
  {"EROFS", EROFS},
#else
  {"EROFS", 0},
#endif
#ifdef ERPCMISMATCH
  {"ERPCMISMATCH", ERPCMISMATCH},
#else
  {"ERPCMISMATCH", 0},
#endif
#ifdef ESHLIBVERS
  {"ESHLIBVERS", ESHLIBVERS},
#else
  {"ESHLIBVERS", 0},
#endif
#ifdef ESHUTDOWN
  {"ESHUTDOWN", ESHUTDOWN},
#else
  {"ESHUTDOWN", 0},
#endif
#ifdef ESOCKTNOSUPPORT
  {"ESOCKTNOSUPPORT", ESOCKTNOSUPPORT},
#else
  {"ESOCKTNOSUPPORT", 0},
#endif
#ifdef ESPIPE
  {"ESPIPE", ESPIPE},
#else
  {"ESPIPE", 0},
#endif
#ifdef ESRCH
  {"ESRCH", ESRCH},
#else
  {"ESRCH", 0},
#endif
#ifdef ESRMNT
  {"ESRMNT", ESRMNT},
#else
  {"ESRMNT", 0},
#endif
#ifdef ESTALE
  {"ESTALE", ESTALE},
#else
  {"ESTALE", 0},
#endif
#ifdef ESTRPIPE
  {"ESTRPIPE", ESTRPIPE},
#else
  {"ESTRPIPE", 0},
#endif
#ifdef ETIME
  {"ETIME", ETIME},
#else
  {"ETIME", 0},
#endif
#ifdef ETIMEDOUT
  {"ETIMEDOUT", ETIMEDOUT},
#else
  {"ETIMEDOUT", 0},
#endif
#ifdef ETOOMANYREFS
  {"ETOOMANYREFS", ETOOMANYREFS},
#else
  {"ETOOMANYREFS", 0},
#endif
#ifdef ETXTBSY
  {"ETXTBSY", ETXTBSY},
#else
  {"ETXTBSY", 0},
#endif
#ifdef EUCLEAN
  {"EUCLEAN", EUCLEAN},
#else
  {"EUCLEAN", 0},
#endif
#ifdef EUNATCH
  {"EUNATCH", EUNATCH},
#else
  {"EUNATCH", 0},
#endif
#ifdef EUSERS
  {"EUSERS", EUSERS},
#else
  {"EUSERS", 0},
#endif
#ifdef EWOULDBLOCK
  {"EWOULDBLOCK", EWOULDBLOCK},
#else
  {"EWOULDBLOCK", 0},
#endif
#ifdef EXDEV
  {"EXDEV", EXDEV},
#else
  {"EXDEV", 0},
#endif
#ifdef EXFULL
  {"EXFULL", EXFULL},
#else
  {"EXFULL", 0},
#endif
};

static int64_t give(const char *s, unsigned char *out, size_t cap) {
  size_t n = strlen(s);
  memcpy(out, s, n < cap ? n : cap);
  return (int64_t)n;
}

/* The name and number of the i-th error, or -1 after the last. */
int64_t bor_errno_name(uint64_t i, int32_t *n, unsigned char *out, size_t cap) {
  if (i >= sizeof errors / sizeof *errors) return -1;
  *n = errors[i].n;
  return give(errors[i].name, out, cap);
}

int64_t bor_strerror(int32_t n, unsigned char *out, size_t cap) { return give(strerror(n), out, cap); }

/* ---------- files that are open ---------- */

/* What a descriptor is, which decides how to wait for it: 0 a file, which never blocks; 1 a pipe; 2 a socket; 3 a
   terminal or another device. Its open flags go in `flags`. */
int64_t bor_fd_kind(int32_t fd, int32_t *flags) {
  struct stat st;
  int f = fcntl(fd, F_GETFL);
  if (f < 0) return -errno;
  *flags = f;
  if (fstat(fd, &st) < 0) return -errno;
  return S_ISFIFO(st.st_mode) ? 1 : S_ISSOCK(st.st_mode) ? 2 : S_ISCHR(st.st_mode) ? 3 : 0;
}

/* Standard descriptors are inherited by programs we start, others are not. */
int bor_fix_cloexec(int fd) {
  if (fd < 0) return -errno;
  int f = fcntl(fd, F_GETFD), g = fd <= 2 ? f & ~FD_CLOEXEC : f | FD_CLOEXEC;
  if (f != g) fcntl(fd, F_SETFD, g);
  return fd;
}

int64_t bor_open(const unsigned char *p, size_t n, int32_t flags, uint32_t mode) {
  PATH(path, p, n);
  int fd = open(path, flags | O_CLOEXEC, mode);
  if (fd < 0) return -errno;
  return fd <= 2 ? bor_fix_cloexec(fd) : fd;
}
int64_t bor_is_fifo(const unsigned char *p, size_t n) {
  PATH(path, p, n);
  struct stat st;
  return stat(path, &st) == 0 && S_ISFIFO(st.st_mode);
}
int64_t bor_close(int32_t fd) { return close(fd) < 0 ? -errno : 0; }
int64_t bor_dup(int32_t fd) { return bor_fix_cloexec(fcntl(fd, F_DUPFD_CLOEXEC, 3)); }
int64_t bor_dup2(int32_t from, int32_t to) {
  if (from != to && dup2(from, to) < 0) return -errno;
  return bor_fix_cloexec(to);
}
/* Close-on-exec: `on` below 0 only asks. */
int64_t bor_cloexec(int32_t fd, int32_t on) {
  int f = fcntl(fd, F_GETFD);
  if (f < 0) return -errno;
  if (on < 0) return (f & FD_CLOEXEC) != 0;
  int g = on ? f | FD_CLOEXEC : f & ~FD_CLOEXEC;
  return f != g && fcntl(fd, F_SETFD, g) < 0 ? -errno : 0;
}
int32_t bor_is_free(int32_t flags) { return (flags & O_NONBLOCK) != 0; }
int64_t bor_getpid(void) { return getpid(); }
int64_t bor_nonblock(int32_t fd, int32_t on) {
  int f = fcntl(fd, F_GETFL);
  if (f < 0) return -errno;
  int g = on ? f | O_NONBLOCK : f & ~O_NONBLOCK;
  return f != g && fcntl(fd, F_SETFL, g) < 0 ? -errno : 0;
}
int64_t bor_pipe(int32_t *r, int32_t *w) {
  int p[2];
#if defined(__linux__)
  if (pipe2(p, O_CLOEXEC | O_NONBLOCK) < 0) return -errno;
#else
  if (pipe(p) < 0) return -errno;
  for (int i = 0; i < 2; i++) fcntl(p[i], F_SETFL, O_NONBLOCK);
#endif
  for (int i = 0; i < 2; i++) {
    /* Never one of the standard three, which programs we start would inherit. */
    if (p[i] <= 2) {
      int q = fcntl(p[i], F_DUPFD_CLOEXEC, 3), e = errno;
      if (q < 0) { close(p[0]); close(p[1]); return -e; }
      close(p[i]);
      p[i] = q;
    }
    fcntl(p[i], F_SETFD, FD_CLOEXEC);
  }
  *r = p[0];
  *w = p[1];
  return 0;
}

/* A call that would block gives BOR_AGAIN and one a signal stopped BOR_INTR, whatever their numbers are here. */
#define BOR_AGAIN -1000000
#define BOR_INTR -1000001
static int64_t done(ssize_t r) {
  if (r >= 0) return r;
  return errno == EAGAIN || errno == EWOULDBLOCK ? BOR_AGAIN : errno == EINTR ? BOR_INTR : -errno;
}
/* `kind` is what bor_fd_kind said. A socket is used without waiting even when it is in blocking mode. */
int64_t bor_read(int32_t fd, unsigned char *b, size_t cap, uint64_t at, uint64_t n, int32_t kind) {
  if (at > cap) at = cap;
  if (n > cap - at) n = cap - at;
  return done(kind == 2 ? recv(fd, b + at, n, MSG_DONTWAIT) : read(fd, b + at, n));
}
/* Writes two pieces as one, no more than `max` bytes of them unless that is 0. */
int64_t bor_write(int32_t fd, const unsigned char *a, size_t an, const unsigned char *b, size_t bn, uint64_t max, int32_t kind) {
  struct iovec v[2];
  if (max && an > max) an = max;
  if (max && bn > max - an) bn = max - an;
  if (an + bn > 0x7ffff000) bn = 0x7ffff000 - (an > 0x7ffff000 ? (an = 0x7ffff000) : an);
  if (kind != 2) {
    if (an == 0) return done(write(fd, b, bn));
    v[0].iov_base = (void *)a; v[0].iov_len = an;
    v[1].iov_base = (void *)b; v[1].iov_len = bn;
    return done(writev(fd, v, bn ? 2 : 1));
  }
  struct msghdr m;
  memset(&m, 0, sizeof m);
  v[0].iov_base = (void *)a; v[0].iov_len = an;
  v[1].iov_base = (void *)b; v[1].iov_len = bn;
  m.msg_iov = v; m.msg_iovlen = 2;
  return done(sendmsg(fd, &m, MSG_DONTWAIT));
}
/* The errno names the engine itself tells apart: 0 EAGAIN, 1 EPIPE, 2 EINVAL, 3 ESPIPE, 4 EINTR, 5 EINPROGRESS, 6 ECHILD, 7 ENOENT,
   8 EEXIST, 9 ENOTDIR, 10 ENOTEMPTY, 11 EISDIR, 12 ENOEXEC, 13 EACCES, 14 ELOOP. */
int64_t bor_errno_of(int32_t i) {
  static const int n[] = {EAGAIN, EPIPE, EINVAL, ESPIPE, EINTR, EINPROGRESS, ECHILD, ENOENT, EEXIST, ENOTDIR, ENOTEMPTY, EISDIR, ENOEXEC, EACCES, ELOOP, ENOSYS};
  return n[i];
}

/* Open flags from the bits that Ruby's own modes use, and back. */
enum { M_READ = 1, M_WRITE = 2, M_APPEND = 64, M_CREATE = 128, M_EXCL = 1024, M_TRUNC = 2048 };
int32_t bor_oflags(uint32_t m) {
  int f = (m & 3) == 3 ? O_RDWR : m & M_WRITE ? O_WRONLY : O_RDONLY;
  return f | (m & M_APPEND ? O_APPEND : 0) | (m & M_TRUNC ? O_TRUNC : 0) | (m & M_CREATE ? O_CREAT : 0) | (m & M_EXCL ? O_EXCL : 0);
}
uint32_t bor_fmode(int32_t f) {
  uint32_t m = (f & O_ACCMODE) == O_RDWR ? 3 : (f & O_ACCMODE) == O_WRONLY ? M_WRITE : (f & O_ACCMODE) == O_RDONLY ? M_READ : 0;
  return m | (f & O_APPEND ? M_APPEND : 0) | (f & O_TRUNC ? M_TRUNC : 0) | (f & O_CREAT ? M_CREATE : 0) | (f & O_EXCL ? M_EXCL : 0);
}
/* Whether a file opened with these flags has no name. */
int32_t bor_unnamed(int32_t f) {
#ifdef O_TMPFILE
  return (f & O_TMPFILE) == O_TMPFILE;
#else
  (void)f;
  return 0;
#endif
}
int64_t bor_shutdown(int32_t fd, int32_t how) { return shutdown(fd, how) < 0 ? -errno : 0; }
int64_t bor_pread(int32_t fd, unsigned char *b, size_t n, int64_t at) { ssize_t r = pread(fd, b, n, at); return r < 0 ? -errno : r; }
int64_t bor_pwrite(int32_t fd, const unsigned char *b, size_t n, int64_t at) { ssize_t r = pwrite(fd, b, n, at); return r < 0 ? -errno : r; }
int64_t bor_seek(int32_t fd, int64_t at, int32_t from) { off_t r = lseek(fd, at, from); return r < 0 ? -errno : r; }
int64_t bor_isatty(int32_t fd) { return isatty(fd); }
int64_t bor_fsync(int32_t fd, int32_t data) {
#if defined(__APPLE__)
  (void)data;
  return fsync(fd) < 0 ? -errno : 0;
#else
  return (data ? fdatasync(fd) : fsync(fd)) < 0 ? -errno : 0;
#endif
}
/* fcntl and ioctl with a number, or with bytes that the call may change. */
int64_t bor_fcntl(int32_t fd, int32_t cmd, int64_t arg) { int r = fcntl(fd, cmd, (long)arg); return r < 0 ? -errno : r; }
int64_t bor_fcntl_bytes(int32_t fd, int32_t cmd, unsigned char *b) { int r = fcntl(fd, cmd, b); return r < 0 ? -errno : r; }
int64_t bor_ioctl(int32_t fd, uint64_t cmd, int64_t arg) { int r = ioctl(fd, cmd, (long)arg); return r < 0 ? -errno : r; }
int64_t bor_ioctl_bytes(int32_t fd, uint64_t cmd, unsigned char *b) { int r = ioctl(fd, cmd, b); return r < 0 ? -errno : r; }
int64_t bor_unread(int32_t fd) { int n = 0; return ioctl(fd, FIONREAD, &n) < 0 ? -errno : n; }
int64_t bor_advise(int32_t fd, int64_t at, int64_t len, int32_t how) {
#if defined(__linux__)
  return posix_fadvise(fd, at, len, how);
#else
  (void)fd; (void)at; (void)len; (void)how;
  return 0;
#endif
}

/* Copies between two descriptors inside the kernel, where it can. -ENOSYS says to copy by hand. `at` below 0 means from
   where the file is. */
int64_t bor_copy(int32_t in, int32_t out, int64_t at, uint64_t n) {
#if defined(__linux__)
  off_t off = at;
  if (n > 0x7ffff000) n = 0x7ffff000;
  ssize_t r = copy_file_range(in, at < 0 ? 0 : &off, out, 0, n, 0);
  /* 0 may also mean a file whose size the kernel does not know, such as those in /proc. */
  if (r > 0) return r;
  if (r < 0 && errno != EXDEV && errno != EINVAL && errno != ENOSYS && errno != EBADF && errno != EPERM && errno != EOPNOTSUPP && errno != ETXTBSY) return -errno;
  r = sendfile(out, in, at < 0 ? 0 : &off, n);
  if (r > 0) return r;
  if (r < 0 && errno != EINVAL && errno != ENOSYS && errno != EOPNOTSUPP && errno != EOVERFLOW) return -errno;
#else
  (void)in; (void)out; (void)at; (void)n;
#endif
  return -ENOSYS;
}

/* ---------- terminals ---------- */

int64_t bor_winsize(int32_t fd, int32_t *rows, int32_t *cols, int32_t *x, int32_t *y, int32_t set) {
  struct winsize w;
  if (set) {
    w.ws_row = (unsigned short)*rows; w.ws_col = (unsigned short)*cols; w.ws_xpixel = (unsigned short)*x; w.ws_ypixel = (unsigned short)*y;
    return ioctl(fd, TIOCSWINSZ, &w) < 0 ? -errno : 0;
  }
  if (ioctl(fd, TIOCGWINSZ, &w) < 0) return -errno;
  *rows = w.ws_row; *cols = w.ws_col; *x = w.ws_xpixel; *y = w.ws_ypixel;
  return 0;
}
/* A terminal's settings as bytes. Returns their size. */
int64_t bor_tty_get(int32_t fd, unsigned char *b, size_t cap) {
  struct termios t;
  if (tcgetattr(fd, &t) < 0) return -errno;
  if (cap < sizeof t) return -EINVAL;
  memcpy(b, &t, sizeof t);
  return sizeof t;
}
int64_t bor_tty_set(int32_t fd, const unsigned char *b, size_t n) {
  struct termios t;
  if (n != sizeof t) return -EINVAL;
  memcpy(&t, b, n);
  return tcsetattr(fd, TCSADRAIN, &t) < 0 ? -errno : 0;
}
/* Changes settings bytes as io/console does. what: 0 raw, 1 cooked, 2 cbreak, 3 echo off, 4 echo on. For raw, `min` and
   `time` in tenths of a second (below 0 keeps the default) and `intr` keeps the keys that send signals. */
void bor_tty_edit(unsigned char *b, size_t n, int32_t what, int32_t min, int32_t time, int32_t intr) {
  struct termios t;
  if (n != sizeof t) return;
  memcpy(&t, b, n);
  switch (what) {
    case 0:
      cfmakeraw(&t);
      t.c_lflag &= ~(ECHOE | ECHOK);
      if (min >= 0) t.c_cc[VMIN] = (cc_t)min;
      if (time >= 0) t.c_cc[VTIME] = (cc_t)time;
      if (intr) { t.c_iflag |= BRKINT; t.c_lflag |= ISIG; t.c_oflag |= OPOST; }
      break;
    case 1:
      t.c_iflag |= BRKINT | ISTRIP | ICRNL | IXON;
      t.c_oflag |= OPOST;
      t.c_lflag |= ECHO | ECHOE | ECHOK | ECHONL | ICANON | ISIG | IEXTEN;
      break;
    case 2: t.c_lflag &= ~(ICANON | ECHO); t.c_lflag |= ISIG; t.c_cc[VMIN] = 1; t.c_cc[VTIME] = 0; break;
    case 3: t.c_lflag &= ~(ECHO | ECHOE | ECHOK | ECHONL); break;
    case 4: t.c_lflag |= ECHO | ECHOE | ECHOK | ECHONL; break;
  }
  memcpy(b, &t, sizeof t);
}
int64_t bor_tty_echo(const unsigned char *b, size_t n) {
  struct termios t;
  if (n != sizeof t) return 0;
  memcpy(&t, b, n);
  return (t.c_lflag & (ECHO | ECHONL)) != 0;
}
int64_t bor_tty_flush(int32_t fd, int32_t which) { return tcflush(fd, which == 0 ? TCIFLUSH : which == 1 ? TCOFLUSH : TCIOFLUSH) < 0 ? -errno : 0; }

/* ---------- calls that cannot be polled ---------- */

/* Such a call runs on a thread of its own, which writes to a pipe when it is done, so that other Ruby threads go on. */
enum { JOB_WAITPID, JOB_FLOCK, JOB_FCNTL, JOB_OPEN, JOB_ADDRINFO, JOB_NAMEINFO, JOB_FSYNC };
typedef struct {
  int op, done[2];
  int64_t a, b, result;
  void *data, *out;
  pthread_t thread;
  atomic_int state; /* 0 running, 1 finished, 2 nobody waits any more */
} Job;

static void nothing(int sig) { (void)sig; }

static void *job_run(void *arg) {
  Job *j = arg;
  int64_t r = 0;
  switch (j->op) {
    case JOB_WAITPID: {
      /* Only look: the engine's own thread collects the child afterwards. */
      siginfo_t info;
      idtype_t type = j->a == -1 ? P_ALL : j->a > 0 ? P_PID : P_PGID;
      id_t id = j->a > 0 ? (id_t)j->a : j->a < -1 ? (id_t)-j->a : j->a == 0 ? (id_t)getpgrp() : 0;
      int how = WEXITED | WNOWAIT | (j->b & WUNTRACED ? WSTOPPED : 0) | (j->b & WCONTINUED ? WCONTINUED : 0);
      r = waitid(type, id, &info, how);
      break;
    }
    case JOB_FLOCK: r = flock((int)j->a, (int)j->b); break;
    case JOB_FCNTL: r = fcntl((int)j->a, (int)j->b, j->data); break;
    case JOB_OPEN: r = open(j->data, (int)j->a | O_CLOEXEC, (mode_t)j->b); break;
    case JOB_ADDRINFO: r = bor_job_addrinfo(j->data, &j->out); break;
    case JOB_NAMEINFO: r = bor_job_nameinfo(j->data); break;
    case JOB_FSYNC: r = bor_fsync((int)j->a, (int)j->b); break;
  }
  j->result = r < 0 && j->op != JOB_FSYNC && j->op != JOB_ADDRINFO && j->op != JOB_NAMEINFO ? -errno : r;
  if (atomic_exchange(&j->state, 1) == 2) {
    /* Given up: tidy up here. */
    if (j->op == JOB_ADDRINFO) bor_addrinfo_free((uint64_t)(uintptr_t)j->out);
    close(j->done[0]);
    close(j->done[1]);
    free(j->data);
    free(j);
    return 0;
  }
  ssize_t n = write(j->done[1], "!", 1);
  (void)n;
  return 0;
}

/* Starts a call and returns it, or -errno. `data` is copied; a path in it ends with NUL. */
int64_t bor_job_start(int32_t op, int64_t a, int64_t b, const unsigned char *data, size_t n, int32_t *fd) {
  Job *j = calloc(1, sizeof *j);
  if (!j) return -ENOMEM;
  j->op = op;
  j->a = a;
  j->b = b;
  j->data = malloc(n + 1);
  if (!j->data) { free(j); return -ENOMEM; }
  memcpy(j->data, data, n);
  ((char *)j->data)[n] = 0;
  int e = (int)bor_pipe(&j->done[0], &j->done[1]);
  if (e < 0) { free(j->data); free(j); return e; }
  static atomic_int ready;
  if (!atomic_exchange(&ready, 1)) {
    struct sigaction s;
    memset(&s, 0, sizeof s);
    s.sa_handler = nothing;
    sigaction(SIGVTALRM, &s, 0);
  }
  /* Signals are for the engine's own thread, but this one ends a call that is given up. */
  sigset_t all, old;
  sigfillset(&all);
  sigdelset(&all, SIGVTALRM);
  pthread_sigmask(SIG_SETMASK, &all, &old);
  e = pthread_create(&j->thread, 0, job_run, j);
  pthread_sigmask(SIG_SETMASK, &old, 0);
  if (e) { close(j->done[0]); close(j->done[1]); free(j->data); free(j); return -e; }
  *fd = j->done[0];
  return (int64_t)(intptr_t)j;
}

/* Ends a job that is done and gives its result; `out` is what it made. With `give_up` it need not be done. */
int64_t bor_job_end(int64_t job, int32_t give_up, uint64_t *out) {
  Job *j = (Job *)(intptr_t)job;
  if (give_up) {
    if (j->op == JOB_ADDRINFO || j->op == JOB_NAMEINFO) {
      /* These cannot be interrupted. The thread tidies up when it gets there. */
      pthread_t thread = j->thread;
      int was = 0;
      if (atomic_compare_exchange_strong(&j->state, &was, 2)) { pthread_detach(thread); return -EINTR; }
      pthread_join(thread, 0);
      if (j->op == JOB_ADDRINFO) bor_addrinfo_free((uint64_t)(uintptr_t)j->out);
      close(j->done[0]);
      close(j->done[1]);
      free(j->data);
      free(j);
      return -EINTR;
    }
    while (atomic_load(&j->state) == 0) {
      pthread_kill(j->thread, SIGVTALRM);
      struct timespec t = {0, 1000000};
      nanosleep(&t, 0);
    }
  }
  pthread_join(j->thread, 0);
  int64_t r = j->result;
  if (give_up && j->op == JOB_FLOCK && r == 0) flock((int)j->a, LOCK_UN);
  if (give_up && j->op == JOB_OPEN && r >= 0) close((int)r);
  *out = (uint64_t)(uintptr_t)j->out;
  close(j->done[0]);
  close(j->done[1]);
  free(j->data);
  free(j);
  return r;
}

/* A trap in the engine's own code is our rb_bug: its state may be half changed, so nothing goes on after it. The Blood
   runtime has printed what failed and where in the engine, and ends with _exit(101); this takes that call. It says what
   the report is and asks for it, and ends as CRuby's rb_bug does, by SIGABRT, so that a supervisor sees a crash and a core
   can be kept. Nothing registered with at_exit runs. Every other _exit (a child that could not exec, exit!) just exits. */
#include <sys/syscall.h>
extern int bor_quitting;
/* The runtime says what trapped with dprintf and gives no other sign of it. This takes that call too, to see whether the
   trap was the allocator's refusal, and prints as before. */
#include <stdarg.h>
#include <stdio.h>
static int bor_trap_no_memory;
int dprintf(int fd, const char *format, ...) {
  char text[1024];
  va_list args;
  va_start(args, format);
  int n = vsnprintf(text, sizeof text, format, args);
  va_end(args);
  if (n < 0) return n;
  size_t len = (size_t)n < sizeof text ? (size_t)n : sizeof text - 1;
  if (strstr(text, "blood trap: arena_out_of_memory") || strstr(text, "blood trap: host_memory_limit")) bor_trap_no_memory = 1;
  ssize_t w = write(fd, text, len);
  return w < 0 ? -1 : n;
}
void _exit(int code) {
  static int once;
  /* 101 is the runtime's status for a trap; the engine's own exits (exit!, a signal's default) go through bor_quit. */
  if (code == 101 && !once && !bor_quitting) {
    once = 1;
    /* Out of memory is not a fault of the engine: the process ends as CRuby does when it cannot even raise
       NoMemoryError, with the same line and status 1. */
    if (bor_trap_no_memory) {
      static const char full[] = "[FATAL] failed to allocate memory\n";
      ssize_t m = write(2, full, sizeof full - 1); (void)m;
      for (;;) syscall(SYS_exit_group, 1);
    }
    static const char say[] =
      "\n[BUG] the Blood engine stopped itself: the lines above say where, in the engine's own code.\n"
      "ruby 3.3.14 on Blood on Rails, engine built " __DATE__ " " __TIME__ "\n"
      "This is a fault of the engine, not of your program. Please report it with everything above:\n"
      "https://github.com/HarryMattocks/blood-on-rails/issues\n\n";
    ssize_t n = write(2, say, sizeof say - 1); (void)n;
    signal(SIGABRT, SIG_DFL);
    abort();
  }
  for (;;) syscall(SYS_exit_group, code);
}
