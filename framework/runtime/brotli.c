/* Brotli::Writer as Rack::Brotli drives it, by the library the gem itself is built on: the body written once where it
   is not empty and flushed, then finished. The length, or -1 when it does not fit. Only an app whose stack has
   Rack::Brotli is built with this file and the library. */
#include <brotli/encode.h>
#include <stdint.h>
#include <string.h>
static int take(BrotliEncoderState *s, unsigned char *to, size_t room, size_t *at) {
  if (BrotliEncoderHasMoreOutput(s)) {
    size_t len = 0; const uint8_t *out = BrotliEncoderTakeOutput(s, &len);
    if (*at + len > room) return 0;
    memcpy(to + *at, out, len); *at += len;
  }
  return 1;
}
int64_t bor_c_brotli(const unsigned char *p, size_t n, int32_t quality, unsigned char *to, size_t room) {
  BrotliEncoderState *s = BrotliEncoderCreateInstance(0, 0, 0);
  size_t at = 0, left = n, zero = 0; const uint8_t *next = p; int ok = 1;
  if (!s) return -1;
  BrotliEncoderSetParameter(s, BROTLI_PARAM_QUALITY, (uint32_t)quality);
  if (n > 0) {
    while (ok && left > 0) { zero = 0; ok = BrotliEncoderCompressStream(s, BROTLI_OPERATION_PROCESS, &left, &next, &zero, 0, 0) && take(s, to, room, &at); }
    if (ok) do { zero = 0; left = 0; ok = BrotliEncoderCompressStream(s, BROTLI_OPERATION_FLUSH, &left, &next, &zero, 0, 0) && take(s, to, room, &at); } while (ok && BrotliEncoderHasMoreOutput(s));
  }
  while (ok && !BrotliEncoderIsFinished(s)) { zero = 0; left = 0; ok = BrotliEncoderCompressStream(s, BROTLI_OPERATION_FINISH, &left, &next, &zero, 0, 0) && take(s, to, room, &at); }
  BrotliEncoderDestroyInstance(s);
  return ok ? (int64_t)at : -1;
}
