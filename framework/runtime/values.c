/* One value asked of the app's own Ruby, over a socket of this machine only the app's user can open (values.rb answers).
   A question and an answer are a length of four bytes and the bytes. When nobody answers, the caller hands the whole
   request to Rails, and nobody is asked again for a second. */
#include <stdint.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include <errno.h>
#include <math.h>
#include <zlib.h>
#ifndef MSG_NOSIGNAL
#define MSG_NOSIGNAL 0
#endif
static int fd = -1;
static time_t rest;
static unsigned char *got;
static size_t got_n;
static time_t clock_now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec; }
static int all_out(const void *p, size_t n) {
  const char *c = p;
  while (n) { ssize_t k = send(fd, c, n, MSG_NOSIGNAL); if (k < 0 && errno == EINTR) continue; if (k <= 0) return 0; c += k; n -= (size_t)k; }
  return 1;
}
static int all_in(void *p, size_t n) {
  char *c = p;
  while (n) { ssize_t k = recv(fd, c, n, 0); if (k < 0 && errno == EINTR) continue; if (k <= 0) return 0; c += k; n -= (size_t)k; }
  return 1;
}
static int opened(void) {
  const char *path = getenv("BOR_VALUES");
  struct sockaddr_un to = { 0 };
  struct timeval most = { 3, 0 };
  if (!path || !*path || strlen(path) >= sizeof to.sun_path) return 0;
  if ((fd = socket(AF_UNIX, SOCK_STREAM, 0)) < 0) return 0;
#ifdef SO_NOSIGPIPE
  { int yes = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes); }
#endif
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &most, sizeof most);
  setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &most, sizeof most);
  to.sun_family = AF_UNIX;
  strcpy(to.sun_path, path);
  if (connect(fd, (struct sockaddr *)&to, sizeof to) == 0) return 1;
  close(fd); fd = -1;
  return 0;
}
static int asked(const char *q, size_t n) {
  uint32_t k = (uint32_t)n, m;
  if (!all_out(&k, 4) || !all_out(q, n) || !all_in(&m, 4) || m == 0xffffffffu) return 0;
  got = realloc(got, m ? m : 1);
  if (!got || !all_in(got, m)) return 0;
  got_n = m;
  return 1;
}
/* The length of the answer and one more; 0 when there is none. */
uint64_t bor_ask(const char *q, size_t n) {
  int again;
  if (n > 8u << 20 || (rest && clock_now() < rest)) return 0;
  /* A line that was open may be of a server that has gone since: then a new one is tried once. */
  for (again = fd >= 0; ; again = 0) {
    if (fd >= 0 || opened()) {
      if (asked(q, n)) { rest = 0; return got_n + 1; }
      close(fd); fd = -1;
    }
    if (!again) break;
  }
  rest = clock_now() + 1;
  return 0;
}
/* A call the app's Ruby is to make, once. The line is tried first with a question that does nothing, and opened anew
   when nobody answers on it; then the call goes out one time, and its answer is waited for as long as a gem may take
   before it gives up by itself. 0: not made (nobody there). 1: sent, and no answer came: whether it was made is not
   known, and it is not sent again. Else the length of the answer and two more. */
uint64_t bor_call(const char *q, size_t n) {
  static const char ping[] = "\1\0\0\0\4\0\0\0ping";
  struct timeval most = { 3, 0 }, long_wait = { 120, 0 };
  int there = 0, again, ok;
  /* (BOR_CALL_WAIT: another number of seconds to wait for a call's answer; the tests wait less.) */
  { const char *w = getenv("BOR_CALL_WAIT"); if (w && atoi(w) > 0) long_wait.tv_sec = atoi(w); }
  if (n > 8u << 20 || (rest && clock_now() < rest)) return 0;
  for (again = fd >= 0; ; again = 0) {
    if (fd >= 0 || opened()) {
      if (asked(ping, sizeof ping - 1)) { there = 1; break; }
      close(fd); fd = -1;
    }
    if (!again) break;
  }
  if (!there) { rest = clock_now() + 1; return 0; }
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &long_wait, sizeof long_wait);
  ok = asked(q, n);
  if (!ok) { close(fd); fd = -1; return 1; }
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &most, sizeof most);
  return got_n + 2;
}
void bor_asked(char *to, size_t n) { if (n && got) memcpy(to, got, n < got_n ? n : got_n); }

/* Compiled code that does what no Ruby does (an index out of its bounds) ends the process, and it is started again at
   once. What it was doing then is in memory the next process finds: a route that has ended the server is Rails' from
   then on, for as long as the server runs. */
typedef struct { uint32_t in; char path[252]; uint8_t fell[7936]; } fallen;
static fallen *seen;
static void look(void) {
  static int once;
  const char *n = getenv("BOR_FELL_FD");
  if (once++ || !n || !*n) return;
  void *at = mmap(0, sizeof *seen, PROT_READ | PROT_WRITE, MAP_SHARED, atoi(n), 0);
  if (at == MAP_FAILED) return;
  seen = at;
  if (seen->in && seen->in <= sizeof seen->fell * 8) {
    uint32_t r = seen->in - 1;
    seen->fell[r / 8] |= (uint8_t)(1u << (r % 8));
    seen->path[sizeof seen->path - 1] = 0;
    fprintf(stderr, "blood on rails: %s ended the server; Rails answers this route from now on. Please report it.\n", seen->path);
  }
  seen->in = 0;
}
/* 1 when this route is not to be entered. */
void bor_db_request(int on);
int32_t bor_enter(uint64_t route, const char *path, size_t n) {
  look();
  bor_db_request(1);
  if (!seen || route >= sizeof seen->fell * 8) return 0;
  if (seen->fell[route / 8] >> (route % 8) & 1) return 1;
  if (n > sizeof seen->path - 1) n = sizeof seen->path - 1;
  memcpy(seen->path, path, n); seen->path[n] = 0;
  __atomic_store_n(&seen->in, (uint32_t)route + 1, __ATOMIC_RELEASE);
  return 0;
}
void bor_leave(void) { bor_db_request(0); if (seen) __atomic_store_n(&seen->in, 0, __ATOMIC_RELEASE); }

double bor_log10(double x) { return log10(x); }
double bor_log2(double x) { return log2(x); }
double bor_log(double x) { return log(x); }
int64_t bor_crc32(const char *p, size_t n) { return (int64_t)crc32_z(0, (const unsigned char *)p, n); }
