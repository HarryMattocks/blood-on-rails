/* Stacks for fibers and threads, waiting on files and time, and signals. The engine runs one strand at a time. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include "capi_host.h"

/* Lazily committed: a fiber that nests little uses a few pages. */
#define STACK_BYTES ((size_t)8 << 20)
#define GUARD_BYTES ((size_t)64 << 10)
#define SPARE_MAX 32

typedef struct { void *sp; char *map; BorStay stay; } Strand;
static Strand *strands;
static uint32_t room;
static char *spare[SPARE_MAX];
static uint32_t spares;
static void *state;

/* Blood: takes the engine's state from the cell and runs the strand. Never returns. */
extern void bor_strand_body(uint64_t cell);
extern const char *blood_last_trap_msg(void) __attribute__((weak));

/* Saves what the C ABI has a callee keep, swaps stacks, and restores it for the other side. */
void bor_stack_swap(void **save, void *to);
#if defined(__APPLE__)
#define SYM(x) "_" x
#else
#define SYM(x) x
#endif
#if defined(__x86_64__)
__asm__(".text\n.p2align 4\n.globl " SYM("bor_stack_swap") "\n" SYM("bor_stack_swap") ":\n"
  "push %rbp\npush %rbx\npush %r12\npush %r13\npush %r14\npush %r15\nsub $8,%rsp\nstmxcsr (%rsp)\nfnstcw 4(%rsp)\n"
  "mov %rsp,(%rdi)\nmov %rsi,%rsp\n"
  "ldmxcsr (%rsp)\nfldcw 4(%rsp)\nadd $8,%rsp\npop %r15\npop %r14\npop %r13\npop %r12\npop %rbx\npop %rbp\nret\n");
#define FRAME_WORDS 9
#elif defined(__aarch64__)
__asm__(".text\n.p2align 4\n.globl " SYM("bor_stack_swap") "\n" SYM("bor_stack_swap") ":\n"
  "sub sp,sp,#176\nstp x19,x20,[sp]\nstp x21,x22,[sp,#16]\nstp x23,x24,[sp,#32]\nstp x25,x26,[sp,#48]\nstp x27,x28,[sp,#64]\n"
  "stp x29,x30,[sp,#80]\nstp d8,d9,[sp,#96]\nstp d10,d11,[sp,#112]\nstp d12,d13,[sp,#128]\nstp d14,d15,[sp,#144]\n"
  "mov x9,sp\nstr x9,[x0]\nmov sp,x1\n"
  "ldp x19,x20,[sp]\nldp x21,x22,[sp,#16]\nldp x23,x24,[sp,#32]\nldp x25,x26,[sp,#48]\nldp x27,x28,[sp,#64]\n"
  "ldp x29,x30,[sp,#80]\nldp d8,d9,[sp,#96]\nldp d10,d11,[sp,#112]\nldp d12,d13,[sp,#128]\nldp d14,d15,[sp,#144]\n"
  "add sp,sp,#176\nret\n");
#else
#error "bor: no stack switch for this processor yet"
#endif

static void begin(void) {
  bor_strand_body((uint64_t)state);
  /* It only comes back when the engine itself failed, which the C boundary swallows. */
  fprintf(stderr, "engine: %s\n", blood_last_trap_msg ? blood_last_trap_msg() : "a strand stopped");
  abort();
}

/* The one place the engine's state waits while stacks change hands. */
uint64_t bor_state_cell(uint64_t bytes) {
  if (!state && posix_memalign(&state, 64, bytes)) abort();
  return (uint64_t)state;
}

/* What to swap to for `body` to start at the top of a new stack. */
static void *fresh_stack(char *top, void (*body)(void)) {
  uint64_t *sp = (uint64_t *)top;
#if defined(__x86_64__)
  /* It starts as if called: 8 bytes off 16. */
  *--sp = 0;
  *--sp = (uint64_t)body;
  for (int i = 0; i < 6; i++) *--sp = 0;
  *--sp = 0x0000037f00001f80ull;
#else
  sp -= 22;
  memset(sp, 0, 176);
  sp[11] = (uint64_t)body;
#endif
  return sp;
}

