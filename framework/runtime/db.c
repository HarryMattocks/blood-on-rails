/* A thin layer over SQLite: handles travel as 64-bit numbers, text as pointer and length. */
#include <sqlite3.h>
#include <stdint.h>
#include <string.h>
#define DB(h) ((sqlite3 *)(uintptr_t)(h))
#define ST(h) ((sqlite3_stmt *)(uintptr_t)(h))
uint64_t bor_db_open(const char *path, size_t n) {
  char name[4096]; sqlite3 *db;
  if (n >= sizeof name) return 0;
  memcpy(name, path, n); name[n] = 0;
  if (sqlite3_open_v2(name, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, 0) != SQLITE_OK) { sqlite3_close(db); return 0; }
  sqlite3_busy_timeout(db, 5000);
  /* What the Rails adapter sets on every connection. */
  sqlite3_exec(db, "PRAGMA foreign_keys=ON;PRAGMA journal_mode=WAL;PRAGMA synchronous=NORMAL;PRAGMA mmap_size=134217728;PRAGMA journal_size_limit=67108864;PRAGMA cache_size=2000", 0, 0, 0);
  return (uintptr_t)db;
}
uint64_t bor_db_prepare(uint64_t db, const char *sql, size_t n) {
  sqlite3_stmt *s = 0;
  return sqlite3_prepare_v3(DB(db), sql, (int)n, SQLITE_PREPARE_PERSISTENT, &s, 0) == SQLITE_OK ? (uintptr_t)s : 0;
}
void bor_db_int(uint64_t s, int32_t i, int64_t v) { sqlite3_bind_int64(ST(s), i, v); }
void bor_db_real(uint64_t s, int32_t i, double v) { sqlite3_bind_double(ST(s), i, v); }
void bor_db_text(uint64_t s, int32_t i, const char *p, size_t n) { sqlite3_bind_text64(ST(s), i, n ? p : "", n, SQLITE_TRANSIENT, SQLITE_UTF8); }
void bor_db_blob(uint64_t s, int32_t i, const char *p, size_t n) { sqlite3_bind_blob64(ST(s), i, n ? p : "", n, SQLITE_TRANSIENT); }
void bor_db_null(uint64_t s, int32_t i) { sqlite3_bind_null(ST(s), i); }
/* 1 a row, 0 done, -1 an error */
int32_t bor_db_step(uint64_t s) { int r = sqlite3_step(ST(s)); return r == SQLITE_ROW ? 1 : r == SQLITE_DONE ? 0 : -1; }
void bor_db_reset(uint64_t s) { sqlite3_reset(ST(s)); }
int32_t bor_db_is_null(uint64_t s, int32_t i) { return sqlite3_column_type(ST(s), i) == SQLITE_NULL; }
int32_t bor_db_is_text(uint64_t s, int32_t i) { return sqlite3_column_type(ST(s), i) == SQLITE_TEXT; }
/* a row asked for as it comes: how many values, and what each is (0 null, 1 integer, 2 float, 3 text, 9 other) */
int32_t bor_db_cols(uint64_t s) { return sqlite3_column_count(ST(s)); }
int32_t bor_db_kind(uint64_t s, int32_t i) { int t = sqlite3_column_type(ST(s), i); return t == SQLITE_NULL ? 0 : t == SQLITE_INTEGER ? 1 : t == SQLITE_FLOAT ? 2 : t == SQLITE_TEXT ? 3 : 9; }
int64_t bor_db_col_int(uint64_t s, int32_t i) { return sqlite3_column_int64(ST(s), i); }
double bor_db_col_real(uint64_t s, int32_t i) { return sqlite3_column_double(ST(s), i); }
uint64_t bor_db_col_len(uint64_t s, int32_t i) { sqlite3_column_text(ST(s), i); return (uint64_t)sqlite3_column_bytes(ST(s), i); }
void bor_db_col_copy(uint64_t s, int32_t i, char *to, size_t n) { if (n) memcpy(to, sqlite3_column_text(ST(s), i), n); }
int64_t bor_db_last_id(uint64_t db) { return sqlite3_last_insert_rowid(DB(db)); }
int64_t bor_db_changes(uint64_t db) { return sqlite3_changes64(DB(db)); }
uint64_t bor_db_error(uint64_t db, char *to, size_t n) { const char *m = sqlite3_errmsg(DB(db)); size_t k = strlen(m); if (k > n) k = n; memcpy(to, m, k); return k; }
void bor_db_finish(uint64_t s) { sqlite3_finalize(ST(s)); }
int64_t bor_db_max_vars(uint64_t db) { return sqlite3_limit(DB(db), SQLITE_LIMIT_VARIABLE_NUMBER, -1); }
/* An app's own connection, read only, and the count of commits other connections made that it has seen. */
uint64_t bor_db_open_ro(const char *path, size_t n) {
  char name[4096]; sqlite3 *db;
  if (n >= sizeof name) return 0;
  memcpy(name, path, n); name[n] = 0;
  if (sqlite3_open_v2(name, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, 0) != SQLITE_OK) { sqlite3_close(db); return 0; }
  sqlite3_busy_timeout(db, 5000);
  return (uintptr_t)db;
}
int64_t bor_db_data_version(uint64_t db) {
  sqlite3_stmt *s = 0; int64_t v = -1;
  if (sqlite3_prepare_v2(DB(db), "PRAGMA data_version", -1, &s, 0) != SQLITE_OK) return -1;
  if (sqlite3_step(s) == SQLITE_ROW) v = sqlite3_column_int64(s, 0);
  sqlite3_finalize(s);
  return v;
}
void bor_db_close(uint64_t db) { sqlite3_close_v2(DB(db)); }
/* (Answers are kept for a request only where the database is a server that is asked over a line: db_pg.c.) */
void bor_db_request(int on) { (void)on; }
