/* Starting programs, waiting for them, and what the system keeps about a process. Results below 0 are -errno. */
#define _GNU_SOURCE
#define _DARWIN_C_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <stdio.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>
#if defined(__linux__)
#include <malloc.h>
#include <sched.h>
#endif
#if defined(__APPLE__)
#include <crt_externs.h>
#define environ (*_NSGetEnviron())
#else
extern char **environ;
#endif
#include "os.h"

/* ---------- finding a program ---------- */

/* Where a program is: a name with a slash is a path already, else each directory of `path` is tried. -1 when nowhere.
   With `path` missing it is $PATH. After dln_find_exe_r. */
int64_t bor_find_exe(const unsigned char *p, size_t n, const unsigned char *path, size_t pn, int32_t given, unsigned char *out, size_t cap) {
  if (n >= PATH_MAX || n >= cap) return -1;
  if (n == 0) { out[0] = 0; }
  char name[PATH_MAX];
  memcpy(name, p, n);
  name[n] = 0;
  if (strchr(name, '/')) { memcpy(out, name, n); return (int64_t)n; }
  const char *dirs = given ? 0 : getenv("PATH");
  char *mine = 0;
  if (given) {
    if (!(mine = malloc(pn + 1))) return -1;
    memcpy(mine, path, pn);
    mine[pn] = 0;
    dirs = mine;
  }
  if (!dirs) dirs = "/usr/local/bin:/usr/ucb:/usr/bin:/bin:.";
  int64_t found = -1;
  for (const char *d = dirs;; d++) {
    const char *end = strchr(d, ':');
    if (!end) end = d + strlen(d);
    size_t len = (size_t)(end - d), at = 0;
    char full[PATH_MAX];
    const char *home = "";
    if (len && *d == '~' && (len == 1 || d[1] == '/')) { home = getenv("HOME"); if (!home) home = ""; d++; len--; }
    if (strlen(home) + len + n + 2 < sizeof full && strlen(home) + len + n + 2 < cap) {
      at = strlen(home);
      memcpy(full, home, at);
      memcpy(full + at, d, len);
      at += len;
      if (at && full[at - 1] != '/') full[at++] = '/';
      memcpy(full + at, name, n + 1);
      at += n;
      struct stat st;
      if (stat(full, &st) == 0 && S_ISREG(st.st_mode) && faccessat(AT_FDCWD, full, X_OK, AT_EACCESS) == 0) {
        memcpy(out, full, at);
        found = (int64_t)at;
        break;
      }
    }
    if (!*end) break;
    d = end;
  }
  free(mine);
  return found;
}

/* ---------- starting a program ---------- */

/* What to run and how, unpacked from the numbers and texts the engine gives (Process.__run in lib/82_process.rb). */
typedef struct {
  int64_t shell, group, mask, others, highest, uid, gid;
  int has_dir, has_env;
  const char *program, *dir, *sh;
  char **argv, **env;
  int limits, dups, closes, children;
  const int64_t *limit, *close_these, *child;
  int (*dup)[2];
} Plan;

/* What went wrong before the program ran. */
enum { AT_EXEC, AT_CHDIR, AT_DUP2, AT_DUP, AT_CLOSE, AT_SETPGID, AT_SETRLIMIT, AT_SETUID, AT_SETGID, AT_FCNTL };

static int fail_at(int32_t *where, int at) { *where = at; return errno; }

/* Redirect in an order that no source is overwritten before its last use. */
static int redirect(Plan *p, int32_t *where) {
  int extra = -1, left = p->dups;
  while (left > 0) {
    int moved = 0;
    for (int i = 0; i < p->dups; i++) {
      int from = p->dup[i][0], to = p->dup[i][1], used = 0;
      if (from < 0) continue;
      for (int k = 0; k < p->dups; k++) used |= p->dup[k][0] == to;
      if (used) continue;
      if (dup2(from, to) < 0) return fail_at(where, AT_DUP2);
      p->dup[i][0] = -1;
      left--;
      moved = 1;
    }
    if (moved) continue;
    /* Only rings are left, where each source is used once. */
    for (int i = 0; i < p->dups; i++) {
      int from = p->dup[i][0];
      if (from < 0) continue;
      if (from == p->dup[i][1]) {
        int f = fcntl(from, F_GETFD);
        if (f < 0 || fcntl(from, F_SETFD, f & ~FD_CLOEXEC) < 0) return fail_at(where, AT_FCNTL);
        p->dup[i][0] = -1;
        left--;
        break;
      }
      if (extra < 0) { if ((extra = fcntl(from, F_DUPFD_CLOEXEC, 3)) < 0) return fail_at(where, AT_DUP); }
      else if (dup2(from, extra) < 0) return fail_at(where, AT_DUP2);
      for (int k = 0; k < p->dups; k++) if (p->dup[k][0] == from) p->dup[k][0] = extra;
      break;
    }
  }
  if (extra >= 0) close(extra);
  return 0;
}

