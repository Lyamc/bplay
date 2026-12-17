/*
 * bplay stream_ftp — seekable `bpftp://<token>` for mpv.
 *
 * One persistent FTP control connection per stream. A data socket is opened
 * lazily on the first read at the demuxer's position and kept while playback is
 * sequential; a seek only updates the local offset, and the next read coalesces
 * ABOR/close + REST <uint64> + RETR. All waits poll with a cancel flag so stop
 * and seek return in milliseconds.
 */
#define _GNU_SOURCE
#include "stream_ftp.h"
#include "net_sys.h"
#include "stream_tokens.h"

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
#define FLOG(...) __android_log_print(ANDROID_LOG_INFO, "bpftp", __VA_ARGS__)
#define FLOGE(...) __android_log_print(ANDROID_LOG_ERROR, "bpftp", __VA_ARGS__)
#else
#define FLOG(...) do { fprintf(stderr, "[bpftp] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define FLOGE(...) do { fprintf(stderr, "[bpftp!] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#endif

typedef struct FtpStream {
    BpToken t;
    int ctrl;
    int data;
    uint64_t size;
    uint64_t pos;
    uint64_t data_pos;   /* file offset where the current data socket starts */
    int cancelled;
    int logged_in;
    char ctrl_host[256];
} FtpStream;

/* Read a complete (possibly multi-line) reply; returns the 3-digit code. */
static int ftp_reply(FtpStream *s, char *out, size_t cap, int timeout_ms) {
    char line[1024];
    int code = -1;
    size_t used = 0;
    if (out && cap) out[0] = '\0';
    for (;;) {
        int n = bp_read_line(s->ctrl, line, sizeof(line), timeout_ms, &s->cancelled);
        if (n < 0) return -1;
        if (out && used + 1 < cap) {
            size_t copy = (size_t)n;
            if (copy > cap - used - 2) copy = cap - used - 2;
            memcpy(out + used, line, copy);
            used += copy;
            out[used++] = '\n';
            out[used] = '\0';
        }
        if (n >= 3 && line[0] >= '1' && line[0] <= '5') {
            int c = (line[0] - '0') * 100 + (line[1] - '0') * 10 + (line[2] - '0');
            if (code < 0) code = c;
            if (n == 3 || line[3] == ' ') return code;
        }
    }
}

static int ftp_cmd(FtpStream *s, const char *cmd, char *out, size_t cap) {
    char buf[2048];
    snprintf(buf, sizeof(buf), "%s\r\n", cmd);
    if (bp_send_all(s->ctrl, buf, strlen(buf)) != 0) return -1;
    return ftp_reply(s, out, cap, 15000);
}

static int ftp_login(FtpStream *s) {
    if (s->logged_in) return 0;
    int code = ftp_reply(s, NULL, 0, 10000);
    if (code < 0 || code / 100 != 2) return -1;

    const char *user = (s->t.user && *s->t.user) ? s->t.user : "anonymous";
    const char *pass = (s->t.pass && *s->t.pass) ? s->t.pass : "anonymous@";
    char cmd[1024];
    snprintf(cmd, sizeof(cmd), "USER %s", user);
    code = ftp_cmd(s, cmd, NULL, 0);
    if (code == 331 || code == 332) {
        snprintf(cmd, sizeof(cmd), "PASS %s", pass);
        code = ftp_cmd(s, cmd, NULL, 0);
    }
    if (code < 0 || code / 100 != 2) {
        FLOGE("login failed: %d", code);
        return -1;
    }
    ftp_cmd(s, "TYPE I", NULL, 0);
    s->logged_in = 1;
    return 0;
}

static int parse_size_reply(const char *resp, uint64_t *out) {
    /* 213 <size> */
    const char *p = strchr(resp, ' ');
    if (!p) return -1;
    while (*p == ' ') p++;
    uint64_t v = 0;
    if (*p < '0' || *p > '9') return -1;
    while (*p >= '0' && *p <= '9') {
        v = v * 10 + (uint64_t)(*p - '0');
        p++;
    }
    *out = v;
    return 0;
}

static int ftp_fetch_size(FtpStream *s) {
    char cmd[2048];
    char resp[1024];
    snprintf(cmd, sizeof(cmd), "SIZE %s", s->t.path);
    int code = ftp_cmd(s, cmd, resp, sizeof(resp));
    if (code == 213 && parse_size_reply(resp, &s->size) == 0) return 0;
    s->size = 0;
    return -1;
}

