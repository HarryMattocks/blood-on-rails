/* C that lets go of the lock: alone, among threads, and stopped by signals, raises and kills. */
#include <ruby.h>
#include <ruby/thread.h>
#include <errno.h>
#include <unistd.h>
#include <poll.h>
typedef struct { int fds[2]; long got; } Wait;
static void *block(void *p) { Wait *w = p; char c = 0; ssize_t n; do n = read(w->fds[0], &c, 1); while (n < 0 && errno == EINTR); w->got = c; return 0; }
static void unblock(void *p) { Wait *w = p; if (write(w->fds[1], "S", 1) < 0) return; }
static VALUE wait_pipe(VALUE self) { Wait w = {{0}, 0}; if (pipe(w.fds)) rb_sys_fail(0); rb_thread_call_without_gvl(block, &w, unblock, &w); close(w.fds[0]); close(w.fds[1]); return LONG2NUM(w.got); }
static void *nap(void *p) { long r = poll(0, 0, (int)(long)p); return (void *)(r < 0 ? (long)errno : 0); }
static VALUE wait_io(VALUE self, VALUE ms) { return LONG2NUM((long)rb_thread_call_without_gvl(nap, (void *)NUM2LONG(ms), RUBY_UBF_IO, 0)); }
static VALUE wait_deaf(VALUE self, VALUE ms) { return LONG2NUM((long)rb_thread_call_without_gvl(nap, (void *)NUM2LONG(ms), 0, 0)); }
static void *back(void *p) { return (void *)rb_funcall((VALUE)p, rb_intern("call"), 0); }
static void *there(void *p) { return rb_thread_call_with_gvl(back, p); }
static VALUE with(VALUE self, VALUE f) { return (VALUE)rb_thread_call_without_gvl(there, (void *)f, RUBY_UBF_IO, 0); }
static void *sum(void *p) { VALUE s = (VALUE)p; long n = 0; for (long i = 0; i < RSTRING_LEN(s); i++) n += RSTRING_PTR(s)[i]; return (void *)n; }
static VALUE reads(VALUE self, VALUE s) { return LONG2NUM((long)rb_thread_call_without_gvl(sum, (void *)s, 0, 0)); }
void Init_nogvl(void) {
  VALUE m = rb_define_module("Nogvl");
  rb_define_singleton_method(m, "wait_pipe", wait_pipe, 0);
  rb_define_singleton_method(m, "wait_io", wait_io, 1);
  rb_define_singleton_method(m, "wait_deaf", wait_deaf, 1);
  rb_define_singleton_method(m, "with", with, 1);
  rb_define_singleton_method(m, "reads", reads, 1);
}
