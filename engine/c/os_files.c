/* Calls about files by name, and directories. Results below 0 are -errno. */
#define _GNU_SOURCE
#define _DARWIN_C_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <pwd.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <sys/attr.h>
#include <sys/mount.h>
#include <sys/param.h>
#endif
#if defined(__linux__)
#include <sys/sysmacros.h>
#include <sys/xattr.h>
#endif
#include "os.h"

#if defined(__APPLE__)
#define NS(st, what) (st).st_##what##timespec
#else
#define NS(st, what) (st).st_##what##tim
#endif

static int64_t put_stat(const struct stat *st, int64_t *o) {
  o[0] = (int64_t)st->st_dev; o[1] = (int64_t)st->st_ino; o[2] = st->st_mode; o[3] = (int64_t)st->st_nlink; o[4] = st->st_uid; o[5] = st->st_gid;
  o[6] = (int64_t)st->st_rdev; o[7] = st->st_size; o[8] = st->st_blksize; o[9] = st->st_blocks;
  o[10] = NS(*st, a).tv_sec; o[11] = NS(*st, a).tv_nsec;
  o[12] = NS(*st, m).tv_sec; o[13] = NS(*st, m).tv_nsec;
  o[14] = NS(*st, c).tv_sec; o[15] = NS(*st, c).tv_nsec;
  o[16] = major(st->st_dev); o[17] = minor(st->st_dev); o[18] = major(st->st_rdev); o[19] = minor(st->st_rdev);
  return 0;
}
int64_t bor_stat(const unsigned char *p, size_t n, int32_t follow, int64_t *out) {
  PATH(path, p, n);
  struct stat st;
  return (follow ? stat(path, &st) : lstat(path, &st)) < 0 ? -errno : put_stat(&st, out);
}
int64_t bor_fstat(int32_t fd, int64_t *out) {
  struct stat st;
  return fstat(fd, &st) < 0 ? -errno : put_stat(&st, out);
}
/* When a file was made, where the system keeps that. `fd` is used when the path is empty. */
int64_t bor_birth(const unsigned char *p, size_t n, int32_t fd, int64_t *sec, int64_t *nsec) {
  PATH(path, p, n);
#if defined(__APPLE__)
  struct stat st;
  if ((n ? stat(path, &st) : fstat(fd, &st)) < 0) return -errno;
  *sec = st.st_birthtimespec.tv_sec;
  *nsec = st.st_birthtimespec.tv_nsec;
  return 0;
#elif defined(STATX_BTIME)
  struct statx st;
  if (statx(n ? AT_FDCWD : fd, path, n ? 0 : AT_EMPTY_PATH, STATX_BTIME, &st) < 0) return -errno;
  if (!(st.stx_mask & STATX_BTIME)) return -ENOSYS;
  *sec = st.stx_btime.tv_sec;
  *nsec = st.stx_btime.tv_nsec;
  return 0;
#else
  (void)path; (void)fd; (void)sec; (void)nsec;
  return -ENOSYS;
#endif
}

/* Calls that take one path and a number: 0 unlink, 1 rmdir, 2 mkdir, 3 mkfifo, 4 chmod, 5 lchmod, 6 chdir, 7 chroot,
   8 access, 9 access as the effective user, 10 truncate. */
