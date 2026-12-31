// What the front asks of the system and of zlib: the listening socket, the two processes `bor server` keeps alive,
// and a gzip stream that can be flushed in the middle.
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef __linux__
#include <sys/prctl.h>
#else
#include <sys/event.h>
#endif
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include <zlib.h>

// ---------- the listening socket ----------

#ifndef __linux__
// Where there is no SOCK_NONBLOCK, SOCK_CLOEXEC, accept4 or pipe2 (macOS), a descriptor is given the flags after it is made.
static int flagged(int fd, int nonblock) {
  if (fd < 0) return fd;
  if (fcntl(fd, F_SETFD, FD_CLOEXEC) < 0 || (nonblock && fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) < 0)) { int e = errno; close(fd); errno = e; return -1; }
  return fd;
}
#endif
// A stream socket that is closed on exec, and does not block where asked.
static int stream(int domain, int nonblock) {
#ifdef __linux__
  return socket(domain, SOCK_STREAM | (nonblock ? SOCK_NONBLOCK : 0) | SOCK_CLOEXEC, 0);
#else
  int fd = flagged(socket(domain, SOCK_STREAM, 0), nonblock);
  // A write to a connection the other end has closed is an error here, as with MSG_NOSIGNAL, not a SIGPIPE.
  int one = 1; if (fd >= 0) setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
  return fd;
#endif
}

// Every address, IPv6 and IPv4 on one socket where the system has IPv6. Negative on failure.
int32_t bor_listen(int32_t port, int32_t loopback) {
  int one = 1, zero = 0;
  int fd = loopback ? -1 : stream(AF_INET6, 1);
  if (fd >= 0) {
    struct sockaddr_in6 a = {0};
    a.sin6_family = AF_INET6; a.sin6_port = htons((uint16_t)port); a.sin6_addr = in6addr_any;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    setsockopt(fd, IPPROTO_IPV6, IPV6_V6ONLY, &zero, sizeof zero);
    if (bind(fd, (struct sockaddr *)&a, sizeof a) == 0 && listen(fd, 1024) == 0) return fd;
    int e = errno; close(fd);
    if (e == EADDRINUSE || e == EACCES) { errno = e; return -1; }
  }
  fd = stream(AF_INET, 1);
  if (fd < 0) return -1;
  struct sockaddr_in a = {0};
  a.sin_family = AF_INET; a.sin_port = htons((uint16_t)port); a.sin_addr.s_addr = htonl(loopback ? INADDR_LOOPBACK : INADDR_ANY);
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
  if (bind(fd, (struct sockaddr *)&a, sizeof a) == 0 && listen(fd, 1024) == 0) return fd;
  int e = errno; close(fd); errno = e;
  return -1;
}

// The next connection, not blocking: its descriptor in the low half, the length of the other end's address, written to
// `addr` as text, in the high half. -1 when there is none now.
int64_t bor_accept(int32_t listener, uint8_t *addr, size_t cap) {
  struct sockaddr_storage s; socklen_t n = sizeof s;
#ifdef __linux__
  int fd = accept4(listener, (struct sockaddr *)&s, &n, SOCK_NONBLOCK | SOCK_CLOEXEC);
  if (fd < 0) return -1;
#else
  int fd = flagged(accept(listener, (struct sockaddr *)&s, &n), 1);
  if (fd < 0) return -1;
  { int one = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one); }
#endif
  int one = 1; setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
  char text[64] = "";
  if (s.ss_family == AF_INET) inet_ntop(AF_INET, &((struct sockaddr_in *)&s)->sin_addr, text, sizeof text);
  else if (s.ss_family == AF_INET6) {
    struct in6_addr *a = &((struct sockaddr_in6 *)&s)->sin6_addr;
    if (IN6_IS_ADDR_V4MAPPED(a)) inet_ntop(AF_INET, a->s6_addr + 12, text, sizeof text); else inet_ntop(AF_INET6, a, text, sizeof text);
  }
  size_t k = strlen(text); if (k > cap) k = cap;
  memcpy(addr, text, k);
  return ((int64_t)k << 32) | (int64_t)fd;
}