static void close_others(Plan *p) {
  int64_t top = sysconf(_SC_OPEN_MAX);
#if defined(__linux__) && defined(F_MAXFD)
  int max = fcntl(0, F_MAXFD);
  if (max > 0) top = max + 1;
#endif
  if (top < 0 || top > 65536) top = 65536;
  for (int fd = 3; fd < top; fd++) {
    int keep = 0;
    for (int i = 0; i < p->dups; i++) keep |= p->dup[i][1] == fd;
    for (int i = 0; i < p->children; i++) keep |= p->child[i * 2] == fd;
    if (keep) continue;
    int f = fcntl(fd, F_GETFD);
    if (f >= 0 && !(f & FD_CLOEXEC)) fcntl(fd, F_SETFD, f | FD_CLOEXEC);
  }
}

/* Applies the options and runs the program. Returns only when that fails. Used in a child that shares our memory, so it
   changes nothing but `p` and calls nothing that is not safe there. */
static int run_plan(Plan *p, int32_t *where) {
  *where = AT_EXEC;
  if (p->group >= 0 && setpgid(0, (pid_t)p->group) < 0) return fail_at(where, AT_SETPGID);
  for (int i = 0; i < p->limits; i++) {
    struct rlimit r = {(rlim_t)p->limit[i * 3 + 1], (rlim_t)p->limit[i * 3 + 2]};
    if (setrlimit((int)p->limit[i * 3], &r) < 0) return fail_at(where, AT_SETRLIMIT);
  }
  if (p->mask >= 0) umask((mode_t)p->mask);
  int e = redirect(p, where);
  if (e) return e;
  if (p->group == -2) {
    /* A session of its own on the terminal it now has. */
    setsid();
    ioctl(0, TIOCSCTTY, 0);
  }
  for (int i = 0; i < p->closes; i++) if (close((int)p->close_these[i]) < 0) return fail_at(where, AT_CLOSE);
  if (p->others) close_others(p);
  for (int i = 0; i < p->children; i++) {
    int to = (int)p->child[i * 2], from = (int)p->child[i * 2 + 1];
    if (to == from) { int f = fcntl(to, F_GETFD); if (f < 0 || fcntl(to, F_SETFD, f & ~FD_CLOEXEC) < 0) return fail_at(where, AT_DUP2); }
    else if (dup2(from, to) < 0) return fail_at(where, AT_DUP2);
  }
  if (p->has_dir && chdir(p->dir) < 0) return fail_at(where, AT_CHDIR);
  if (p->gid >= 0 && setgid((gid_t)p->gid) < 0) return fail_at(where, AT_SETGID);
  if (p->uid >= 0 && setuid((uid_t)p->uid) < 0) return fail_at(where, AT_SETUID);
  /* The standard three belong to whoever comes next as much as to us: they must block. */
  for (int fd = 0; fd < 3; fd++) {
    int f = fcntl(fd, F_GETFL);
    if (f >= 0 && f & O_NONBLOCK) fcntl(fd, F_SETFL, f & ~O_NONBLOCK);
  }
  if (!p->program) return ENOENT;
  char **env = p->has_env ? p->env : environ;
  /* argv[0] is spare, for a script without "#!". */
  execve(p->program, p->argv + 1, env);
  e = errno;
  if (e == ENOEXEC && !p->shell) {
    p->argv[1] = (char *)p->program;
    p->argv[0] = (char *)"sh";
    execve("/bin/sh", p->argv, env);
    e = ENOEXEC;
  }
  return e;
}