int64_t bor_path_op(int32_t op, const unsigned char *p, size_t n, int64_t arg) {
  PATH(path, p, n);
  int r = 0;
  switch (op) {
    case 0: r = unlink(path); break;
    case 1: r = rmdir(path); break;
    case 2: r = mkdir(path, (mode_t)arg); break;
    case 3: r = mkfifo(path, (mode_t)arg); break;
    case 4: r = chmod(path, (mode_t)arg); break;
#if defined(__APPLE__)
    case 5: r = lchmod(path, (mode_t)arg); break;
#else
    case 5: return -ENOSYS;
#endif
    case 6: r = chdir(path); break;
    case 7: r = chroot(path); break;
    case 8: r = access(path, (int)arg); break;
    case 9: r = faccessat(AT_FDCWD, path, (int)arg, AT_EACCESS); break;
    case 10: r = truncate(path, arg); break;
  }
  return r < 0 ? -errno : 0;
}
/* The same for an open file: 4 chmod, 6 chdir, 10 truncate, 11 flock. */
int64_t bor_fd_op(int32_t op, int32_t fd, int64_t arg) {
  int r = op == 4 ? fchmod(fd, (mode_t)arg) : op == 6 ? fchdir(fd) : op == 10 ? ftruncate(fd, arg) : flock(fd, (int)arg);
  return r < 0 ? -errno : 0;
}
int64_t bor_chown(const unsigned char *p, size_t n, int32_t fd, int64_t uid, int64_t gid, int32_t follow) {
  PATH(path, p, n);
  int r = !n && fd >= 0 ? fchown(fd, (uid_t)uid, (gid_t)gid) : follow ? chown(path, (uid_t)uid, (gid_t)gid) : lchown(path, (uid_t)uid, (gid_t)gid);
  return r < 0 ? -errno : 0;
}
/* 0 rename, 1 link, 2 symlink. */
int64_t bor_two_paths(int32_t op, const unsigned char *a, size_t an, const unsigned char *b, size_t bn) {
  PATH(from, a, an);
  PATH(to, b, bn);
  int r = op == 0 ? rename(from, to) : op == 1 ? link(from, to) : symlink(from, to);
  return r < 0 ? -errno : 0;
}
int64_t bor_readlink(const unsigned char *p, size_t n, unsigned char *out, size_t cap) {
  PATH(path, p, n);
  ssize_t r = readlink(path, (char *)out, cap);
  return r < 0 ? -errno : r;
}
int64_t bor_getcwd(unsigned char *out, size_t cap) {
  if (!getcwd((char *)out, cap)) return -errno;
  return (int64_t)strlen((char *)out);
}
int64_t bor_realpath(const unsigned char *p, size_t n, unsigned char *out, size_t cap) {
  PATH(path, p, n);
  char *r = realpath(path, 0);
  if (!r) return -errno;
  size_t len = strlen(r);
  memcpy(out, r, len < cap ? len : cap);
  free(r);
  return (int64_t)len;
}
/* `now` sets both times to the present. */
int64_t bor_utimens(const unsigned char *p, size_t n, int64_t as, int64_t an, int64_t ms, int64_t mn, int32_t now, int32_t follow) {
  PATH(path, p, n);
  struct timespec t[2] = {{as, an}, {ms, mn}};
  return utimensat(AT_FDCWD, path, now ? 0 : t, follow ? 0 : AT_SYMLINK_NOFOLLOW) < 0 ? -errno : 0;
}
int64_t bor_umask(int64_t mask) {
  if (mask < 0) { mode_t old = umask(0); umask(old); return old; }
  return umask((mode_t)mask);
}

/* ---------- directories ---------- */

#define D(h) ((DIR *)(intptr_t)(h))
int64_t bor_opendir(const unsigned char *p, size_t n) {
  PATH(path, p, n);
  DIR *d = opendir(path);
  if (!d) return -errno;
  int f = fcntl(dirfd(d), F_GETFD);
  fcntl(dirfd(d), F_SETFD, f | FD_CLOEXEC);
  return (int64_t)(intptr_t)d;
}
int64_t bor_fdopendir(int32_t fd) { DIR *d = fdopendir(fd); return d ? (int64_t)(intptr_t)d : -errno; }
int64_t bor_closedir(int64_t d) { return closedir(D(d)) < 0 ? -errno : 0; }
int64_t bor_dirfd(int64_t d) { return dirfd(D(d)); }
int64_t bor_telldir(int64_t d) { return telldir(D(d)); }
void bor_seekdir(int64_t d, int64_t at) { seekdir(D(d), (long)at); }
void bor_rewinddir(int64_t d) { rewinddir(D(d)); }
/* The next name and its length, -1 at the end. `type`: 0 not known, 1 a directory, 2 a symbolic link, 3 anything else. */
int64_t bor_readdir(int64_t d, unsigned char *out, size_t cap, int32_t *type) {
  errno = 0;
  struct dirent *e = readdir(D(d));
  if (!e) return errno ? -errno - 1 : -1;
  size_t n = strlen(e->d_name);
  if (n > cap) n = cap;
  memcpy(out, e->d_name, n);
  *type = e->d_type == DT_UNKNOWN ? 0 : e->d_type == DT_DIR ? 1 : e->d_type == DT_LNK ? 2 : 3;
  return (int64_t)n;
}
/* The same from an open directory, or from where the program is when `fd` is below 0. An empty path is the directory itself. */
int64_t bor_stat_at(int32_t fd, const unsigned char *p, size_t n, int32_t follow, int64_t *out) {
  PATH(path, p, n);
  struct stat st;
  return fstatat(fd < 0 ? AT_FDCWD : fd, n ? path : ".", &st, follow ? 0 : AT_SYMLINK_NOFOLLOW) < 0 ? -errno : put_stat(&st, out);
}
int64_t bor_opendir_at(int32_t fd, const unsigned char *p, size_t n) {
  PATH(path, p, n);
  int f = openat(fd < 0 ? AT_FDCWD : fd, n ? path : ".", O_RDONLY | O_NONBLOCK | O_DIRECTORY | O_CLOEXEC);
  if (f < 0) return -errno;
  DIR *d = fdopendir(f);
  if (d) return (int64_t)(intptr_t)d;
  int e = errno;
  close(f);
  return -e;
}
/* Whether names in an open directory match without regard to case. */
int32_t bor_ignores_case(int64_t d) {
#if defined(__APPLE__)
  struct { u_int32_t length; vol_capabilities_attr_t cap; } __attribute__((aligned(4), packed)) b;
  struct attrlist al = {ATTR_BIT_MAP_COUNT, 0, 0, ATTR_VOL_INFO | ATTR_VOL_CAPABILITIES, 0, 0, 0};
  struct statfs fs;
  if (fstatfs(dirfd(D(d)), &fs) < 0 || getattrlist(fs.f_mntonname, &al, &b, sizeof b, FSOPT_NOFOLLOW) != 0) return 0;
  const int i = VOL_CAPABILITIES_FORMAT, bit = VOL_CAP_FMT_CASE_SENSITIVE;
  return (b.cap.valid[i] & bit) && !(b.cap.capabilities[i] & bit);
#else
  (void)d;
  return 0;
#endif
}
/* A file's own name as the disk has it, where that can differ from the one asked for; else 0. */
int64_t bor_real_name(const unsigned char *p, size_t n, unsigned char *out, size_t cap) {
#if defined(__APPLE__)
  PATH(path, p, n);
  struct { u_int32_t length; attrreference_t ref; char name[MAXPATHLEN * 3]; } __attribute__((aligned(4), packed)) b;
  struct attrlist al = {ATTR_BIT_MAP_COUNT, 0, ATTR_CMN_NAME, 0, 0, 0, 0};
  if (getattrlist(path, &al, &b, sizeof b, FSOPT_NOFOLLOW) != 0) return 0;
  size_t len = b.ref.attr_length ? b.ref.attr_length - 1 : 0;
  if (len > cap) return 0;
  memcpy(out, (char *)&b.ref + b.ref.attr_dataoffset, len);
  return (int64_t)len;
#else
  (void)p; (void)n; (void)out; (void)cap;
  return 0;
#endif
}

