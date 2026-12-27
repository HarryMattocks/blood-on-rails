/* The system calls the engine makes. Results below 0 are -errno. Text comes as a pointer and a length, not NUL-ended. */
#define _GNU_SOURCE
#define _DARWIN_C_SOURCE
#include <errno.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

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