// 1 when the other end has closed or failed a connection nobody is reading, 0 while it is quiet and open.
int32_t bor_gone(int32_t fd) {
  char c;
  ssize_t n = recv(fd, &c, 1, MSG_PEEK | MSG_DONTWAIT);
  if (n == 0) return 1;
  if (n < 0) return errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR ? 0 : 1;
  return 2;
}

// 0 while a connection is still being made, 1 once it is made or has failed. Linux's connect_finish tells by itself.
int32_t bor_connected(int32_t fd) {
#ifdef __linux__
  (void)fd;
  return 1;
#else
  struct pollfd p = {fd, POLLOUT, 0};
  int n; do n = poll(&p, 1, 0); while (n < 0 && errno == EINTR);
  return n != 0;
#endif
}

void bor_nodelay(int32_t fd) { int one = 1; setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one); }

// ---------- gzip ----------

typedef struct { z_stream z; gz_header head; char comment[80]; uint8_t *out; size_t len, cap; int32_t level; } Gz;
// Making a compressor costs as much as compressing a small page, so each thread keeps the few it has done with.
static __thread Gz *gz_kept[8];
static __thread int gz_count;

void *bor_gz_new(int32_t level, const uint8_t *comment, size_t n) {
  Gz *g = 0;
  for (int i = gz_count - 1; i >= 0 && !g; i--) if (gz_kept[i]->level == level) { g = gz_kept[i]; gz_kept[i] = gz_kept[--gz_count]; }
  if (g) {
    g->len = 0;
    if (deflateReset(&g->z) != Z_OK || deflateSetHeader(&g->z, Z_NULL) != Z_OK) { deflateEnd(&g->z); free(g->out); free(g); g = 0; }
  }
  if (!g) {
    g = calloc(1, sizeof *g);
    if (!g) return 0;
    g->level = level;
    if (deflateInit2(&g->z, level, Z_DEFLATED, 15 + 16, 8, Z_DEFAULT_STRATEGY) != Z_OK) { free(g); return 0; }
  }
  if (n > 0) {
    if (n > sizeof g->comment - 1) n = sizeof g->comment - 1;
    memset(&g->head, 0, sizeof g->head); memset(g->comment, 0, sizeof g->comment);
    memcpy(g->comment, comment, n);
    g->head.comment = (Bytef *)g->comment; g->head.os = 255;
    deflateSetHeader(&g->z, &g->head);
  }
  return g;
}
// Compresses `in` and keeps the result until bor_gz_take. `flush`: 0 no, 1 so that the reader can decode all so far, 2 the end.
// Returns how much is waiting.
uint64_t bor_gz_push(void *p, const uint8_t *in, size_t n, int32_t flush) {
  Gz *g = p;
  g->z.next_in = (Bytef *)in; g->z.avail_in = (uInt)n;
  int how = flush == 2 ? Z_FINISH : flush == 1 ? Z_SYNC_FLUSH : Z_NO_FLUSH;
  for (;;) {
    if (g->cap - g->len < 16384) {
      size_t cap = g->cap ? g->cap * 2 : 32768; uint8_t *o = realloc(g->out, cap);
      if (!o) break;
      g->out = o; g->cap = cap;
    }
    g->z.next_out = g->out + g->len; g->z.avail_out = (uInt)(g->cap - g->len);
    int r = deflate(&g->z, how);
    g->len = g->cap - g->z.avail_out;
    if (r == Z_STREAM_END || r == Z_BUF_ERROR || r == Z_STREAM_ERROR) break;
    if (g->z.avail_in == 0 && g->z.avail_out > 0) break;
  }
  return g->len;
}
uint64_t bor_gz_take(void *p, uint8_t *to, size_t cap) {
  Gz *g = p; size_t n = g->len < cap ? g->len : cap;
  memcpy(to, g->out, n); memmove(g->out, g->out + n, g->len - n); g->len -= n;
  return n;
}
void bor_gz_free(void *p) {
  Gz *g = p; if (!g) return;
  if (g->cap <= 262144 && gz_count < 8) { gz_kept[gz_count++] = g; return; }
  deflateEnd(&g->z); free(g->out); free(g);
}

