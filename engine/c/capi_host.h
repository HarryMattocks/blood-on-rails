/* What the engine and its C API library, c/capi*.c, know of each other. The library is loaded with the first extension:
   extensions find their functions in it, which an executable could not offer them. */
#ifndef BOR_CAPI_HOST_H
#define BOR_CAPI_HOST_H
#include <setjmp.h>
#include <stddef.h>
#include <stdint.h>

/* src/capi.blood has the same numbers. */
enum { E_CALL, E_BLOCK, E_INIT, E_ALLOC, E_FREE, E_GET, E_SET, E_END, E_START, E_MARK };
#define BOR_FAIL 0xFFFFFFFFFFFFFF00ull

/* One stay in C: from the engine's call until C returns. Errors jump to the innermost one, over C frames only. */
typedef struct BorFrame {
  struct BorFrame *prev;
  jmp_buf jump;
  uint64_t self, blk, method;
  int kw;
} BorFrame;

typedef struct {
  /* Every call to the engine. */
  uint64_t (*api)(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e);
  /* An encoding by its place in Encoding.list. */
  const void *(*enc)(int index);
  /* The address of the engine's Vm while C runs. */
  uint64_t *vm;
  /* What a signal handler calls besides noting the signal. */
  void (**on_signal)(void);
  /* The running strand's innermost stay. */
  BorFrame **top;
} BorHost;

typedef struct {
  uint64_t (*enter)(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, const uint64_t *argv, uint64_t n);
  /* Pushes with `add` whatever may be a value among what extensions registered. */
  void (*roots)(void (*add)(const uint64_t *from, uint64_t n));
  int (*has)(uint64_t slot);
  void (*doom)(uint64_t slot);
  uint64_t (*size)(uint64_t slot);
  /* What the engine's records look like: see Vm.capi_learn. */
  void (*learn)(uint32_t what, uint32_t step, const void *at, uint64_t bytes);
  int (*learned)(const char *vm, uint64_t bytes);
} BorLib;

/* What c/strand.c keeps for each stack while another one runs: the innermost stay, and where its outermost one began. */
typedef struct { BorFrame *top; char *base; } BorStay;
extern BorStay bor_stay;
/* The part of a waiting strand's stack in use by C. 0 when it has none. */
int bor_stack_part(uint32_t id, char **from, char **to);
#endif
