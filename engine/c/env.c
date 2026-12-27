/* The process environment, which the C library, child processes and the program share. */
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

extern char **environ;

static int64_t copy_out(const char *s, unsigned char *out, size_t cap) {
  size_t n = strlen(s);
  memcpy(out, s, n < cap ? n : cap);
  return (int64_t)n;
}

/* The value of a variable, or -1. The length may be more than what fits. */
int64_t bor_env_get(const char *name, unsigned char *out, size_t cap) {
  const char *s = getenv(name);
  return s ? copy_out(s, out, cap) : -1;
}

/* Line `i` of the environment, or -1 past the last. */
int64_t bor_env_line(uint64_t i, unsigned char *out, size_t cap) { return environ && environ[i] ? copy_out(environ[i], out, cap) : -1; }

int64_t bor_env_size(void) {
  int64_t n = 0;
  if (environ) while (environ[n]) n++;
  return n;
}

/* Set or remove a variable: 0, or an error number. */
int64_t bor_env_set(const char *name, const char *value) { return setenv(name, value, 1) ? errno : 0; }
int64_t bor_env_unset(const char *name) { return unsetenv(name) ? errno : 0; }
