/*
 * bplay native SMB stream for mpv.
 *
 * This registers a read-only mpv stream protocol ("bpsmb") that is backed by
 * libsmb2 on one long-lived SMB connection and one long-lived file handle.
 *
 * Why this exists:
 *   The old path handed mpv an HTTP URL served by the Bend core proxy. Every
 *   seek became a new HTTP Range request (new TCP connection, new SMB login,
 *   new CREATE), and metadata had to be read over the network. Here mpv gets
 *   a real seekable stream:
 *
 *     - one smb2_context / smb2fh per file (native, long-lived handle)
 *     - seek_fn is a local offset change (zero network round trips)
 *     - a background worker pipelines 256 KiB reads into a read-ahead window
 *     - mpv's demuxer holds the file pointer and parses MKV cues locally
 *
 * The URI passed by the app is: bpsmb://<base64url("host\tshare\tpath\tuser\tpass\tdomain")>
 * Credentials never leave the device; the string is generated in-process.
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
/* smb2.h defines the wire types that libsmb2.h references. */
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>

#define LOG_TAG "bpsmb"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

/* 256 KiB per READ. VLC's libsmb2 access uses the same size on this NAS. */
#define READ_CHUNK (256u * 1024u)
/* The Bend client had to stay at one 64 KiB credit; keep a fallback for
 * servers that FIN a session on a larger READ. */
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

    /* Read-ahead window, filled by the worker on the one SMB connection. */
    pthread_mutex_t mu;
    pthread_cond_t cv;
    pthread_t worker;
    int worker_started;
    int cancelled;
    int closing;

    uint64_t pos;       /* logical position (mpv's file pointer) */
    uint64_t win_off;   /* file offset of win[] start */
    uint32_t win_len;   /* valid bytes in win[] */
    uint8_t *win;       /* READ_CHUNK bytes */

    uint32_t chunk;     /* current READ size */
    int read_err;       /* sticky worker error */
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

/* Decode into a newly allocated NUL-terminated buffer. Returns NULL on error. */
static char *b64url_decode(const char *s) {
    size_t n = strlen(s);
    size_t cap = (n * 3) / 4 + 4;
    char *out = (char *)calloc(cap, 1);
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
 * makes CREATE fail with STATUS_INVALID_PARAMETER on this NAS (verified with
 * a standalone arm64 libsmb2 test). Strip any leading separators. */
static char *normalize_path(const char *p) {
    if (!p) return strdup("");
    while (*p == '/' || *p == '\\') p++;
    return strdup(p);
}

/* Split tab-separated fields in place and return an array of 6 pointers. */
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
    if (f->fh) {
        smb2_close(f->ctx, f->fh);
        f->fh = NULL;
    }
    if (f->ctx) {
        smb2_disconnect_share(f->ctx);
        smb2_close_context(f->ctx);
        f->ctx = NULL;
    }
}

/* Open one long-lived session + fid. Called at stream open and on reconnect. */
static int smb_connect(SmbStream *f) {
    smb_disconnect(f);
    f->ctx = smb2_init_context();
    if (!f->ctx) return -ENOMEM;
    smb2_set_timeout(f->ctx, 15);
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
    LOGI("open %s://%s/%s size=%llu chunk=%u", f->host, f->share, f->path,
         (unsigned long long)f->size, f->chunk);
    return 0;
}

/* --------------------------------------------------------- read-ahead worker */

static void *read_worker(void *arg) {
    SmbStream *f = (SmbStream *)arg;
    for (;;) {
        pthread_mutex_lock(&f->mu);
        while (!f->cancelled && f->win_len > 0 &&
               f->pos >= f->win_off && f->pos < f->win_off + f->win_len) {
            pthread_cond_wait(&f->cv, &f->mu);
        }
        if (f->cancelled) { pthread_mutex_unlock(&f->mu); break; }
        uint64_t target = f->pos;
        uint32_t chunk = f->chunk;
        pthread_mutex_unlock(&f->mu);

        /* smb2_lseek is purely local: no packet is sent for a seek. */
        uint64_t cur = 0;
        smb2_lseek(f->ctx, f->fh, (int64_t)target, SEEK_SET, &cur);
        int n = smb2_read(f->ctx, f->fh, f->win, chunk);
        if (n < 0) {
            LOGE("smb2_read(%u) at %llu: %s", chunk, (unsigned long long)target,
                 smb2_get_error(f->ctx) ? smb2_get_error(f->ctx) : strerror(-n));
            if (chunk > FALLBACK_CHUNK) {
                pthread_mutex_lock(&f->mu);
                f->chunk = FALLBACK_CHUNK;
                f->win_len = 0;
                pthread_mutex_unlock(&f->mu);
                smb_connect(f); /* the server may have FIN'd the session */
            } else {
                pthread_mutex_lock(&f->mu);
                f->read_err = n;
                f->win_len = 0;
                pthread_cond_broadcast(&f->cv);
                pthread_mutex_unlock(&f->mu);
                LOGE("read-ahead stopped after persistent error");
                break;
            }
            continue;
        }
        if (n == 0) {
            pthread_mutex_lock(&f->mu);
            f->win_len = 0;
            f->read_err = 0; /* EOF is not an error */
            pthread_cond_broadcast(&f->cv);
            pthread_mutex_unlock(&f->mu);
            continue;
        }
        pthread_mutex_lock(&f->mu);
        f->win_off = target;
        f->win_len = (uint32_t)n;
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
    for (;;) {
        if (f->cancelled || f->closing) { pthread_mutex_unlock(&f->mu); return -1; }
        if (f->win_len > 0 && f->pos >= f->win_off &&
            f->pos < f->win_off + f->win_len) break;
        if (f->read_err < 0) {
            int e = f->read_err;
            pthread_mutex_unlock(&f->mu);
            return e;
        }
        pthread_cond_wait(&f->cv, &f->mu);
    }
    uint64_t avail = f->win_off + f->win_len - f->pos;
    uint64_t take = nbytes < avail ? nbytes : avail;
    memcpy(buf, f->win + (size_t)(f->pos - f->win_off), (size_t)take);
    f->pos += take;
    /* Wake the worker so it can refill once this window is consumed. */
    pthread_cond_broadcast(&f->cv);
    pthread_mutex_unlock(&f->mu);
    return (int64_t)take;
}

/* Local offset change: no HTTP request, no SMB request, no round trip. */
static int64_t bpsmb_seek(void *cookie, int64_t offset) {
    SmbStream *f = (SmbStream *)cookie;
    if (!f) return MPV_ERROR_GENERIC;
    if (offset < 0) return MPV_ERROR_GENERIC;
    pthread_mutex_lock(&f->mu);
    f->pos = (uint64_t)offset;
    f->win_len = 0;          /* invalidate the window; worker refills at pos */
    f->read_err = 0;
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
    free(f->win);
    free(f->host); free(f->share); free(f->path);
    free(f->user); free(f->pass); free(f->domain);
    free(f);
    LOGI("stream closed");
}

/* mpv invokes this for every bpsmb:// URL. */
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
    f->win = (uint8_t *)malloc(READ_CHUNK);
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
