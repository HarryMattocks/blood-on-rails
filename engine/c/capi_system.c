/* The C API library: structs, ranges, times, files, threads, fibers, evaluation, warnings and trace points. */
#include "capi.h"
#include <ruby/debug.h>
#include <ruby/ractor.h>
#include <ruby/random.h>
#include <ruby/version.h>
#include <ruby/vm.h>
#include <ruby/thread_native.h>
#include <fcntl.h>
#include <math.h>
#include <poll.h>
#include <pthread.h>
#include <semaphore.h>
#include <signal.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define SYM(name) ID2SYM(rb_intern(name))

/* ---------- variables that headers name ---------- */

VALUE rb_stdin, rb_stdout, rb_stderr, rb_fs, rb_output_fs, rb_rs, rb_default_rs, rb_output_rs, rb_argv0;
const char ruby_hexdigits[] = "0123456789abcdef0123456789ABCDEF";
const int ruby_api_version[] = {3, 3, 0};
const char ruby_version[] = "3.3.14";
const char ruby_engine[] = "ruby";
const int ruby_patchlevel = 0;
#undef rb_f_notimplement
VALUE rb_f_notimplement(int argc, const VALUE *argv, VALUE self, VALUE marker) { rb_notimplement(); }
VALUE (*const rb_f_notimplement_)(int, const VALUE *, VALUE, VALUE) = rb_f_notimplement;
/* As they are when an extension is loaded. */
void Init_MemoryView(void);
void bor_globals(void) {
  static int made;
  struct { VALUE *at; const char *name; } all[] = {{&rb_stdin, "$stdin"}, {&rb_stdout, "$stdout"}, {&rb_stderr, "$stderr"}, {&rb_fs, "$;"}, {&rb_output_fs, "$,"}, {&rb_rs, "$/"}, {&rb_output_rs, "$\\"}, {&rb_argv0, "$0"}};
  for (size_t i = 0; i < sizeof all / sizeof *all; i++) { *all[i].at = rb_gv_get(all[i].name); if (!made) rb_gc_register_address(all[i].at); }
  if (!made) { rb_default_rs = rb_str_freeze(rb_utf8_str_new_cstr("\n")); rb_gc_register_address(&rb_default_rs); Init_MemoryView(); }
  made = 1;
}
VALUE *(rb_ruby_verbose_ptr)(void) { static VALUE v; v = rb_gv_get("$VERBOSE"); return &v; }
VALUE *(rb_ruby_debug_ptr)(void) { static VALUE v; v = rb_gv_get("$DEBUG"); return &v; }

/* ---------- structs and ranges ---------- */

static VALUE list_of(const char *first, va_list ap) { VALUE a = rb_ary_new(); for (const char *n = first; n; n = va_arg(ap, const char *)) rb_ary_push(a, SYM(n)); return a; }
static VALUE define_struct(VALUE up, VALUE name, VALUE names) {
  VALUE args = rb_ary_new();
  if (!NIL_P(name)) rb_ary_push(args, name);
  rb_ary_concat(args, names);
  return rb_funcallv(up, rb_intern("new"), (int)RARRAY_LEN(args), RARRAY_CONST_PTR(args));
}
VALUE (rb_struct_define)(const char *name, ...) {
  va_list ap;
  va_start(ap, name);
  VALUE names = list_of(va_arg(ap, const char *), ap);
  va_end(ap);
  VALUE k = define_struct(rb_cStruct, name ? rb_str_new_cstr(name) : Qnil, names);
  rb_gc_register_mark_object(k);
  return k;
}
VALUE (rb_struct_define_under)(VALUE under, const char *name, ...) {
  va_list ap;
  va_start(ap, name);
  VALUE names = list_of(va_arg(ap, const char *), ap);
  va_end(ap);
  VALUE k = define_struct(rb_cStruct, Qnil, names);
  rb_const_set(under, rb_intern(name), k);
  rb_gc_register_mark_object(k);
  return k;
}
static VALUE struct_without_accessors(VALUE under, const char *name, VALUE up, rb_alloc_func_t alloc, VALUE names) {
  VALUE k = under ? rb_define_class_under(under, name, up) : name ? rb_define_class(name, up) : rb_class_new(up);
  rb_ivar_set(k, rb_intern("__members__"), names);
  if (alloc) rb_define_alloc_func(k, alloc);
  return k;
}
VALUE (rb_struct_define_without_accessor)(const char *name, VALUE up, rb_alloc_func_t alloc, ...) {
  va_list ap;
  va_start(ap, alloc);
  VALUE names = list_of(va_arg(ap, const char *), ap);
  va_end(ap);
  return struct_without_accessors(0, name, up, alloc, names);
}
VALUE (rb_data_define)(VALUE up, ...) {
  va_list ap;
  va_start(ap, up);
  if (up) Check_Type(up, T_CLASS);
  VALUE names = list_of(va_arg(ap, const char *), ap);
  va_end(ap);
  return rb_funcallv(up ? up : bor_path("Data"), rb_intern("define"), (int)RARRAY_LEN(names), RARRAY_CONST_PTR(names));
}
VALUE (rb_struct_alloc)(VALUE k, VALUE values) { return rb_class_new_instance((int)RARRAY_LEN(values), RARRAY_CONST_PTR(values), k); }
VALUE (rb_struct_initialize)(VALUE s, VALUE values) {
  if (RTEST(rb_obj_is_kind_of(s, bor_path("Data")))) {
    VALUE names = rb_struct_members(s), h = rb_hash_new();
    if (RARRAY_LEN(values) > RARRAY_LEN(names)) rb_raise(rb_eArgError, "struct size differs");
    for (long i = 0; i < RARRAY_LEN(names); i++) rb_hash_aset(h, rb_ary_entry(names, i), rb_ary_entry(values, i));
    rb_funcallv_kw(s, rb_intern("initialize"), 1, &h, RB_PASS_KEYWORDS);
    return Qnil;
  }
  rb_funcallv(s, rb_intern("initialize"), (int)RARRAY_LEN(values), RARRAY_CONST_PTR(values)); return Qnil; }
VALUE (rb_struct_alloc_noinit)(VALUE k) { return rb_obj_alloc(k); }
VALUE (rb_struct_s_members)(VALUE k) { return bor_call(k, "members", 0); }
VALUE (rb_struct_members)(VALUE s) { return bor_call(s, "members", 0); }
VALUE (rb_struct_new)(VALUE k, ...) {
  long n = RARRAY_LEN(rb_struct_s_members(k));
  VALUE a[n + 1];
  va_list ap;
  va_start(ap, k);
  for (long i = 0; i < n; i++) a[i] = va_arg(ap, VALUE);
  va_end(ap);
  return rb_class_new_instance((int)n, a, k);
}
VALUE (rb_struct_aref)(VALUE s, VALUE i) { return bor_core(s, rb_cStruct, "[]", 1, i); }
VALUE (rb_struct_aset)(VALUE s, VALUE i, VALUE v) { return bor_core(s, rb_cStruct, "[]=", 2, i, v); }
VALUE (rb_struct_getmember)(VALUE s, ID id) {
  if (!RTEST(rb_ary_includes(rb_struct_members(s), ID2SYM(id)))) rb_name_error(id, "`%" PRIsVALUE "' is not a struct member", rb_id2str(id));
  return rb_struct_aref(s, ID2SYM(id));
}
VALUE (rb_struct_size)(VALUE s) { return bor_core(s, rb_cStruct, "size", 0); }
VALUE (rb_range_new)(VALUE a, VALUE b, int open) { VALUE v[3] = {a, b, open ? Qtrue : Qfalse}; return rb_class_new_instance(3, v, rb_cRange); }
int (rb_range_values)(VALUE r, VALUE *a, VALUE *b, int *open) {
  if (RTEST(rb_obj_is_kind_of(r, rb_cRange))) {
    *a = bor_core(r, rb_cRange, "begin", 0);
    *b = bor_core(r, rb_cRange, "end", 0);
    *open = RTEST(bor_core(r, rb_cRange, "exclude_end?", 0));
    return 1;
  }
  if (RTEST(rb_obj_is_kind_of(r, bor_path("Enumerator::ArithmeticSequence")))) return 0;
  VALUE x = rb_check_funcall(r, rb_intern("begin"), 0, 0), y, z;
  if (x == Qundef || (y = rb_check_funcall(r, rb_intern("end"), 0, 0)) == Qundef || (z = rb_check_funcall(r, rb_intern("exclude_end?"), 0, 0)) == Qundef) return 0;
  *a = x; *b = y; *open = RTEST(z);
  return 1;
}
static VALUE span(VALUE a, VALUE b, long *begp, long *lenp, long len, int open, int err) {
  long beg = NIL_P(a) ? 0 : NUM2LONG(a), end = NIL_P(b) ? -1 : NUM2LONG(b);
  if (NIL_P(b)) open = 0;
  if (beg < 0) { beg += len; if (beg < 0) goto out; }
  if (end < 0) end += len;
  if (!open) end++;
  if (err == 0 || err == 2) { if (beg > len) goto out; if (end > len) end = len; }
  *begp = beg;
  *lenp = end - beg < 0 ? 0 : end - beg;
  return Qtrue;
out:
  return Qnil;
}
VALUE (rb_range_beg_len)(VALUE r, long *begp, long *lenp, long len, int err) {
  VALUE a, b;
  int open;
  if (!rb_range_values(r, &a, &b, &open)) return Qfalse;
  VALUE ok = span(a, b, begp, lenp, len, open, err);
  if (NIL_P(ok) && err) rb_raise(rb_eRangeError, "%+" PRIsVALUE " out of range", r);
  return ok;
}
int (rb_arithmetic_sequence_extract)(VALUE v, rb_arithmetic_sequence_components_t *c) {
  if (RTEST(rb_obj_is_kind_of(v, bor_path("Enumerator::ArithmeticSequence")))) {
    c->begin = bor_call(v, "begin", 0); c->end = bor_call(v, "end", 0); c->step = bor_call(v, "step", 0); c->exclude_end = RTEST(bor_call(v, "exclude_end?", 0));
    return 1;
  }
  if (rb_range_values(v, &c->begin, &c->end, &c->exclude_end)) { c->step = INT2FIX(1); return 1; }
  return 0;
}
VALUE (rb_arithmetic_sequence_beg_len_step)(VALUE v, long *begp, long *lenp, long *stepp, long len, int err) {
  rb_arithmetic_sequence_components_t c;
  if (!rb_arithmetic_sequence_extract(v, &c)) return Qfalse;
  long step = NIL_P(c.step) ? 1 : NUM2LONG(c.step);
  *stepp = step;
  if (step < 0) {
    if (c.exclude_end && !NIL_P(c.end)) { if (c.end == LONG2FIX(-1)) c.end = Qnil; else c.end = bor_call(c.end, "+", 1, INT2FIX(1)); c.exclude_end = 0; }
    VALUE t = c.begin; c.begin = c.end; c.end = t;
  }
  if (err == 0 && (step < -1 || step > 1)) { if (span(c.begin, c.end, begp, lenp, len, c.exclude_end, 1) == Qtrue) { if (*begp <= len && *lenp <= len) return Qtrue; } }
  else return span(c.begin, c.end, begp, lenp, len, c.exclude_end, err);
  rb_raise(rb_eRangeError, "%+" PRIsVALUE " out of range", v);
}

