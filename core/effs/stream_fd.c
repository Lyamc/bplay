/*
 * bplay stream_fd — seekable `bpfd://<fd>` over pread64/fstat64.
 *
 * The Android SAF picker hands the app a ParcelFileDescriptor. Calling
 * detachFd() and passing that number here lets mpv read the file in place:
 * no copy into cacheDir, no DocumentFile walk, no second file handle.
 *
 * The protocol is portable C11 (POSIX), so the desktop runner uses the same
 * implementation for local files.
 */
#define _GNU_SOURCE
#include "stream_fd.h"

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include <mpv/client.h>
#include <mpv/stream_cb.h>

#ifdef __ANDROID__
#include <android/log.h>
#define FLOG(...) __android_log_print(ANDROID_LOG_INFO, "bpfd", __VA_ARGS__)
#define FLOGE(...) __android_log_print(ANDROID_LOG_ERROR, "bpfd", __VA_ARGS__)
#else
#define FLOG(...) do { fprintf(stderr, "[bpfd] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define FLOGE(...) do { fprintf(stderr, "[bpfd!] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#endif

typedef struct FdStream {
    int fd;
    uint64_t base;   /* first byte of this slice in the descriptor */
    uint64_t size;   /* logical size exposed to mpv */
    uint64_t pos;    /* logical offset, 0-based */
    int cancelled;
    int owns_fd;
} FdStream;

static int64_t bpfd_read(void *cookie, char *buf, uint64_t nbytes) {
    FdStream *s = (FdStream *)cookie;
    if (!s || s->cancelled) return -1;
    if (nbytes == 0) return 0;
    uint64_t left = nbytes;
    uint64_t off = s->base + s->pos;
    char *p = buf;
    while (left > 0) {
        ssize_t n = pread(s->fd, p, (size_t)left, (off_t)off);
        if (n < 0) {
            if (errno == EINTR) continue;
            return -1;
        }
        if (n == 0) break;
        p += n;
        off += (uint64_t)n;
        left -= (uint64_t)n;
    }
    uint64_t got = nbytes - left;
    s->pos += got;
    return (int64_t)got;
}

static int64_t bpfd_seek(void *cookie, int64_t offset) {
    FdStream *s = (FdStream *)cookie;
    if (!s || offset < 0) return MPV_ERROR_GENERIC;
    s->pos = (uint64_t)offset;
    return offset;
}

static int64_t bpfd_size(void *cookie) {
    FdStream *s = (FdStream *)cookie;
    return s ? (int64_t)s->size : MPV_ERROR_UNSUPPORTED;
}

static void bpfd_cancel(void *cookie) {
    FdStream *s = (FdStream *)cookie;
    if (s) s->cancelled = 1;
}

static void bpfd_close(void *cookie) {
    FdStream *s = (FdStream *)cookie;
    if (!s) return;
    if (s->owns_fd && s->fd >= 0) close(s->fd);
    free(s);
}

/* Parse `bpfd://<fd>`; an optional `?offset=N&length=M` presents a slice of a
 * larger descriptor (used by ISO/container playback). Plain SAF playback is
 * just `bpfd://<fd>` with base 0 and the full file size. */
static int bpfd_open(void *user_data, char *uri, mpv_stream_cb_info *info) {
    (void)user_data;
    const char *p = uri + strlen("bpfd://");
    if (*p == '\0') return MPV_ERROR_LOADING_FAILED;
    char *end = NULL;
    long fd = strtol(p, &end, 10);
    if (end == p || fd < 0) {
        FLOGE("bad fd uri: %s", uri);
        return MPV_ERROR_LOADING_FAILED;
    }
    uint64_t base = 0;
    uint64_t length = 0;
    if (end && *end == '?') {
        char *q = end + 1;
        while (q && *q) {
            if (strncmp(q, "offset=", 7) == 0) base = strtoull(q + 7, &q, 10);
            else if (strncmp(q, "length=", 7) == 0) length = strtoull(q + 7, &q, 10);
            char *amp = strchr(q, '&');
            if (!amp) break;
            q = amp + 1;
        }
    }

    struct stat64 st;
    if (fstat64((int)fd, &st) != 0) {
        FLOGE("fstat(%ld): %s", fd, strerror(errno));
        return MPV_ERROR_LOADING_FAILED;
    }
    uint64_t total = (uint64_t)st.st_size;
    if (base > total) base = total;
    uint64_t avail = total - base;
    if (length == 0 || length > avail) length = avail;

    FdStream *s = (FdStream *)calloc(1, sizeof(FdStream));
    if (!s) return MPV_ERROR_NOMEM;
    s->fd = (int)fd;
    s->base = base;
    s->size = length;
    s->pos = 0;
    s->owns_fd = 1;
    FLOG("open fd=%d base=%llu size=%llu", (int)fd,
         (unsigned long long)base, (unsigned long long)length);

    info->cookie = s;
    info->read_fn = bpfd_read;
    info->seek_fn = bpfd_seek;
    info->size_fn = bpfd_size;
    info->close_fn = bpfd_close;
    info->cancel_fn = bpfd_cancel;
    return 0;
}

int bpfd_stream_register(struct mpv_handle *mpv) {
    if (!mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_stream_cb_add_ro(mpv, "bpfd", NULL, bpfd_open);
    FLOG("mpv_stream_cb_add_ro(bpfd) -> %d", rc);
    return rc;
}
