// String#crypt, with the system's own libcrypt as CRuby uses it. It is only looked for when a program asks.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef char *(*crypt_fn)(const char *, const char *);

/* The length of the result. -1 when there is no libcrypt, or -1 minus the error number. */
int bor_crypt(const unsigned char *text, size_t n, const unsigned char *salt, size_t m, unsigned char *out, size_t cap) {
    static crypt_fn found;
    if (!found) {
        const char *names[] = {"libcrypt.so.2", "libcrypt.so.1", "libcrypt.so"};
        for (int i = 0; i < 3 && !found; i++) {
            void *lib = dlopen(names[i], RTLD_NOW | RTLD_LOCAL);
            if (lib) found = (crypt_fn)dlsym(lib, "crypt");
        }
        if (!found) return -1;
    }
    char *a = malloc(n + 1), *b = malloc(m + 1);
    memcpy(a, text, n); a[n] = 0;
    memcpy(b, salt, m); b[m] = 0;
    errno = 0;
    const char *r = found(a, b);
    int error = errno;
    free(a); free(b);
    if (!r || r[0] == '*') return -1 - (error ? error : EINVAL);
    size_t len = strlen(r);
    if (len > cap) len = cap;
    memcpy(out, r, len);
    return (int)len;
}
