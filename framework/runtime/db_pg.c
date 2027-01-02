/* The same calls as db.c, over PostgreSQL's own client library. Every statement is prepared once per connection;
   values travel as text, which the server reads as the column's type.

   While a request is answered (bor_db_request), a SELECT asked again with the same text and the same values is
   answered from what the database said the first time, as Active Record's query cache answers it for Rails: kept for
   each connection by itself, and all of it dropped when the connection is sent anything that may change a row
   (whatever is neither a SELECT nor the start or the keeping of a transaction). A SELECT that locks rows, or calls
   for the next number of a sequence or an advisory lock, is always sent. */
#include <libpq-fe.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
typedef struct Kept { struct Kept *next; char *key; size_t n; PGresult *r; int held, gone; } Kept;
typedef struct Db { struct Db *next; PGconn *c; unsigned epoch, names; int64_t changes; char error[512]; Kept *kept; } Db;
typedef struct { Db *db; char *sql; char name[24]; unsigned epoch; int n, row, reads; char **v; size_t *room; int *null; PGresult *r; Kept *k; } St;
static Db *all;
static int asking;
#define DB(h) ((Db *)(uintptr_t)(h))
#define ST(h) ((St *)(uintptr_t)(h))

static void quiet(void *a, const char *m) { (void)a; (void)m; }
static int settle(Db *d) { /* what the Rails adapter sets on every connection */
  PGresult *r = PQexec(d->c, "SET client_min_messages TO 'warning'; SET standard_conforming_strings = on; SET intervalstyle = iso_8601; SET timezone TO 'UTC'; SET datestyle TO 'ISO'");
  int ok = PQresultStatus(r) == PGRES_COMMAND_OK; PQclear(r); d->epoch++; return ok;
}
uint64_t bor_db_open(const char *url, size_t n) {
  char *u = malloc(n + 1); memcpy(u, url, n); u[n] = 0;
  if (!strncmp(u, "postgis:", 8)) memmove(u + 3, u + 7, n - 6);
  Db *d = calloc(1, sizeof *d); d->c = PQconnectdb(u); free(u);
  PQsetNoticeProcessor(d->c, quiet, 0);
  if (PQstatus(d->c) != CONNECTION_OK || !settle(d)) { fprintf(stderr, "%s", PQerrorMessage(d->c)); PQfinish(d->c); free(d); return 0; }
  d->next = all; all = d;
  return (uintptr_t)d;
}
/* What was kept for a connection is dropped; an answer a statement is still reading goes when it lets go of it. */
static void forget(Db *d) {
  for (Kept *k = d->kept, *next; k; k = next) {
    next = k->next; k->gone = 1;
    if (!k->held) { PQclear(k->r); free(k->key); free(k); }
  }
  d->kept = 0;
}
static void let_go(St *s) {
  Kept *k = s->k;
  if (k) { s->k = 0; s->r = 0; if (!--k->held && k->gone) { PQclear(k->r); free(k->key); free(k); } }
}
/* A request begins (1) or is over (0): nothing is kept from one to the next, and nothing outside one. */
void bor_db_request(int on) { asking = on; for (Db *d = all; d; d = d->next) forget(d); }
static int word(const char *sql, const char *w) {
  size_t n = strlen(w);
  for (const char *p = sql; *p; p++) if (!strncasecmp(p, w, n)) return 1;
  return 0;
}
/* 1: a SELECT whose answer may be kept. 0: one that must be sent, or what changes nothing. -1: anything else. */
static int reads(const char *sql) {
  while (*sql == ' ' || *sql == '\n' || *sql == '(') sql++;
  if (!strncasecmp(sql, "SELECT", 6)) return !(word(sql, " FOR UPDATE") || word(sql, " FOR SHARE") || word(sql, " FOR NO KEY") || word(sql, " FOR KEY") || word(sql, "nextval") || word(sql, "setval") || word(sql, "advisory") ||
    /* (Solid Cache reads its entries past the query cache: another process may have written one meanwhile) */
    word(sql, "solid_cache_entries"));
  if (!strncasecmp(sql, "BEGIN", 5) || !strncasecmp(sql, "COMMIT", 6) || !strncasecmp(sql, "SAVEPOINT", 9) || !strncasecmp(sql, "RELEASE", 7)) return 0;
  return -1;
}
static int fail(St *s, const char *m) { snprintf(s->db->error, sizeof s->db->error, "%s", m); return -1; }
static int prepare(St *s) {
  if (s->epoch == s->db->epoch) return 1;
  snprintf(s->name, sizeof s->name, "b%u", ++s->db->names);
  PGresult *r = PQprepare(s->db->c, s->name, s->sql, 0, 0);
  int ok = PQresultStatus(r) == PGRES_COMMAND_OK;
  if (ok) s->epoch = s->db->epoch; else fail(s, PQresultErrorMessage(r));
  PQclear(r); return ok;
}
/* ? becomes $1, $2, ... outside quotes */
/* The ids of a list are written into the SQL on PostgreSQL (Rt.ids_in): no limit is asked. */
int64_t bor_db_max_vars(uint64_t db) { (void)db; return 0; }
uint64_t bor_db_prepare(uint64_t h, const char *sql, size_t n) {
  St *s = calloc(1, sizeof *s); s->db = DB(h); s->row = -1; s->sql = malloc(n * 6 + 1); s->reads = 2;
  char *o = s->sql, q = 0;
  for (size_t i = 0; i < n; i++) {
    if (q) { if (sql[i] == q) q = 0; } else if (sql[i] == '\'' || sql[i] == '"') q = sql[i];
    /* \? is a question mark of the SQL's own (the jsonb operator), not the place of a value. */
    if (!q && sql[i] == '\\' && i + 1 < n && sql[i + 1] == '?') { *o++ = '?'; i++; continue; }
    if (sql[i] == '?' && !q) o += sprintf(o, "$%d", ++s->n); else *o++ = sql[i];
  }
  *o = 0;
  if (!strcmp(s->sql, "BEGIN IMMEDIATE")) strcpy(s->sql, "BEGIN");
  s->v = calloc(s->n + 1, sizeof *s->v); s->room = calloc(s->n + 1, sizeof *s->room); s->null = calloc(s->n + 1, sizeof *s->null);
  if (PQstatus(s->db->c) != CONNECTION_OK) { PQreset(s->db->c); settle(s->db); }
  return prepare(s) ? (uintptr_t)s : 0;
}
static char *room(St *s, int i, size_t n) {
  if (s->room[i] < n) { s->v[i] = realloc(s->v[i], n); s->room[i] = n; }
  s->null[i] = 0; return s->v[i];
}
void bor_db_int(uint64_t h, int32_t i, int64_t v) { sprintf(room(ST(h), i - 1, 24), "%lld", (long long)v); }
void bor_db_real(uint64_t h, int32_t i, double v) { sprintf(room(ST(h), i - 1, 40), "%.17g", v); }
void bor_db_text(uint64_t h, int32_t i, const char *p, size_t n) { char *t = room(ST(h), i - 1, n + 1); if (n) memcpy(t, p, n); t[n] = 0; }
/* Bytes for a bytea column: as \\x and two hexadecimal digits a byte. */
void bor_db_blob(uint64_t h, int32_t i, const char *p, size_t n) { char *t = room(ST(h), i - 1, 2 * n + 3); t[0] = '\\'; t[1] = 'x'; for (size_t k = 0; k < n; k++) sprintf(t + 2 + 2 * k, "%02x", (unsigned char)p[k]); t[2 + 2 * n] = 0; }
void bor_db_null(uint64_t h, int32_t i) { ST(h)->null[i - 1] = 1; }
/* The statement with its values, as what a kept answer is found by. */
static char *key_of(St *s, size_t *n) {
  size_t len = strlen(s->sql) + 1;
  for (int i = 0; i < s->n; i++) len += (s->null[i] ? 0 : strlen(s->v[i])) + 2;
  char *k = malloc(len), *o = k;
  o += sprintf(o, "%s", s->sql) + 1;
  for (int i = 0; i < s->n; i++) { *o++ = s->null[i] ? 'n' : 'v'; if (!s->null[i]) { size_t m = strlen(s->v[i]); memcpy(o, s->v[i], m); o += m; } *o++ = 0; }
  *n = (size_t)(o - k);
  return k;
}
static int run(St *s) {
  Db *d = s->db; const char *v[64], **vs = s->n > 64 ? malloc(s->n * sizeof *vs) : v;
  for (int i = 0; i < s->n; i++) vs[i] = s->null[i] ? 0 : s->v[i];
  int ok = -1;
  char *key = 0; size_t key_n = 0;
  if (s->reads == 2) s->reads = reads(s->sql);
  if (s->reads < 0) forget(d);
  else if (s->reads == 1 && asking) {
    key = key_of(s, &key_n);
    for (Kept *k = d->kept; k; k = k->next) if (k->n == key_n && !memcmp(k->key, key, key_n)) {
      free(key); if (vs != v) free(vs);
      s->k = k; k->held++; s->r = k->r; s->row = -1; d->changes = atoll(PQcmdTuples(k->r));
      return 1;
    }
  }
  for (int t = 0; t < 2; t++) {
    /* A connection found dead is opened again; what was only read is asked once more. */
    if (PQstatus(d->c) != CONNECTION_OK) { PQreset(d->c); if (PQstatus(d->c) != CONNECTION_OK || !settle(d)) { fail(s, PQerrorMessage(d->c)); break; } }
    if (!prepare(s)) break;
    s->r = PQexecPrepared(d->c, s->name, s->n, vs, 0, 0, 0);
    ExecStatusType k = PQresultStatus(s->r);
    if (k == PGRES_TUPLES_OK || k == PGRES_COMMAND_OK) {
      d->changes = atoll(PQcmdTuples(s->r)); s->row = -1; ok = 1;
      if (key && k == PGRES_TUPLES_OK) { Kept *e = calloc(1, sizeof *e); e->key = key; e->n = key_n; e->r = s->r; e->held = 1; e->next = d->kept; d->kept = e; s->k = e; key = 0; }
      break;
    }
    fail(s, PQresultErrorMessage(s->r)); PQclear(s->r); s->r = 0;
    if (PQstatus(d->c) == CONNECTION_OK || strncmp(s->sql, "SELECT", 6)) break;
  }
  if (vs != v) free(vs);
  free(key);
  return ok;
}
int32_t bor_db_step(uint64_t h) {
  St *s = ST(h);
  if (!s->r && run(s) < 0) return -1;
  return ++s->row < PQntuples(s->r);
}
void bor_db_reset(uint64_t h) { St *s = ST(h); if (s->k) let_go(s); else if (s->r) PQclear(s->r); s->r = 0; s->row = -1; }
void bor_db_finish(uint64_t h) {
  St *s = ST(h); bor_db_reset(h);
  if (s->epoch == s->db->epoch) { char q[40]; sprintf(q, "DEALLOCATE %s", s->name); PQclear(PQexec(s->db->c, q)); }
  for (int i = 0; i < s->n; i++) free(s->v[i]);
  free(s->v); free(s->room); free(s->null); free(s->sql); free(s);
}
int32_t bor_db_is_null(uint64_t h, int32_t i) { return PQgetisnull(ST(h)->r, ST(h)->row, i); }
/* text, varchar, bpchar, name */
/* a row asked for as it comes: how many values, and what each is as Rails' adapter reads it: 0 null, 1 a whole
   number (int2, int4, int8, oid), 2 a float, 3 a text (text, varchar, bpchar, name, unknown), 4 a timestamp without
   zone, 5 a boolean, 9 anything else */
