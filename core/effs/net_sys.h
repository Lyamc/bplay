#ifndef BPLAY_NET_SYS_H
#define BPLAY_NET_SYS_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Portable POSIX networking helpers for the native effects. No Android
 * framework dependency: getaddrinfo / sockets / poll only. */

/* Connect to host:port with a millisecond timeout. Returns a socket or -1. */
int bp_tcp_connect(const char *host, int port, int timeout_ms);

/* Send all bytes, retrying EINTR/EAGAIN. Returns 0 or -errno. */
int bp_send_all(int fd, const void *buf, size_t n);

/* Read up to n bytes. timeout_ms <= 0 means block. Returns bytes, 0 on EOF,
 * -1 on error, -2 on timeout/cancel. `cancel` may be NULL. */
int bp_recv_some(int fd, void *buf, size_t n, int timeout_ms, const volatile int *cancel);

/* Read one CRLF/LF-terminated line, NUL-terminated. Returns length or <0. */
int bp_read_line(int fd, char *buf, size_t cap, int timeout_ms, const volatile int *cancel);

/* Resolve a hostname to a numeric IPv4 string. Returns 0 or -1. */
int bp_resolve_ipv4(const char *host, char *out, size_t cap);

/* Open a UDP socket bound to INADDR_ANY:port (port 0 = ephemeral).
 * Returns fd or -1. */
int bp_udp_open(int port);

/* Join an IPv4 multicast group on the default interface. */
int bp_udp_join(int fd, const char *group);

/* Send a datagram to host:port. Returns 0 or -errno. */
int bp_udp_send(int fd, const char *host, int port, const void *buf, size_t n);

/* Receive a datagram with a timeout; returns bytes or -1/-2. */
int bp_udp_recv(int fd, void *buf, size_t n, int timeout_ms, char *from, size_t fromcap, int *fromport);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_NET_SYS_H */