/* ---------- times ---------- */

VALUE (rb_time_nano_new)(time_t s, long ns) { return bor_core(rb_cTime, rb_singleton_class(rb_cTime), "at", 3, rb_ll2inum(s), LONG2NUM(ns), SYM("nsec")); }
VALUE (rb_time_new)(time_t s, long us) { return bor_core(rb_cTime, rb_singleton_class(rb_cTime), "at", 2, rb_ll2inum(s), LONG2NUM(us)); }
VALUE (rb_time_num_new)(VALUE v, VALUE off) { VALUE t = bor_core(rb_cTime, rb_singleton_class(rb_cTime), "at", 1, v); return NIL_P(off) ? t : bor_call(t, "localtime", 1, off); }
VALUE (rb_time_timespec_new)(const struct timespec *ts, int off) {
  VALUE t = rb_time_nano_new(ts->tv_sec, ts->tv_nsec);
  if (off > -86400 && off < 86400) return bor_call(t, "localtime", 1, INT2FIX(off));
  if (off == INT_MAX) return bor_call(t, "localtime", 0);
  if (off == INT_MAX - 1) return bor_call(t, "utc", 0);
  rb_raise(rb_eArgError, "utc_offset out of range");
}
void (rb_timespec_now)(struct timespec *ts) { clock_gettime(CLOCK_REALTIME, ts); }
static struct timespec spec(VALUE v, int interval) {
  struct timespec t = {0, 0};
  if (!interval && RTEST(rb_obj_is_kind_of(v, rb_cTime))) { t.tv_sec = NUM2TIMET(bor_call(v, "to_i", 0)); t.tv_nsec = NUM2LONG(bor_call(v, "nsec", 0)); return t; }
  const char *what = interval ? "time interval" : "time";
  if (RB_INTEGER_TYPE_P(v)) { t.tv_sec = NUM2TIMET(v); if (interval && t.tv_sec < 0) rb_raise(rb_eArgError, "%s must not be negative", what); return t; }
  if (RB_FLOAT_TYPE_P(v)) {
    double d = RFLOAT_VALUE(v), whole = floor(d);
    if (isnan(d)) rb_raise(rb_eFloatDomainError, "NaN");
    if (interval && d < 0) rb_raise(rb_eArgError, "%s must not be negative", what);
    if (whole >= 9223372036854775808.0 || whole < -9223372036854775808.0) rb_raise(rb_eRangeError, "%f out of Time range", d);
    t.tv_sec = (time_t)whole;
    t.tv_nsec = (long)((d - whole) * 1e9 + 0.5);
    if (t.tv_nsec >= 1000000000) { t.tv_nsec -= 1000000000; t.tv_sec++; }
    return t;
  }
  if (NIL_P(v) || RB_TYPE_P(v, T_STRING)) rb_raise(rb_eTypeError, "can't convert %" PRIsVALUE " into %s", rb_obj_class(v), what);
  VALUE both = rb_check_funcall(v, rb_intern("divmod"), 1, (VALUE[]){INT2FIX(1)});
  if (both == Qundef || NIL_P(both = rb_check_array_type(both))) rb_raise(rb_eTypeError, "can't convert %" PRIsVALUE " into %s", rb_obj_class(v), what);
  t.tv_sec = NUM2TIMET(rb_ary_entry(both, 0));
  if (interval && t.tv_sec < 0) rb_raise(rb_eArgError, "%s must not be negative", what);
  t.tv_nsec = NUM2LONG(bor_call(bor_call(rb_ary_entry(both, 1), "*", 1, INT2FIX(1000000000)), "to_i", 0));
  return t;
}
static struct timeval val(struct timespec t) { struct timeval v = {t.tv_sec, t.tv_nsec / 1000}; return v; }
struct timespec (rb_time_timespec)(VALUE v) { return spec(v, 0); }
struct timespec (rb_time_timespec_interval)(VALUE v) { return spec(v, 1); }
struct timeval (rb_time_timeval)(VALUE v) { return val(spec(v, 0)); }
struct timeval (rb_time_interval)(VALUE v) { return val(spec(v, 1)); }
VALUE (rb_time_utc_offset)(VALUE v) { return bor_call(v, "utc_offset", 0); }
VALUE (rb_time_succ)(VALUE v) { return bor_call(v, "+", 1, INT2FIX(1)); }

/* ---------- files ---------- */

#pragma GCC diagnostic ignored "-Wdeprecated-declarations"

