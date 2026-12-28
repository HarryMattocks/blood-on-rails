/* Sockets and names on the network. Addresses go in and out as the bytes of a sockaddr. */
#define _GNU_SOURCE
#ifdef __APPLE__
#define _DARWIN_C_SOURCE
#define __APPLE_USE_RFC_3542
#endif
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include "os.h"
#include <arpa/inet.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <net/if.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/ip.h>
#include <netinet/tcp.h>
#include <netinet/udp.h>
#include <ifaddrs.h>
#include <pthread.h>
#include <unistd.h>
#ifdef __linux__
#include <linux/errqueue.h>
#include <linux/netlink.h>
#include <netpacket/packet.h>
#else
#include <net/if_dl.h>
#include <sys/ucred.h>
#endif

/* As in os.c. */
#define BOR_AGAIN -1000000
#define BOR_INTR -1000001
static int64_t done(ssize_t r) {
  if (r >= 0) return r;
  return errno == EAGAIN || errno == EWOULDBLOCK ? BOR_AGAIN : errno == EINTR ? BOR_INTR : -errno;
}
typedef union { struct sockaddr any; struct sockaddr_storage all; struct sockaddr_in in; struct sockaddr_in6 in6; struct sockaddr_un un; char pad[2048]; } Address;

static int64_t ready(int fd) {
  if (fd < 0) return -errno;
  bor_fix_cloexec(fd);
  int f = fcntl(fd, F_GETFL);
  if (f >= 0 && !(f & O_NONBLOCK)) fcntl(fd, F_SETFL, f | O_NONBLOCK);
#ifdef SO_NOSIGPIPE
  int on = 1;
  setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
#endif
  return fd;
}
int64_t bor_net_new(int32_t domain, int32_t type, int32_t proto) {
#ifdef SOCK_CLOEXEC
  type |= SOCK_CLOEXEC | SOCK_NONBLOCK;
#endif
  return ready(socket(domain, type, proto));
}
int64_t bor_net_pair(int32_t domain, int32_t type, int32_t proto, int32_t *a, int32_t *b) {
  int s[2];
#ifdef SOCK_CLOEXEC
  type |= SOCK_CLOEXEC | SOCK_NONBLOCK;
#endif
  if (socketpair(domain, type, proto, s) < 0) return -errno;
  *a = (int32_t)ready(s[0]);
  *b = (int32_t)ready(s[1]);
  return 0;
}
/* 0 bind, 1 connect, 2 listen, 3 shutdown, 4 setsockopt. */
int64_t bor_net_call(int32_t op, int32_t fd, int32_t a, int32_t b, const unsigned char *p, size_t n) {
  Address to;
  if (op < 2) {
    memset(&to, 0, sizeof to);
    memcpy(&to, p, n < sizeof to ? n : sizeof to);
  }
  switch (op) {
    case 0: return done(bind(fd, &to.any, (socklen_t)n));
    case 1: return done(connect(fd, &to.any, (socklen_t)n));
    case 2: return done(listen(fd, a));
    case 3: return done(shutdown(fd, a));
    case 4: return done(setsockopt(fd, a, b, p, (socklen_t)n));
  }
  return -EINVAL;
}
int64_t bor_net_name(int32_t fd, int32_t peer, unsigned char *out, size_t cap) {
  Address at;
  socklen_t n = sizeof at;
  memset(&at, 0, sizeof at);
  if ((peer ? getpeername(fd, &at.any, &n) : getsockname(fd, &at.any, &n)) < 0) return -errno;
  if (n > sizeof at) n = sizeof at;
  memcpy(out, &at, n < cap ? n : cap);
  return n;
}
int64_t bor_net_option(int32_t fd, int32_t level, int32_t option, unsigned char *out, size_t cap) {
  socklen_t n = (socklen_t)cap;
  return getsockopt(fd, level, option, out, &n) < 0 ? -errno : (int64_t)n;
}
int64_t bor_net_accept(int32_t fd, unsigned char *out, size_t cap, uint64_t *len) {
  Address from;
  socklen_t n = sizeof from;
  memset(&from, 0, sizeof from);
#ifdef __linux__
  int r = accept4(fd, &from.any, &n, SOCK_CLOEXEC | SOCK_NONBLOCK);
#else
  int r = accept(fd, &from.any, &n);
#endif
  if (r < 0) return done(-1);
  if (n > sizeof from) n = sizeof from;
  *len = n;
  memcpy(out, &from, n < cap ? n : cap);
  return ready(r);
}
int64_t bor_net_send(int32_t fd, const unsigned char *p, size_t n, int32_t flags, const unsigned char *to, size_t to_len, const unsigned char *ctl, size_t ctl_len) {
  struct iovec v = {(void *)p, n};
  struct msghdr m;
  memset(&m, 0, sizeof m);
  m.msg_iov = &v;
  m.msg_iovlen = 1;
  if (to_len) { m.msg_name = (void *)to; m.msg_namelen = (socklen_t)to_len; }
  if (ctl_len) { m.msg_control = (void *)ctl; m.msg_controllen = (socklen_t)ctl_len; }
  ssize_t r;
  do r = sendmsg(fd, &m, flags);
#ifdef __APPLE__
  while (r < 0 && errno == EPROTOTYPE);
#else
  while (0);
#endif
  return done(r);
}
/* `lens`: the address, the control messages, and the flags that came. */
int64_t bor_net_receive(int32_t fd, unsigned char *p, size_t n, int32_t flags, unsigned char *from, size_t from_cap, unsigned char *ctl, size_t ctl_cap, int64_t *lens, size_t many) {
  struct iovec v = {p, n};
  struct msghdr m;
  memset(&m, 0, sizeof m);
  m.msg_iov = &v;
  m.msg_iovlen = 1;
  m.msg_name = from;
  m.msg_namelen = (socklen_t)from_cap;
  if (ctl_cap) { m.msg_control = ctl; m.msg_controllen = (socklen_t)ctl_cap; }
#ifdef MSG_CMSG_CLOEXEC
  flags |= MSG_CMSG_CLOEXEC;
#endif
  ssize_t r = recvmsg(fd, &m, flags);
  if (r < 0) return done(-1);
  if (many > 2) {
    lens[0] = m.msg_namelen > from_cap ? (int64_t)from_cap : (int64_t)m.msg_namelen;
    lens[1] = (int64_t)m.msg_controllen;
    lens[2] = m.msg_flags;
  }
  return r;
}
/* A control message with its padding. `last` drops the padding after file descriptors. */
int64_t bor_net_control(int32_t level, int32_t type, const unsigned char *p, size_t n, unsigned char *out, size_t cap, int32_t last) {
  size_t room = CMSG_SPACE(n);
  if (room > cap) return (int64_t)room;
  memset(out, 0, room);
  struct cmsghdr h;
  memset(&h, 0, sizeof h);
  h.cmsg_level = level;
  h.cmsg_type = type;
  h.cmsg_len = CMSG_LEN(n);
  memcpy(out, &h, sizeof h);
  memcpy(out + CMSG_LEN(0), p, n);
  return last && level == SOL_SOCKET && type == SCM_RIGHTS ? (int64_t)CMSG_LEN(n) : (int64_t)room;
}
/* The control message at `at`: out are level, type, and where its data begins and ends. Gives where the next one is, or -1 past the end. */
int64_t bor_net_control_at(const unsigned char *p, size_t n, uint64_t at, int64_t *out, size_t many) {
  struct cmsghdr h;
  if (at + sizeof h > n || many < 4) return -1;
  memcpy(&h, p + at, sizeof h);
  size_t len = h.cmsg_len;
  out[0] = h.cmsg_level;
  out[1] = h.cmsg_type;
  out[2] = (int64_t)(at + CMSG_LEN(0));
  if (len == 0) { out[3] = -1; return (int64_t)n; }
  if (len < CMSG_LEN(0)) len = CMSG_LEN(0);
  out[3] = (int64_t)(at + len < n ? at + len : n);
  if (out[3] < out[2]) out[3] = out[2];
  return (int64_t)(at + CMSG_SPACE(len - CMSG_LEN(0)));
}

