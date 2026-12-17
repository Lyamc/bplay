/*
 * bplay stream_dav — seekable `bpdav://<token>` over HTTP/1.1 Range.
 *
 * Persistent keep-alive control connection, 64-bit Range/Content-Range,
 * coalesced seeks (a seek only updates the offset; the next read sends one
 * Range request), and a poll-based cancel path. The token table keeps
 * credentials out of the URL. HTTPS uses the optional bp_tls_* provider so the
 * effect stays free of a hard OpenSSL dependency.
 */
#define _GNU_SOURCE
#include "stream_dav.h"
#include "net_sys.h"
#include "stream_tokens.h"

#include <ctype.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

#include <mpv/client.h>
#include <mpv/stream_cb.h>

#ifdef __ANDROID__
#include <android/log.h>
#define DLOG(...) __android_log_print(ANDROID_LOG_INFO, "bpdav", __VA_ARGS__)
#define DLOGE(...) __android_log_print(ANDROID_LOG_ERROR, "bpdav", __VA_ARGS__)
#else
#define DLOG(...) do { fprintf(stderr, "[bpdav] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define DLOGE(...) do { fprintf(stderr, "[bpdav!] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#endif

/* Optional TLS provider, supplied by the platform host. */
#ifdef BPLAY_HAVE_TLS
extern int bp_tls_connect(const char *host, int port, int timeout_ms,
                          const char *sni, void **out);
extern int bp_tls_send(void *tls, const void *buf, size_t n);
extern int bp_tls_recv(void *tls, void *buf, size_t n, int timeout_ms, const volatile int *cancel);
extern void bp_tls_close(void *tls);
#endif

typedef struct DavStream {
    BpToken t;
    int fd;
    void *tls;
    uint64_t size;
    uint64_t pos;

    int resp_active;
    uint64_t resp_start;     /* file offset covered by the active response */
    uint64_t resp_end;       /* exclusive end of the active response */
    uint64_t resp_remaining; /* bytes left in the body */
    int chunked;
    int eof;
    char chunkbuf[65536];
    uint64_t chunk_pos;
    uint64_t chunk_len;

    int cancelled;
    int keepalive;
    char host_hdr[512];
    char auth[1024];
} DavStream;

static const char b64tab[] =
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

static void b64encode(const unsigned char *in, size_t n, char *out, size_t cap) {
    size_t o = 0;
    for (size_t i = 0; i < n; i += 3) {
        unsigned v = (unsigned)in[i] << 16;
        if (i + 1 < n) v |= (unsigned)in[i + 1] << 8;
        if (i + 2 < n) v |= in[i + 2];
        char c0 = b64tab[(v >> 18) & 63];
        char c1 = b64tab[(v >> 12) & 63];
        char c2 = (i + 1 < n) ? b64tab[(v >> 6) & 63] : '=';
        char c3 = (i + 2 < n) ? b64tab[v & 63] : '=';
        if (o + 4 >= cap) break;
        out[o++] = c0; out[o++] = c1; out[o++] = c2; out[o++] = c3;
    }
    if (o < cap) out[o] = '\0';
}

static int io_send(DavStream *s, const void *buf, size_t n) {
#ifdef BPLAY_HAVE_TLS
    if (s->tls) return bp_tls_send(s->tls, buf, n) == 0 ? 0 : -1;
#endif
    return bp_send_all(s->fd, buf, n) == 0 ? 0 : -1;
}

static int io_recv(DavStream *s, void *buf, size_t n, int timeout_ms) {
#ifdef BPLAY_HAVE_TLS
    if (s->tls) return bp_tls_recv(s->tls, buf, n, timeout_ms, &s->cancelled);
#endif
    return bp_recv_some(s->fd, buf, n, timeout_ms, &s->cancelled);
}