// ---------- files ----------

// Size and time of change (seconds) of a file. 0 when it is one, 1 a directory, -1 anything else or missing.
// Into `out`: the size, then the time, 8 bytes each.
int32_t bor_stat(const uint8_t *path, size_t n, uint8_t *out, size_t cap) {
  struct stat s; char *p = strndup((const char *)path, n);
  if (!p || cap < 16) { free(p); return -1; }
  int r = stat(p, &s); free(p);
  if (r != 0) return -1;
  uint64_t size = (uint64_t)s.st_size; int64_t mtime = (int64_t)s.st_mtime;
  memcpy(out, &size, 8); memcpy(out + 8, &mtime, 8);
  return S_ISREG(s.st_mode) ? 0 : S_ISDIR(s.st_mode) ? 1 : -1;
}
int32_t bor_open(const uint8_t *path, size_t n) {
  char *p = strndup((const char *)path, n); if (!p) return -1;
  int fd = open(p, O_RDONLY | O_CLOEXEC); free(p);
  return fd;
}
int64_t bor_pread(int32_t fd, uint8_t *to, size_t n, uint64_t at) { ssize_t r; do r = pread(fd, to, n, (off_t)at); while (r < 0 && errno == EINTR); return r; }
void bor_close(int32_t fd) { close(fd); }

// ---------- the supervisor ----------

static void say(const char *level, const char *msg, const char *key, const char *value) {
  struct timeval tv; gettimeofday(&tv, 0); struct tm t; gmtime_r(&tv.tv_sec, &t);
  char when[40]; strftime(when, sizeof when, "%Y-%m-%dT%H:%M:%S", &t);
  if (key) printf("{\"time\":\"%s.%06ldZ\",\"level\":\"%s\",\"msg\":\"%s\",\"%s\":\"%s\"}\n", when, (long)tv.tv_usec, level, msg, key, value);
  else printf("{\"time\":\"%s.%06ldZ\",\"level\":\"%s\",\"msg\":\"%s\"}\n", when, (long)tv.tv_usec, level, msg);
  fflush(stdout);
}

/* A page of memory that outlives the front: the route it is in, and the routes that ended it (values.c). */
static int fell = -1;
static void remember(void) {
  char name[] = "/tmp/bor-fell-XXXXXX";
  fell = mkstemp(name);
  if (fell < 0) return;
  unlink(name);
  if (ftruncate(fell, 8192) != 0) { close(fell); fell = -1; return; }
  setenv("BOR_FELL_FD", "4", 1);
}

// Called in a child that was just forked: it is killed when `parent` ends, however that ends, and ends at once if that has
// happened already. Linux does it by itself. Elsewhere a watcher does it: a process of its own (forked twice, so that
// nobody waits for it, nor sees it as a child), which holds no descriptor, minds no signal from the terminal, and waits by
// kqueue for either of the two to end; it kills the child when the parent goes first.
static void bound(pid_t parent) {
#ifdef __linux__
  prctl(PR_SET_PDEATHSIG, SIGKILL);
  if (getppid() != parent) _exit(1);
#else
  if (getppid() != parent) _exit(1);
  pid_t child = getpid(), w = fork();
  if (w < 0) _exit(1);
  if (w == 0) {
    pid_t g = fork();
    if (g != 0) _exit(g < 0);
    int stray[] = {SIGINT, SIGQUIT, SIGHUP, SIGTERM, SIGTSTP, SIGTTIN, SIGTTOU, SIGUSR1, SIGUSR2, SIGPIPE};
    for (unsigned i = 0; i < sizeof stray / sizeof *stray; i++) signal(stray[i], SIG_IGN);
    sigset_t none; sigemptyset(&none); sigprocmask(SIG_SETMASK, &none, 0);
    for (int fd = 0; fd < 4096; fd++) close(fd);
    int kq = kqueue();
    if (kq < 0) { kill(child, SIGKILL); _exit(1); }
    struct kevent ev;
    EV_SET(&ev, child, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, 0);
    if (kevent(kq, &ev, 1, 0, 0, 0) < 0) _exit(0);
    EV_SET(&ev, parent, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, 0);
    if (kevent(kq, &ev, 1, 0, 0, 0) < 0) { kill(child, SIGKILL); _exit(0); }
    for (;;) {
      struct kevent got[2];
      int n = kevent(kq, 0, 0, got, 2, 0);
      if (n < 0 && errno == EINTR) continue;
      int child_gone = 0, parent_gone = n < 0;
      for (int i = 0; i < n; i++) { if ((pid_t)got[i].ident == child) child_gone = 1; else parent_gone = 1; }
      if (child_gone) _exit(0);
      if (parent_gone) { kill(child, SIGKILL); _exit(0); }
    }
  }
  int status; while (waitpid(w, &status, 0) < 0 && errno == EINTR) {}
  if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) _exit(1);