/* Gives strand `id` a stack that starts in bor_strand_body. 0 when there is no memory. */
int32_t bor_stack_new(uint32_t id) {
  if (id >= room) {
    uint32_t want = room ? room * 2 : 64;
    while (want <= id) want *= 2;
    Strand *more = realloc(strands, want * sizeof(Strand));
    if (!more) return 0;
    memset(more + room, 0, (want - room) * sizeof(Strand));
    strands = more;
    room = want;
  }
  char *map;
  if (spares) map = spare[--spares];
  else {
    map = mmap(0, STACK_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0);
    if (map == MAP_FAILED) return 0;
    mprotect(map, GUARD_BYTES, PROT_NONE);
  }
  strands[id].sp = fresh_stack(map + STACK_BYTES, begin);
  strands[id].map = map;
  strands[id].stay = (BorStay){0};
  return 1;
}

void bor_stack_free(uint32_t id) {
  /* A continuation's copy has none. */
  char *map = id < room ? strands[id].map : 0;
  if (!map) return;
  strands[id].sp = 0;
  strands[id].stay = (BorStay){0};
  strands[id].map = 0;
  if (spares < SPARE_MAX) {
    /* Keep the pages near the top, hand back what a deep call used. */
    madvise(map + GUARD_BYTES, STACK_BYTES - GUARD_BYTES - (64 << 10), MADV_DONTNEED);
    spare[spares++] = map;
  } else munmap(map, STACK_BYTES);
}

/* ---------- the main program's stack ---------- */

/* What the system gives is 8 MB, and where it ends is a crash. Nested data can need more than that before CRuby gives up. */
#define MAIN_BYTES ((size_t)256 << 20)
static void *first, *big;
static char *main_low;
extern void bor_main_body(void);

static int32_t main_code = 1;
void bor_main_ended(int32_t code) { main_code = code; }
int32_t bor_main_code(void) { return main_code; }

static void main_begin(void) {
  bor_main_body();
  void *done;
  bor_stack_swap(&done, first);
}

/* Runs bor_main_body on a stack of its own, or on the system's when there is no room for one. */
void bor_main_run(void) {
  char *map = mmap(0, MAIN_BYTES, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON | MAP_NORESERVE, -1, 0);
  if (map == MAP_FAILED) { bor_main_body(); return; }
  mprotect(map, GUARD_BYTES, PROT_NONE);
  main_low = map + GUARD_BYTES;
  big = fresh_stack(map + MAIN_BYTES, main_begin);
  bor_stack_swap(&first, big);
}

static uint32_t standing;
/* How many bytes of machine stack the running strand has left. */
uint64_t bor_stack_left(void) {
  static char *base;
  if (!base) base = main_low;
  char here, *low = base;
  if (standing && strands[standing].map) low = strands[standing].map + GUARD_BYTES;
  else if (!base) {
#if defined(__APPLE__)
    low = (char *)pthread_get_stackaddr_np(pthread_self()) - pthread_get_stacksize_np(pthread_self());
#else
    pthread_attr_t at;
    void *from = 0;
    size_t size;
    if (pthread_getattr_np(pthread_self(), &at)) return UINT64_MAX;
    pthread_attr_getstack(&at, &from, &size);
    pthread_attr_destroy(&at);
    low = from;
#endif
    base = low;
  }
  return &here > low ? (uint64_t)(&here - low) : 0;
}

void bor_stack_switch(uint32_t from, uint32_t to) {
  if (!strands) { strands = calloc(64, sizeof(Strand)); room = 64; }
  standing = to;
  strands[from].stay = bor_stay;
  bor_stay = strands[to].stay;
  bor_stack_swap(&strands[from].sp, strands[to].sp);
}

/* What the running strand has going on in C extensions. */
BorStay bor_stay;
int bor_stack_part(uint32_t id, char **from, char **to) {
  if (id >= room || !strands[id].sp || !strands[id].stay.base) return 0;
  *from = strands[id].sp;
  *to = strands[id].stay.base;
  return *from < *to;
}

/* ---------- signals ---------- */

static _Atomic uint64_t raised;
static int wake[2] = {-1, -1};

