#define _GNU_SOURCE
/* Everything secret is done by OpenSSL, the library Ruby itself uses: sessions, tokens, signatures, keys. 0 is success. */
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/hmac.h>
#include <openssl/rand.h>
#include <openssl/sha.h>
#include <openssl/core_names.h>
#include <openssl/params.h>
#include <dirent.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
/* OpenSSL 3 looks an algorithm up by its name whenever one is used through EVP_sha256() and its kin, which costs more
   than the work itself on a cookie. So each is looked up once, and each thread keeps the contexts it works with. */
static const EVP_MD *md256(void) { static const EVP_MD *m; if (!m) { const EVP_MD *f = EVP_MD_fetch(0, "SHA256", 0); m = f ? f : EVP_sha256(); } return m; }
int32_t bor_c_random(unsigned char *to, size_t n) { return RAND_bytes(to, (int)n) == 1 ? 0 : 1; }
int32_t bor_c_equal(const unsigned char *a, size_t n, const unsigned char *b, size_t m) { return n == m && CRYPTO_memcmp(a, b, n) == 0; }
void bor_c_sha256(const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  static __thread EVP_MD_CTX *c; unsigned len = 32;
  if (room != 32) return;
  if (!c) c = EVP_MD_CTX_new();
  if (!c || EVP_DigestInit_ex2(c, md256(), 0) != 1 || EVP_DigestUpdate(c, p, n) != 1 || EVP_DigestFinal_ex(c, to, &len) != 1) SHA256(p, n, to);
}
/* MD5, for what an app makes its own marks with (Digest::MD5.hexdigest): never for anything secret */
int32_t bor_c_md5(const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  unsigned len = 16;
  if (room != 16) return 1;
  return EVP_Digest(p, n, to, &len, EVP_md5(), 0) == 1 ? 0 : 1;
}
/* `to` of 20 bytes asks for SHA-1, of 32 for SHA-256 */
int32_t bor_c_hmac(const unsigned char *k, size_t kn, const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  static __thread EVP_MAC_CTX *kept[2];
  int one = room == 20; size_t len = 0;
  if (room != 20 && room != 32) return 1;
  if (!kept[one]) {
    EVP_MAC *m = EVP_MAC_fetch(0, "HMAC", 0);
    OSSL_PARAM how[] = { OSSL_PARAM_construct_utf8_string(OSSL_MAC_PARAM_DIGEST, one ? "SHA1" : "SHA256", 0), OSSL_PARAM_construct_end() };
    kept[one] = m ? EVP_MAC_CTX_new(m) : 0;
    EVP_MAC_free(m);
    if (kept[one] && EVP_MAC_CTX_set_params(kept[one], how) != 1) { EVP_MAC_CTX_free(kept[one]); kept[one] = 0; }
    if (!kept[one]) return 1;
  }
  /* A key is always given: without one the context would go on with the last. */
  return EVP_MAC_init(kept[one], kn ? k : (const unsigned char *)"", kn, 0) == 1 && EVP_MAC_update(kept[one], p, n) == 1 && EVP_MAC_final(kept[one], to, &len, room) == 1 && len == room ? 0 : 1;
}
int32_t bor_c_pbkdf2(const char *pass, size_t pn, const unsigned char *salt, size_t sn, int32_t rounds, unsigned char *to, size_t n) {
  return PKCS5_PBKDF2_HMAC(pass, (int)pn, salt, (int)sn, rounds, EVP_sha256(), (int)n, to) == 1 ? 0 : 1;
}
static const EVP_CIPHER *gcm(size_t key) {
  static const EVP_CIPHER *kept[2]; int small = key == 16;
  if (key != 32 && key != 16) return 0;
  if (!kept[small]) { const EVP_CIPHER *f = EVP_CIPHER_fetch(0, small ? "AES-128-GCM" : "AES-256-GCM", 0); kept[small] = f ? f : small ? EVP_aes_128_gcm() : EVP_aes_256_gcm(); }
  return kept[small];
}
static EVP_CIPHER_CTX *clean(void) { static __thread EVP_CIPHER_CTX *c; if (!c) c = EVP_CIPHER_CTX_new(); else EVP_CIPHER_CTX_reset(c); return c; }
/* `to` holds the text and then the 16 bytes that prove it. */
int32_t bor_c_seal(const unsigned char *k, size_t kn, const unsigned char *iv, size_t in, const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  EVP_CIPHER_CTX *c = clean(); int l = 0, m = 0;
  int ok = c && gcm(kn) && in == 12 && room == n + 16 && EVP_EncryptInit_ex(c, gcm(kn), 0, k, iv) == 1 && EVP_EncryptUpdate(c, to, &l, p, (int)n) == 1
    && EVP_EncryptFinal_ex(c, to + l, &m) == 1 && EVP_CIPHER_CTX_ctrl(c, EVP_CTRL_GCM_GET_TAG, 16, to + n) == 1;
  if (c) EVP_CIPHER_CTX_reset(c);
  return ok ? 0 : 1;
}
int32_t bor_c_open(const unsigned char *k, size_t kn, const unsigned char *iv, size_t in, const unsigned char *p, size_t n, unsigned char *to, size_t room) {
  if (n < 16 || room != n - 16) return 1;
  EVP_CIPHER_CTX *c = clean(); int l = 0, m = 0; size_t t = n - 16;
  int ok = c && gcm(kn) && in == 12 && EVP_DecryptInit_ex(c, gcm(kn), 0, k, iv) == 1 && EVP_DecryptUpdate(c, to, &l, p, (int)t) == 1
    && EVP_CIPHER_CTX_ctrl(c, EVP_CTRL_GCM_SET_TAG, 16, (void *)(p + t)) == 1 && EVP_DecryptFinal_ex(c, to + l, &m) == 1;
  if (!ok) OPENSSL_cleanse(to, room);
  if (c) EVP_CIPHER_CTX_reset(c);
  return ok ? 0 : 1;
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
/* Zlib::GzipWriter as Rack::Deflater drives it: the header Ruby writes (no name, the time given, made on Unix), the body
   written once where it is not empty and flushed, then finished; the sum and the length after it. The length, or -1
   when it does not fit. */
int64_t bor_c_gzip(const unsigned char *p, size_t n, uint32_t mtime, unsigned char *to, size_t room) {
  z_stream z; size_t at = 0; uLong sum = crc32(0, Z_NULL, 0);
  if (room < 64) return -1;
  memset(&z, 0, sizeof z);
  if (deflateInit2(&z, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) return -1;
  to[at++] = 0x1f; to[at++] = 0x8b; to[at++] = 8; to[at++] = 0;
  to[at++] = mtime & 255; to[at++] = (mtime >> 8) & 255; to[at++] = (mtime >> 16) & 255; to[at++] = (mtime >> 24) & 255;
  to[at++] = 0; to[at++] = 3;
  z.next_out = to + at; z.avail_out = (uInt)(room - at - 8);
  if (n > 0) {
    sum = crc32_z(sum, p, n);
    z.next_in = (Bytef *)p; z.avail_in = (uInt)n;
    if (deflate(&z, Z_NO_FLUSH) != Z_OK || z.avail_in != 0 || z.avail_out == 0) { deflateEnd(&z); return -1; }
    if (deflate(&z, Z_SYNC_FLUSH) != Z_OK || z.avail_out == 0) { deflateEnd(&z); return -1; }
  }
  if (deflate(&z, Z_FINISH) != Z_STREAM_END) { deflateEnd(&z); return -1; }
  at = (size_t)(z.next_out - to);
  deflateEnd(&z);
  to[at++] = sum & 255; to[at++] = (sum >> 8) & 255; to[at++] = (sum >> 16) & 255; to[at++] = (sum >> 24) & 255;
  to[at++] = n & 255; to[at++] = (n >> 8) & 255; to[at++] = (n >> 16) & 255; to[at++] = (n >> 24) & 255;
  return (int64_t)at;
}
/* Brotli is linked only into an app that has Rack::Brotli (brotli.c): for every other this stands in its place. */
__attribute__((weak)) int64_t bor_c_brotli(const unsigned char *p, size_t n, int32_t quality, unsigned char *to, size_t room) {
  (void)p; (void)n; (void)quality; (void)to; (void)room; return -1;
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
/* Whether public/ may hold a file for this path: 0 when nothing in the folder begins as the path does. The folder is
   looked at once a second at most, so that a page costs no look at the disk. */
/* How many bytes of its stack this thread has left. */
int64_t bor_c_stack_left(void) {
  static __thread char *low; char here;
  if (!low) {
#ifdef __APPLE__
    low = (char *)pthread_get_stackaddr_np(pthread_self()) - pthread_get_stacksize_np(pthread_self());
#else
    pthread_attr_t a; void *at = 0; size_t size = 0;
    if (!pthread_getattr_np(pthread_self(), &a)) { pthread_attr_getstack(&a, &at, &size); pthread_attr_destroy(&a); }
    low = at;
#endif
  }
  return low ? (int64_t)(&here - low) : INT64_MAX;
}
/* How long a file is, or -1; what fits of it is written to `to`. */
int64_t bor_c_file_read(const char *path, size_t n, uint8_t *to, size_t room) {
  char *name = strndup(path, n); if (!name) return -1;
  FILE *f = fopen(name, "rb"); free(name); if (!f) return -1;
  int64_t size = fseek(f, 0, SEEK_END) ? -1 : (int64_t)ftell(f);
  if (size > 0 && room > (size_t)size) { rewind(f); if (fread(to, 1, (size_t)size, f) != (size_t)size) size = -1; }
  fclose(f); return size;
}
int32_t bor_c_public_may(const char *dir, size_t dn, const char *path, size_t n) {
  static __thread char **names; static __thread size_t count; static __thread time_t at; static __thread char *of;
  struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
  if (!of || strlen(of) != dn || memcmp(of, dir, dn) || t.tv_sec != at) {
    char *d = strndup(dir, dn); struct dirent **l = 0; int k = d ? scandir(d, &l, 0, 0) : -1;
    for (size_t i = 0; i < count; i++) free(names[i]);
    free(names); names = 0; count = 0; free(of); of = d; at = t.tv_sec;
    if (k > 0) { names = calloc((size_t)k, sizeof *names); for (int i = 0; i < k; i++) { if (names) names[count++] = strdup(l[i]->d_name); free(l[i]); } free(l); }
  }
  while (n && *path == '/') path++, n--;
  size_t s = 0; while (s < n && path[s] != '/') { if (path[s] == '%') return 1; s++; }
  if (!s) { path = "index"; s = 5; }
  for (size_t i = 0; i < count; i++) if (names[i] && !strncmp(names[i], path, s) && (!names[i][s] || !strncmp(names[i] + s, ".html", 5))) return 1;
  return 0;
}
