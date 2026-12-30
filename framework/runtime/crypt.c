/* Everything secret is done by OpenSSL, the library Ruby itself uses: sessions, tokens, signatures, keys. 0 is success. */
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>
#include <openssl/sha.h>
#include <stdint.h>
int32_t bor_c_random(unsigned char *to, size_t n) { return RAND_bytes(to, (int)n) == 1 ? 0 : 1; }
int32_t bor_c_equal(const unsigned char *a, size_t n, const unsigned char *b, size_t m) { return n == m && CRYPTO_memcmp(a, b, n) == 0; }
void bor_c_sha256(const unsigned char *p, size_t n, unsigned char *to, size_t room) { if (room == 32) SHA256(p, n, to); }
/* `to` of 20 bytes asks for SHA-1, of 32 for SHA-256 */
int32_t bor_c_hmac(const unsigned char *k, size_t kn, const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  unsigned len = 0;
  return HMAC(room == 20 ? EVP_sha1() : EVP_sha256(), k, (int)kn, p, n, to, &len) && len == room ? 0 : 1;
}
int32_t bor_c_pbkdf2(const char *pass, size_t pn, const unsigned char *salt, size_t sn, int32_t rounds, unsigned char *to, size_t n) {
  return PKCS5_PBKDF2_HMAC(pass, (int)pn, salt, (int)sn, rounds, EVP_sha256(), (int)n, to) == 1 ? 0 : 1;
}
static const EVP_CIPHER *gcm(size_t key) { return key == 32 ? EVP_aes_256_gcm() : key == 16 ? EVP_aes_128_gcm() : 0; }
/* `to` holds the text and then the 16 bytes that prove it. */
int32_t bor_c_seal(const unsigned char *k, size_t kn, const unsigned char *iv, size_t in, const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new(); int l = 0, m = 0;
  int ok = c && gcm(kn) && in == 12 && room == n + 16 && EVP_EncryptInit_ex(c, gcm(kn), 0, k, iv) == 1 && EVP_EncryptUpdate(c, to, &l, p, (int)n) == 1
    && EVP_EncryptFinal_ex(c, to + l, &m) == 1 && EVP_CIPHER_CTX_ctrl(c, EVP_CTRL_GCM_GET_TAG, 16, to + n) == 1;
  EVP_CIPHER_CTX_free(c); return ok ? 0 : 1;
}
int32_t bor_c_open(const unsigned char *k, size_t kn, const unsigned char *iv, size_t in, const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  if (n < 16 || room != n - 16) return 1;
  EVP_CIPHER_CTX *c = EVP_CIPHER_CTX_new(); int l = 0, m = 0; size_t t = n - 16;
  int ok = c && gcm(kn) && in == 12 && EVP_DecryptInit_ex(c, gcm(kn), 0, k, iv) == 1 && EVP_DecryptUpdate(c, to, &l, p, (int)t) == 1
    && EVP_CIPHER_CTX_ctrl(c, EVP_CTRL_GCM_SET_TAG, 16, (void *)(p + t)) == 1 && EVP_DecryptFinal_ex(c, to + l, &m) == 1;
  if (!ok) OPENSSL_cleanse(to, room);
  EVP_CIPHER_CTX_free(c); return ok ? 0 : 1;
}
/* "%.*f" of C: the digits Ruby's format gives too. Returns the length, or -1 when it does not fit. */
#include <stdio.h>
#include <math.h>
/* Float#round(ndigits) of Ruby for 1 to 14 digits (numeric.c: flo_round, round_half_up). NaN for anything else. */
#include <float.h>
static double bor_round_half_up(double x, double s) {
  double f, xs = x * s;
  f = round(xs);
  if (s == 1.0) return f;
  if (x > 0) { if ((double)((f + 0.5) / s) <= x) f += 1; x = f; }
  else { if ((double)((f - 0.5) / s) >= x) f -= 1; x = f; }
  return x;
}
double bor_c_round(double number, int32_t ndigits) {
  enum { float_dig = DBL_DIG + 2 };
  int binexp;
  if (!isfinite(number) || ndigits < 1 || ndigits > 14) return NAN;
  if (number == 0.0) return number;
  frexp(number, &binexp);
  if (ndigits >= float_dig - (binexp > 0 ? binexp / 4 : binexp / 3 - 1)) return number;
  if (number > 0.0 && ndigits < -(binexp > 0 ? binexp / 3 + 1 : binexp / 4)) return 0.0;
  double f = pow(10, ndigits);
  return bor_round_half_up(number, f) / f;
}
int32_t bor_c_fixed(double f, int32_t decimals, char *to, size_t room) {
  if (!isfinite(f) || decimals < 0 || decimals > 100) return -1;
  int n = snprintf(to, room, "%.*f", (int)decimals, f);
  return n >= 0 && (size_t)n < room ? n : -1;
}