__attribute__((noinline)) static void in_child(Plan *p, int tell, const sigset_t *old) {
  struct sigaction a;
  for (int s = 1; s < NSIG; s++) {
    if (sigaction(s, 0, &a) < 0 || a.sa_handler == SIG_IGN || a.sa_handler == SIG_DFL) continue;
    a.sa_handler = SIG_DFL;
    a.sa_flags = 0;
    sigaction(s, &a, 0);
  }
  pthread_sigmask(SIG_SETMASK, old, 0);
  int32_t say[2];
  say[1] = run_plan(p, &say[0]);
  ssize_t n = write(tell, say, sizeof say);
  (void)n;
  _exit(127);
}

/* Runs a program: in our place, or as a child whose number this gives. When that fails `where` says at what.
   `pid` is the child's even then, once it has ended.
   nums: in place, shell, group, umask, close others, highest fd, uid, gid, has dir, has env, program found,
         argc, envc, limits, dups, closes, children, then those four lists.
   text: program, dir, arguments and environment, each ending with NUL. */
int64_t bor_run(const int64_t *nums, size_t n, const unsigned char *text, size_t size, int32_t *where, int64_t *child) {
  *where = AT_EXEC;
  *child = -1;
  if (n < 17 || size == 0 || text[size - 1]) return -EINVAL;
  Plan p = {.shell = nums[1], .group = nums[2], .mask = nums[3], .others = nums[4], .highest = nums[5], .uid = nums[6], .gid = nums[7],
            .has_dir = nums[8] != 0, .has_env = nums[9] != 0, .limits = (int)nums[13], .dups = (int)nums[14], .closes = (int)nums[15], .children = (int)nums[16]};
  size_t argc = (size_t)nums[11], envc = (size_t)nums[12];
  char **argv = malloc((argc + 2 + envc + 1) * sizeof *argv);
  int (*dups)[2] = malloc((size_t)(p.dups + 1) * sizeof *dups);
  if (!argv || !dups) { free(argv); free(dups); return -ENOMEM; }
  const char *at = (const char *)text;
  p.program = nums[10] ? at : 0; at += strlen(at) + 1;
  p.dir = at; at += strlen(at) + 1;
  p.argv = argv;
  argv[0] = (char *)"sh";
  for (size_t i = 0; i < argc; i++) { argv[i + 1] = (char *)at; at += strlen(at) + 1; }
  argv[argc + 1] = 0;
  p.env = argv + argc + 2;
  for (size_t i = 0; i < envc; i++) { p.env[i] = (char *)at; at += strlen(at) + 1; }
  p.env[envc] = 0;
  p.limit = nums + 17;
  const int64_t *pairs = p.limit + p.limits * 3;
  p.dup = dups;
  for (int i = 0; i < p.dups; i++) { dups[i][1] = (int)pairs[i * 2]; dups[i][0] = (int)pairs[i * 2 + 1]; }
  p.close_these = pairs + p.dups * 2;
  p.child = p.close_these + p.closes;
  if (nums[0]) {
    int e = run_plan(&p, where);
    free(argv);
    free(dups);
    return -e;
  }
  int tell[2];
  int e = (int)bor_pipe(&tell[0], &tell[1]);
  if (e < 0) { free(argv); free(dups); return e; }
  fcntl(tell[0], F_SETFL, 0);
  /* Out of the way of every file the options name. */
  if (tell[1] <= p.highest) {
    int up = fcntl(tell[1], F_DUPFD_CLOEXEC, (int)p.highest + 1);
    if (up >= 0) { close(tell[1]); tell[1] = up; }
  }
  sigset_t all, old;
  sigfillset(&all);
  pthread_sigmask(SIG_SETMASK, &all, &old);
  pid_t pid;
#if defined(__linux__)
  /* A child that shares our memory costs nothing to make, but must not while users change (vfork(2)). */
  int plain = p.uid >= 0 || p.gid >= 0 || getuid() != geteuid() || getgid() != getegid();
  pid = plain ? fork() : vfork();
#else
  pid = fork();
#endif
  if (pid == 0) in_child(&p, tell[1], &old);
  e = errno;
  pthread_sigmask(SIG_SETMASK, &old, 0);
  close(tell[1]);
  int64_t r = pid;
  if (pid < 0) r = -e;
  else {
    int32_t say[2];
    ssize_t got;
    do got = read(tell[0], say, sizeof say); while (got < 0 && errno == EINTR);
    if (got == sizeof say) {
      int st;
      while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
      *where = say[0];
      *child = pid;
      r = -say[1];
    }
  }
  close(tell[0]);
  free(argv);
  free(dups);
  return r;
}