/* ---------- addresses ---------- */

/* What an address is: its family, its port, and its number of bytes in `ip`. */
int64_t bor_net_parts(const unsigned char *p, size_t n, int32_t *family, int32_t *port, unsigned char *ip, size_t cap) {
  Address a;
  memset(&a, 0, sizeof a);
  memcpy(&a, p, n < sizeof a ? n : sizeof a);
  *family = n >= offsetof(struct sockaddr, sa_family) + sizeof a.any.sa_family ? a.any.sa_family : AF_UNSPEC;
  *port = 0;
  if (cap < 16) return 0;
  if (*family == AF_INET) { *port = ntohs(a.in.sin_port); memcpy(ip, &a.in.sin_addr, 4); return 4; }
  if (*family == AF_INET6) { *port = ntohs(a.in6.sin6_port); memcpy(ip, &a.in6.sin6_addr, 16); return 16; }
  return 0;
}
/* The address of a path. */
int64_t bor_net_unix(const unsigned char *p, size_t n, unsigned char *out, size_t cap) {
  struct sockaddr_un a;
  memset(&a, 0, sizeof a);
  if (n > sizeof a.sun_path || cap < sizeof a) return -1;
  a.sun_family = AF_UNIX;
#ifndef __linux__
  a.sun_len = sizeof a;
#endif
  memcpy(a.sun_path, p, n);
  memcpy(out, &a, sizeof a);
#ifdef __linux__
  if (n == 0) return sizeof(sa_family_t);
  if (p[0] == 0) return (int64_t)(offsetof(struct sockaddr_un, sun_path) + n);
#endif
  return sizeof a;
}
/* The address of 4 or 16 bytes. */
int64_t bor_net_ip(const unsigned char *ip, size_t n, int32_t port, uint32_t scope, unsigned char *out, size_t cap) {
  if (n == 4) {
    struct sockaddr_in a;
    memset(&a, 0, sizeof a);
    a.sin_family = AF_INET;
#ifndef __linux__
    a.sin_len = sizeof a;
#endif
    a.sin_port = htons((uint16_t)port);
    memcpy(&a.sin_addr, ip, 4);
    if (cap >= sizeof a) memcpy(out, &a, sizeof a);
    return sizeof a;
  }
  if (n != 16) return -1;
  struct sockaddr_in6 a;
  memset(&a, 0, sizeof a);
  a.sin6_family = AF_INET6;
#ifndef __linux__
  a.sin6_len = sizeof a;
#endif
  a.sin6_port = htons((uint16_t)port);
  a.sin6_scope_id = scope;
  memcpy(&a.sin6_addr, ip, 16);
  if (cap >= sizeof a) memcpy(out, &a, sizeof a);
  return sizeof a;
}
/* The 4 or 16 bytes of an address that is written as a number, or 0. */
int64_t bor_net_number(const char *text, size_t n, unsigned char *out, size_t cap) {
  char b[64];
  if (n >= sizeof b || cap < 16) return 0;
  memcpy(b, text, n);
  b[n] = 0;
  if (strspn(b, "0123456789abcdefABCDEF.:") != n) return 0;
  return inet_pton(AF_INET6, b, out) == 1 ? 16 : inet_pton(AF_INET, b, out) == 1 ? 4 : 0;
}
/* 4 or 16 bytes as text. */
int64_t bor_net_show(const unsigned char *ip, size_t n, char *out, size_t cap) {
  return inet_ntop(n == 4 ? AF_INET : AF_INET6, ip, out, (socklen_t)cap) ? (int64_t)strlen(out) : -1;
}