int (rb_io_descriptor)(VALUE io) { return NUM2INT(bor_call(io, "fileno", 0)); }
VALUE (rb_io_closed_p)(VALUE io) { return bor_call(io, "closed?", 0); }
static int is_closed(VALUE io) { return RTEST(rb_io_closed_p(io)); }
int (rb_io_mode)(VALUE io) {
  if (is_closed(io)) return 0;
  int f = fcntl(rb_io_descriptor(io), F_GETFL), m = f & O_ACCMODE;
  int mode = m == O_RDONLY ? FMODE_READABLE : m == O_WRONLY ? FMODE_WRITABLE : FMODE_READWRITE;
  if (f & O_APPEND) mode |= FMODE_APPEND;
  if (RTEST(bor_call(io, "sync", 0))) mode |= FMODE_SYNC;
  if (RTEST(bor_call(io, "binmode?", 0))) mode |= FMODE_BINMODE;
  if (RTEST(bor_call(io, "tty?", 0))) mode |= FMODE_TTY;
  return mode;
}
VALUE (rb_io_path)(VALUE io) { return bor_call(io, "path", 0); }
/* Whether something read ahead is waiting. */
int (rb_io_read_pending)(rb_io_t *f) { return (int)ask1(io_ahead, f->self); }
VALUE (rb_io_timeout)(VALUE io) { return bor_call(io, "timeout", 0); }
VALUE (rb_io_set_timeout)(VALUE io, VALUE t) { return bor_call(io, "timeout=", 1, t); }
/* What CRuby keeps of an open file, as it is now. It belongs to the object, and C's changes to it are not seen. */
struct rb_io *bor_file(VALUE io) {
  ID id = rb_intern("__c_file");
  VALUE kept = rb_attr_get(io, id);
  struct rb_io *f;
  if (NIL_P(kept)) {
    f = ruby_xcalloc(1, sizeof *f);
    kept = rb_data_object_wrap(0, f, 0, RUBY_DEFAULT_FREE);
    int frozen = RTEST(rb_obj_frozen_p(io));
    if (!frozen) rb_ivar_set(io, id, kept); else rb_gc_register_mark_object(kept);
  }
  f = DATA_PTR(kept);
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
  f->self = io;
  int open = !is_closed(io);
  f->fd = open ? rb_io_descriptor(io) : -1;
  f->mode = open ? rb_io_mode(io) : 0;
  f->pathv = open && rb_respond_to(io, rb_intern("path")) ? rb_io_path(io) : Qnil;
  f->timeout = Qnil;
#pragma GCC diagnostic pop
  return f;
}
#pragma GCC diagnostic ignored "-Wdeprecated-declarations"
VALUE (rb_io_get_io)(VALUE v) { return rb_convert_type_with_id(v, T_FILE, "IO", rb_intern("to_io")); }
VALUE (rb_io_check_io)(VALUE v) { return rb_check_convert_type_with_id(v, T_FILE, "IO", rb_intern("to_io")); }
/* The IO that C said takes what is written to this one. */
VALUE (rb_io_get_write_io)(VALUE io) { VALUE w = rb_attr_get(io, rb_intern("__c_write")); return NIL_P(w) ? io : w; }
VALUE (rb_io_set_write_io)(VALUE io, VALUE w) {
  ID id = rb_intern("__c_write");
  VALUE was = rb_attr_get(io, id);
  rb_ivar_set(io, id, RTEST(w) ? w : Qnil);
  return was;
}
VALUE (rb_io_taint_check)(VALUE io) { rb_check_frozen(io); return io; }
void (rb_io_check_initialized)(rb_io_t *f) { if (!f) rb_raise(rb_eIOError, "uninitialized stream"); }
void (rb_io_check_closed)(rb_io_t *f) { rb_io_check_initialized(f); if (f->fd < 0) rb_raise(rb_eIOError, "closed stream"); }
void (rb_io_check_char_readable)(rb_io_t *f) { rb_io_check_closed(f); if (!(f->mode & FMODE_READABLE)) rb_raise(rb_eIOError, "not opened for reading"); }
void (rb_io_check_byte_readable)(rb_io_t *f) { rb_io_check_char_readable(f); }
void (rb_io_check_readable)(rb_io_t *f) { rb_io_check_char_readable(f); }
void (rb_io_check_writable)(rb_io_t *f) { rb_io_check_closed(f); if (!(f->mode & FMODE_WRITABLE)) rb_raise(rb_eIOError, "not opened for writing"); }
void (rb_io_synchronized)(rb_io_t *f) { rb_io_check_initialized(f); bor_call(f->self, "sync=", 1, Qtrue); }
void (rb_io_set_nonblock)(rb_io_t *f) { int n = fcntl(f->fd, F_GETFL); if (n == -1 || (!(n & O_NONBLOCK) && fcntl(f->fd, F_SETFL, n | O_NONBLOCK) == -1)) rb_sys_fail(0); }
FILE *(rb_io_stdio_file)(rb_io_t *f) {
  if (!f->stdio_file) f->stdio_file = fdopen(f->fd, (f->mode & FMODE_READWRITE) == FMODE_READWRITE ? "r+" : f->mode & FMODE_WRITABLE ? "w" : "r");
  return f->stdio_file;
}
VALUE (rb_io_open_descriptor)(VALUE k, int fd, int mode, VALUE path, VALUE timeout, struct rb_io_encoding *enc) {
  int f = (mode & FMODE_READWRITE) == FMODE_READWRITE ? O_RDWR : mode & FMODE_WRITABLE ? O_WRONLY : O_RDONLY;
  if (mode & FMODE_APPEND) f |= O_APPEND;
  VALUE h = rb_hash_new(), io;
  if (!NIL_P(path)) rb_hash_aset(h, SYM("path"), path);
  if (mode & FMODE_EXTERNAL) rb_hash_aset(h, SYM("autoclose"), Qfalse);
  VALUE a[3] = {INT2FIX(fd), INT2FIX(f), h};
  io = rb_class_new_instance_kw(3, a, k, RB_PASS_KEYWORDS);
  if (enc && enc->enc) { VALUE e[2] = {rb_enc_from_encoding(enc->enc2 ? enc->enc2 : enc->enc), enc->enc2 ? rb_enc_from_encoding(enc->enc) : Qnil}; rb_funcallv(io, rb_intern("set_encoding"), 2, e); }
  if (mode & FMODE_SYNC) bor_call(io, "sync=", 1, Qtrue);
  if (!NIL_P(timeout)) rb_io_set_timeout(io, timeout);
  return io;
}
int (rb_io_modestr_fmode)(const char *m) {
  int f = *m == 'r' ? FMODE_READABLE : *m == 'w' ? FMODE_WRITABLE | FMODE_TRUNC | FMODE_CREATE : *m == 'a' ? FMODE_WRITABLE | FMODE_APPEND | FMODE_CREATE : -1;
  if (f < 0) rb_raise(rb_eArgError, "invalid access mode %s", m);
  for (const char *p = m + 1; *p; p++) {
    if (*p == 'b') f |= FMODE_BINMODE; else if (*p == 't') f |= FMODE_TEXTMODE; else if (*p == '+') f |= FMODE_READWRITE; else if (*p == 'x' && *m == 'w') f |= FMODE_EXCL;
    else if (*p == ':') break; else rb_raise(rb_eArgError, "invalid access mode %s", m);
  }
  return f;
}
int (rb_io_modestr_oflags)(const char *m) {
  int f = rb_io_modestr_fmode(m), o = (f & FMODE_READWRITE) == FMODE_READWRITE ? O_RDWR : f & FMODE_WRITABLE ? O_WRONLY : O_RDONLY;
  return o | (f & FMODE_APPEND ? O_APPEND : 0) | (f & FMODE_TRUNC ? O_TRUNC : 0) | (f & FMODE_CREATE ? O_CREAT : 0) | (f & FMODE_EXCL ? O_EXCL : 0);
}
#define IO0(fn, name) VALUE (fn)(VALUE io) { return bor_call(io, name, 0); }
#define IO1(fn, name) VALUE (fn)(VALUE io, VALUE v) { return bor_call(io, name, 1, v); }
#define IOS(fn, name) VALUE (fn)(int argc, const VALUE *argv, VALUE io) { return rb_funcallv(io, rb_intern(name), argc, argv); }
IO0(rb_io_getbyte, "getbyte") IO0(rb_io_gets, "gets") IO0(rb_io_eof, "eof?") IO0(rb_io_flush, "flush") IO0(rb_io_binmode, "binmode") IO0(rb_io_ascii8bit_binmode, "binmode") IO0(rb_io_close, "close")
IO1(rb_io_write, "write") IO1(rb_io_ungetc, "ungetc") IO1(rb_io_ungetbyte, "ungetbyte")
/* These are methods in their own right, of StringIO for one: all they ask of the object is `write`. */
VALUE (rb_io_addstr)(VALUE io, VALUE v) { rb_io_write(io, v); return io; }
VALUE (rb_io_print)(int argc, const VALUE *argv, VALUE io) {
  VALUE line, sep = rb_gv_get("$,"), end = rb_gv_get("$\\");
  if (argc == 0) { argc = 1; line = rb_lastline_get(); argv = &line; }
  for (int i = 0; i < argc; i++) { if (!NIL_P(sep) && i > 0) rb_io_write(io, sep); rb_io_write(io, argv[i]); }
  if (!NIL_P(end)) rb_io_write(io, end);
  return Qnil;
}
VALUE (rb_io_printf)(int argc, const VALUE *argv, VALUE io) { rb_io_write(io, rb_f_sprintf(argc, argv)); return Qnil; }
static VALUE put_all(VALUE list, VALUE io, int again) {
  if (again) { rb_io_puts(1, (VALUE[]){rb_str_new_cstr("[...]")}, io); return Qtrue; }
  if (NIL_P(list = rb_check_array_type(list))) return Qfalse;
  for (long i = 0; i < RARRAY_LEN(list); i++) rb_io_puts(1, (VALUE[]){rb_ary_entry(list, i)}, io);
  return Qtrue;
}
VALUE (rb_io_puts)(int argc, const VALUE *argv, VALUE io) {
  if (argc == 0) { rb_io_write(io, rb_default_rs); return Qnil; }
  for (int i = 0; i < argc; i++) {
    VALUE line = argv[i];
    if (!RB_TYPE_P(line, T_STRING)) {
      if (RTEST(rb_exec_recursive(put_all, line, io))) continue;
      line = rb_obj_as_string(line);
    }
    long n = RSTRING_LEN(line);
    if (n > 0 && RSTRING_PTR(line)[n - 1] == '\n') { rb_io_write(io, line); continue; }
    VALUE both[2] = {line, rb_default_rs};
    if (rb_obj_method_arity(io, rb_intern("write")) == 1) rb_io_write(io, rb_str_plus(line, rb_default_rs)); else rb_funcallv(io, rb_intern("write"), 2, both);
  }
  return Qnil;
}
VALUE (rb_file_open)(const char *name, const char *mode) { return rb_file_open_str(rb_str_new_cstr(name), mode); }
VALUE (rb_file_open_str)(VALUE name, const char *mode) { return bor_call(rb_cFile, "open", 2, name, rb_str_new_cstr(mode)); }
VALUE (rb_get_path)(VALUE v) { return bor_call(rb_cFile, "path", 1, v); }
VALUE (rb_get_path_no_checksafe)(VALUE v) { return rb_get_path(v); }
VALUE (rb_file_absolute_path)(VALUE f, VALUE dir) { return bor_call(rb_cFile, "absolute_path", 2, f, dir); }
VALUE (rb_file_expand_path)(VALUE f, VALUE dir) { return bor_call(rb_cFile, "expand_path", 2, f, dir); }
VALUE (rb_file_dirname)(VALUE f) { return bor_call(rb_cFile, "dirname", 1, f); }
VALUE (rb_file_directory_p)(VALUE me, VALUE f) { return bor_call(rb_cFile, "directory?", 1, f); }
off_t (rb_file_size)(VALUE f) { return NUM2OFFT(bor_call(f, "size", 0)); }
VALUE (rb_find_file)(VALUE path) {
  VALUE all = rb_gv_get("$LOAD_PATH");
  path = rb_get_path(path);
  if (RSTRING_LEN(path) && *RSTRING_PTR(path) == '/') return RTEST(bor_call(rb_cFile, "file?", 1, path)) ? path : 0;
  for (long i = 0; i < RARRAY_LEN(all); i++) { VALUE f = rb_file_expand_path(path, rb_get_path(rb_ary_entry(all, i))); if (RTEST(bor_call(rb_cFile, "file?", 1, f))) return f; }
  return 0;
}
VALUE (rb_dir_getwd)(void) { return bor_call(rb_cDir, "pwd", 0); }
void (rb_eof_error)(void) { rb_raise(rb_eEOFError, "end of file reached"); }
void (rb_write_error2)(const char *p, long n) { bor_call(rb_gv_get("$stderr"), "write", 1, rb_str_new(p, n)); }
VALUE (rb_f_print)(int argc, const VALUE *argv) { return rb_funcallv(rb_mKernel, rb_intern("print"), argc, argv); }
void (rb_p)(VALUE v) { bor_call(rb_mKernel, "p", 1, v); }
VALUE (rb_lastline_get)(void) { return rb_gv_get("$_"); }
void (rb_lastline_set)(VALUE v) { rb_gv_set("$_", v); }

void (rb_update_max_fd)(int fd) { (void)fd; }
void rb_maygvl_fd_fix_cloexec(int fd) { int f = fcntl(fd, F_GETFD); if (f == -1) rb_bug("rb_maygvl_fd_fix_cloexec: fcntl(%d, F_GETFD) failed: %s", fd, strerror(errno)); if (fd > 2) f |= FD_CLOEXEC; else f &= ~FD_CLOEXEC; fcntl(fd, F_SETFD, f); }
void (rb_fd_fix_cloexec)(int fd) { rb_maygvl_fd_fix_cloexec(fd); }
int (rb_cloexec_open)(const char *path, int flags, mode_t mode) { int fd = open(path, flags | O_CLOEXEC, mode); if (fd >= 0) rb_maygvl_fd_fix_cloexec(fd); return fd; }
int (rb_cloexec_dup)(int fd) { return rb_cloexec_fcntl_dupfd(fd, 3); }
int (rb_cloexec_fcntl_dupfd)(int fd, int min) { return fcntl(fd, F_DUPFD_CLOEXEC, min); }
int (rb_cloexec_dup2)(int from, int to) { if (from == to) return from; int fd = dup2(from, to); if (fd >= 0) rb_maygvl_fd_fix_cloexec(fd); return fd; }
int (rb_cloexec_pipe)(int fds[2]) { if (pipe(fds)) return -1; rb_maygvl_fd_fix_cloexec(fds[0]); rb_maygvl_fd_fix_cloexec(fds[1]); return 0; }
int (rb_pipe)(int *fds) { return rb_cloexec_pipe(fds); }
int (rb_reserved_fd_p)(int fd) { return 0; }