int64_t bor_fork(void) { pid_t r = fork(); return r < 0 ? -errno : r; }
int64_t bor_waitpid(int64_t pid, int32_t flags, int32_t *status) { *status = 0; pid_t r = waitpid((pid_t)pid, status, flags); return r < 0 ? -errno : r; }
/* About a status: 0 stopped, 1 stop signal, 2 ended by a signal, 3 which, 4 exited, 5 with what, 6 left a core. */
int32_t bor_status(int32_t st, int32_t what) {
  switch (what) {
    case 0: return WIFSTOPPED(st) != 0;
    case 1: return WSTOPSIG(st);
    case 2: return WIFSIGNALED(st) != 0;
    case 3: return WTERMSIG(st);
    case 4: return WIFEXITED(st) != 0;
    case 5: return WEXITSTATUS(st);
    default: return WCOREDUMP(st) != 0;
  }
}

/* ---------- about processes ---------- */

/* Calls with up to three numbers: see Process in lib/82_process.rb. The answer is in `out`. */
int64_t bor_process(int32_t op, int64_t a, int64_t b, int64_t c, int64_t *out) {
  int64_t r = 0;
  errno = 0;
  switch (op) {
    case 0: r = getppid(); break;
    case 1: r = getpgrp(); break;
    case 2: r = setpgid(0, 0); break;
    case 3: r = getpgid((pid_t)a); break;
    case 4: r = setpgid((pid_t)a, (pid_t)b); break;
    case 5: r = getsid((pid_t)a); break;
    case 6: r = setsid(); break;
    case 7: *out = getpriority((int)a, (id_t)b); return errno ? -errno : 0;
    case 8: r = setpriority((int)a, (id_t)b, (int)c); break;
    case 9: r = kill((pid_t)a, (int)b); break;
    case 10: r = setuid((uid_t)a); break;
    case 11: r = setgid((gid_t)a); break;
    case 12: r = seteuid((uid_t)a); break;
    case 13: r = setegid((gid_t)a); break;
    case 14: r = setreuid((uid_t)a, (uid_t)b); break;
    case 15: r = setregid((gid_t)a, (gid_t)b); break;
#if defined(__linux__)
    case 16: r = setresuid((uid_t)a, (uid_t)b, (uid_t)c); break;
    case 17: r = setresgid((gid_t)a, (gid_t)b, (gid_t)c); break;
    case 18: { uid_t x, y, z; r = getresuid(&x, &y, &z); *out = z; return r < 0 ? -errno : 0; }
    case 19: { gid_t x, y, z; r = getresgid(&x, &y, &z); *out = z; return r < 0 ? -errno : 0; }
#endif
#if defined(__APPLE__)
    case 20: r = issetugid(); break;
    case 21: r = setruid((uid_t)a); break;
    case 22: r = setrgid((gid_t)a); break;
#endif
#if defined(__linux__)
    case 23: r = malloc_trim(0); break;
#endif
    /* Blood's runtime reports a crash for SIGTRAP: not when the program sends it to itself. */
    case 24: if (b && a == SIGTRAP) signal(SIGTRAP, SIG_DFL); r = raise((int)a); break;
    default: return -ENOSYS;
  }
  if (r < 0) return -errno;
  *out = r;
  return 0;
}
int64_t bor_rlimit(int32_t set, int64_t what, uint64_t *soft, uint64_t *hard) {
  struct rlimit r = {(rlim_t)*soft, (rlim_t)*hard};
  if ((set ? setrlimit((int)what, &r) : getrlimit((int)what, &r)) < 0) return -errno;
  *soft = r.rlim_cur;
  *hard = r.rlim_max;
  return 0;
}
/* The groups we are in: how many. */
int64_t bor_groups(int64_t *out, size_t cap) {
  int n = getgroups(0, 0);
  if (n < 0) return -errno;
  gid_t *g = malloc(((size_t)n + 1) * sizeof *g);
  if (!g) return -ENOMEM;
  n = getgroups(n, g);
  int e = errno;
  for (int i = 0; i < n && (size_t)i < cap; i++) out[i] = g[i];
  free(g);
  return n < 0 ? -e : n;
}
int64_t bor_set_groups(const int64_t *ids, size_t n) {
  gid_t *g = malloc((n + 1) * sizeof *g);
  if (!g) return -ENOMEM;
  for (size_t i = 0; i < n; i++) g[i] = (gid_t)ids[i];
#if defined(__APPLE__)
  int r = setgroups((int)n, g);
#else
  int r = setgroups(n, g);
#endif
  int e = errno;
  free(g);
  return r < 0 ? -e : 0;
}
int64_t bor_init_groups(const unsigned char *p, size_t n, int64_t gid) {
  PATH(user, p, n);
#if defined(__APPLE__)
  return initgroups(user, (int)gid) < 0 ? -errno : 0;
#else
  return initgroups(user, (gid_t)gid) < 0 ? -errno : 0;
#endif
}
/* Times used, in nanoseconds: our own user and system, then those of children. */
void bor_times(int64_t *out) {
  struct rusage u;
  for (int i = 0; i < 2; i++) {
    getrusage(i ? RUSAGE_CHILDREN : RUSAGE_SELF, &u);
    out[i * 2] = (int64_t)u.ru_utime.tv_sec * 1000000000 + u.ru_utime.tv_usec * 1000;
    out[i * 2 + 1] = (int64_t)u.ru_stime.tv_sec * 1000000000 + u.ru_stime.tv_usec * 1000;
  }
}
/* Point the standard three at /dev/null. */
void bor_use_null(void) {
  int fd = open("/dev/null", O_RDWR | O_CLOEXEC);
  if (fd < 0) return;
  for (int i = 0; i < 3; i++) dup2(fd, i);
  if (fd > 2) close(fd);
}

