/*
 * bplay native SMB stream for mpv.
 *
 * Registers a read-only mpv stream protocol ("bpsmb") backed by libsmb2 on
 * one long-lived SMB connection and one long-lived file handle.
 *
 * Why this exists:
 *   The old path handed mpv an HTTP URL served by the Bend core proxy. Every
 *   seek became a new HTTP Range request (new TCP connection, new SMB login,
 *   new CREATE), and metadata had to be read over the network. Here mpv gets
 *   a real seekable file handle:
 *
 *     - one smb2_context / smb2fh per file (native, long-lived handle)
 *     - seek_fn is a local offset change (zero network round trips)
 *     - a worker thread issues 256 KiB READs DIRECTLY into mpv's buffer:
 *       no intermediate read-ahead buffer and no memcpy in this bridge
 *     - mpv's demuxer holds the file pointer and parses MKV cues locally
 *
 * Zero-copy is made possible by mpv's `--stream-buffer-size=262144`: mpv's
 * stream layer then calls fill_buffer() with a 256 KiB caller-owned buffer.
 * stream_read_unbuffered() documents that it writes into that buffer directly,
 * so passing it to smb2_read() removes the copy that a private window would
 * require. (mpv still copies from its own ring buffer into the lavf demuxer;
 * that is internal to mpv and outside this bridge.)
 *
 * The URI passed by the app is:
 *   bpsmb://<base64url("host\tshare\tpath\tuser\tpass\tdomain")>
 */
#include <jni.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>

#include <android/log.h>

#include <mpv/client.h>
#include <mpv/stream_cb.h>
/* smb2.h defines wire types that libsmb2.h references. */
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>

#define LOG_TAG "bpsmb"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

#define READ_CHUNK (256u * 1024u)
/* Fallback for servers that FIN the session on a larger READ. */
#define FALLBACK_CHUNK (64u * 1024u)

typedef struct SmbStream {
    struct smb2_context *ctx;
    struct smb2fh *fh;
    uint64_t size;

    char *host;
    char *share;
    char *path;
    char *user;
    char *pass;
    char *domain;

    pthread_mutex_t mu;
    pthread_cond_t cv;
    pthread_t worker;
    int worker_started;
    int cancelled;
    int closing;

    uint64_t pos;       /* logical file pointer (mpv's position) */
    uint32_t chunk;     /* max bytes per SMB READ */

    /* The single in-flight read. The worker fills mpv's buffer directly. */
    char *req_buf;
    uint32_t req_len;
    uint64_t req_off;
    int req_pending;
    int req_done;
    int req_result;

    int seek_gen;       /* bumped on seek; used to discard a stale read */
} SmbStream;

/* --------------------------------------------------------------- base64url */

static int b64val(unsigned char c) {
    if (c >= 'A' && c <= 'Z') return c - 'A';
    if (c >= 'a' && c <= 'z') return c - 'a' + 26;
    if (c >= '0' && c <= '9') return c - '0' + 52;
    if (c == '-') return 62;
    if (c == '_') return 63;
    return -1;
}

static char *b64url_decode(const char *s) {
    size_t n = strlen(s);
    char *out = (char *)calloc((n * 3) / 4 + 4, 1);
    if (!out) return NULL;
    size_t oi = 0;
    int acc = 0, bits = 0;
    for (size_t i = 0; i < n; i++) {
        int v = b64val((unsigned char)s[i]);
        if (v < 0) { free(out); return NULL; }
        acc = (acc << 6) | v;
        bits += 6;
        if (bits >= 8) {
            bits -= 8;
            out[oi++] = (char)((acc >> bits) & 0xff);
        }
    }
    out[oi] = '\0';
    return out;
}

/* libsmb2 wants a share-relative path WITHOUT a leading slash. A leading '/'
 * makes CREATE fail with STATUS_INVALID_PARAMETER on this NAS. */
static char *normalize_path(const char *p) {
    if (!p) return strdup("");
    while (*p == '/' || *p == '\\') p++;
    return strdup(p);
}

static int split_fields(char *raw, char **out, int max) {
    int n = 0;
    char *p = raw;
    while (n < max) {
        out[n++] = p;
        char *tab = strchr(p, '\t');
        if (!tab) break;
        *tab = '\0';
        p = tab + 1;
    }
    return n;
}

/* ----------------------------------------------------------- SMB lifecycle */

static void smb_disconnect(SmbStream *f) {
    if (f->fh) { smb2_close(f->ctx, f->fh); f->fh = NULL; }
    if (f->ctx) {
        smb2_disconnect_share(f->ctx);
        smb2_close_context(f->ctx);
        f->ctx = NULL;
    }
}

