/* One value asked of the app's own Ruby, over a socket of this machine only the app's user can open (values.rb answers).
   A question and an answer are a length of four bytes and the bytes. When nobody answers, the caller hands the whole
   request to Rails, and nobody is asked again for a second. */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>
#include <errno.h>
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
void bor_asked(char *to, size_t n) { if (n && got) memcpy(to, got, n < got_n ? n : got_n); }