#undef vsnprintf
#undef snprintf
int (ruby_vsnprintf)(char *to, size_t n, const char *fmt, va_list ap) { return vsnprintf(to, n, fmt, ap); }
int (ruby_snprintf)(char *to, size_t n, const char *fmt, ...) { va_list ap; va_start(ap, fmt); int r = vsnprintf(to, n, fmt, ap); va_end(ap); return r; }

/* ---------- threads ---------- */

static VALUE current(void) { return ask0(thread_now); }
VALUE (rb_thread_current)(void) { return current(); }
VALUE (rb_thread_main)(void) { return bor_call(rb_cThread, "main", 0); }
VALUE (rb_thread_local_aref)(VALUE t, ID id) { return t == current() ? rb_hash_lookup(ask0(locals), ID2SYM(id)) : bor_call(t, "[]", 1, ID2SYM(id)); }
VALUE (rb_thread_local_aset)(VALUE t, ID id, VALUE v) { return bor_call(t, "[]=", 2, ID2SYM(id), v); }
VALUE (rb_thread_wakeup)(VALUE t) { return bor_call(t, "wakeup", 0); }
VALUE (rb_thread_wakeup_alive)(VALUE t) { return RTEST(bor_call(t, "alive?", 0)) ? bor_call(t, "wakeup", 0) : Qnil; }
VALUE (rb_thread_run)(VALUE t) { return bor_call(t, "run", 0); }
VALUE (rb_thread_kill)(VALUE t) { return bor_call(t, "kill", 0); }
VALUE (rb_thread_stop)(void) { return bor_call(rb_cThread, "stop", 0); }
void (rb_thread_schedule)(void) { bor_call(rb_cThread, "pass", 0); }
void (rb_thread_check_ints)(void) { ask0(check_ints); }
int (rb_thread_interrupted)(VALUE t) { return RTEST(bor_call(t, "pending_interrupt?", 0)); }
int (rb_thread_alone)(void) { return ask0(thread_count) <= 1; }
void (rb_thread_sleep)(int s) { bor_call(rb_mKernel, "sleep", 1, INT2FIX(s)); }
void (rb_thread_sleep_forever)(void) { bor_call(rb_mKernel, "sleep", 0); }
void (rb_thread_sleep_deadly)(void) { bor_call(rb_mKernel, "sleep", 0); }
void (rb_thread_wait_for)(struct timeval t) { bor_call(rb_mKernel, "sleep", 1, DBL2NUM((double)t.tv_sec + (double)t.tv_usec / 1e6)); }
void (rb_thread_atfork)(void) {}
void (rb_thread_fd_close)(int fd) { (void)fd; }
typedef struct { VALUE (*f)(void *); void *arg; } Start;
static VALUE started(RB_BLOCK_CALL_FUNC_ARGLIST(y, p)) { Start s = *(Start *)p; ruby_xfree((void *)p); return s.f(s.arg); }
VALUE (rb_thread_create)(VALUE (*f)(void *), void *arg) {
  Start *s = ruby_xmalloc(sizeof *s);
  s->f = f; s->arg = arg;
  return rb_block_call(rb_cThread, rb_intern("new"), 0, 0, started, (VALUE)s);
}
/* C that lets go of the lock runs on a helper, a machine thread of its own, while the Ruby thread that called it waits
   as it would for a file: other Ruby threads go on, and it can be woken. Helpers are kept and used again. */
typedef struct Helper {
  struct Helper *next, *made_before;
  pthread_t thread;
  pthread_mutex_t lock;
  pthread_cond_t go;
  int said[2], busy, answered;
  void *(*f)(void *);
  void *arg, *result;
  int err;
  /* rb_thread_call_with_gvl from the helper. */
  void *(*back)(void *);
  void *back_arg, *back_result;
} Helper;
static Helper *idle, *made_last;
static __thread Helper *helper_here __attribute__((tls_model("initial-exec")));
static pthread_t engine_thread;
static void say(Helper *h, char what) { while (write(h->said[1], &what, 1) < 0 && errno == EINTR) {} }
static void *help(void *p) {
  Helper *h = helper_here = p;
  bor_is_away = 1;
  pthread_mutex_lock(&h->lock);
  for (;;) {
    while (!h->busy) pthread_cond_wait(&h->go, &h->lock);
    pthread_mutex_unlock(&h->lock);
    errno = h->err;
    h->result = h->f(h->arg);
    h->err = errno;
    pthread_mutex_lock(&h->lock);
    h->busy = 0;
    say(h, 'd');
  }
  return 0;
}
static void on_poke(int sig) { (void)sig; }
static Helper *helper_new(void) {
  Helper *h = calloc(1, sizeof *h);
  if (!h) return 0;
  if (rb_cloexec_pipe(h->said)) { free(h); return 0; }
  struct sigaction now, poke = {.sa_handler = on_poke};
  sigaction(SIGVTALRM, 0, &now);
  if (now.sa_handler == SIG_DFL) sigaction(SIGVTALRM, &poke, 0);
  pthread_mutex_init(&h->lock, 0);
  pthread_cond_init(&h->go, 0);
  /* Signals are the engine's thread's business. */
  sigset_t all, was;
  sigfillset(&all);
  sigdelset(&all, SIGVTALRM);
  pthread_sigmask(SIG_SETMASK, &all, &was);
  int bad = pthread_create(&h->thread, 0, help, h);
  pthread_sigmask(SIG_SETMASK, &was, 0);
  if (bad) { close(h->said[0]); close(h->said[1]); free(h); return 0; }
  h->made_before = made_last;
  made_last = h;
  return h;
}
static VALUE park(VALUE p) { uint64_t *a = (uint64_t *)p; return ask3(park, a[0], POLLIN, a[1]); }
static void unblock(Helper *h, rb_unblock_function_t *ubf, void *arg) {
  if (ubf == RUBY_UBF_IO || ubf == RUBY_UBF_PROCESS) pthread_kill(h->thread, SIGVTALRM); else if (ubf) ubf(arg);
}
int (ruby_native_thread_p)(void) { return helper_here || pthread_equal(pthread_self(), engine_thread); }
int (ruby_thread_has_gvl_p)(void) { return pthread_equal(pthread_self(), engine_thread); }
/* With no other Ruby thread, such C runs right here. Only a signal could want to stop it, and then a watcher, another
   machine thread, calls its unblock function, again and again until it is done: it may not have been listening yet. */
static struct { pthread_mutex_t lock; sem_t poked; pthread_t thread; int made, active, wanted; rb_unblock_function_t *ubf; void *arg; } watch = {.lock = PTHREAD_MUTEX_INITIALIZER};
static void on_poke(int sig);
static void poke_watcher(void) { watch.wanted = 1; sem_post(&watch.poked); }
static void *watcher(void *p) {
  for (;;) {
    while (sem_wait(&watch.poked)) {}
    for (;;) {
      pthread_mutex_lock(&watch.lock);
      int go = watch.active && watch.wanted;
      if (go) { if (watch.ubf == RUBY_UBF_IO || watch.ubf == RUBY_UBF_PROCESS) pthread_kill(engine_thread, SIGVTALRM); else watch.ubf(watch.arg); }
      pthread_mutex_unlock(&watch.lock);
      if (!go) break;
      usleep(10000);
    }
  }
  return 0;
}
static int watcher_start(void) {
  if (watch.made) return watch.made > 0;
  struct sigaction now, poke = {.sa_handler = on_poke};
  sigaction(SIGVTALRM, 0, &now);
  if (now.sa_handler == SIG_DFL) sigaction(SIGVTALRM, &poke, 0);
  sem_init(&watch.poked, 0, 0);
  sigset_t all, was;
  sigfillset(&all);
  pthread_sigmask(SIG_SETMASK, &all, &was);
  watch.made = pthread_create(&watch.thread, 0, watcher, 0) ? -1 : 1;
  pthread_sigmask(SIG_SETMASK, &was, 0);
  return watch.made > 0;
}
/* A forked child has the thread that forked and no other: helpers and the watcher are made anew there. */
static void alone_now(void) {
  if (helper_here) return;
  for (Helper *h = made_last; h; h = h->made_before) { close(h->said[0]); close(h->said[1]); }
  idle = made_last = 0;
  if (watch.made <= 0) return;
  watch.made = 0;
  pthread_mutex_init(&watch.lock, 0);
  if (watch.active) watcher_start();
}
void bor_thread_start(void) {
  if (!engine_thread) pthread_atfork(0, 0, alone_now);
  engine_thread = pthread_self();
}
static void *run_here(void *(*f)(void *), void *arg, rb_unblock_function_t *ubf, void *arg2, int keep) {
  pthread_mutex_lock(&watch.lock);
  watch.ubf = ubf;
  watch.arg = arg2;
  watch.wanted = 0;
  watch.active = 1;
  pthread_mutex_unlock(&watch.lock);
  *bor_host.on_signal = poke_watcher;
  errno = keep;
  void *r = f(arg);
  keep = errno;
  *bor_host.on_signal = 0;
  pthread_mutex_lock(&watch.lock);
  watch.active = 0;
  pthread_mutex_unlock(&watch.lock);
  errno = keep;
  return r;
}
void *(rb_nogvl)(void *(*f)(void *), void *arg, rb_unblock_function_t *ubf, void *arg2, int flags) {
  int keep = errno, soft = flags & RB_NOGVL_INTR_FAIL;
  if (!soft) ask0(check_ints);
  Helper *h = 0;
  /* Nobody is waiting and nothing could stop it: no need for another thread. */
  int alone = ask0(thread_count) <= 1;
  if (alone && ubf && !*bor_host.on_signal && watcher_start()) {
    void *r = run_here(f, arg, ubf, arg2, keep);
    keep = errno;
    if (!soft) ask0(check_ints);
    errno = keep;
    return r;
  }
  if (ubf || !alone) { h = idle; if (h) idle = h->next; else h = helper_new(); }
  if (!h) {
    errno = keep;
    void *r = f(arg);
    keep = errno;
    if (!soft) ask0(check_ints);
    errno = keep;
    return r;
  }
  pthread_mutex_lock(&h->lock);
  h->f = f;
  h->arg = arg;
  h->err = keep;
  h->busy = 1;
  pthread_cond_signal(&h->go);
  pthread_mutex_unlock(&h->lock);
  uint64_t what[2] = {(uint64_t)h->said[0], 0};
  Pending why;
  int failed = 0, poked = 0;
  for (;;) {
    VALUE ready = 0;
    Pending now;
    /* Once told to stop, it may take a while, and may have missed it. */
    what[1] = poked ? 10000000 : 0;
    if (bor_try(park, (VALUE)what, &ready, &now)) { if (!failed) why = now; failed = 1; ready = 0; }
    if (!ready) { poked = 1; unblock(h, ubf, arg2); continue; }
    char c = 0;
    if (read(h->said[0], &c, 1) != 1) continue;
    if (c == 'd') break;
    h->back_result = h->back(h->back_arg);
    pthread_mutex_lock(&h->lock);
    h->answered = 1;
    pthread_cond_signal(&h->go);
    pthread_mutex_unlock(&h->lock);
  }
  void *r = h->result;
  keep = h->err;
  h->next = idle;
  idle = h;
  if (failed) bor_go_on(&why);
  if (!soft) ask0(check_ints);
  errno = keep;
  return r;
}
void *(rb_thread_call_with_gvl)(void *(*f)(void *), void *arg) {
  Helper *h = helper_here;
  if (!h) return f(arg);
  h->back = f;
  h->back_arg = arg;
  say(h, 'c');
  pthread_mutex_lock(&h->lock);
  while (!h->answered) pthread_cond_wait(&h->go, &h->lock);
  h->answered = 0;
  pthread_mutex_unlock(&h->lock);
  return h->back_result;
}
/* Some C reads a string's length and the like without the lock, which in CRuby is only a look into memory. From a helper
   it is asked of the engine's thread. */