/* Open one long-lived session + fid. Called at open and on reconnect. */
static int smb_connect(SmbStream *f) {
    smb_disconnect(f);
    f->ctx = smb2_init_context();
    if (!f->ctx) return -ENOMEM;
    smb2_set_timeout(f->ctx, 10);
    if (f->user && *f->user) smb2_set_user(f->ctx, f->user);
    if (f->pass && *f->pass) smb2_set_password(f->ctx, f->pass);
    if (f->domain && *f->domain) smb2_set_domain(f->ctx, f->domain);

    int rc = smb2_connect_share(f->ctx, f->host, f->share, f->user);
    if (rc < 0) {
        LOGE("connect_share(%s\\%s): %s", f->host, f->share,
             smb2_get_error(f->ctx) ? smb2_get_error(f->ctx) : strerror(-rc));
        return rc;
    }
    f->fh = smb2_open(f->ctx, f->path, O_RDONLY);
    if (!f->fh) {
        LOGE("open(%s): %s", f->path,
             smb2_get_error(f->ctx) ? smb2_get_error(f->ctx) : "unknown");
        return -EIO;
    }
    struct smb2_stat_64 st;
    memset(&st, 0, sizeof(st));
    if (smb2_fstat(f->ctx, f->fh, &st) == 0) f->size = st.smb2_size;
    LOGI("open %s://%s/%s size=%llu chunk=%u (zero-copy bridge)",
         f->host, f->share, f->path, (unsigned long long)f->size, f->chunk);
    return 0;
}

/* ------------------------------------------------- zero-copy worker thread */

static void *read_worker(void *arg) {
    SmbStream *f = (SmbStream *)arg;
    for (;;) {
        pthread_mutex_lock(&f->mu);
        while (!f->req_pending && !f->cancelled)
            pthread_cond_wait(&f->cv, &f->mu);
        if (f->cancelled && !f->req_pending) { pthread_mutex_unlock(&f->mu); break; }

        char *buf  = f->req_buf;
        uint32_t len = f->req_len;
        uint64_t off = f->req_off;
        int gen = f->seek_gen;
        f->req_pending = 0;
        pthread_mutex_unlock(&f->mu);

        /* smb2_lseek is purely local: no packet is sent for a seek. */
        uint64_t cur = 0;
        smb2_lseek(f->ctx, f->fh, (int64_t)off, SEEK_SET, &cur);

        /* smb2_read writes straight into mpv's buffer: no private window,
         * no memcpy. The I/O happens on this thread, so the demuxer thread
         * only waits on the condition variable. */
        int n = smb2_read(f->ctx, f->fh, (uint8_t *)buf, len);
        static int io_logged = 0;
        if (io_logged < 3) {
            io_logged++;
            LOGI("smb2_read DIRECT buf=%p len=%u n=%d (no intermediate buffer)",
                 (void *)buf, len, n);
        }

        pthread_mutex_lock(&f->mu);
        int retry = 0;
        if (n < 0) {
            LOGE("smb2_read(%u) at %llu: %s", len, (unsigned long long)off,
                 smb2_get_error(f->ctx) ? smb2_get_error(f->ctx) : strerror(-n));
            if (len > FALLBACK_CHUNK && f->chunk > FALLBACK_CHUNK) {
                f->chunk = FALLBACK_CHUNK;
                smb_connect(f);          /* the server may have FIN'd the session */
                retry = 1;
            }
        }
        if (retry) {
            /* Re-queue at the current logical position and let mpv retry. */
            f->req_buf = NULL;
            f->req_len = 0;
            f->req_result = -EIO;
            f->req_done = 1;
        } else if (f->seek_gen != gen) {
            /* A seek landed while this read was in flight. Drop the stale
             * result and service the new position instead. */
            f->req_buf = buf;
            f->req_len = len;
            f->req_off = f->pos;
            f->req_pending = 1;
        } else {
            f->req_result = n;
            f->req_done = 1;
        }
        pthread_cond_broadcast(&f->cv);
        pthread_mutex_unlock(&f->mu);
    }
    return NULL;
}

/* ------------------------------------------------------------ stream callbacks */

static int64_t bpsmb_read(void *cookie, char *buf, uint64_t nbytes) {
    SmbStream *f = (SmbStream *)cookie;
    if (!f || f->closing) return -1;

    pthread_mutex_lock(&f->mu);
    if (f->cancelled || f->closing) { pthread_mutex_unlock(&f->mu); return -1; }

    /* Cap to the current READ size (64 KiB after a server-side fallback). */
    uint32_t want = (uint32_t)(nbytes < f->chunk ? nbytes : f->chunk);
    f->req_buf = buf;                 /* mpv's buffer, written directly */
    f->req_len = want;
    f->req_off = f->pos;
    f->req_pending = 1;
    f->req_done = 0;
    static int reads_logged = 0;
    if (reads_logged < 3) {
        reads_logged++;
        LOGI("read[%d] nbytes=%llu cap=%u mpv_buf=%p -> smb2_read DIRECT",
             reads_logged, (unsigned long long)nbytes, want, (void *)buf);
    }
    pthread_cond_broadcast(&f->cv);

    while (!f->req_done && !f->cancelled && !f->closing)
        pthread_cond_wait(&f->cv, &f->mu);

    int n = f->cancelled || f->closing ? -1 : f->req_result;
    if (n > 0) f->pos += (uint64_t)n;
    f->req_buf = NULL;
    pthread_mutex_unlock(&f->mu);
    return n;
}