static int dav_open_conn(DavStream *s) {
    if (s->tls || s->fd >= 0) return 0;
    int port = s->t.port > 0 ? s->t.port : (s->t.tls ? 443 : 80);
#ifdef BPLAY_HAVE_TLS
    if (s->t.tls) {
        if (bp_tls_connect(s->t.host, port, 8000, s->t.host, &s->tls) == 0) return 0;
        return -1;
    }
#else
    if (s->t.tls) {
        DLOGE("HTTPS requires a TLS provider (rebuild with BPLAY_HAVE_TLS)");
        return -1;
    }
#endif
    s->fd = bp_tcp_connect(s->t.host, port, 8000);
    return s->fd >= 0 ? 0 : -1;
}

/* Read response headers; returns HTTP status or -1. */
static int dav_read_headers(DavStream *s, uint64_t *content_length,
                            uint64_t *range_start, uint64_t *range_total,
                            int *chunked, int *close_conn) {
    char line[2048];
    *content_length = 0;
    *range_start = 0;
    *range_total = 0;
    *chunked = 0;
    *close_conn = 0;

    int n = bp_read_line(s->fd, line, sizeof(line), 15000, &s->cancelled);
    /* TLS path uses io_recv for headers through a tiny line reader. */
    if (s->tls) {
#ifdef BPLAY_HAVE_TLS
        size_t used = 0;
        while (used + 1 < sizeof(line)) {
            char c;
            int r = io_recv(s, &c, 1, 15000);
            if (r <= 0) return -1;
            line[used++] = c;
            if (c == '\n') break;
        }
        line[used] = '\0';
        while (used > 0 && (line[used - 1] == '\n' || line[used - 1] == '\r')) line[--used] = '\0';
        n = (int)used;
#endif
    }
    if (n <= 0) return -1;
    int status = 0;
    if (sscanf(line, "HTTP/%*d.%*d %d", &status) != 1) return -1;

    for (;;) {
        if (s->tls) {
#ifdef BPLAY_HAVE_TLS
            size_t used = 0;
            while (used + 1 < sizeof(line)) {
                char c;
                int r = io_recv(s, &c, 1, 15000);
                if (r <= 0) return -1;
                line[used++] = c;
                if (c == '\n') break;
            }
            line[used] = '\0';
            while (used > 0 && (line[used - 1] == '\n' || line[used - 1] == '\r')) line[--used] = '\0';
            n = (int)used;
#endif
        } else {
            n = bp_read_line(s->fd, line, sizeof(line), 15000, &s->cancelled);
        }
        if (n < 0) return -1;
        if (n == 0) break;
        if (strncasecmp(line, "Content-Length:", 15) == 0)
            *content_length = strtoull(line + 15, NULL, 10);
        else if (strncasecmp(line, "Content-Range:", 14) == 0) {
            char *p = strstr(line, "bytes ");
            if (p) {
                unsigned long long a = 0, b = 0, total = 0;
                if (sscanf(p + 6, "%llu-%llu/%llu", &a, &b, &total) >= 2) {
                    *range_start = a;
                    *range_total = total;
                    if (*content_length == 0) *content_length = b - a + 1;
                }
            }
        } else if (strncasecmp(line, "Transfer-Encoding:", 18) == 0) {
            if (strcasestr(line + 18, "chunked")) *chunked = 1;
        } else if (strncasecmp(line, "Connection:", 11) == 0) {
            if (strcasestr(line + 11, "close")) *close_conn = 1;
        }
    }
    return status;
}

static void dav_drop_conn(DavStream *s) {
    if (s->tls) {
#ifdef BPLAY_HAVE_TLS
        bp_tls_close(s->tls);
#endif
        s->tls = NULL;
    }
    if (s->fd >= 0) {
        close(s->fd);
        s->fd = -1;
    }
    s->resp_active = 0;
}