uint64_t (*bor_direct)(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e);
#ifdef BOR_COUNT
/* How often each operation is asked for: build with BOR_CAPI_FLAGS=-DBOR_COUNT. */
static uint64_t bor_counts[OP_COUNT];
__attribute__((destructor)) static void tell(void) { for (int i = 0; i < OP_COUNT; i++) if (bor_counts[i]) fprintf(stderr, "%12lu op %d\n", (unsigned long)bor_counts[i], i); }
#endif
int bor_away(void) { return helper_here != 0; }
typedef struct { uint32_t op; uint64_t a, b, c, d, e, r; } Asked;
static void *answer(void *p) { Asked *q = p; q->r = bor_direct(q->op, q->a, q->b, q->c, q->d, q->e); return 0; }
uint64_t bor_any_thread(uint32_t op, uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e) {
  if (__builtin_expect(!helper_here, 1)) {
#ifdef BOR_COUNT
    bor_counts[op]++;
#endif
    /* Asking the engine something leaves C's errno alone. */
    int keep = errno;
    uint64_t r = bor_direct(op, a, b, c, d, e);
    errno = keep;
    return r;
  }
  Asked q = {op, a, b, c, d, e, 0};
  rb_thread_call_with_gvl(answer, &q);
  return q.r;
}
void *(rb_thread_call_without_gvl)(void *(*f)(void *), void *arg, rb_unblock_function_t *ubf, void *arg2) { return rb_nogvl(f, arg, ubf, arg2, 0); }
void *(rb_thread_call_without_gvl2)(void *(*f)(void *), void *arg, rb_unblock_function_t *ubf, void *arg2) { return rb_nogvl(f, arg, ubf, arg2, RB_NOGVL_INTR_FAIL); }
VALUE (rb_thread_io_blocking_region)(rb_blocking_function_t *f, void *arg, int fd) { return (VALUE)rb_nogvl((void *(*)(void *))f, arg, RUBY_UBF_IO, 0, 0); }
VALUE (rb_thread_blocking_region)(rb_blocking_function_t *f, void *arg, rb_unblock_function_t *ubf, void *arg2) { return (VALUE)rb_nogvl((void *(*)(void *))f, arg, ubf, arg2, 0); }

rb_nativethread_id_t (rb_nativethread_self)(void) { return pthread_self(); }
static void native(const char *what, int n) { if (n) rb_bug("%s: %s", what, strerror(n)); }
#define NATIVE(fn, type, does) void (fn)(type *p) { native(#fn, does); }
NATIVE(rb_native_mutex_initialize, rb_nativethread_lock_t, pthread_mutex_init(p, 0)) NATIVE(rb_native_mutex_destroy, rb_nativethread_lock_t, pthread_mutex_destroy(p))
NATIVE(rb_native_mutex_lock, rb_nativethread_lock_t, pthread_mutex_lock(p)) NATIVE(rb_native_mutex_unlock, rb_nativethread_lock_t, pthread_mutex_unlock(p))
NATIVE(rb_nativethread_lock_initialize, rb_nativethread_lock_t, pthread_mutex_init(p, 0)) NATIVE(rb_nativethread_lock_destroy, rb_nativethread_lock_t, pthread_mutex_destroy(p))
NATIVE(rb_nativethread_lock_lock, rb_nativethread_lock_t, pthread_mutex_lock(p)) NATIVE(rb_nativethread_lock_unlock, rb_nativethread_lock_t, pthread_mutex_unlock(p))
NATIVE(rb_native_cond_initialize, rb_nativethread_cond_t, pthread_cond_init(p, 0)) NATIVE(rb_native_cond_destroy, rb_nativethread_cond_t, pthread_cond_destroy(p))
NATIVE(rb_native_cond_signal, rb_nativethread_cond_t, pthread_cond_signal(p)) NATIVE(rb_native_cond_broadcast, rb_nativethread_cond_t, pthread_cond_broadcast(p))
int (rb_native_mutex_trylock)(rb_nativethread_lock_t *p) { int n = pthread_mutex_trylock(p); if (n && n != EBUSY) native("pthread_mutex_trylock", n); return n; }
void (rb_native_cond_wait)(rb_nativethread_cond_t *c, rb_nativethread_lock_t *m) { native("pthread_cond_wait", pthread_cond_wait(c, m)); }

static VALUE for_fd(int fd) { VALUE h = rb_hash_new(); rb_hash_aset(h, SYM("autoclose"), Qfalse); VALUE a[2] = {INT2FIX(fd), h}; return rb_funcallv_kw(rb_cIO, rb_intern("for_fd"), 2, a, RB_PASS_KEYWORDS); }
int (rb_wait_for_single_fd)(int fd, int events, struct timeval *t) {
  VALUE wait = t ? DBL2NUM((double)t->tv_sec + (double)t->tv_usec / 1e6) : Qnil;
  if (fcntl(fd, F_GETFD) == -1) return -1;
  VALUE r = bor_call(for_fd(fd), "wait", 2, INT2FIX(events), wait);
  return RB_INTEGER_TYPE_P(r) ? NUM2INT(r) : RTEST(r) ? events : 0;
}
int (rb_thread_wait_fd)(int fd) { rb_wait_for_single_fd(fd, RUBY_IO_READABLE, 0); return Qtrue; }
int (rb_thread_fd_writable)(int fd) { rb_wait_for_single_fd(fd, RUBY_IO_WRITABLE, 0); return Qtrue; }
VALUE (rb_io_wait)(VALUE io, VALUE events, VALUE timeout) {
  VALUE r = bor_call(io, "wait", 2, events, timeout);
  return RB_INTEGER_TYPE_P(r) || !RTEST(r) ? (RTEST(r) ? r : Qfalse) : events;
}
VALUE (rb_io_maybe_wait)(int err, VALUE io, VALUE events, VALUE timeout) {
  if (err == EINTR) { ask0(check_ints); return events; }
  if (err == EAGAIN || err == EWOULDBLOCK) return rb_io_wait(io, events, timeout);
  return Qnil;
}
int (rb_io_maybe_wait_readable)(int err, VALUE io, VALUE t) { VALUE r = rb_io_maybe_wait(err, io, INT2FIX(RUBY_IO_READABLE), t); return RTEST(r) ? NUM2INT(r) : 0; }
int (rb_io_maybe_wait_writable)(int err, VALUE io, VALUE t) { VALUE r = rb_io_maybe_wait(err, io, INT2FIX(RUBY_IO_WRITABLE), t); return RTEST(r) ? NUM2INT(r) : 0; }
static int again(int fd, int events) {
  if (errno == EINTR) { ask0(check_ints); return 1; }
  if (errno != EAGAIN && errno != EWOULDBLOCK) return 0;
  rb_wait_for_single_fd(fd, events, 0);
  return 1;
}
int (rb_io_wait_readable)(int fd) { return again(fd, RUBY_IO_READABLE); }
int (rb_io_wait_writable)(int fd) { return again(fd, RUBY_IO_WRITABLE); }

