/* Sockets and names on the network. */
#include <errno.h>
#include "os.h"
#include <netdb.h>
#include <sys/socket.h>
#include <sys/types.h>

int64_t bor_job_addrinfo(void *data, void **out) { (void)data; *out = 0; return EAI_FAIL; }
int64_t bor_job_nameinfo(void *data) { (void)data; return EAI_FAIL; }
void bor_addrinfo_free(uint64_t list) { if (list) freeaddrinfo((struct addrinfo *)(uintptr_t)list); }
const struct constant *bor_socket_constants(int32_t table, size_t *n) { (void)table; *n = 0; return 0; }