static int dav_request(DavStream *s, uint64_t off) {
    if (dav_open_conn(s) < 0) return -1;
    char req[2048];
    int n = snprintf(req, sizeof(req),
                     "GET %s HTTP/1.1\r\n"
                     "Host: %s\r\n"
                     "Range: bytes=%llu-\r\n"
                     "Connection: keep-alive\r\n"
                     "%s%s"
                     "User-Agent: bplay/1\r\n\r\n",
                     s->t.path[0] ? s->t.path : "/",
                     s->host_hdr,
                     (unsigned long long)off,
                     s->auth[0] ? "Authorization: " : "",
                     s->auth);
    if (io_send(s, req, (size_t)n) != 0) {
        if (s->cancelled) return -1;
        /* A keep-alive peer may have closed the socket. Reconnect once. */
        dav_drop_conn(s);
        if (dav_open_conn(s) < 0) return -1;
        if (io_send(s, req, (size_t)n) != 0) return -1;
    }

    uint64_t len = 0, start = 0, total = 0;
    int chunked = 0, close_conn = 0;
    int status = dav_read_headers(s, &len, &start, &total, &chunked, &close_conn);
    if (status != 200 && status != 206) {
        DLOGE("HTTP %d for %s", status, s->t.path);
        return -1;
    }
    if (total > 0) s->size = total;
    else if (status == 200 && len > 0) s->size = len;
    s->resp_active = 1;
    s->resp_start = (status == 206) ? start : 0;
    s->resp_remaining = len;
    if (status == 200 && len == 0 && !chunked) s->resp_remaining = UINT64_MAX;
    s->resp_end = chunked ? UINT64_MAX
                          : s->resp_start + (s->resp_remaining == UINT64_MAX ? UINT64_MAX : s->resp_remaining);
    s->chunked = chunked;
    s->keepalive = !close_conn;
    s->eof = 0;
    return 0;
}

/* Undo HTTP chunk framing for one read. */
static int dav_read_chunked(DavStream *s, char *buf, uint64_t nbytes) {
    uint64_t done = 0;
    while (done < nbytes) {
        if (s->chunk_pos >= s->chunk_len) {
            char line[128];
            int n = bp_read_line(s->fd, line, sizeof(line), 15000, &s->cancelled);
            if (n <= 0) return done ? (int)done : -1;
            unsigned long sz = strtoul(line, NULL, 16);
            if (sz == 0) {
                bp_read_line(s->fd, line, sizeof(line), 5000, &s->cancelled);
                s->resp_active = 0;
                return done ? (int)done : 0;
            }
            s->chunk_len = sz;
            s->chunk_pos = 0;
        }
        uint64_t want = s->chunk_len - s->chunk_pos;
        if (want > nbytes - done) want = nbytes - done;
        if (want > sizeof(s->chunkbuf)) want = sizeof(s->chunkbuf);
        int r = s->tls ? io_recv(s, s->chunkbuf, (size_t)want, 15000)
                       : bp_recv_some(s->fd, s->chunkbuf, (size_t)want, 15000, &s->cancelled);
        if (r <= 0) return done ? (int)done : r;
        memcpy(buf + done, s->chunkbuf, (size_t)r);
        s->chunk_pos += (uint64_t)r;
        done += (uint64_t)r;
        if (s->chunk_pos >= s->chunk_len) {
            char crlf[4];
            bp_read_line(s->fd, crlf, sizeof(crlf), 5000, &s->cancelled);
        }
    }
    return (int)done;
}

static int64_t dav_read(void *cookie, char *buf, uint64_t nbytes) {
    DavStream *s = (DavStream *)cookie;
    if (!s || s->cancelled) return -1;
    if (nbytes == 0) return 0;
    if (s->size > 0 && s->pos >= s->size) return 0;

    if (!s->resp_active || s->pos < s->resp_start || s->pos >= s->resp_end) {
        if (dav_request(s, s->pos) < 0) return -1;
        if (s->pos != s->resp_start) {
            /* A server ignored Range: skip to the requested offset. */
            uint64_t skip = s->pos - s->resp_start;
            char tmp[8192];
            while (skip > 0) {
                uint64_t want = skip > sizeof(tmp) ? sizeof(tmp) : skip;
                int r = s->chunked ? dav_read_chunked(s, tmp, want)
                                   : io_recv(s, tmp, (size_t)want, 15000);
                if (r <= 0) return -1;
                skip -= (uint64_t)r;
            }
            s->resp_start = s->pos;
        }
    }

    int r;
    if (s->chunked) {
        r = dav_read_chunked(s, buf, nbytes);
    } else {
        uint64_t want = nbytes;
        if (s->resp_remaining && want > s->resp_remaining) want = s->resp_remaining;
        r = io_recv(s, buf, (size_t)want, 15000);
        if (r > 0) s->resp_remaining -= (uint64_t)r;
    }
    if (r == -2) return -1;
    if (r < 0) return -1;
    if (r == 0) {
        s->resp_active = 0;
        if (!s->keepalive) {
            if (s->tls) {
#ifdef BPLAY_HAVE_TLS
                bp_tls_close(s->tls); s->tls = NULL;
#endif
            } else if (s->fd >= 0) { close(s->fd); s->fd = -1; }
        }
        return 0;
    }
    s->pos += (uint64_t)r;
    return r;
}