static size_t set_bytes(int n) { size_t b = ((size_t)n + NFDBITS - 1) / NFDBITS * sizeof(fd_mask); return b < sizeof(fd_set) ? sizeof(fd_set) : b; }
void (rb_fd_init)(rb_fdset_t *s) { s->maxfd = 0; s->fdset = ruby_xcalloc(1, sizeof(fd_set)); }
void (rb_fd_term)(rb_fdset_t *s) { ruby_xfree(s->fdset); s->maxfd = 0; s->fdset = 0; }
void (rb_fd_zero)(rb_fdset_t *s) { if (s->fdset) memset(s->fdset, 0, set_bytes(s->maxfd)); }
void (rb_fd_set)(int n, rb_fdset_t *s) {
  size_t need = set_bytes(n + 1), have = set_bytes(s->maxfd);
  if (need > have) { s->fdset = ruby_xrealloc(s->fdset, need); memset((char *)s->fdset + have, 0, need - have); }
  if (n >= s->maxfd) s->maxfd = n + 1;
  ((fd_mask *)s->fdset)[n / NFDBITS] |= (fd_mask)(1ul << (n % NFDBITS));
}
void (rb_fd_clr)(int n, rb_fdset_t *s) { if (n < s->maxfd) ((fd_mask *)s->fdset)[n / NFDBITS] &= ~(fd_mask)(1ul << (n % NFDBITS)); }
int (rb_fd_isset)(int n, const rb_fdset_t *s) { return n < s->maxfd && (((fd_mask *)s->fdset)[n / NFDBITS] >> (n % NFDBITS) & 1); }
void (rb_fd_copy)(rb_fdset_t *to, const fd_set *from, int max) { size_t b = set_bytes(max); to->maxfd = max; to->fdset = ruby_xrealloc(to->fdset, b); memcpy(to->fdset, from, b); }
void (rb_fd_dup)(rb_fdset_t *to, const rb_fdset_t *from) { rb_fd_copy(to, from->fdset, from->maxfd); }
static VALUE set_list(rb_fdset_t *s, int max) { VALUE a = rb_ary_new(); if (s) for (int i = 0; i < max; i++) if (rb_fd_isset(i, s)) rb_ary_push(a, for_fd(i)); return a; }
static int keep_only(rb_fdset_t *s, VALUE ready) {
  if (!s) return 0;
  rb_fd_zero(s);
  long n = NIL_P(ready) ? 0 : RARRAY_LEN(ready);
  for (long i = 0; i < n; i++) rb_fd_set(rb_io_descriptor(rb_ary_entry(ready, i)), s);
  return (int)n;
}
int (rb_thread_fd_select)(int max, rb_fdset_t *r, rb_fdset_t *w, rb_fdset_t *e, struct timeval *t) {
  VALUE wait = t ? DBL2NUM((double)t->tv_sec + (double)t->tv_usec / 1e6) : Qnil;
  if (!r && !w && !e) { if (t) rb_thread_wait_for(*t); else rb_thread_sleep_forever(); return 0; }
  VALUE got = bor_call(rb_cIO, "select", 4, set_list(r, max), set_list(w, max), set_list(e, max), wait);
  if (NIL_P(got)) got = rb_ary_new();
  return keep_only(r, rb_ary_entry(got, 0)) + keep_only(w, rb_ary_entry(got, 1)) + keep_only(e, rb_ary_entry(got, 2));
}

VALUE (rb_mutex_new)(void) { return rb_class_new_instance(0, 0, bor_path("Thread::Mutex")); }
VALUE (rb_mutex_lock)(VALUE m) { return bor_call(m, "lock", 0); }
VALUE (rb_mutex_unlock)(VALUE m) { return bor_call(m, "unlock", 0); }
VALUE (rb_mutex_trylock)(VALUE m) { return bor_call(m, "try_lock", 0); }
VALUE (rb_mutex_locked_p)(VALUE m) { return bor_call(m, "locked?", 0); }
VALUE (rb_mutex_sleep)(VALUE m, VALUE t) { return bor_call(m, "sleep", 1, t); }
VALUE (rb_mutex_synchronize)(VALUE m, VALUE (*f)(VALUE), VALUE arg) { rb_mutex_lock(m); return rb_ensure(f, arg, rb_mutex_unlock, m); }

VALUE (rb_fiber_new)(rb_block_call_func_t f, VALUE v) { return rb_block_call(bor_path("Fiber"), rb_intern("new"), 0, 0, f, v); }
VALUE (rb_fiber_current)(void) { return bor_call(bor_path("Fiber"), "current", 0); }
VALUE (rb_fiber_alive_p)(VALUE f) { return bor_call(f, "alive?", 0); }
VALUE (rb_obj_is_fiber)(VALUE v) { return rb_obj_is_kind_of(v, bor_path("Fiber")); }
VALUE (rb_fiber_resume)(VALUE f, int argc, const VALUE *argv) { return rb_funcallv(f, rb_intern("resume"), argc, argv); }
VALUE (rb_fiber_resume_kw)(VALUE f, int argc, const VALUE *argv, int kw) { return rb_funcallv_kw(f, rb_intern("resume"), argc, argv, kw); }
VALUE (rb_fiber_yield)(int argc, const VALUE *argv) { return rb_funcallv(bor_path("Fiber"), rb_intern("yield"), argc, argv); }
VALUE (rb_fiber_yield_kw)(int argc, const VALUE *argv, int kw) { return rb_funcallv_kw(bor_path("Fiber"), rb_intern("yield"), argc, argv, kw); }
VALUE (rb_fiber_transfer)(VALUE f, int argc, const VALUE *argv) { return rb_funcallv(f, rb_intern("transfer"), argc, argv); }
VALUE (rb_fiber_raise)(VALUE f, int argc, const VALUE *argv) { return rb_funcallv(f, rb_intern("raise"), argc, argv); }

/* What is being gone into, by function and object, for the running thread. */
typedef VALUE Recursive(VALUE, VALUE, int);
typedef struct { Recursive *f; VALUE g, h, list; } Deep;
static VALUE deeper(VALUE p) { Deep *d = (Deep *)p; return d->f(d->g, d->h, 0); }
static VALUE done_with(VALUE p) { rb_ary_pop(((Deep *)p)->list); return Qnil; }
static VALUE recursive(Recursive *f, VALUE g, VALUE pair, VALUE h) {
  ID key = rb_intern_str(rb_sprintf("__c_recursive_%p", (void *)f));
  VALUE list = rb_thread_local_aref(current(), key);
  if (NIL_P(list)) rb_thread_local_aset(current(), key, list = rb_ary_new());
  VALUE me = rb_assoc_new(rb_obj_id(g), pair ? rb_obj_id(pair) : Qnil);
  if (RTEST(rb_ary_includes(list, me))) return f(g, h, 1);
  rb_ary_push(list, me);
  Deep d = {f, g, h, list};
  return rb_ensure(deeper, (VALUE)&d, done_with, (VALUE)&d);
}
#undef rb_exec_recursive
#undef rb_exec_recursive_paired
VALUE rb_exec_recursive(Recursive *f, VALUE g, VALUE h) { return recursive(f, g, 0, h); }
VALUE rb_exec_recursive_paired(Recursive *f, VALUE g, VALUE p, VALUE h) { return recursive(f, g, p, h); }

/* ---------- patterns ---------- */

unsigned int (onig_get_parse_depth_limit)(void) { return NUM2UINT(rb_funcall(rb_cRegexp, rb_intern("\001depth"), 1, Qnil)); }
int (onig_set_parse_depth_limit)(unsigned int depth) { rb_funcall(rb_cRegexp, rb_intern("\001depth"), 1, UINT2NUM(depth)); return 0; }

/* ---------- ractors: there is one ---------- */

#undef rb_ext_ractor_safe
void rb_ext_ractor_safe(bool on) { (void)on; }
void (rb_ext_resolve_symbol_missing)(void) {}
struct rb_ractor_local_key_struct { void *value; };
rb_ractor_local_key_t (rb_ractor_local_storage_value_newkey)(void) { struct rb_ractor_local_key_struct *k = ruby_xcalloc(1, sizeof *k); k->value = (void *)Qundef; rb_gc_register_address((VALUE *)&k->value); return k; }
VALUE (rb_ractor_local_storage_value)(rb_ractor_local_key_t k) { return (VALUE)k->value == Qundef ? Qnil : (VALUE)k->value; }
bool (rb_ractor_local_storage_value_lookup)(rb_ractor_local_key_t k, VALUE *v) { if ((VALUE)k->value == Qundef) return false; *v = (VALUE)k->value; return true; }
void (rb_ractor_local_storage_value_set)(rb_ractor_local_key_t k, VALUE v) { k->value = (void *)v; }
const struct rb_ractor_local_storage_type rb_ractor_local_storage_type_free = {0, ruby_xfree};
rb_ractor_local_key_t (rb_ractor_local_storage_ptr_newkey)(const struct rb_ractor_local_storage_type *t) { return ruby_xcalloc(1, sizeof(struct rb_ractor_local_key_struct)); }
void *(rb_ractor_local_storage_ptr)(rb_ractor_local_key_t k) { return k->value; }
void (rb_ractor_local_storage_ptr_set)(rb_ractor_local_key_t k, void *p) { k->value = p; }
VALUE (rb_ractor_make_shareable)(VALUE v) { return bor_call(bor_path("Ractor"), "make_shareable", 1, v); }
VALUE (rb_ractor_stdout)(void) { return rb_gv_get("$stdout"); }
VALUE (rb_ractor_stderr)(void) { return rb_gv_get("$stderr"); }
VALUE (rb_ractor_stdin)(void) { return rb_gv_get("$stdin"); }

/* ---------- evaluating, loading, ending ---------- */