int32_t bor_db_cols(uint64_t h) { return ST(h)->r ? PQnfields(ST(h)->r) : 0; }
int32_t bor_db_kind(uint64_t h, int32_t i) {
  if (PQgetisnull(ST(h)->r, ST(h)->row, i)) return 0;
  Oid t = PQftype(ST(h)->r, i);
  return t == 20 || t == 21 || t == 23 || t == 26 ? 1 : t == 700 || t == 701 ? 2 : t == 25 || t == 1043 || t == 1042 || t == 19 || t == 705 ? 3 : t == 1114 ? 4 : t == 16 ? 5 : 9;
}
int32_t bor_db_is_text(uint64_t h, int32_t i) { Oid t = PQftype(ST(h)->r, i); return t == 25 || t == 1043 || t == 1042 || t == 19; }
int64_t bor_db_col_int(uint64_t h, int32_t i) { const char *t = PQgetvalue(ST(h)->r, ST(h)->row, i); return *t == 't' ? 1 : *t == 'f' ? 0 : atoll(t); }
double bor_db_col_real(uint64_t h, int32_t i) { return strtod(PQgetvalue(ST(h)->r, ST(h)->row, i), 0); }
uint64_t bor_db_col_len(uint64_t h, int32_t i) { return PQgetlength(ST(h)->r, ST(h)->row, i); }
void bor_db_col_copy(uint64_t h, int32_t i, char *to, size_t n) { if (n) memcpy(to, PQgetvalue(ST(h)->r, ST(h)->row, i), n); }
int64_t bor_db_last_id(uint64_t h) { (void)h; return 0; }
int64_t bor_db_changes(uint64_t h) { return DB(h)->changes; }
uint64_t bor_db_error(uint64_t h, char *to, size_t n) { size_t k = strlen(DB(h)->error); if (k > n) k = n; memcpy(to, DB(h)->error, k); return k; }
/* An app's own read-only SQLite connection has no place beside PostgreSQL: it never opens, and so is Rails'. */
uint64_t bor_db_open_ro(const char *path, size_t n) { (void)path; (void)n; return 0; }
int64_t bor_db_data_version(uint64_t db) { (void)db; return -1; }
void bor_db_close(uint64_t db) { (void)db; }
