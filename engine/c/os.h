/* Shared by c/os*.c. */
#ifndef BOR_OS_H
#define BOR_OS_H
#include <alloca.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* A path of the engine's as C wants it. One too long for the stack is too long for the system too. */
#define PATH(name, p, n) \
  if ((n) > 65536) return -ENAMETOOLONG; \
  char *name = alloca((n) + 1); \
  memcpy(name, (p), (n)); \
  name[n] = 0

int bor_fix_cloexec(int fd);
int64_t bor_job_addrinfo(void *data, void **out);
int64_t bor_job_nameinfo(void *data);
void bor_addrinfo_free(uint64_t list);
/* A table of names and numbers. */
struct constant { const char *name; int64_t value; };
#define K(name, value) {#name, (int64_t)(value)}
/* Tables 1 and up: 1 processes, 2 sockets. */
const struct constant *bor_more_constants(int32_t table, size_t *n);
#endif
