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

/* For the cache: what Ruby's Marshal and zlib make, made by the same C. */
#include <stdlib.h>
#include <string.h>
#include <zlib.h>
/* Zlib::Deflate.deflate(text): the length, or -1 when it does not fit. */
int64_t bor_c_deflate(const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  uLongf len = room;
  return compress2(to, &len, p, n, Z_DEFAULT_COMPRESSION) == Z_OK ? (int64_t)len : -1;
}
/* Zlib::Inflate.inflate(text): the length, -1 when it does not fit, -2 when it is not a zlib stream. */
int64_t bor_c_inflate(const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  uLongf len = room;
  int r = uncompress(to, &len, p, n);
  return r == Z_OK ? (int64_t)len : r == Z_BUF_ERROR ? -1 : -2;
}
/* A double as its eight bytes, the low one first, and back. */
void bor_c_f64_bytes(double d, unsigned char *to, size_t room) { if (room == 8) { uint64_t u; memcpy(&u, &d, 8); for (int i = 0; i < 8; i++) to[i] = (unsigned char)(u >> (8 * i)); } }
double bor_c_f64_of(const unsigned char *p, size_t n) { uint64_t u = 0; double d; if (n != 8) return 0; for (int i = 0; i < 8; i++) u |= (uint64_t)p[i] << (8 * i); memcpy(&d, &u, 8); return d; }
/* A float as Marshal writes it (marshal.c, w_float): the shortest digits that read back as the same number. */
int32_t bor_c_marshal_float(double d, char *to, size_t room) {
  char e[40], digits[32]; int len = 0, digs, decpt, k;
  if (room < 48) return -1;
  if (isinf(d)) { strcpy(to, d < 0 ? "-inf" : "inf"); return (int32_t)strlen(to); }
  if (isnan(d)) { strcpy(to, "nan"); return 3; }
  if (d == 0.0) { strcpy(to, signbit(d) ? "-0" : "0"); return (int32_t)strlen(to); }
  for (k = 1; k <= 17; k++) { snprintf(e, sizeof e, "%.*e", k - 1, fabs(d)); if (strtod(e, 0) == fabs(d)) break; }
  /* e is D.DDDDe[+-]XX */
  digs = 0; for (char *c = e; *c && *c != 'e'; c++) if (*c != '.') digits[digs++] = *c;
  while (digs > 1 && digits[digs - 1] == '0') digs--;
  decpt = atoi(strchr(e, 'e') + 1) + 1;
  if (d < 0) to[len++] = '-';
  if (decpt < -3 || decpt > digs) {
    to[len++] = digits[0];
    if (--digs > 0) to[len++] = '.';
    memcpy(to + len, digits + 1, digs); len += digs;
    len += snprintf(to + len, room - len, "e%d", decpt - 1);
  } else if (decpt > 0) {
    memcpy(to + len, digits, decpt); len += decpt;
    if ((digs -= decpt) > 0) { to[len++] = '.'; memcpy(to + len, digits + decpt, digs); len += digs; }
  } else {
    to[len++] = '0'; to[len++] = '.';
    memset(to + len, '0', -decpt); len += -decpt;
    memcpy(to + len, digits, digs); len += digs;
  }
  return len;
}
/* The number a float of Marshal stands for (strtod, as Ruby reads it). */
double bor_c_float_of(const char *p, size_t n) {
  char b[64]; if (n >= sizeof b) return 0; memcpy(b, p, n); b[n] = 0;
  if (!strcmp(b, "inf")) return INFINITY; if (!strcmp(b, "-inf")) return -INFINITY; if (!strcmp(b, "nan")) return NAN;
  return strtod(b, 0);
}

/* number_to_rounded: the number as Ruby writes it (its shortest digits), rounded half up as a decimal to so many
   places, as BigDecimal rounds it. The length, or -1 when it is no finite number or does not fit. */