/* ---------- looking up ---------- */

/* What a lookup is about: four numbers (family, type, protocol, flags), whether there are a host and a service, and both texts with NUL. */
typedef struct { int32_t hints[4], has[2]; char text[]; } Question;
static int look(const Question *q, struct addrinfo **out) {
  struct addrinfo h;
  memset(&h, 0, sizeof h);
  h.ai_family = q->hints[0];
  h.ai_socktype = q->hints[1];
  h.ai_protocol = q->hints[2];
  h.ai_flags = q->hints[3];
  const char *host = q->has[0] ? q->text : 0, *service = q->text + strlen(q->text) + 1;
  int e = getaddrinfo(host, q->has[1] ? service : 0, &h, out);
  if (e == EAI_SYSTEM && errno == ENOENT) e = EAI_NONAME;
  return e;
}
/* A lookup gives EAI's number, and errno above it. */
#define SAY(e) ((e) == EAI_SYSTEM ? (int64_t)errno << 32 | (uint32_t)(e) : (int64_t)(uint32_t)(e))
int64_t bor_job_addrinfo(void *data, void **out) {
  struct addrinfo *list = 0;
  int e = look(data, &list);
  *out = e ? 0 : list;
  return SAY(e);
}
int64_t bor_net_look(const unsigned char *q, size_t n, uint64_t *out) {
  struct addrinfo *list = 0;
  Question *copy = malloc(n + 2);
  if (!copy) return EAI_MEMORY;
  memcpy(copy, q, n);
  memset((char *)copy + n, 0, 2);
  int e = look(copy, &list);
  int64_t r = SAY(e);
  free(copy);
  *out = e ? 0 : (uint64_t)(uintptr_t)list;
  return r;
}
void bor_addrinfo_free(uint64_t list) { if (list) freeaddrinfo((struct addrinfo *)(uintptr_t)list); }
/* One result: its address goes to `addr`, its canonical name to `name`. Gives the next, or 0. */
uint64_t bor_addrinfo_take(uint64_t list, int64_t *nums, size_t many, unsigned char *addr, size_t cap, char *name, size_t name_cap) {
  struct addrinfo *a = (struct addrinfo *)(uintptr_t)list;
  if (many < 5) return 0;
  nums[0] = a->ai_family;
  nums[1] = a->ai_socktype;
  nums[2] = a->ai_protocol;
  nums[3] = (int64_t)a->ai_addrlen;
  nums[4] = -1;
  memcpy(addr, a->ai_addr, a->ai_addrlen < cap ? a->ai_addrlen : cap);
  if (a->ai_canonname) {
    size_t n = strlen(a->ai_canonname);
    if (n > name_cap) n = name_cap;
    memcpy(name, a->ai_canonname, n);
    nums[4] = (int64_t)n;
  }
  return (uint64_t)(uintptr_t)a->ai_next;
}