#endif
}

static pid_t start(char **argv, int keep_fd, int group, const sigset_t *old) {
  pid_t parent = getpid();
  pid_t pid = fork();
  if (pid != 0) return pid;
  // Gone with the supervisor, however that ends.
  bound(parent);
  if (group) setpgid(0, 0);
  sigprocmask(SIG_SETMASK, old, 0);
  if (keep_fd >= 0 && keep_fd != 3) { dup2(keep_fd, 3); close(keep_fd); }
  if (keep_fd >= 0) { int f = fcntl(3, F_GETFD); fcntl(3, F_SETFD, f & ~FD_CLOEXEC); }
  if (keep_fd >= 0 && fell >= 0) { if (fell != 4) dup2(fell, 4); int f = fcntl(4, F_GETFD); fcntl(4, F_SETFD, f & ~FD_CLOEXEC); }
  execvp(argv[0], argv);
  fprintf(stderr, "bor: cannot start %s: %s\n", argv[0], strerror(errno));
  _exit(127);
}

static int answers(int port) {
  int fd = stream(AF_INET, 0);
  if (fd < 0) return 0;
  struct sockaddr_in a = {0};
  a.sin_family = AF_INET; a.sin_port = htons((uint16_t)port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  int ok = connect(fd, (struct sockaddr *)&a, sizeof a) == 0;
  close(fd);
  return ok;
}

#ifdef __linux__
#define wait_signal(set, wait) sigtimedwait(set, 0, wait)
#else
// There is no sigtimedwait (macOS): a kqueue is told of every signal in the set, which stays blocked, and the one it
// names is taken off the pending ones. -1 when the time is up, as sigtimedwait gives.
static int signals = -1;
static int watch_signals(const sigset_t *set) {
  if ((signals = kqueue()) < 0) return -1;
  fcntl(signals, F_SETFD, FD_CLOEXEC);
  for (int sig = 1; sig < NSIG; sig++) if (sigismember(set, sig)) {
    struct kevent ev; EV_SET(&ev, sig, EVFILT_SIGNAL, EV_ADD, 0, 0, 0);
    if (kevent(signals, &ev, 1, 0, 0, 0) < 0) return -1;
  }
  return 0;
}
static int wait_signal(const sigset_t *set, const struct timespec *wait) {
  struct kevent got;
  int n = kevent(signals, 0, 0, &got, 1, wait);
  if (n <= 0) { if (n == 0) errno = EAGAIN; return -1; }
  int sig = (int)got.ident; sigset_t pending; sigpending(&pending);
  if (sigismember(set, sig) && sigismember(&pending, sig)) { sigset_t one; sigemptyset(&one); sigaddset(&one, sig); int taken; sigwait(&one, &taken); }
  return sig;
}
#endif

static int code_of(int status) { return WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status); }