/* ---------- the name other programs see ---------- */

static char *title;
static size_t title_room, title_used;
/* The system puts the arguments and the environment one after the other: that is the room there is. */
__attribute__((constructor)) static void keep_args(int argc, char **argv, char **envp) {
  if (argc < 1 || !argv || !argv[0]) return;
  char *end = argv[0];
  for (int i = 0; i < argc; i++) if (argv[i] == end) end = argv[i] + strlen(argv[i]) + 1;
  title_used = (size_t)(end - argv[0]);
  title = argv[0];
  (void)envp;
  title_room = title_used;
}
/* The environment is moved away once, to use its room. */
static void take_room(void) {
  static int taken;
  if (taken || !title) return;
  taken = 1;
  char *end = title + title_room;
  size_t n = 0;
  int whole = 1;
  for (; environ[n]; n++) { if (environ[n] != end) { whole = 0; break; } end = environ[n] + strlen(environ[n]) + 1; }
  if (!whole) return;
  char **env = malloc((n + 1) * sizeof *env);
  if (!env) return;
  for (size_t i = 0; i < n; i++) if (!(env[i] = strdup(environ[i]))) return;
  env[n] = 0;
  environ = env;
  title_room = (size_t)(end - title);
}
void bor_title(const unsigned char *b, size_t n) {
  if (!title) return;
  take_room();
  if (title_room < 2) return;
  if (n > title_room - 1) n = title_room - 1;
  memcpy(title, b, n);
  memset(title + n, 0, (title_used > n ? title_used : n + 1) - n);
  title_used = n + 1;
}

/* ---------- users, groups and the system ---------- */

static size_t put(unsigned char *out, size_t cap, size_t at, const char *s) {
  size_t n = s ? strlen(s) : 0;
  if (at + n + 1 <= cap) { if (n) memcpy(out + at, s, n); out[at + n] = 0; }
  return at + n + 1;
}
/* One user as "name\0password\0gecos\0dir\0shell\0", with uid and gid in `ids`. How: 0 by number, 1 by name, 2 the next one,
   3 start again, 4 done. Gives the length, 0 when there is none. */
