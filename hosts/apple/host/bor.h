#ifndef BOR_HOST_H
#define BOR_HOST_H
#include <stddef.h>
#include <stdint.h>

uint64_t bor_start(uint64_t now_ms, int32_t tz_min, uint64_t seed, uint8_t *_Nonnull out, size_t out_len);
uint64_t bor_step(const uint8_t *_Nullable state, size_t state_len, uint32_t target,
                  const uint8_t *_Nullable value, size_t value_len,
                  uint64_t now_ms, int32_t tz_min, uint64_t seed,
                  uint8_t *_Nonnull out, size_t out_len);
const char *_Nullable blood_last_trap_msg(void);

#endif