/* The other way: an address, its length and flags in; the answer is kept until it is taken. */
typedef struct { int32_t flags, len; unsigned char addr[]; } Reverse;
static pthread_mutex_t held = PTHREAD_MUTEX_INITIALIZER;
/* Nobody holds it while the program forks, so the child does not find it locked for good. */
static void hold(void) { pthread_mutex_lock(&held); }
static void let_go(void) { pthread_mutex_unlock(&held); }
__attribute__((constructor)) static void at_fork(void) { pthread_atfork(hold, let_go, let_go); }
static int reverse(const unsigned char *p, size_t n, int flags, char *host, size_t host_cap, char *serv, size_t serv_cap) {
  Address a;
  memset(&a, 0, sizeof a);
  memcpy(&a, p, n < sizeof a ? n : sizeof a);
  host[0] = serv[0] = 0;
  return getnameinfo(&a.any, (socklen_t)n, host, (socklen_t)host_cap, serv, (socklen_t)serv_cap, flags);
}
int64_t bor_net_text(const unsigned char *p, size_t n, int32_t flags, char *host, size_t host_cap, char *serv, size_t serv_cap) {
  int e = reverse(p, n, flags, host, host_cap, serv, serv_cap);
  return SAY(e);
}
/* On a thread of its own the texts go through a slot that the asker names. */
static struct { int64_t id; char host[1025], serv[256]; } answers[64];
int64_t bor_job_nameinfo(void *data) {
  int64_t id;
  memcpy(&id, data, 8);
  Reverse r;
  memcpy(&r, (char *)data + 8, sizeof r);
  char host[1025], serv[256];
  int e = reverse((unsigned char *)data + 8 + sizeof r, (size_t)r.len, r.flags, host, sizeof host, serv, sizeof serv);
  int64_t said = SAY(e);
  if (e) return said;
  pthread_mutex_lock(&held);
  answers[id % 64].id = id;
  memcpy(answers[id % 64].host, host, sizeof host);
  memcpy(answers[id % 64].serv, serv, sizeof serv);
  pthread_mutex_unlock(&held);
  return 0;
}
int64_t bor_net_answer(int64_t id, char *host, size_t host_cap, char *serv, size_t serv_cap) {
  pthread_mutex_lock(&held);
  int ok = answers[id % 64].id == id && host_cap >= 1025 && serv_cap >= 256;
  if (ok) { memcpy(host, answers[id % 64].host, 1025); memcpy(serv, answers[id % 64].serv, 256); }
  pthread_mutex_unlock(&held);
  return ok;
}
static int64_t say(const char *s, char *out, size_t cap) {
  size_t n = strlen(s);
  memcpy(out, s, n < cap ? n : cap);
  return (int64_t)n;
}
int64_t bor_net_says(int32_t e, char *out, size_t cap) { return say(gai_strerror(e), out, cap); }
int64_t bor_net_host(char *out, size_t cap) { return gethostname(out, cap) < 0 ? -errno : (int64_t)strnlen(out, cap); }
/* A service by name, or by port. -1 when there is none. */
int64_t bor_net_port(const char *name, size_t n, const char *proto, size_t m) {
  PATH(a, name, n);
  PATH(b, proto, m);
  struct servent *s = getservbyname(a, b);
  return s ? ntohs((uint16_t)s->s_port) : -1;
}
int64_t bor_net_service(int32_t port, const char *proto, size_t m, char *out, size_t cap) {
  PATH(b, proto, m);
  struct servent *s = getservbyport(htons((uint16_t)port), b);
  return s ? say(s->s_name, out, cap) : -1;
}
/* A host by address (family above 0) or by name: name, aliases and addresses, each with its length in two bytes before it.
   Below 0 it is h_errno, which can be -1, two less and negated. */
