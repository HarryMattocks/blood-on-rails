/* The memory of IO::Buffer: some of our own, a mapping, or the bytes of a string. Addresses are numbers to the engine. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include "os.h"
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

enum { EXTERNAL = 1, INTERNAL = 2, MAPPED = 4, SHARED = 8, PRIVATE = 64, READONLY = 128 };
#define AT(p) ((unsigned char *)(uintptr_t)(p))

/* New memory, all zero. 0 when there is none of that kind to be had, or -errno. */
int64_t bor_buffer_new(uint64_t size, uint32_t flags) {
  if (flags & INTERNAL) return (int64_t)(intptr_t)calloc(size, 1);
  if (!(flags & MAPPED)) return 0;
  void *p = mmap(0, size, PROT_READ | PROT_WRITE, MAP_ANONYMOUS | (flags & SHARED ? MAP_SHARED : MAP_PRIVATE), -1, 0);
  return p == MAP_FAILED ? -(int64_t)errno : (int64_t)(intptr_t)p;
}
int64_t bor_buffer_map(int32_t fd, uint64_t size, int64_t from, uint32_t flags) {
  void *p = mmap(0, size, PROT_READ | (flags & READONLY ? 0 : PROT_WRITE), flags & PRIVATE ? MAP_PRIVATE : MAP_SHARED, fd, from);
  return p == MAP_FAILED ? -(int64_t)errno : (int64_t)(intptr_t)p;
}
void bor_buffer_free(uint64_t p, uint64_t size, uint32_t flags) {
  if (!p) return;
  if (flags & INTERNAL) free(AT(p));
  if (flags & MAPPED) munmap(AT(p), size);
}
/* Another size for the same memory; what is new in it is zero. */
int64_t bor_buffer_resize(uint64_t p, uint64_t old, uint64_t size, uint32_t flags) {
  void *q;
  if (flags & INTERNAL) {
    if (!(q = realloc(AT(p), size))) return -(int64_t)errno;
  } else {
#ifdef MREMAP_MAYMOVE
    q = mremap(AT(p), old, size, MREMAP_MAYMOVE);
    if (q == MAP_FAILED) return -(int64_t)errno;
#else
    q = mmap(0, size, PROT_READ | PROT_WRITE, MAP_ANONYMOUS | (flags & SHARED ? MAP_SHARED : MAP_PRIVATE), -1, 0);
    if (q == MAP_FAILED) return -(int64_t)errno;
    memcpy(q, AT(p), old < size ? old : size);
    munmap(AT(p), old);
#endif
  }
  if (size > old) memset((unsigned char *)q + old, 0, size - old);
  return (int64_t)(intptr_t)q;
}
uint64_t bor_buffer_at(const unsigned char *b, size_t n) { (void)n; return (uint64_t)(uintptr_t)b; }
void bor_buffer_get(uint64_t p, unsigned char *out, size_t n) { if (n) memcpy(out, AT(p), n); }
void bor_buffer_put(uint64_t p, const unsigned char *b, size_t n) { if (n) memcpy(AT(p), b, n); }
void bor_buffer_move(uint64_t to, uint64_t from, uint64_t n) { if (n) memmove(AT(to), AT(from), n); }
void bor_buffer_fill(uint64_t p, int32_t byte, uint64_t n) { if (n) memset(AT(p), byte, n); }
int64_t bor_buffer_compare(uint64_t a, uint64_t b, uint64_t n) { return n ? memcmp(AT(a), AT(b), n) : 0; }
/* 0 and, 1 or, 2 xor with a mask that repeats, 3 not. */
void bor_buffer_mask(int32_t op, uint64_t out, uint64_t in, uint64_t n, uint64_t mask, uint64_t m) {
  unsigned char *o = AT(out), *i = AT(in), *k = AT(mask);
  for (uint64_t j = 0, x = 0; j < n; j++, x = x + 1 == m ? 0 : x + 1)
    o[j] = op == 0 ? i[j] & k[x] : op == 1 ? i[j] | k[x] : op == 2 ? i[j] ^ k[x] : (unsigned char)~i[j];
}
/* One read (0), write (1), pread (2) or pwrite (3). */
int64_t bor_buffer_io(int32_t op, int32_t fd, uint64_t p, uint64_t n, int64_t from) {
  ssize_t r = op == 0 ? read(fd, AT(p), n) : op == 1 ? write(fd, AT(p), n) : op == 2 ? pread(fd, AT(p), n, from) : pwrite(fd, AT(p), n, from);
  return r < 0 ? -(int64_t)errno : (int64_t)r;
}
/* Whether a call on it can wait: a blocking pipe, socket or terminal. */
int64_t bor_buffer_waits(int32_t fd) {
  struct stat s;
  int f = fcntl(fd, F_GETFL);
  return f >= 0 && !(f & O_NONBLOCK) && fstat(fd, &s) == 0 && !S_ISREG(s.st_mode) && !S_ISDIR(s.st_mode) && !S_ISBLK(s.st_mode);
}
int64_t bor_buffer_page(void) { return sysconf(_SC_PAGESIZE); }