// Starts the front (`argv[0..split]`, which inherits the listening socket as descriptor 3) and the engine (the rest), and
// keeps both running: one that ends by itself is started again, but an engine that never got as far as answering ends
// everything, with its status. TERM, INT and QUIT go to the engine, as Thruster passes them on; when it has ended the front
// is told to finish, and the status is the engine's. Nothing started here outlives this process.
int32_t bor_supervise(const uint8_t *blob, size_t len, uint32_t split, int32_t listener, int32_t target) {
  char *argv[256]; int n = 0;
  for (size_t at = 0; at < len && n < 254; at += strlen((const char *)blob + at) + 1) argv[n++] = (char *)blob + at;
  if ((int)split >= n) { fprintf(stderr, "bor: no command to start\n"); return 1; }
  char **front = calloc(split + 1, sizeof *front), **engine = calloc(n - split + 1, sizeof *engine);
  memcpy(front, argv, split * sizeof *front); memcpy(engine, argv + split, (n - split) * sizeof *engine);

  sigset_t set, old; sigemptyset(&set);
  int watched[] = {SIGTERM, SIGINT, SIGQUIT, SIGHUP, SIGCHLD, SIGUSR1, SIGUSR2};
  for (unsigned i = 0; i < sizeof watched / sizeof *watched; i++) sigaddset(&set, watched[i]);
#ifndef __linux__
  if (watch_signals(&set) < 0) { fprintf(stderr, "bor: cannot watch for signals: %s\n", strerror(errno)); return 1; }
#endif
  sigprocmask(SIG_BLOCK, &set, &old);

  remember();
  if (fell >= 0) fcntl(fell, F_SETFD, FD_CLOEXEC);
  pid_t fp = start(front, listener, 0, &old), ep = start(engine, -1, 1, &old);
  if (fp < 0 || ep < 0) { fprintf(stderr, "bor: cannot start a process: %s\n", strerror(errno)); if (fp > 0) kill(fp, SIGKILL); if (ep > 0) kill(-ep, SIGKILL); return 1; }
  int ready = 0, ever = 0, stopping = 0, result = 0, quick = 0;
  time_t engine_at = time(0), front_at = engine_at, again_at = 0;
  for (;;) {
    struct timespec wait = {ready && !again_at ? 3600 : 0, ready && !again_at ? 0 : 100000000};
    int sig = wait_signal(&set, &wait);
    if (sig == SIGCHLD || sig < 0) {
      int status; pid_t pid;
      while ((pid = waitpid(-1, &status, WNOHANG)) > 0) {
        if (pid == ep) {
          ep = 0; ready = 0; result = code_of(status);
          if (stopping) continue;
          if (!ever) { fprintf(stderr, "bor: the app ended before it answered (status %d)\n", result); stopping = 2; continue; }
          // Not faster than once a second, and slower when it keeps failing.
          quick = time(0) - engine_at < 10 ? quick + 1 : 0;
          again_at = time(0) + (quick > 5 ? 10 : quick > 0 ? quick : 1);
          char why[40]; snprintf(why, sizeof why, "%d", result); say("ERROR", "The app ended; starting it again", "status", why);
        } else if (pid == fp) {
          fp = 0;
          if (stopping) continue;
          char why[40]; snprintf(why, sizeof why, "%d", code_of(status)); say("ERROR", "The front ended; starting it again", "status", why);
          if (time(0) - front_at < 2) { struct timespec nap = {1, 0}; nanosleep(&nap, 0); }
          front_at = time(0); fp = start(front, listener, 0, &old);
        }
      }
    } else if (sig == SIGTERM || sig == SIGINT || sig == SIGQUIT) {
      if (!stopping) say("INFO", "Relaying signal to upstream process", "signal", sig == SIGTERM ? "terminated" : sig == SIGINT ? "interrupt" : "quit");
      stopping = 1; again_at = 0;
      if (ep > 0) kill(ep, sig); else result = 128 + sig;
    } else if (sig > 0 && ep > 0) kill(ep, sig);
    if (stopping) {
      if (ep > 0) continue;
      // The engine has ended: whatever it left in its group goes, and the front finishes what it has in hand.
      if (fp > 0) { if (stopping == 1) { stopping = 3; kill(fp, SIGTERM); } else if (stopping == 2) { stopping = 3; kill(fp, SIGTERM); } continue; }
      break;
    }
    if (again_at && time(0) >= again_at && ep == 0) { again_at = 0; engine_at = time(0); ep = start(engine, -1, 1, &old); if (ep < 0) ep = 0, again_at = time(0) + 1; }
    if (!ready && ep > 0 && answers(target)) {
      ready = 1;
      if (!ever) { char p[16]; snprintf(p, sizeof p, "%d", target); say("INFO", "Ready", "app", p); }
      ever = 1;
    }
  }
  return result;
}