/* In the Ruby method that called, or at the top when an extension is being loaded. */
VALUE (rb_eval_string)(const char *s) {
  VALUE text = rb_utf8_str_new_cstr(s);
  return TOP->method ? bor_call(rb_mKernel, "eval", 1, text) : bor_call(rb_mKernel, "eval", 2, text, bor_path("TOPLEVEL_BINDING"));
}
static VALUE eval_text(VALUE s) { return rb_eval_string((const char *)s); }
VALUE (rb_eval_string_protect)(const char *s, int *state) { return rb_protect(eval_text, (VALUE)s, state); }
VALUE (rb_eval_string_wrap)(const char *s, int *state) { return rb_eval_string_protect(s, state); }
VALUE (rb_eval_cmd_kw)(VALUE cmd, VALUE args, int kw) {
  if (!RB_TYPE_P(cmd, T_STRING)) return rb_funcallv_kw(cmd, rb_intern("call"), (int)RARRAY_LEN(args), RARRAY_CONST_PTR(args), kw);
  return bor_call(rb_mKernel, "eval", 2, cmd, bor_path("TOPLEVEL_BINDING"));
}
VALUE (rb_binding_new)(void) { rb_raise(rb_eRuntimeError, "Cannot create Binding object for non-Ruby caller"); }
VALUE (rb_require)(const char *name) { return bor_call(rb_mKernel, "require", 1, rb_str_new_cstr(name)); }
VALUE (rb_f_require)(VALUE me, VALUE name) { return bor_call(rb_mKernel, "require", 1, name); }
VALUE (rb_require_string)(VALUE name) { return bor_call(rb_mKernel, "require", 1, name); }
void (rb_load)(VALUE name, int wrap) { bor_call(rb_mKernel, "load", 2, name, wrap ? Qtrue : Qfalse); }
int (rb_provided)(const char *f) { return rb_feature_provided(f, 0); }
int (rb_feature_provided)(const char *f, const char **loading) {
  VALUE all = rb_gv_get("$LOADED_FEATURES");
  size_t n = strlen(f);
  for (long i = 0; i < RARRAY_LEN(all); i++) {
    VALUE s = rb_ary_entry(all, i);
    long len;
    const char *p = bor_str_mem(s, &len), *end = p + len, *dot = strrchr(p, '.');
    if (dot && !strchr(dot, '/') && !strchr(f, '.')) end = dot;
    if ((size_t)(end - p) >= n && !memcmp(end - n, f, n) && (end - n == p || end[-(long)n - 1] == '/')) return 1;
  }
  return 0;
}
void (rb_provide)(const char *f) { rb_ary_push(rb_gv_get("$LOADED_FEATURES"), rb_str_new_cstr(f)); }
typedef struct { void (*f)(VALUE); VALUE v; } End;
static VALUE ended(RB_BLOCK_CALL_FUNC_ARGLIST(y, p)) { End e = *(End *)DATA_PTR(p); e.f(e.v); return Qnil; }
static void end_mark(void *p) { rb_gc_mark(((End *)p)->v); }
void (rb_set_end_proc)(void (*f)(VALUE), VALUE v) {
  End *e = ruby_xmalloc(sizeof *e);
  e->f = f; e->v = v;
  VALUE keep = rb_data_object_wrap(0, e, end_mark, RUBY_DEFAULT_FREE);
  rb_block_call(rb_mKernel, rb_intern("at_exit"), 0, 0, ended, keep);
}
static struct { void (*f)(ruby_vm_t *); } ends[64];
static int ends_count;
void (ruby_vm_at_exit)(void (*f)(ruby_vm_t *)) { if (ends_count == 64) rb_raise(rb_eRuntimeError, "too many ruby_vm_at_exit functions"); ends[ends_count++].f = f; }
void bor_at_end(void) { while (ends_count) ends[--ends_count].f(0); }
void (rb_exit)(int n) { bor_call(rb_mKernel, "exit", 1, INT2FIX(n)); bor_escape(); }
void (rb_fatal)(const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  VALUE s = bor_vformat(0, fmt, ap);
  va_end(ap);
  rb_exc_raise(rb_exc_new_str(rb_eFatal, s));
}
void (rb_iter_break_value)(VALUE v);
VALUE (rb_catch_obj)(VALUE tag, rb_block_call_func_t f, VALUE data) { return rb_block_call(rb_mKernel, rb_intern("catch"), 1, &tag, f, data); }
VALUE (rb_catch)(const char *tag, rb_block_call_func_t f, VALUE data) { return rb_catch_obj(SYM(tag), f, data); }
void (rb_throw_obj)(VALUE tag, VALUE v) { bor_call(rb_mKernel, "throw", 2, tag, v); bor_escape(); }
void (rb_throw)(const char *tag, VALUE v) { rb_throw_obj(SYM(tag), v); }
VALUE (rb_each)(VALUE v) { return rb_funcall_with_block(v, rb_intern("each"), 0, 0, TOP->blk); }
VALUE (rb_marshal_dump)(VALUE v, VALUE io) { return NIL_P(io) ? bor_call(bor_path("Marshal"), "dump", 1, v) : bor_call(bor_path("Marshal"), "dump", 2, v, io); }
VALUE (rb_marshal_load)(VALUE v) { return bor_call(bor_path("Marshal"), "load", 1, v); }

/* ---------- enumerators ---------- */

typedef struct { VALUE me, args; rb_enumerator_size_func *f; } Size;
static void size_mark(void *p) { rb_gc_mark(((Size *)p)->me); rb_gc_mark(((Size *)p)->args); }
static VALUE sized(RB_BLOCK_CALL_FUNC_ARGLIST(y, p)) { Size *s = DATA_PTR(p); return s->f(s->me, s->args, Qnil); }
VALUE (rb_enumeratorize_with_size_kw)(VALUE me, VALUE meth, int argc, const VALUE *argv, rb_enumerator_size_func *f, int kw) {
  VALUE a[argc + 1];
  a[0] = rb_to_symbol(meth);
  for (int i = 0; i < argc; i++) a[i + 1] = argv[i];
  if (!f) return rb_funcallv_kw(me, rb_intern("enum_for"), argc + 1, a, kw);
  Size *s = ruby_xmalloc(sizeof *s);
  s->me = me; s->args = rb_ary_new_from_values(argc, argv); s->f = f;
  VALUE keep = rb_data_object_wrap(0, s, size_mark, RUBY_DEFAULT_FREE);
  return rb_funcall_with_block_kw(me, rb_intern("enum_for"), argc + 1, a, rb_proc_new(sized, keep), kw);
}
#undef rb_enumeratorize_with_size
VALUE rb_enumeratorize_with_size(VALUE me, VALUE meth, int argc, const VALUE *argv, rb_enumerator_size_func *f) { return rb_enumeratorize_with_size_kw(me, meth, argc, argv, f, rb_keyword_given_p()); }
VALUE (rb_enumeratorize)(VALUE me, VALUE meth, int argc, const VALUE *argv) { return rb_enumeratorize_with_size(me, meth, argc, argv, 0); }
VALUE (rb_enum_values_pack)(int argc, const VALUE *argv) { return argc == 0 ? Qnil : argc == 1 ? argv[0] : rb_ary_new_from_values(argc, argv); }

/* ---------- warnings and where things are ---------- */

const char *rb_source_location_cstr(int *line) {
  VALUE f = Qnil;
  int n = (int)ask1(source, &f);
  if (line) *line = n;
  return NIL_P(f) ? 0 : rb_id2name(rb_intern_str(f));
}
const char *(rb_sourcefile)(void) { return rb_source_location_cstr(0); }
int (rb_sourceline)(void) { VALUE f = Qnil; return (int)ask1(source, &f); }
static void warn(const char *fmt, va_list ap, VALUE category) {
  VALUE f = Qnil, text = rb_enc_str_new(0, 0, rb_utf8_encoding());
  int line = (int)ask1(source, &f);
  if (!NIL_P(f)) rb_str_append(text, line ? rb_sprintf("%" PRIsVALUE ":%d: ", f, line) : rb_sprintf("%" PRIsVALUE ": ", f));
  rb_str_cat_cstr(text, "warning: ");
  rb_str_append(text, bor_vformat(rb_utf8_encoding(), fmt, ap));
  rb_str_cat(text, "\n", 1);
  if (NIL_P(category)) { bor_call(bor_path("Warning"), "warn", 1, text); return; }
  VALUE h = rb_hash_new();
  rb_hash_aset(h, SYM("category"), category);
  VALUE a[2] = {text, h};
  rb_funcallv_kw(bor_path("Warning"), rb_intern("warn"), 2, a, RB_PASS_KEYWORDS);
}
static VALUE category_name(rb_warning_category_t c) { return c == RB_WARN_CATEGORY_DEPRECATED ? SYM("deprecated") : c == RB_WARN_CATEGORY_EXPERIMENTAL ? SYM("experimental") : c == RB_WARN_CATEGORY_PERFORMANCE ? SYM("performance") : Qnil; }
#define WARN(cond, category) do { if (cond) { va_list ap; va_start(ap, fmt); warn(fmt, ap, category); va_end(ap); } } while (0)
void (rb_warn)(const char *fmt, ...) { WARN(!NIL_P(rb_gv_get("$VERBOSE")), Qnil); }
void (rb_warning)(const char *fmt, ...) { WARN(RTEST(rb_gv_get("$VERBOSE")), Qnil); }
int (rb_warning_category_enabled_p)(rb_warning_category_t c) { VALUE n = category_name(c); return NIL_P(n) || RTEST(bor_call(bor_path("Warning"), "[]", 1, n)); }
void (rb_category_warn)(rb_warning_category_t c, const char *fmt, ...) { WARN(!NIL_P(rb_gv_get("$VERBOSE")) && rb_warning_category_enabled_p(c), category_name(c)); }
void (rb_category_warning)(rb_warning_category_t c, const char *fmt, ...) { WARN(RTEST(rb_gv_get("$VERBOSE")) && rb_warning_category_enabled_p(c), category_name(c)); }
void (rb_sys_warning)(const char *fmt, ...) { int n = errno; if (!RTEST(rb_gv_get("$VERBOSE"))) return; va_list ap; va_start(ap, fmt); VALUE s = bor_vformat(0, fmt, ap); va_end(ap); rb_warning("%" PRIsVALUE ": %s", s, strerror(n)); }
VALUE (rb_make_backtrace)(void) { return bor_call(rb_mKernel, "caller", 1, INT2FIX(0)); }
void (rb_backtrace)(void) { VALUE a = rb_make_backtrace(); for (long i = 0; i < RARRAY_LEN(a); i++) fprintf(stderr, "\tfrom %s\n", StringValueCStr(RARRAY_PTR(a)[i])); }
VALUE (rb_make_exception)(int argc, const VALUE *argv) {
  if (argc == 0) return Qnil;
  if (argc == 1 && !NIL_P(rb_check_string_type(argv[0]))) return rb_exc_new_str(rb_eRuntimeError, rb_check_string_type(argv[0]));
  rb_check_arity(argc, 1, 3);
  VALUE e = rb_check_funcall(argv[0], rb_intern("exception"), argc > 1, argv + 1);
  if (e == Qundef) rb_raise(rb_eTypeError, "exception class/object expected");
  if (!RTEST(rb_obj_is_kind_of(e, rb_eException))) rb_raise(rb_eTypeError, "exception object expected");
  if (argc == 3) bor_call(e, "set_backtrace", 1, argv[2]);
  return e;
}
void (rb_name_error)(ID id, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  VALUE a[2] = {bor_vformat(rb_utf8_encoding(), fmt, ap), ID2SYM(id)};
  va_end(ap);
  rb_exc_raise(rb_class_new_instance(2, a, rb_eNameError));
}
void (rb_loaderror)(const char *fmt, ...) { va_list ap; va_start(ap, fmt); VALUE s = bor_vformat(rb_utf8_encoding(), fmt, ap); va_end(ap); rb_exc_raise(rb_exc_new_str(rb_eLoadError, s)); }
void (rb_frozen_error_raise)(VALUE v, const char *fmt, ...) {
  va_list ap;
  va_start(ap, fmt);
  VALUE h = rb_hash_new(), a[2] = {bor_vformat(rb_utf8_encoding(), fmt, ap), h};
  va_end(ap);
  rb_hash_aset(h, SYM("receiver"), v);
  rb_exc_raise(rb_class_new_instance_kw(2, a, rb_eFrozenError, RB_PASS_KEYWORDS));
}
void (rb_error_frozen)(const char *what) { rb_raise(rb_eFrozenError, "can't modify frozen %s", what); }
void (rb_invalid_str)(const char *s, const char *type) { rb_raise(rb_eArgError, "invalid value for %s: %+" PRIsVALUE, type, rb_str_new_cstr(s)); }
void (rb_mod_sys_fail)(VALUE m, const char *text) { VALUE e = rb_syserr_new(errno, text); rb_extend_object(e, m); rb_exc_raise(e); }
void (rb_mod_syserr_fail)(VALUE m, int n, const char *text) { VALUE e = rb_syserr_new(n, text); rb_extend_object(e, m); rb_exc_raise(e); }