/* Local offset change: no HTTP request, no SMB request, no round trip. */
static int64_t bpsmb_seek(void *cookie, int64_t offset) {
    SmbStream *f = (SmbStream *)cookie;
    if (!f) return MPV_ERROR_GENERIC;
    if (offset < 0) return MPV_ERROR_GENERIC;
    pthread_mutex_lock(&f->mu);
    f->pos = (uint64_t)offset;
    f->seek_gen++;                    /* invalidate any in-flight read */
    pthread_cond_broadcast(&f->cv);
    pthread_mutex_unlock(&f->mu);
    return offset;
}

static int64_t bpsmb_size(void *cookie) {
    SmbStream *f = (SmbStream *)cookie;
    if (!f) return MPV_ERROR_UNSUPPORTED;
    return (int64_t)f->size;
}

static void bpsmb_close(void *cookie) {
    SmbStream *f = (SmbStream *)cookie;
    if (!f) return;
    pthread_mutex_lock(&f->mu);
    f->cancelled = 1;
    f->closing = 1;
    pthread_cond_broadcast(&f->cv);
    pthread_mutex_unlock(&f->mu);
    if (f->worker_started) pthread_join(f->worker, NULL);
    smb_disconnect(f);
    pthread_cond_destroy(&f->cv);
    pthread_mutex_destroy(&f->mu);
    free(f->host); free(f->share); free(f->path);
    free(f->user); free(f->pass); free(f->domain);
    free(f);
    LOGI("stream closed");
}

static int bpsmb_open(void *user_data, char *uri, mpv_stream_cb_info *info) {
    (void)user_data;
    const char *prefix = "bpsmb://";
    if (strncmp(uri, prefix, strlen(prefix)) != 0) {
        LOGE("bad uri: %s", uri);
        return MPV_ERROR_LOADING_FAILED;
    }
    char *raw = b64url_decode(uri + strlen(prefix));
    if (!raw) { LOGE("bad base64 uri"); return MPV_ERROR_LOADING_FAILED; }

    char *fields[8];
    int nf = split_fields(raw, fields, 8);
    if (nf < 6) {
        LOGE("bad field count: %d", nf);
        free(raw);
        return MPV_ERROR_LOADING_FAILED;
    }

    SmbStream *f = (SmbStream *)calloc(1, sizeof(SmbStream));
    if (!f) { free(raw); return MPV_ERROR_NOMEM; }
    f->host   = strdup(fields[0]);
    f->share  = strdup(fields[1]);
    f->path   = normalize_path(fields[2]);
    f->user   = strdup(fields[3]);
    f->pass   = strdup(fields[4]);
    f->domain = strdup(fields[5]);
    free(raw);

    f->chunk = READ_CHUNK;
    pthread_mutex_init(&f->mu, NULL);
    pthread_cond_init(&f->cv, NULL);

    if (smb_connect(f) < 0) {
        bpsmb_close(f);
        return MPV_ERROR_LOADING_FAILED;
    }
    if (pthread_create(&f->worker, NULL, read_worker, f) == 0) {
        f->worker_started = 1;
    } else {
        LOGE("pthread_create failed");
        bpsmb_close(f);
        return MPV_ERROR_LOADING_FAILED;
    }

    info->cookie = f;
    info->read_fn = bpsmb_read;
    info->seek_fn = bpsmb_seek;
    info->size_fn = bpsmb_size;
    info->close_fn = bpsmb_close;
    info->cancel_fn = NULL;
    return 0;
}

/* ------------------------------------------------------------------- JNI */

JNIEXPORT jint JNICALL
Java_app_bplay_player_NativeSmbStream_register(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    if (!handle) {
        LOGE("register: null MPVInstance");
        return MPV_ERROR_INVALID_PARAMETER;
    }
    /* dev.jdtech.mpv:libmpv 1.0.0 keeps a per-instance wrapper whose first
     * member is the mpv_handle*. Passing the wrapper itself to mpv crashed in
     * mpv_stream_cb_add_ro() -> pthread_mutex_lock(). */
    mpv_handle *mpv = *(mpv_handle **)(intptr_t)handle;
    if (!mpv) {
        LOGE("register: null mpv_handle");
        return MPV_ERROR_INVALID_PARAMETER;
    }
    LOGI("register: instance=%p mpv=%p", (void *)(intptr_t)handle, (void *)mpv);
    int rc = mpv_stream_cb_add_ro(mpv, "bpsmb", NULL, bpsmb_open);
    LOGI("mpv_stream_cb_add_ro(bpsmb) -> %d", rc);
    return rc;
}