static int64_t dav_seek(void *cookie, int64_t offset) {
    DavStream *s = (DavStream *)cookie;
    if (!s || offset < 0) return MPV_ERROR_GENERIC;
    s->pos = (uint64_t)offset;
    return offset;
}

static int64_t dav_size_fn(void *cookie) {
    DavStream *s = (DavStream *)cookie;
    return s ? (int64_t)s->size : MPV_ERROR_UNSUPPORTED;
}

static void dav_cancel(void *cookie) {
    DavStream *s = (DavStream *)cookie;
    if (s) s->cancelled = 1;
}

static void dav_close(void *cookie) {
    DavStream *s = (DavStream *)cookie;
    if (!s) return;
#ifdef BPLAY_HAVE_TLS
    if (s->tls) bp_tls_close(s->tls);
#endif
    if (s->fd >= 0) close(s->fd);
    bptok_free(&s->t);
    free(s);
}

static int dav_open(void *user_data, char *uri, mpv_stream_cb_info *info) {
    (void)user_data;
    const char *prefix = "bpdav://";
    if (strncmp(uri, prefix, strlen(prefix)) != 0) return MPV_ERROR_LOADING_FAILED;
    BpToken t;
    if (bptok_get(uri + strlen(prefix), &t) < 0) {
        DLOGE("unknown token");
        return MPV_ERROR_LOADING_FAILED;
    }

    DavStream *s = (DavStream *)calloc(1, sizeof(DavStream));
    if (!s) { bptok_free(&t); return MPV_ERROR_NOMEM; }
    s->t = t;
    s->fd = -1;
    int port = t.port > 0 ? t.port : (t.tls ? 443 : 80);
    snprintf(s->host_hdr, sizeof(s->host_hdr), "%s:%d", t.host, port);
    if (t.user && *t.user) {
        char plain[512];
        snprintf(plain, sizeof(plain), "%s:%s", t.user, t.pass ? t.pass : "");
        char enc[768];
        b64encode((const unsigned char *)plain, strlen(plain), enc, sizeof(enc));
        snprintf(s->auth, sizeof(s->auth), "Basic %s\r\n", enc);
    }

    if (dav_request(s, 0) < 0) {
        dav_close(s);
        return MPV_ERROR_LOADING_FAILED;
    }
    DLOG("open %s://%s%s size=%llu", t.tls ? "https" : "http", t.host, t.path,
         (unsigned long long)s->size);

    info->cookie = s;
    info->read_fn = dav_read;
    info->seek_fn = dav_seek;
    info->size_fn = dav_size_fn;
    info->close_fn = dav_close;
    info->cancel_fn = dav_cancel;
    return 0;
}

int bpdav_stream_register(struct mpv_handle *mpv) {
    if (!mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_stream_cb_add_ro(mpv, "bpdav", NULL, dav_open);
    DLOG("mpv_stream_cb_add_ro(bpdav) -> %d", rc);
    return rc;
}

int bpdav_open_info(const char *uri, mpv_stream_cb_info *info) {
    if (!uri || !info) return MPV_ERROR_INVALID_PARAMETER;
    memset(info, 0, sizeof(*info));
    return dav_open(NULL, (char *)uri, info);
}