/* C that has let go of the lock is running on this thread: a signal must reach it (c/capi_system.c). */
void (*bor_on_signal)(void);
static void on_signal(int sig) {
  int keep = errno;
  if (bor_on_signal) bor_on_signal();
  atomic_fetch_or(&raised, 1ull << (sig & 63));
  if (wake[1] >= 0) { ssize_t n = write(wake[1], "!", 1); (void)n; }
  errno = keep;
}

static void on_nothing(int sig) { (void)sig; }

/* What to do with a signal: 0 the system's default, 1 ignore, 2 note it for the engine, 3 nothing, which unlike 1 a
   program started from here does not inherit. Returns what was done until now, or -1 if refused. */
int32_t bor_signal(int32_t sig, int32_t how) {
  if (wake[0] < 0) {
    if (pipe(wake)) return -1;
    for (int i = 0; i < 2; i++) { fcntl(wake[i], F_SETFL, O_NONBLOCK); fcntl(wake[i], F_SETFD, FD_CLOEXEC); }
  }
  struct sigaction a, was;
  memset(&a, 0, sizeof a);
  a.sa_handler = how == 0 ? SIG_DFL : how == 1 ? SIG_IGN : how == 2 ? on_signal : on_nothing;
  sigemptyset(&a.sa_mask);
  if (sigaction(sig, &a, &was)) return -1;
  return was.sa_handler == SIG_DFL ? 0 : was.sa_handler == SIG_IGN ? 1 : was.sa_handler == on_signal ? 2 : 3;
}

/* Ends the process now, with a status, or below 0 by that signal. */
/* Set while the engine ends the process itself, so that `_exit` (c/os.c) can tell that from the Blood runtime ending it after a trap. */
int bor_quitting;
void bor_quit(int32_t status) {
  bor_quitting = 1;
  if (status < 0) {
    sigset_t one;
    signal(-status, SIG_DFL);
    sigemptyset(&one);
    sigaddset(&one, -status);
    raise(-status);
    pthread_sigmask(SIG_UNBLOCK, &one, 0);
    status = 128 - status;
  }
  _exit(status);
}

/* The signals noted since last asked, one bit each. */
uint64_t bor_signals(void) {
  if (atomic_load_explicit(&raised, memory_order_relaxed) == 0) return 0;
  return atomic_exchange(&raised, 0);
}

/* After fork the child must not share the parent's pipe. */
void bor_strand_forked(void) {
  if (wake[0] >= 0) {
    close(wake[0]);
    close(wake[1]);
    if (pipe(wake)) { wake[0] = wake[1] = -1; return; }
    for (int i = 0; i < 2; i++) { fcntl(wake[i], F_SETFL, O_NONBLOCK); fcntl(wake[i], F_SETFD, FD_CLOEXEC); }
  }
}

/* ---------- waiting ---------- */

/* Waits for any of the files, a signal or the time. Each entry is fd << 32 | poll events, and comes back with what
   happened in its low half. `ns` below 0 waits for ever. Returns how many files are ready. */
int32_t bor_wait(uint64_t *set, size_t n, int64_t ns) {
  struct pollfd few[64], *p = few;
  if (n + 1 > 64 && !(p = malloc((n + 1) * sizeof *p))) return -1;
  for (size_t i = 0; i < n; i++) {
    p[i].fd = (int)(set[i] >> 32);
    p[i].events = (short)set[i];
    p[i].revents = 0;
  }
  size_t all = n;
  if (wake[0] >= 0) { p[all].fd = wake[0]; p[all].events = POLLIN; p[all].revents = 0; all++; }
  int r;
#if defined(__linux__)
  struct timespec t = {ns / 1000000000, ns % 1000000000};
  r = ppoll(p, all, ns < 0 ? 0 : &t, 0);
#else
  r = poll(p, all, ns < 0 ? -1 : ns > 2000000000000 ? 2000000000 : (int)((ns + 999999) / 1000000));
#endif
  int ready = 0;
  for (size_t i = 0; i < n; i++) {
    uint32_t got = r > 0 ? (uint16_t)p[i].revents : 0;
    set[i] = (set[i] & 0xffffffff00000000ull) | got;
    ready += got != 0;
  }
  if (all > n && r > 0 && p[n].revents) { char b[64]; while (read(wake[0], b, sizeof b) > 0) {} }
  if (p != few) free(p);
  return ready;
}
