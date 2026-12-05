#define _GNU_SOURCE
#include "net_sys.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

int bp_tcp_connect(const char *host, int port, int timeout_ms) {
    struct addrinfo hints;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    char service[16];
    snprintf(service, sizeof(service), "%d", port);
    struct addrinfo *res = NULL;
    if (getaddrinfo(host, service, &hints, &res) != 0 || !res) return -1;

    int fd = -1;
    for (struct addrinfo *ai = res; ai; ai = ai->ai_next) {
        fd = socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) continue;
        int flags = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
        int rc = connect(fd, ai->ai_addr, ai->ai_addrlen);
        if (rc == 0) break;
        if (errno == EINPROGRESS) {
            struct pollfd p = {fd, POLLOUT, 0};
            rc = poll(&p, 1, timeout_ms);
            if (rc > 0) {
                int err = 0;
                socklen_t len = sizeof(err);
                getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len);
                if (err == 0) break;
            }
        }
        close(fd);
        fd = -1;
    }
    freeaddrinfo(res);
    if (fd >= 0) {
        int flags = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, flags & ~O_NONBLOCK);
    }
    return fd;
}

int bp_send_all(int fd, const void *buf, size_t n) {
    const char *p = (const char *)buf;
    while (n > 0) {
        ssize_t w = send(fd, p, n, 0);
        if (w < 0) {
            if (errno == EINTR) continue;
            if (errno == EAGAIN || errno == EWOULDBLOCK) {
                struct pollfd pfd = {fd, POLLOUT, 0};
                poll(&pfd, 1, 5000);
                continue;
            }
            return -errno;
        }
        p += w;
        n -= (size_t)w;
    }
    return 0;
}

static int64_t bp_now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

int bp_recv_some(int fd, void *buf, size_t n, int timeout_ms, const volatile int *cancel) {
    int64_t deadline = timeout_ms > 0 ? bp_now_ms() + timeout_ms : 0;
    for (;;) {
        if (cancel && *cancel) return -2;
        int wait = 100;
        if (deadline) {
            int64_t rem = deadline - bp_now_ms();
            if (rem <= 0) return -2;
            if (rem < wait) wait = (int)rem;
        }
        struct pollfd p = {fd, POLLIN, 0};
        int rc = poll(&p, 1, wait);
        if (rc == 0) continue;
        if (rc < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        ssize_t r = recv(fd, buf, n, 0);
        if (r < 0) {
            if (errno == EINTR || errno == EAGAIN) continue;
            return -1;
        }
        return (int)r;
    }
}

int bp_read_line(int fd, char *buf, size_t cap, int timeout_ms, const volatile int *cancel) {
    size_t used = 0;
    int64_t deadline = timeout_ms > 0 ? bp_now_ms() + timeout_ms : 0;
    while (used + 1 < cap) {
        if (cancel && *cancel) return -2;
        int wait = 100;
        if (deadline) {
            int64_t rem = deadline - bp_now_ms();
            if (rem <= 0) return -2;
            if (rem < wait) wait = (int)rem;
        }
        struct pollfd p = {fd, POLLIN, 0};
        int rc = poll(&p, 1, wait);
        if (rc == 0) continue;
        if (rc < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        char ch;
        ssize_t r = recv(fd, &ch, 1, 0);
        if (r < 0) {
            if (errno == EINTR || errno == EAGAIN) continue;
            return -1;
        }
        if (r == 0) break;
        buf[used++] = ch;
        if (ch == '\n') break;
    }
    buf[used] = '\0';
    while (used > 0 && (buf[used - 1] == '\n' || buf[used - 1] == '\r')) buf[--used] = '\0';
    return (int)used;
}

int bp_resolve_ipv4(const char *host, char *out, size_t cap) {
    struct addrinfo hints;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_INET;
    hints.ai_socktype = SOCK_STREAM;
    struct addrinfo *res = NULL;
    if (getaddrinfo(host, NULL, &hints, &res) != 0 || !res) return -1;
    struct sockaddr_in *sin = (struct sockaddr_in *)res->ai_addr;
    const char *s = inet_ntop(AF_INET, &sin->sin_addr, out, (socklen_t)cap);
    freeaddrinfo(res);
    return s ? 0 : -1;
}

int bp_udp_open(int port) {
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) return -1;
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in a;
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_ANY);
    a.sin_port = htons((uint16_t)port);
    if (bind(fd, (struct sockaddr *)&a, sizeof(a)) != 0) {
        close(fd);
        return -1;
    }
    return fd;
}

int bp_udp_join(int fd, const char *group) {
    struct ip_mreq mreq;
    memset(&mreq, 0, sizeof(mreq));
    if (inet_pton(AF_INET, group, &mreq.imr_multiaddr) != 1) return -1;
    mreq.imr_interface.s_addr = htonl(INADDR_ANY);
    return setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &mreq, sizeof(mreq));
}

int bp_udp_send(int fd, const char *host, int port, const void *buf, size_t n) {
    struct sockaddr_in a;
    memset(&a, 0, sizeof(a));
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    if (inet_pton(AF_INET, host, &a.sin_addr) != 1) return -EINVAL;
    ssize_t w = sendto(fd, buf, n, 0, (struct sockaddr *)&a, sizeof(a));
    return w < 0 ? -errno : 0;
}

int bp_udp_recv(int fd, void *buf, size_t n, int timeout_ms, char *from, size_t fromcap, int *fromport) {
    struct pollfd p = {fd, POLLIN, 0};
    int rc = poll(&p, 1, timeout_ms);
    if (rc == 0) return -2;
    if (rc < 0) return -1;
    struct sockaddr_in a;
    socklen_t alen = sizeof(a);
    ssize_t r = recvfrom(fd, buf, n, 0, (struct sockaddr *)&a, &alen);
    if (r < 0) return -1;
    if (from && fromcap) inet_ntop(AF_INET, &a.sin_addr, from, (socklen_t)fromcap);
    if (fromport) *fromport = ntohs(a.sin_port);
    return (int)r;
}