/* ---------- users and groups ---------- */

/* 0 real user, 1 effective user, 2 real group, 3 effective group. */
int64_t bor_id(int32_t which) { return which == 0 ? getuid() : which == 1 ? geteuid() : which == 2 ? getgid() : getegid(); }
int32_t bor_in_group(int64_t gid) {
  if ((int64_t)getgid() == gid || (int64_t)getegid() == gid) return 1;
  int n = getgroups(0, 0), found = 0;
  gid_t *g = n > 0 ? malloc((size_t)n * sizeof *g) : 0;
  if (!g) return 0;
  n = getgroups(n, g);
  for (int i = 0; i < n; i++) found |= (int64_t)g[i] == gid;
  free(g);
  return found;
}
/* A user's home directory; with no name $HOME, else what the user list says. Below 0 when there is none. */
int64_t bor_home(const unsigned char *p, size_t n, unsigned char *out, size_t cap) {
  PATH(user, p, n);
  const char *h = n ? 0 : getenv("HOME");
  if (!h) {
    struct passwd *w = n ? getpwnam(user) : 0;
    if (!n) {
      const char *login = getlogin();
      if (login) w = getpwnam(login);
      if (!w) w = getpwuid(getuid());
    }
    if (!w) return -1;
    h = w->pw_dir;
  }
  size_t len = strlen(h);
  if (len > cap) len = cap;
  memcpy(out, h, len);
  return (int64_t)len;
}

/* ---------- constants ---------- */

#ifndef O_BINARY
#define O_BINARY 0
#endif
#ifndef O_SHARE_DELETE
#define O_SHARE_DELETE 0
#endif
static const struct constant files[] = {
  K(RDONLY, O_RDONLY), K(WRONLY, O_WRONLY), K(RDWR, O_RDWR), K(APPEND, O_APPEND), K(CREAT, O_CREAT), K(EXCL, O_EXCL),
  K(NONBLOCK, O_NONBLOCK), K(TRUNC, O_TRUNC), K(NOCTTY, O_NOCTTY), K(BINARY, O_BINARY), K(SHARE_DELETE, O_SHARE_DELETE), K(SYNC, O_SYNC),
#ifdef O_DSYNC
  K(DSYNC, O_DSYNC),
#endif
#ifdef O_RSYNC
  K(RSYNC, O_RSYNC),
#endif
#ifdef O_NOFOLLOW
  K(NOFOLLOW, O_NOFOLLOW),
#endif
#ifdef O_NOATIME
  K(NOATIME, O_NOATIME),
#endif
#ifdef O_DIRECT
  K(DIRECT, O_DIRECT),
#endif
#ifdef O_TMPFILE
  K(TMPFILE, O_TMPFILE),
#endif
  K(LOCK_SH, LOCK_SH), K(LOCK_EX, LOCK_EX), K(LOCK_UN, LOCK_UN), K(LOCK_NB, LOCK_NB),
};
/* The i-th constant of a table: its name's length, or -1 past the end. */
int64_t bor_constant(int32_t table, uint64_t i, unsigned char *out, size_t cap, int64_t *value) {
  const struct constant *t = files;
  size_t n = sizeof files / sizeof *files;
  if (table != 0) t = bor_more_constants(table, &n);
  if (!t || i >= n) return -1;
  *value = t[i].value;
  size_t len = strlen(t[i].name);
  if (len > cap) len = cap;
  memcpy(out, t[i].name, len);
  return (int64_t)len;
}