int64_t bor_passwd(int32_t how, int64_t id, const unsigned char *p, size_t n, unsigned char *out, size_t cap, int64_t *ids) {
  PATH(name, p, n);
  if (how == 3) { setpwent(); return 0; }
  if (how == 4) { endpwent(); return 0; }
  errno = 0;
  struct passwd *w = how == 0 ? getpwuid((uid_t)id) : how == 1 ? getpwnam(name) : getpwent();
  if (!w) return 0;
  size_t at = put(out, cap, 0, w->pw_name);
  at = put(out, cap, at, w->pw_passwd);
  at = put(out, cap, at, w->pw_gecos);
  at = put(out, cap, at, w->pw_dir);
  at = put(out, cap, at, w->pw_shell);
  ids[0] = w->pw_uid;
  ids[1] = w->pw_gid;
  return (int64_t)at;
}
/* One group as "name\0password\0member\0...", the same way. */
int64_t bor_group(int32_t how, int64_t id, const unsigned char *p, size_t n, unsigned char *out, size_t cap, int64_t *ids) {
  PATH(name, p, n);
  if (how == 3) { setgrent(); return 0; }
  if (how == 4) { endgrent(); return 0; }
  errno = 0;
  struct group *g = how == 0 ? getgrgid((gid_t)id) : how == 1 ? getgrnam(name) : getgrent();
  if (!g) return 0;
  size_t at = put(out, cap, 0, g->gr_name);
  at = put(out, cap, at, g->gr_passwd);
  for (char **m = g->gr_mem; m && *m; m++) at = put(out, cap, at, *m);
  ids[0] = g->gr_gid;
  return (int64_t)at;
}
int64_t bor_login(unsigned char *out, size_t cap) {
  const char *s = getlogin();
  if (!s) s = getenv("USER");
  return s ? (int64_t)put(out, cap, 0, s) - 1 : -1;
}
int64_t bor_uname(unsigned char *out, size_t cap) {
  struct utsname u;
  if (uname(&u) < 0) return -errno;
  size_t at = put(out, cap, 0, u.sysname);
  at = put(out, cap, at, u.nodename);
  at = put(out, cap, at, u.release);
  at = put(out, cap, at, u.version);
  return (int64_t)put(out, cap, at, u.machine);
}
int64_t bor_cpus(void) {
#if defined(__linux__)
  for (int max = CPU_SETSIZE; max <= 1 << 20; max *= 2) {
    cpu_set_t *s = CPU_ALLOC((size_t)max);
    size_t size = CPU_ALLOC_SIZE((size_t)max);
    if (!s) break;
    CPU_ZERO_S(size, s);
    int r = sched_getaffinity(0, size, s), n = r == 0 ? CPU_COUNT_S(size, s) : 0;
    CPU_FREE(s);
    if (r == 0) return n;
    if (errno != EINVAL) break;
  }
#endif
  return sysconf(_SC_NPROCESSORS_ONLN);
}
/* -1 when there is no limit. */
int64_t bor_sysconf(int32_t what, int64_t *out) { errno = 0; long r = sysconf(what); *out = r; return r == -1 && errno ? -errno : 0; }
int64_t bor_fpathconf(int32_t fd, int32_t what, int64_t *out) { errno = 0; long r = fpathconf(fd, what); *out = r; return r == -1 && errno ? -errno : 0; }
int64_t bor_confstr(int32_t what, unsigned char *out, size_t cap) { errno = 0; size_t n = confstr(what, (char *)out, cap); return n ? (int64_t)n : errno ? -errno : 0; }

/* ---------- constants ---------- */