static int ftp_open_data(FtpStream *s) {
    if (s->data >= 0) {
        close(s->data);
        s->data = -1;
    }
    char resp[1024];
    int code = ftp_cmd(s, "EPSV", resp, sizeof(resp));
    int port = 0;
    const char *p = strchr(resp, '(');
    if (code == 229 && p) {
        /* (|||port|) */
        const char *a = strchr(p, '|');
        if (a) {
            const char *b = strchr(a + 1, '|');
            if (b) {
                const char *c = strchr(b + 1, '|');
                if (c) {
                    port = atoi(b + 1);
                }
            }
        }
    }
    if (port <= 0) {
        code = ftp_cmd(s, "PASV", resp, sizeof(resp));
        if (code == 227) {
            int h1, h2, h3, h4, p1, p2;
            const char *q = strchr(resp, '(');
            if (q && sscanf(q, "(%d,%d,%d,%d,%d,%d)", &h1, &h2, &h3, &h4, &p1, &p2) == 6)
                port = p1 * 256 + p2;
        }
    }
    if (port <= 0) {
        FLOGE("EPSV/PASV failed");
        return -1;
    }
    s->data = bp_tcp_connect(s->ctrl_host, port, 8000);
    if (s->data < 0) {
        FLOGE("data connect %s:%d failed", s->ctrl_host, port);
        return -1;
    }
    if (s->pos > 0) {
        char cmd[64];
        snprintf(cmd, sizeof(cmd), "REST %llu", (unsigned long long)s->pos);
        code = ftp_cmd(s, cmd, NULL, 0);
        if (code != 350) {
            FLOGE("REST rejected: %d", code);
            close(s->data);
            s->data = -1;
            return -1;
        }
    }
    char cmd[2048];
    snprintf(cmd, sizeof(cmd), "RETR %s", s->t.path);
    code = ftp_cmd(s, cmd, NULL, 0);
    if (code != 150 && code != 125) {
        FLOGE("RETR rejected: %d", code);
        close(s->data);
        s->data = -1;
        return -1;
    }
    s->data_pos = s->pos;
    return 0;
}

static int64_t ftp_read(void *cookie, char *buf, uint64_t nbytes) {
    FtpStream *s = (FtpStream *)cookie;
    if (!s || s->cancelled) return -1;
    if (nbytes == 0) return 0;
    if (s->size > 0 && s->pos >= s->size) return 0;

    if (s->data < 0 || s->data_pos != s->pos) {
        if (ftp_open_data(s) < 0) return -1;
    }
    int n = bp_recv_some(s->data, buf, (size_t)nbytes, 15000, &s->cancelled);
    if (n == -2) return -1;
    if (n < 0) return -1;
    if (n == 0) {
        close(s->data);
        s->data = -1;
        int code = ftp_reply(s, NULL, 0, 5000);
        if (code < 0 || code / 100 != 2) FLOG("RETR finish: %d", code);
        return 0;
    }
    s->pos += (uint64_t)n;
    s->data_pos = s->pos;
    return n;
}

static int64_t ftp_seek(void *cookie, int64_t offset) {
    FtpStream *s = (FtpStream *)cookie;
    if (!s || offset < 0) return MPV_ERROR_GENERIC;
    s->pos = (uint64_t)offset;
    return offset;
}

static int64_t ftp_size_fn(void *cookie) {
    FtpStream *s = (FtpStream *)cookie;
    return s ? (int64_t)s->size : MPV_ERROR_UNSUPPORTED;
}

static void ftp_cancel(void *cookie) {
    FtpStream *s = (FtpStream *)cookie;
    if (s) s->cancelled = 1;
}

static void ftp_close(void *cookie) {
    FtpStream *s = (FtpStream *)cookie;
    if (!s) return;
    if (s->data >= 0) close(s->data);
    if (s->ctrl >= 0) {
        if (s->logged_in) bp_send_all(s->ctrl, "QUIT\r\n", 6);
        close(s->ctrl);
    }
    bptok_free(&s->t);
    free(s);
}

static int ftp_open(void *user_data, char *uri, mpv_stream_cb_info *info) {
    (void)user_data;
    const char *prefix = "bpftp://";
    if (strncmp(uri, prefix, strlen(prefix)) != 0) return MPV_ERROR_LOADING_FAILED;
    BpToken t;
    if (bptok_get(uri + strlen(prefix), &t) < 0) {
        FLOGE("unknown token");
        return MPV_ERROR_LOADING_FAILED;
    }

    FtpStream *s = (FtpStream *)calloc(1, sizeof(FtpStream));
    if (!s) { bptok_free(&t); return MPV_ERROR_NOMEM; }
    s->t = t;
    s->ctrl = -1;
    s->data = -1;
    int port = t.port > 0 ? t.port : 21;
    s->ctrl = bp_tcp_connect(t.host, port, 8000);
    if (s->ctrl < 0) {
        FLOGE("control connect %s:%d failed", t.host, port);
        ftp_close(s);
        return MPV_ERROR_LOADING_FAILED;
    }
    snprintf(s->ctrl_host, sizeof(s->ctrl_host), "%s", t.host);
    /* Prefer the numeric peer address for PASV data connections. */
    if (bp_resolve_ipv4(t.host, s->ctrl_host, sizeof(s->ctrl_host)) != 0)
        snprintf(s->ctrl_host, sizeof(s->ctrl_host), "%s", t.host);

    if (ftp_login(s) < 0) {
        ftp_close(s);
        return MPV_ERROR_LOADING_FAILED;
    }
    ftp_fetch_size(s);
    FLOG("open %s/%s size=%llu", t.host, t.path, (unsigned long long)s->size);

    info->cookie = s;
    info->read_fn = ftp_read;
    info->seek_fn = ftp_seek;
    info->size_fn = ftp_size_fn;
    info->close_fn = ftp_close;
    info->cancel_fn = ftp_cancel;
    return 0;
}

int bpftp_stream_register(struct mpv_handle *mpv) {
    if (!mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_stream_cb_add_ro(mpv, "bpftp", NULL, ftp_open);
    FLOG("mpv_stream_cb_add_ro(bpftp) -> %d", rc);
    return rc;
}

int bpftp_open_info(const char *uri, mpv_stream_cb_info *info) {
    if (!uri || !info) return MPV_ERROR_INVALID_PARAMETER;
    memset(info, 0, sizeof(*info));
    return ftp_open(NULL, (char *)uri, info);
}