/* ---------- processes and chance ---------- */

VALUE (rb_last_status_get)(void) { return rb_gv_get("$?"); }
rb_pid_t (rb_waitpid)(rb_pid_t pid, int *status, int flags) {
  VALUE r = bor_call(rb_mProcess, "waitpid2", 2, PIDT2NUM(pid), INT2FIX(flags));
  if (NIL_P(r)) return 0;
  if (status) *status = NUM2INT(bor_call(rb_ary_entry(r, 1), "to_i", 0));
  return NUM2PIDT(rb_ary_entry(r, 0));
}
VALUE (rb_detach_process)(rb_pid_t pid) { return bor_call(rb_mProcess, "detach", 1, PIDT2NUM(pid)); }
rb_pid_t (rb_spawn)(int argc, const VALUE *argv) { return NUM2PIDT(rb_funcallv(rb_mProcess, rb_intern("spawn"), argc, argv)); }
VALUE (rb_f_kill)(int argc, const VALUE *argv) { return rb_funcallv(rb_mProcess, rb_intern("kill"), argc, argv); }
VALUE (rb_f_abort)(int argc, const VALUE *argv) { rb_funcallv(rb_mKernel, rb_intern("abort"), argc, argv); bor_escape(); }
VALUE (rb_f_exit)(int argc, const VALUE *argv) { rb_funcallv(rb_mKernel, rb_intern("exit"), argc, argv); bor_escape(); }
double (rb_genrand_real)(void) { return NUM2DBL(bor_call(rb_cRandom, "rand", 0)); }
unsigned int (rb_genrand_int32)(void) { return NUM2UINT(bor_call(rb_cRandom, "rand", 1, rb_ull2inum(1ull << 32))); }
unsigned long (rb_genrand_ulong_limited)(unsigned long n) { return NUM2ULONG(bor_call(rb_cRandom, "rand", 1, bor_call(ULONG2NUM(n), "+", 1, INT2FIX(1)))); }
double (rb_random_real)(VALUE r) { return NUM2DBL(bor_call(r, "rand", 0)); }
unsigned int (rb_random_int32)(VALUE r) { return NUM2UINT(bor_call(r, "rand", 1, rb_ull2inum(1ull << 32))); }
unsigned long (rb_random_ulong_limited)(VALUE r, unsigned long n) { return NUM2ULONG(bor_call(r, "rand", 1, bor_call(ULONG2NUM(n), "+", 1, INT2FIX(1)))); }
VALUE (rb_random_bytes)(VALUE r, long n) { return bor_call(r, "bytes", 1, LONG2NUM(n)); }
st_index_t (rb_hash_start)(st_index_t h) { static st_index_t seed; if (!seed) seed = st_hash("bor", 3, 1469598103934665603ull) | 1; return st_hash_start(seed + h); }
st_index_t (rb_memhash)(const void *p, long n) { return st_hash(p, (size_t)n, rb_hash_start(0)); }

/* ---------- looking at frames ---------- */

struct rb_debug_inspector_struct { VALUE all; };
VALUE (rb_debug_inspector_open)(rb_debug_inspector_func_t f, void *data) {
  rb_debug_inspector_t dc = {ask1(frames, TOP->self)};
  VALUE r = f(&dc, data);
  RB_GC_GUARD(dc.all);
  return r;
}
VALUE (rb_debug_inspector_backtrace_locations)(const rb_debug_inspector_t *dc) { return rb_ary_entry(dc->all, 0); }
static VALUE frame_part(const rb_debug_inspector_t *dc, int part, long i) {
  VALUE list = rb_ary_entry(dc->all, part);
  if (i < 0 || i >= RARRAY_LEN(list)) rb_raise(rb_eArgError, "no such frame");
  return rb_ary_entry(list, i);
}
VALUE (rb_debug_inspector_frame_self_get)(const rb_debug_inspector_t *dc, long i) { return frame_part(dc, 1, i); }
VALUE (rb_debug_inspector_frame_class_get)(const rb_debug_inspector_t *dc, long i) { return frame_part(dc, 2, i); }
VALUE (rb_debug_inspector_frame_binding_get)(const rb_debug_inspector_t *dc, long i) { return frame_part(dc, 3, i); }
VALUE (rb_debug_inspector_frame_depth)(const rb_debug_inspector_t *dc, long i) { return frame_part(dc, 4, i); }
VALUE (rb_debug_inspector_current_depth)(void) { return SIZET2NUM(RARRAY_LEN(rb_ary_entry(ask1(frames, TOP->self), 0))); }
/* The engine's bytecode is not CRuby's: there is nothing to show of it. */
VALUE (rb_debug_inspector_frame_iseq_get)(const rb_debug_inspector_t *dc, long i) { frame_part(dc, 1, i); return Qnil; }

/* ---------- trace points ---------- */

/* What a function of a trace point gets is the TracePoint itself. */
static const struct { rb_event_flag_t flag; const char *name; } events[] = {{RUBY_EVENT_LINE, "line"}, {RUBY_EVENT_CLASS, "class"}, {RUBY_EVENT_END, "end"}, {RUBY_EVENT_CALL, "call"}, {RUBY_EVENT_RETURN, "return"},
  {RUBY_EVENT_C_CALL, "c_call"}, {RUBY_EVENT_C_RETURN, "c_return"}, {RUBY_EVENT_RAISE, "raise"}, {RUBY_EVENT_B_CALL, "b_call"}, {RUBY_EVENT_B_RETURN, "b_return"}, {RUBY_EVENT_THREAD_BEGIN, "thread_begin"},
  {RUBY_EVENT_THREAD_END, "thread_end"}, {RUBY_EVENT_FIBER_SWITCH, "fiber_switch"}, {RUBY_EVENT_SCRIPT_COMPILED, "script_compiled"}, {RUBY_EVENT_RESCUE, "rescue"}};
typedef struct { void (*f)(VALUE, void *); void *arg; } Trace;
static VALUE traced(RB_BLOCK_CALL_FUNC_ARGLIST(tp, p)) { Trace *t = DATA_PTR(p); t->f(tp, t->arg); return Qnil; }
VALUE (rb_tracepoint_new)(VALUE target, rb_event_flag_t flags, void (*f)(VALUE, void *), void *arg) {
  VALUE a[sizeof events / sizeof *events];
  int n = 0;
  if (!NIL_P(target) && target) rb_raise(rb_eNotImpError, "rb_tracepoint_new for one thread is not supported");
  if (flags & RUBY_INTERNAL_EVENT_MASK) rb_raise(rb_eNotImpError, "trace points for the garbage collector are not supported");
  for (size_t i = 0; i < sizeof events / sizeof *events; i++) if (flags & events[i].flag) a[n++] = SYM(events[i].name);
  Trace *t = ruby_xmalloc(sizeof *t);
  t->f = f; t->arg = arg;
  VALUE keep = rb_data_object_wrap(0, t, 0, RUBY_DEFAULT_FREE);
  return rb_block_call(bor_path("TracePoint"), rb_intern("new"), n, a, traced, keep);
}
VALUE (rb_tracepoint_enable)(VALUE t) { return bor_call(t, "enable", 0); }
VALUE (rb_tracepoint_disable)(VALUE t) { return bor_call(t, "disable", 0); }
VALUE (rb_tracepoint_enabled_p)(VALUE t) { return bor_call(t, "enabled?", 0); }
rb_trace_arg_t *(rb_tracearg_from_tracepoint)(VALUE t) { return (rb_trace_arg_t *)t; }
#define TRACE(fn, name) VALUE (fn)(rb_trace_arg_t *t) { return bor_call((VALUE)t, name, 0); }
TRACE(rb_tracearg_event, "event") TRACE(rb_tracearg_lineno, "lineno") TRACE(rb_tracearg_path, "path") TRACE(rb_tracearg_method_id, "method_id") TRACE(rb_tracearg_callee_id, "callee_id") TRACE(rb_tracearg_defined_class, "defined_class")
TRACE(rb_tracearg_binding, "binding") TRACE(rb_tracearg_self, "self") TRACE(rb_tracearg_return_value, "return_value") TRACE(rb_tracearg_raised_exception, "raised_exception")
rb_event_flag_t (rb_tracearg_event_flag)(rb_trace_arg_t *t) { VALUE e = rb_tracearg_event(t); for (size_t i = 0; i < sizeof events / sizeof *events; i++) if (e == SYM(events[i].name)) return events[i].flag; return 0; }