static const struct constant processes[] = {
#ifdef WNOHANG
  K(WNOHANG, WNOHANG),
#endif
#ifdef WUNTRACED
  K(WUNTRACED, WUNTRACED),
#endif
  K(PRIO_PROCESS, PRIO_PROCESS), K(PRIO_PGRP, PRIO_PGRP), K(PRIO_USER, PRIO_USER),
#define MOST(x) (sizeof(rlim_t) == 8 && (uint64_t)(x) > INT64_MAX ? -1 : (int64_t)(x))
#ifdef RLIM_SAVED_MAX
  K(RLIM_SAVED_MAX, MOST(RLIM_SAVED_MAX)),
#endif
  K(RLIM_INFINITY, MOST(RLIM_INFINITY)),
#ifdef RLIM_SAVED_CUR
  K(RLIM_SAVED_CUR, MOST(RLIM_SAVED_CUR)),
#endif
#ifdef RLIMIT_AS
  K(RLIMIT_AS, RLIMIT_AS),
#endif
  K(RLIMIT_CORE, RLIMIT_CORE), K(RLIMIT_CPU, RLIMIT_CPU), K(RLIMIT_DATA, RLIMIT_DATA), K(RLIMIT_FSIZE, RLIMIT_FSIZE),
#ifdef RLIMIT_MEMLOCK
  K(RLIMIT_MEMLOCK, RLIMIT_MEMLOCK),
#endif
#ifdef RLIMIT_MSGQUEUE
  K(RLIMIT_MSGQUEUE, RLIMIT_MSGQUEUE),
#endif
  K(RLIMIT_NOFILE, RLIMIT_NOFILE),
#ifdef RLIMIT_NPROC
  K(RLIMIT_NPROC, RLIMIT_NPROC),
#endif
#ifdef RLIMIT_NICE
  K(RLIMIT_NICE, RLIMIT_NICE),
#endif
#ifdef RLIMIT_RSS
  K(RLIMIT_RSS, RLIMIT_RSS),
#endif
#ifdef RLIMIT_RTPRIO
  K(RLIMIT_RTPRIO, RLIMIT_RTPRIO),
#endif
#ifdef RLIMIT_RTTIME
  K(RLIMIT_RTTIME, RLIMIT_RTTIME),
#endif
#ifdef RLIMIT_SBSIZE
  K(RLIMIT_SBSIZE, RLIMIT_SBSIZE),
#endif
#ifdef RLIMIT_SIGPENDING
  K(RLIMIT_SIGPENDING, RLIMIT_SIGPENDING),
#endif
  K(RLIMIT_STACK, RLIMIT_STACK),
};
#define C(name) {#name, name}
static const struct constant fcntls[] = {
  C(F_DUPFD), C(F_GETFD), C(F_GETLK), C(F_SETFD), C(F_GETFL), C(F_SETFL), C(F_SETLK), C(F_SETLKW), C(FD_CLOEXEC), C(F_RDLCK), C(F_UNLCK), C(F_WRLCK),
#ifdef F_SETPIPE_SZ
  C(F_SETPIPE_SZ), C(F_GETPIPE_SZ),
#endif
  C(O_CREAT), C(O_EXCL), C(O_NOCTTY), C(O_TRUNC), C(O_APPEND), C(O_NONBLOCK), C(O_NDELAY), C(O_RDONLY), C(O_RDWR), C(O_WRONLY), C(O_ACCMODE),
#ifdef F_DUP2FD
  C(F_DUP2FD),
#endif
#ifdef F_DUP2FD_CLOEXEC
  C(F_DUP2FD_CLOEXEC),
#endif
};
static const struct constant limits_of_system[] = {
#include "os_etc.h"
};
const struct constant *bor_more_constants(int32_t table, size_t *n) {
  if (table == 1) { *n = sizeof processes / sizeof *processes; return processes; }
  if (table == 4) { *n = sizeof fcntls / sizeof *fcntls; return fcntls; }
  if (table == 3) { *n = sizeof limits_of_system / sizeof *limits_of_system; return limits_of_system; }
  return bor_socket_constants(table, n);
}

/* A system call by number. Where `at` is not below 0, the argument is that place in `text`. */
int64_t bor_syscall(int64_t number, const int64_t *args, size_t n, const int64_t *at, size_t many, unsigned char *text, size_t len) {
  int64_t a[7] = {0};
  (void)many;
  (void)len;
  for (size_t i = 0; i < n && i < 7; i++) a[i] = at[i] < 0 ? args[i] : (int64_t)(intptr_t)(text + at[i]);
#ifdef __APPLE__
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
  int r = syscall((int)number, a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
#pragma clang diagnostic pop
#else
  long r = syscall((long)number, a[0], a[1], a[2], a[3], a[4], a[5], a[6]);
#endif
  return r == -1 ? -(int64_t)errno : (int64_t)r;
}

/* A new terminal: both ends and its name. With `closed` nobody else may write to it. */
int64_t bor_terminal(int32_t closed, int32_t *main_end, int32_t *other, char *name, size_t cap) {
  int m = posix_openpt(O_RDWR | O_NOCTTY), s = -1;
  if (m < 0) return -(int64_t)errno;
  bor_fix_cloexec(m);
  const char *n;
  if (grantpt(m) < 0 || unlockpt(m) < 0 || !(n = ptsname(m)) || strlen(n) >= cap || (closed && chmod(n, 0600) < 0) || (s = open(n, O_RDWR | O_NOCTTY | O_CLOEXEC)) < 0) {
    int e = errno;
    close(m);
    return -(int64_t)e;
  }
  strcpy(name, n);
  *main_end = m;
  *other = s;
  return (int64_t)strlen(n);
}