int32_t bor_c_rounded(double d, int32_t places, char *to, size_t room) {
  char e[40], digits[400]; int digs = 0, decpt, k, len = 0;
  if (!isfinite(d) || places < 0 || places > 100 || room < 360) return -1;
  if (d == 0.0) { digits[0] = '0'; digs = 1; decpt = 1; }
  else {
    for (k = 1; k <= 17; k++) { snprintf(e, sizeof e, "%.*e", k - 1, fabs(d)); if (strtod(e, 0) == fabs(d)) break; }
    for (char *c = e; *c && *c != 'e'; c++) if (*c != '.') digits[digs++] = *c;
    decpt = atoi(strchr(e, 'e') + 1) + 1;
    if (decpt > 310 || decpt < -330) return -1;
  }
  /* all digits before the point, then the places after it and one more to round by */
  char num[800]; int n = 0, whole = decpt > 0 ? decpt : 1;
  for (k = 0; k < whole; k++) { int at = decpt > 0 ? k : -1; num[n++] = at >= 0 && at < digs ? digits[at] : '0'; }
  for (k = 0; k <= places; k++) { int at = decpt + k; num[n++] = at >= 0 && at < digs ? digits[at] : '0'; }
  if (num[n - 1] >= '5') { int i = n - 2; while (i >= 0 && num[i] == '9') num[i--] = '0'; if (i >= 0) num[i]++; else { memmove(num + 1, num, n); num[0] = '1'; n++; whole++; } }
  n--;
  int some = 0; for (k = 0; k < n; k++) if (num[k] != '0') some = 1;   /* a rounded nought has no sign */
  if (signbit(d) && some) to[len++] = '-';
  memcpy(to + len, num, whole); len += whole;
  if (places > 0) { to[len++] = '.'; memcpy(to + len, num + whole, places); len += places; }
  return len;
}
/* bcrypt: Openwall's crypt_blowfish, the C the app's own bcrypt gem is made of, copied beside this file where the app is
   built (BOR_HAS_BCRYPT is set there). Nothing of it is ours: the hash is the one Ruby makes. 0 is success. */
#include <string.h>
#ifdef BOR_HAS_BCRYPT
#include "crypt_blowfish.h"
int32_t bor_c_bcrypt(const unsigned char *key, size_t kn, const unsigned char *setting, size_t sn, unsigned char *to, size_t room) {
  char k[73], s[64], out[64];
  if (kn > 72 || sn > 63 || room != 60 || memchr(key, 0, kn) || memchr(setting, 0, sn)) return 1;
  memcpy(k, key, kn); k[kn] = 0; memcpy(s, setting, sn); s[sn] = 0;
  char *r = _crypt_blowfish_rn(k, s, out, sizeof out);
  OPENSSL_cleanse(k, sizeof k);
  if (!r || strlen(r) != 60) return 1;
  memcpy(to, r, 60); return 0;
}
int32_t bor_c_bcrypt_salt(int32_t cost, const unsigned char *rnd, size_t rn, unsigned char *to, size_t room) {
  char out[64];
  if (rn != 16 || room != 29) return 1;
  char *r = _crypt_gensalt_blowfish_rn("$2a$", (unsigned long)cost, (const char *)rnd, 16, out, sizeof out);
  if (!r || strlen(r) != 29) return 1;
  memcpy(to, r, 29); return 0;
}
#else
int32_t bor_c_bcrypt(const unsigned char *key, size_t kn, const unsigned char *setting, size_t sn, unsigned char *to, size_t room) { return 1; }
int32_t bor_c_bcrypt_salt(int32_t cost, const unsigned char *rnd, size_t rn, unsigned char *to, size_t room) { return 1; }
#endif
/* Time.at(t.to_f) of Ruby, in nanoseconds: what a moment becomes when it has been through a float, as a job's
   scheduled time has (ActiveJob hands the adapter scheduled_at.to_f). */
int64_t bor_c_float_time(int64_t ns) {
  double f = (double)ns / 1e9, s = floor(f);
  return (int64_t)s * 1000000000LL + (int64_t)floor((f - s) * 1e9);
}