int64_t bor_net_host_of(const char *key, size_t n, int32_t family, unsigned char *out, size_t cap, int64_t *nums, size_t many) {
  PATH(name, key, n);
  struct hostent *h = family ? gethostbyaddr(key, (socklen_t)n, family) : gethostbyname(name);
  if (!h || many < 3) return -(int64_t)h_errno - 2;
  size_t at = 0;
  nums[0] = h->h_addrtype;
  nums[1] = nums[2] = 0;
#define PUT(p, len) do { size_t l = (len); if (at + l + 2 > cap) return (int64_t)at; out[at] = (unsigned char)(l >> 8); out[at + 1] = (unsigned char)l; memcpy(out + at + 2, (p), l); at += l + 2; } while (0)
  PUT(h->h_name, strlen(h->h_name));
  for (char **p = h->h_aliases; p && *p; p++) { PUT(*p, strlen(*p)); nums[1]++; }
  for (char **p = h->h_addr_list; p && *p; p++) { PUT(*p, (size_t)h->h_length); nums[2]++; }
  return (int64_t)at;
}
int64_t bor_net_host_says(int32_t e, char *out, size_t cap) { return say(hstrerror(e), out, cap); }

/* ---------- interfaces ---------- */

static size_t length_of(const struct sockaddr *a) {
  if (!a) return 0;
#ifndef __linux__
  if (a->sa_len) return a->sa_len;
#endif
  switch (a->sa_family) {
    case AF_INET: return sizeof(struct sockaddr_in);
    case AF_INET6: return sizeof(struct sockaddr_in6);
    case AF_UNIX: return sizeof(struct sockaddr_un);
#ifdef AF_PACKET
    case AF_PACKET: return offsetof(struct sockaddr_ll, sll_addr) + ((const struct sockaddr_ll *)a)->sll_halen;
#endif
  }
  return offsetof(struct sockaddr, sa_family) + sizeof a->sa_family;
}
/* All of them, one after the other: name, flags and index as 4 bytes each, and four addresses, each part with its length before it. */
int64_t bor_net_interfaces(unsigned char *out, size_t cap) {
  struct ifaddrs *list = 0;
  if (getifaddrs(&list) < 0) return -errno;
  size_t at = 0;
  for (struct ifaddrs *i = list; i; i = i->ifa_next) {
    int32_t nums[2] = {(int32_t)i->ifa_flags, (int32_t)if_nametoindex(i->ifa_name)};
    const void *p[6] = {i->ifa_name, nums, i->ifa_addr, i->ifa_netmask, i->ifa_flags & IFF_BROADCAST ? i->ifa_broadaddr : 0, i->ifa_flags & IFF_POINTOPOINT ? i->ifa_dstaddr : 0};
    for (int k = 0; k < 6; k++) {
      size_t n = k == 0 ? strlen(p[0]) : k == 1 ? sizeof nums : length_of(p[k]);
      if (at + n + 2 <= cap) {
        out[at] = (unsigned char)(n >> 8);
        out[at + 1] = (unsigned char)n;
        if (n) memcpy(out + at + 2, p[k], n);
      }
      at += n + 2;
    }
  }
  freeifaddrs(list);
  return (int64_t)at;
}
int64_t bor_net_interface(uint32_t index, char *out, size_t cap) {
  char name[IF_NAMESIZE];
  return if_indextoname(index, name) ? say(name, out, cap) : -1;
}
/* Whether a descriptor is a socket (1), something else (0) or nothing (-errno). */
int64_t bor_net_is(int32_t fd) {
  struct stat s;
  if (fstat(fd, &s) < 0) return -errno;
  return S_ISSOCK(s.st_mode);
}

static const struct constant sockets[] = {
#include "os_net.h"
};
/* Sizes and offsets. */
static const struct constant sizes[] = {
  {"UNIX", sizeof(struct sockaddr_un)},
  {"PATH", sizeof(((struct sockaddr_un *)0)->sun_path)},
  {"PATH_AT", offsetof(struct sockaddr_un, sun_path)},
  {"IN", sizeof(struct sockaddr_in)},
  {"IN6", sizeof(struct sockaddr_in6)},
  {"ADDRESS", sizeof(Address)},
#ifdef __linux__
  {"PACKET", sizeof(struct sockaddr_ll)},
  {"TCP_INFO", 104},
#endif
};
const struct constant *bor_socket_constants(int32_t table, size_t *n) {
  if (table == 5) { *n = sizeof sizes / sizeof *sizes; return sizes; }
  if (table != 2) { *n = 0; return 0; }
  *n = sizeof sockets / sizeof *sockets;
  return sockets;
}