void bor_setenv(const uint8_t *name, size_t n, const uint8_t *value, size_t m) {
  char *k = strndup((const char *)name, n), *v = strndup((const char *)value, m);
  if (k && v) setenv(k, v, 1);
  free(k); free(v);
}

// ---------- the facts helper ----------

// The helper is the command in BOR_FACTS: a short-lived Ruby process that starts the app with this server's environment
// and writes the facts to its standard output, which is a pipe to us. Nothing of it is written anywhere else.
static int facts_state, facts_fd = -1; static pid_t facts_pid; static char *facts_buf; static size_t facts_len, facts_cap; static time_t facts_at;

// -1 not yet, -2 there are none (no command, or the helper failed), otherwise how many bytes wait in bor_facts_take.
// With `target`, the helper starts once the app's own server answers there, so that two of them never start side by side.
// With `block`, the call returns only when the helper has ended.
int64_t bor_facts_poll(int32_t target, int32_t block) {
  if (facts_state == 0) {
    const char *cmd = getenv("BOR_FACTS");
    if (!cmd || !*cmd) { facts_state = 3; return -2; }
    if (target > 0 && !answers(target)) return -1;
    int p[2];
#ifdef __linux__
    if (pipe2(p, O_CLOEXEC) < 0) { facts_state = 3; return -2; }
#else
    if (pipe(p) < 0) { facts_state = 3; return -2; }
    fcntl(p[0], F_SETFD, FD_CLOEXEC); fcntl(p[1], F_SETFD, FD_CLOEXEC);
#endif
    pid_t parent = getpid();
    facts_pid = fork();
    if (facts_pid < 0) { close(p[0]); close(p[1]); facts_state = 3; return -2; }
    if (facts_pid == 0) {
      bound(parent);
      sigset_t none; sigemptyset(&none); sigprocmask(SIG_SETMASK, &none, 0);
      dup2(p[1], 1);
      // Not the listening socket, nor any connection.
      for (int fd = 3; fd < 4096; fd++) close(fd);
      execl("/bin/sh", "sh", "-c", cmd, (char *)0);
      _exit(127);
    }
    close(p[1]); facts_fd = p[0]; facts_at = time(0); facts_state = 1;
    if (!block) fcntl(facts_fd, F_SETFL, fcntl(facts_fd, F_GETFL) | O_NONBLOCK);
  }
  if (facts_state == 1) {
    for (;;) {
      if (facts_len + 65536 > facts_cap) { facts_cap = facts_cap ? facts_cap * 2 : 131072; facts_buf = realloc(facts_buf, facts_cap); if (!facts_buf) { facts_state = 3; return -2; } }
      ssize_t n = read(facts_fd, facts_buf + facts_len, 65536);
      if (n > 0) { facts_len += (size_t)n; if (facts_len > (64u << 20)) n = 0; else continue; }
      if (n < 0 && errno == EINTR) continue;
      if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
        // An app that takes five minutes to start has not started.
        if (time(0) - facts_at < 300) return -1;
        kill(facts_pid, SIGKILL);
      }
      break;
    }
    close(facts_fd); facts_fd = -1;
    int status = 0; pid_t w; do w = waitpid(facts_pid, &status, 0); while (w < 0 && errno == EINTR);
    facts_state = w == facts_pid && WIFEXITED(status) && WEXITSTATUS(status) == 0 ? 2 : 3;
  }
  return facts_state == 2 ? (int64_t)facts_len : -2;
}

// Hands the helper's answer over, once, and forgets it.
void bor_facts_take(uint8_t *to, size_t cap) {
  if (facts_state != 2) return;
  memcpy(to, facts_buf, cap < facts_len ? cap : facts_len);
  // A value may be a secret: nothing of it stays behind.
  memset(facts_buf, 0, facts_cap); free(facts_buf); facts_buf = 0; facts_len = facts_cap = 0;
}
