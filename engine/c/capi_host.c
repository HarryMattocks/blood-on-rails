/* The executable's side of C extensions: loads the C API library and extensions, and goes into C and back.
   docs/C-EXTENSIONS.md says how. */
#define _GNU_SOURCE
#include "capi_host.h"
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <mach-o/dyld.h>
#endif

extern uint64_t bor_api(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e);

extern const void *bor_enc(int index);

extern void (*bor_on_signal)(void);
static BorLib lib;
/* A Vec of one Vm for the engine to find itself in, and one for lists over C's memory. */
static uint64_t cell[3], lent[3];
static uint64_t distance;

uint64_t bor_capi_here(void *spot) { return (uint64_t)spot; }
uint64_t bor_capi_cell(void) { return (uint64_t)cell; }
uint64_t bor_capi_scratch(void) { return (uint64_t)lent; }
uint64_t bor_capi_addr(void *p) { return (uint64_t)p; }

static _Alignas(16) char room_for[1024];
uint64_t bor_capi_room(void) { memset(room_for, 0, sizeof room_for); return (uint64_t)room_for; }
void bor_capi_learn(uint32_t what, uint32_t step, uint64_t bytes) { if (bytes <= sizeof room_for) lib.learn(what, step, room_for, bytes); }
int32_t bor_capi_learned(void *spot, uint64_t bytes) { return lib.learned((char *)spot - distance, bytes); }

static int64_t say(char *why, size_t room, const char *text) {
  size_t n = strlen(text);
  if (n > room) n = room;
  memcpy(why, text, n);
  return n ? (int64_t)n : -1;
}

/* 0, or the length of the reason in `why`. */
int64_t bor_capi_start(const char *path, size_t len, uint64_t away, char *why, size_t room) {
  char name[4096];
  if (len >= sizeof name) return say(why, room, "BOR_CAPI is too long");
  memcpy(name, path, len);
  name[len] = 0;
  /* It lies next to the executable. */
  if (len == 0) {
#if defined(__APPLE__)
    uint32_t size = sizeof name - 32;
    if (_NSGetExecutablePath(name, &size)) return say(why, room, "the engine does not know where it is");
#else
    ssize_t n = readlink("/proc/self/exe", name, sizeof name - 32);
    if (n < 0) return say(why, room, "the engine does not know where it is");
    name[n] = 0;
#endif
    strcpy(strrchr(name, '/') + 1, "bor_capi.so");
  }
  void *h = dlopen(name, RTLD_NOW | RTLD_GLOBAL);
  if (!h) return say(why, room, dlerror());
  void (*init)(const BorHost *, BorLib *) = (void (*)(const BorHost *, BorLib *))dlsym(h, "bor_capi_library");
  if (!init) return say(why, room, dlerror());
  distance = away;
  static BorHost host;
  host.api = bor_api;
  host.enc = bor_enc;
  host.vm = cell;
  host.on_signal = &bor_on_signal;
  host.top = &bor_stay.top;
  init(&host, &lib);
  return 0;
}

static void *latest;
static uint64_t *found;
static uint64_t count, space;
static void add(const uint64_t *from, uint64_t n);
/* Both texts end with a NUL. */
int64_t bor_capi_open(const char *path, size_t len, const char *init, size_t len2, char *why, size_t room) {
  (void)len; (void)len2;
  void *h = dlopen(path, RTLD_LAZY | RTLD_GLOBAL);
  if (!h) return say(why, room, dlerror());
  /* Every file that includes our ruby.h carries this. Values and structures differ from CRuby's, so nothing else may run. */
  if (!dlsym(h, "bor_abi_1")) {
    dlclose(h);
    return say(why, room, "incompatible library version");
  }
  latest = dlsym(h, init);
  if (!latest) return say(why, room, dlerror());
  return 0;
}

uint64_t bor_capi_enter(void *spot, uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, const uint64_t *argv, size_t n) {
  if (op == E_INIT) a = (uint64_t)latest;
  if (op == E_MARK) { count = 0; b = (uint64_t)add; }
  char *base = bor_stay.base;
  if (!base) bor_stay.base = (char *)__builtin_frame_address(0) + 16;
  cell[0] = (uint64_t)spot - distance;
  cell[1] = cell[2] = 1;
  uint64_t r = lib.enter(op, a, b, c, d, argv, n);
  bor_stay.base = base;
  return r;
}

/* ---------- collecting ---------- */

/* Keeps the words that look like a value with a slot. The engine checks the rest. */
__attribute__((no_sanitize_address)) static void add(const uint64_t *from, uint64_t n) {
  for (uint64_t i = 0; i < n; i++) {
    uint64_t v = from[i], k = v >> 2 & 63;
    if (v & 3 || k < 2 || k > 14 || v >> 40) continue;
    if (count == space) {
      uint64_t want = space ? space * 2 : 1024;
      uint64_t *more = realloc(found, want * 8);
      if (!more) abort();
      found = more;
      space = want;
    }
    found[count++] = v;
  }
}

/* What the C on a strand's stack holds. Below 0 is the running strand, with what extensions registered. */
__attribute__((noinline)) uint64_t bor_capi_roots(int32_t strand, uint64_t *n) {
  count = 0;
  if (strand < 0) {
    __builtin_unwind_init();
    jmp_buf regs;
    (void)_setjmp(regs);
    char *sp = (char *)((uint64_t)__builtin_frame_address(0) & ~7ull);
    if ((char *)&regs < sp) sp = (char *)((uint64_t)&regs & ~7ull);
    if (bor_stay.base && bor_stay.base > sp) add((uint64_t *)sp, (uint64_t)(bor_stay.base - sp) / 8);
    lib.roots(add);
  } else {
    char *from, *to;
    if (bor_stack_part((uint32_t)strand, &from, &to)) add((uint64_t *)from, (uint64_t)(to - from) / 8);
  }
  *n = count;
  return (uint64_t)found;
}
uint64_t bor_capi_marked(uint64_t *n) {
  *n = count;
  return (uint64_t)found;
}
int32_t bor_capi_has(uint64_t slot) { return lib.has ? lib.has(slot) : 0; }
uint64_t bor_capi_size(uint64_t slot) { return lib.size ? lib.size(slot) : 0; }
void bor_capi_doom(uint64_t slot) { if (lib.doom) lib.doom(slot); }
