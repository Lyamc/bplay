/*
 * bplay stream_smb — async, pipelined, pooled SMB2 stream for mpv.
 *
 * Replaces android/native/bpstream.c's stop-and-wait worker:
 *   - 2-4 concurrent `smb2_pread_async()` READs, driven by a `poll()` loop
 *   - a completed-chunk ring so sequential reads return from memory
 *   - a self-pipe + `cancel_fn` so seek/stop breaks the loop in <1 ms
 *   - a session pool keyed by (host, port, share, user, domain)
 *   - transparent 64 KiB fallback: reconnect the fid and retry the read
 *   - opaque `bpsmb://<token>` URLs; credentials live only in this table
 *
 * Portable C11: no Android headers except the optional log shim, so the same
 * effect serves the desktop runner.
 */
#define _GNU_SOURCE
#include "stream_smb.h"

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include <mpv/client.h>
#include <mpv/stream_cb.h>
#include <smb2/smb2.h>
#include <smb2/libsmb2.h>

#ifdef __ANDROID__
#include <android/log.h>
#define SLOG(...) __android_log_print(ANDROID_LOG_INFO, "bpsmb", __VA_ARGS__)
#define SLOGE(...) __android_log_print(ANDROID_LOG_ERROR, "bpsmb", __VA_ARGS__)
#else
#define SLOG(...) do { fprintf(stderr, "[bpsmb] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define SLOGE(...) do { fprintf(stderr, "[bpsmb!] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#endif

#define READ_CHUNK      (256u * 1024u)
#define MAX_CHUNK       (512u * 1024u)
#define MIN_CHUNK       (64u * 1024u)
#define PIPELINE_DEPTH  4
#define MAX_SLOTS       32
#define READY_SLOTS     32
#define POOL_TTL_SEC    60

/* ------------------------------------------------------------------ tokens */

typedef struct Token {
    char *id;
    char *host;
    char *share;
    char *path;
    char *user;
    char *pass;
    char *domain;
    int port;
    struct Token *next;
} Token;

static pthread_mutex_t g_token_mu = PTHREAD_MUTEX_INITIALIZER;
static Token *g_tokens = NULL;

static char *xstrdup(const char *s) {
    if (!s) s = "";
    size_t n = strlen(s) + 1;
    char *p = (char *)malloc(n);
    if (p) memcpy(p, s, n);
    return p;
}

static void token_clear(Token *t) {
    if (!t) return;
    free(t->id); free(t->host); free(t->share); free(t->path);
    free(t->user); free(t->pass); free(t->domain);
    memset(t, 0, sizeof(*t));
}

static void token_free(Token *t) {
    if (!t) return;
    token_clear(t);
    free(t);
}

int bpsmb_token_add(const char *token, const char *host, const char *share,
                    const char *path, const char *user, const char *pass,
                    const char *domain, int port) {
    if (!token || !*token || !host || !*host || !share || !*share) return -EINVAL;
    Token *t = (Token *)calloc(1, sizeof(Token));
    if (!t) return -ENOMEM;
    t->id = xstrdup(token);
    t->host = xstrdup(host);
    t->share = xstrdup(share);
    /* libsmb2 wants a share-relative path with no leading slash. */
    while (path && (*path == '/' || *path == '\\')) path++;
    t->path = xstrdup(path ? path : "");
    t->user = xstrdup(user);
    t->pass = xstrdup(pass);
    t->domain = xstrdup(domain);
    t->port = port;
    if (!t->id || !t->host || !t->share || !t->path || !t->user || !t->pass || !t->domain) {
        token_free(t);
        return -ENOMEM;
    }
    pthread_mutex_lock(&g_token_mu);
    Token **pp = &g_tokens;
    while (*pp) {
        if (strcmp((*pp)->id, token) == 0) {
            Token *old = *pp;
            *pp = old->next;
            token_free(old);
            break;
        }
        pp = &(*pp)->next;
    }
    t->next = g_tokens;
    g_tokens = t;
    pthread_mutex_unlock(&g_token_mu);
    return 0;
}

void bpsmb_token_revoke(const char *token) {
    if (!token) return;
    pthread_mutex_lock(&g_token_mu);
    Token **pp = &g_tokens;
    while (*pp) {
        if (strcmp((*pp)->id, token) == 0) {
            Token *old = *pp;
            *pp = old->next;
            token_free(old);
            break;
        }
        pp = &(*pp)->next;
    }
    pthread_mutex_unlock(&g_token_mu);
}

void bpsmb_token_clear(void) {
    pthread_mutex_lock(&g_token_mu);
    Token *t = g_tokens;
    g_tokens = NULL;
    pthread_mutex_unlock(&g_token_mu);
    while (t) {
        Token *n = t->next;
        token_free(t);
        t = n;
    }
}

static int token_lookup(const char *id, Token *out) {
    memset(out, 0, sizeof(*out));
    pthread_mutex_lock(&g_token_mu);
    for (Token *t = g_tokens; t; t = t->next) {
        if (strcmp(t->id, id) == 0) {
            out->id = xstrdup(t->id);
            out->host = xstrdup(t->host);
            out->share = xstrdup(t->share);
            out->path = xstrdup(t->path);
            out->user = xstrdup(t->user);
            out->pass = xstrdup(t->pass);
            out->domain = xstrdup(t->domain);
            out->port = t->port;
            break;
        }
    }
    pthread_mutex_unlock(&g_token_mu);
    return out->id ? 0 : -ENOENT;
}

/* -------------------------------------------------------------------- pool */

typedef struct PoolEntry {
    char *key;
    struct smb2_context *ctx;
    time_t last_used;
    int in_use;
    struct PoolEntry *next;
} PoolEntry;

static pthread_mutex_t g_pool_mu = PTHREAD_MUTEX_INITIALIZER;
static PoolEntry *g_pool = NULL;

static char *pool_key(const Token *t) {
    char buf[1024];
    snprintf(buf, sizeof(buf), "%s|%d|%s|%s|%s|%s",
             t->host, t->port, t->share, t->user, t->domain, t->pass);
    return xstrdup(buf);
}

static struct smb2_context *pool_open(const Token *t) {
    struct smb2_context *ctx = smb2_init_context();
    if (!ctx) return NULL;
    smb2_set_timeout(ctx, 10);
    if (t->user && *t->user) smb2_set_user(ctx, t->user);
    if (t->pass && *t->pass) smb2_set_password(ctx, t->pass);
    if (t->domain && *t->domain) smb2_set_domain(ctx, t->domain);

    char server[512];
    if (t->port > 0 && t->port != 445)
        snprintf(server, sizeof(server), "%s:%d", t->host, t->port);
    else
        snprintf(server, sizeof(server), "%s", t->host);

    const char *user = (t->user && *t->user) ? t->user : NULL;
    if (smb2_connect_share(ctx, server, t->share, user) < 0) {
        SLOGE("connect_share(%s\\%s): %s", server, t->share,
              smb2_get_error(ctx) ? smb2_get_error(ctx) : "unknown");
        smb2_destroy_context(ctx);
        return NULL;
    }
    return ctx;
}

/* Acquire an authenticated context. A pooled context is reused when its key
 * matches and it is idle; otherwise a fresh handshake happens. */
static struct smb2_context *pool_acquire(const Token *t, int *pool_hit) {
    char *key = pool_key(t);
    struct smb2_context *ctx = NULL;
    time_t now = time(NULL);
    *pool_hit = 0;
    pthread_mutex_lock(&g_pool_mu);
    PoolEntry **pp = &g_pool;
    while (*pp) {
        PoolEntry *e = *pp;
        if (now - e->last_used > POOL_TTL_SEC) {
            *pp = e->next;
            smb2_destroy_context(e->ctx);
            free(e->key);
            free(e);
            continue;
        }
        if (key && strcmp(e->key, key) == 0) {
            *pp = e->next;
            ctx = e->ctx;
            free(e->key);
            free(e);
            *pool_hit = 1;
            break;
        }
        pp = &e->next;
    }
    pthread_mutex_unlock(&g_pool_mu);
    free(key);
    if (!ctx) ctx = pool_open(t);
    return ctx;
}

static void pool_release(struct smb2_context *ctx, const Token *t, int reusable) {
    if (!ctx) return;
    if (!reusable) {
        smb2_destroy_context(ctx);
        return;
    }
    char *key = pool_key(t);
    PoolEntry *e = (PoolEntry *)calloc(1, sizeof(PoolEntry));
    if (!e || !key) {
        free(e); free(key);
        smb2_destroy_context(ctx);
        return;
    }
    e->key = key;
    e->ctx = ctx;
    e->last_used = time(NULL);
    e->in_use = 0;

    pthread_mutex_lock(&g_pool_mu);
    int count = 0;
    for (PoolEntry *it = g_pool; it; it = it->next) {
        if (strcmp(it->key, key) == 0) {
            /* already have an idle context for this key: drop ours */
            pthread_mutex_unlock(&g_pool_mu);
            smb2_destroy_context(ctx);
            free(e->key);
            free(e);
            return;
        }
        count++;
    }
    if (count >= 4) {
        pthread_mutex_unlock(&g_pool_mu);
        smb2_destroy_context(ctx);
        free(e->key);
        free(e);
        return;
    }
    e->next = g_pool;
    g_pool = e;
    pthread_mutex_unlock(&g_pool_mu);
}

int bpsmb_pool_size(void) {
    int n = 0;
    pthread_mutex_lock(&g_pool_mu);
    for (PoolEntry *e = g_pool; e; e = e->next) n++;
    pthread_mutex_unlock(&g_pool_mu);
    return n;
}

int bpsmb_pipeline_depth(void) { return PIPELINE_DEPTH; }

/* -------------------------------------------------------------- telemetry */

static BpsmbTelemetryFn g_tel_cb = NULL;
static void *g_tel_user = NULL;
static pthread_mutex_t g_tel_mu = PTHREAD_MUTEX_INITIALIZER;

void bpsmb_set_telemetry(BpsmbTelemetryFn cb, void *user) {
    pthread_mutex_lock(&g_tel_mu);
    g_tel_cb = cb;
    g_tel_user = user;
    pthread_mutex_unlock(&g_tel_mu);
}

static void emit_tel(const char *json) {
    pthread_mutex_lock(&g_tel_mu);
    BpsmbTelemetryFn cb = g_tel_cb;
    void *user = g_tel_user;
    pthread_mutex_unlock(&g_tel_mu);
    if (cb) cb(json, user);
}

/* ------------------------------------------------------------------ stream */

typedef struct Chunk {
    struct SmbStream *owner;
    uint8_t *buf;
    uint64_t off;
    uint32_t len;
    int got;         /* bytes returned, or negative status */
    int gen;
    int in_use;
    int stale;
} Chunk;

typedef struct SmbStream {
    pthread_mutex_t mu;
    pthread_cond_t cv;
    pthread_t worker;
    int worker_started;
    int cancelled;
    int closing;

    int wake[2];

    struct smb2_context *ctx;
    struct smb2fh *fh;
    uint64_t size;
    uint64_t pos;
    uint32_t chunk;
    uint32_t depth;
    uint64_t prefetch_end;
    int seek_gen;

    int io_err;              /* raw libsmb2 status of the last failed read */
    uint64_t retry_off;
    int retry_gen;
    int fatal;
    int fallback_done;
    int64_t seek_start_ms;
    int seek_pending;

    Chunk slots[MAX_SLOTS];
    Chunk *ready[READY_SLOTS];
    int nready;
    int inflight;
    int pool_hit;

    Token t;
} SmbStream;

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void wake_worker(SmbStream *s) {
    if (s->wake[1] >= 0) {
        char b = 1;
        ssize_t r = write(s->wake[1], &b, 1);
        (void)r;
    }
}

static void drain_wake(SmbStream *s) {
    char buf[64];
    while (read(s->wake[0], buf, sizeof(buf)) > 0) { }
}

static Chunk *slot_alloc(SmbStream *s) {
    for (int i = 0; i < MAX_SLOTS; i++) {
        if (!s->slots[i].in_use) {
            memset(&s->slots[i], 0, sizeof(Chunk));
            s->slots[i].in_use = 1;
            s->slots[i].owner = s;
            return &s->slots[i];
        }
    }
    return NULL;
}

static void chunk_free(SmbStream *s, Chunk *c) {
    if (!c) return;
    free(c->buf);
    c->buf = NULL;
    c->in_use = 0;
}

static void ready_clear(SmbStream *s) {
    for (int i = 0; i < s->nready; i++) chunk_free(s, s->ready[i]);
    s->nready = 0;
}

static void ready_add(SmbStream *s, Chunk *c) {
    int i = 0;
    while (i < s->nready && s->ready[i]->off <= c->off) i++;
    if (i < s->nready && s->ready[i]->off == c->off) {
        chunk_free(s, c);
        return;
    }
    if (s->nready >= READY_SLOTS) {
        chunk_free(s, s->ready[0]);
        memmove(&s->ready[0], &s->ready[1], sizeof(Chunk *) * (READY_SLOTS - 1));
        s->nready--;
        if (i > 0) i--;
    }
    memmove(&s->ready[i + 1], &s->ready[i], sizeof(Chunk *) * (s->nready - i));
    s->ready[i] = c;
    s->nready++;
}

static Chunk *ready_find(SmbStream *s, uint64_t pos) {
    for (int i = 0; i < s->nready; i++) {
        Chunk *c = s->ready[i];
        if (c->off <= pos && pos < c->off + (uint64_t)c->got) return c;
    }
    return NULL;
}

static int covers(SmbStream *s, uint64_t pos) {
    if (ready_find(s, pos)) return 1;
    for (int i = 0; i < MAX_SLOTS; i++) {
        Chunk *c = &s->slots[i];
        if (c->in_use && !c->stale && c->gen == s->seek_gen &&
            c->off <= pos && pos < c->off + (uint64_t)c->len)
            return 1;
    }
    return 0;
}

static void reset_pipeline(SmbStream *s, uint64_t pos) {
    s->seek_gen++;
    ready_clear(s);
    for (int i = 0; i < MAX_SLOTS; i++) {
        Chunk *c = &s->slots[i];
        if (c->in_use) c->stale = 1;
    }
    s->prefetch_end = pos;
    s->io_err = 0;
}

/* --------------------------------------------------------------- callbacks */

static void read_cb(struct smb2_context *smb2, int status, void *data, void *cb) {
    (void)smb2; (void)data;
    Chunk *c = (Chunk *)cb;
    SmbStream *s = c->owner;
    if (s->closing) {
        s->inflight--;
        return;
    }
    c->got = status;
    if (status > 0 && c->gen == s->seek_gen && !c->stale) {
        c->len = (uint32_t)status;
        c->in_use = 1;
        s->inflight--;
        ready_add(s, c);
    } else {
        if (status < 0 && c->gen == s->seek_gen && !s->io_err) {
            s->io_err = status;
            s->retry_off = c->off;
            s->retry_gen = c->gen;
        }
        s->inflight--;
        chunk_free(s, c);
    }
    pthread_cond_broadcast(&s->cv);
}

/* --------------------------------------------------------------- SMB setup */

static int smb_open_fh(SmbStream *s) {
    if (s->fh) {
        smb2_close(s->ctx, s->fh);
        s->fh = NULL;
    }
    s->fh = smb2_open(s->ctx, s->t.path, O_RDONLY);
    if (!s->fh) {
        SLOGE("open(%s): %s", s->t.path,
              smb2_get_error(s->ctx) ? smb2_get_error(s->ctx) : "unknown");
        return -EIO;
    }
    struct smb2_stat_64 st;
    memset(&st, 0, sizeof(st));
    if (smb2_fstat(s->ctx, s->fh, &st) == 0) s->size = st.smb2_size;
    return 0;
}

static int smb_connect_stream(SmbStream *s) {
    s->ctx = pool_acquire(&s->t, &s->pool_hit);
    if (!s->ctx) return -EIO;
    if (smb_open_fh(s) < 0) {
        pool_release(s->ctx, &s->t, 0);
        s->ctx = NULL;
        return -EIO;
    }
    uint32_t max = smb2_get_max_read_size(s->ctx);
    s->chunk = READ_CHUNK;
    if (max >= MIN_CHUNK && max < s->chunk) s->chunk = max;
    if (s->chunk > MAX_CHUNK) s->chunk = MAX_CHUNK;
    if (s->chunk < MIN_CHUNK) s->chunk = MIN_CHUNK;
    SLOG("open %s:%d/%s/%s size=%llu chunk=%u depth=%d pool=%s",
         s->t.host, s->t.port, s->t.share, s->t.path,
         (unsigned long long)s->size, s->chunk, s->depth,
         s->pool_hit ? "hit" : "miss");
    return 0;
}

/* Retry a failed large read after shrinking to 64 KiB. Reconnect the fid so a
 * server that FIN'd the session is not reused. Returns 0 when requeued. */
static int smb_retry_small(SmbStream *s) {
    uint64_t off = s->retry_off;
    if (s->chunk <= MIN_CHUNK) return -1;
    s->chunk = MIN_CHUNK;
    SLOG("fallback to %u-byte reads at %llu", s->chunk, (unsigned long long)off);

    s->seek_gen++;
    ready_clear(s);
    for (int i = 0; i < MAX_SLOTS; i++) {
        if (s->slots[i].in_use) s->slots[i].stale = 1;
    }
    if (s->fh) {
        smb2_close(s->ctx, s->fh);
        s->fh = NULL;
    }
    /* The context may be wedged; reconnect cheaply through the pool. */
    if (smb_open_fh(s) < 0) return -1;
    s->prefetch_end = off;
    s->io_err = 0;
    s->fallback_done = 1;
    return 0;
}

/* ------------------------------------------------------------------ worker */

static void worker_fill(SmbStream *s) {
    while (s->inflight < (int)s->depth && !s->cancelled && !s->io_err) {
        if (s->prefetch_end >= s->size) break;
        Chunk *c = slot_alloc(s);
        if (!c) break;
        uint64_t remaining = s->size - s->prefetch_end;
        uint32_t want = s->chunk;
        if ((uint64_t)want > remaining) want = (uint32_t)remaining;
        c->buf = (uint8_t *)malloc(want);
        if (!c->buf) { c->in_use = 0; break; }
        c->off = s->prefetch_end;
        c->len = want;
        c->gen = s->seek_gen;
        c->stale = 0;
        int rc = smb2_pread_async(s->ctx, s->fh, c->buf, want, c->off, read_cb, c);
        if (rc < 0) {
            SLOGE("pread_async(%u) at %llu: %s", want,
                  (unsigned long long)c->off,
                  smb2_get_error(s->ctx) ? smb2_get_error(s->ctx) : strerror(-rc));
            chunk_free(s, c);
            s->io_err = rc;
            s->retry_off = c->off;
            s->retry_gen = s->seek_gen;
            break;
        }
        s->inflight++;
        s->prefetch_end += want;
    }
}

static void *read_worker(void *arg) {
    SmbStream *s = (SmbStream *)arg;
    for (;;) {
        pthread_mutex_lock(&s->mu);
        if (s->cancelled) { pthread_mutex_unlock(&s->mu); break; }

        if (s->io_err) {
            if (smb_retry_small(s) < 0) {
                s->fatal = 1;
                s->io_err = 0;
                pthread_cond_broadcast(&s->cv);
            }
        }
        worker_fill(s);
        struct smb2_context *ctx = s->ctx;
        pthread_mutex_unlock(&s->mu);

        struct pollfd pfd[2];
        int nfds = 1;
        pfd[0].fd = s->wake[0];
        pfd[0].events = POLLIN;
        pfd[1].fd = -1;
        pfd[1].events = 0;
        int timeout = 100;
        if (ctx) {
            t_socket fd = smb2_get_fd(ctx);
            pfd[1].fd = (int)fd;
            pfd[1].events = (short)smb2_which_events(ctx);
            nfds = 2;
            if (pfd[1].events == 0) timeout = 50;
        }

        int pr = poll(pfd, (nfds_t)nfds, timeout);
        if (pr > 0 && (pfd[0].revents & POLLIN)) drain_wake(s);

        pthread_mutex_lock(&s->mu);
        if (s->cancelled) { pthread_mutex_unlock(&s->mu); break; }
        if (ctx && s->ctx == ctx) {
            int revents = (pr > 0) ? pfd[1].revents : 0;
            int rc = smb2_service(ctx, revents);
            if (rc < 0) {
                SLOGE("smb2_service: %s",
                      smb2_get_error(ctx) ? smb2_get_error(ctx) : strerror(-rc));
                s->fatal = 1;
                pthread_cond_broadcast(&s->cv);
            }
        }
        pthread_mutex_unlock(&s->mu);
    }
    return NULL;
}

/* --------------------------------------------------------- stream callbacks */

static int64_t bpsmb_read(void *cookie, char *buf, uint64_t nbytes) {
    SmbStream *s = (SmbStream *)cookie;
    if (!s || nbytes == 0) return s ? 0 : -1;

    pthread_mutex_lock(&s->mu);
    int64_t started = now_ms();
    int64_t deadline = started + 15000;
    for (;;) {
        if (s->cancelled || s->closing) { pthread_mutex_unlock(&s->mu); return -1; }
        if (s->pos >= s->size && s->nready == 0) {
            pthread_mutex_unlock(&s->mu);
            return 0;
        }
        Chunk *c = ready_find(s, s->pos);
        if (c) {
            uint64_t skip = s->pos - c->off;
            uint32_t avail = (uint32_t)((uint64_t)c->got - skip);
            uint32_t n = (uint32_t)(nbytes < avail ? nbytes : avail);
            memcpy(buf, c->buf + skip, n);
            s->pos += n;
            if (s->seek_pending) {
                int64_t seek_ms = now_ms() - s->seek_start_ms;
                if (seek_ms > 150) {
                    SLOG("slow seek done at %llu in %lld ms",
                         (unsigned long long)s->pos, (long long)seek_ms);
                }
                s->seek_pending = 0;
            }
            if (now_ms() - started > 250) {
                SLOG("slow read at %llu: %lld ms for %u bytes",
                     (unsigned long long)(s->pos - n), (long long)(now_ms() - started), n);
            }
            if (s->pos >= c->off + (uint64_t)c->got) {
                for (int i = 0; i < s->nready; i++) {
                    if (s->ready[i] == c) {
                        memmove(&s->ready[i], &s->ready[i + 1],
                                sizeof(Chunk *) * (s->nready - i - 1));
                        s->nready--;
                        break;
                    }
                }
                chunk_free(s, c);
            }
            wake_worker(s);
            pthread_mutex_unlock(&s->mu);
            return (int64_t)n;
        }
        if (s->fatal) { pthread_mutex_unlock(&s->mu); return -1; }
        if (!covers(s, s->pos)) {
            /* A gap: restart the pipeline at the demuxer's position. */
            reset_pipeline(s, s->pos);
            wake_worker(s);
        }
        if (now_ms() > deadline) {
            SLOG("read timeout at %llu after %lld ms", (unsigned long long)s->pos,
                 (long long)(now_ms() - started));
            pthread_mutex_unlock(&s->mu);
            return -1;
        }
        pthread_cond_wait(&s->cv, &s->mu);
    }
}

static int64_t bpsmb_seek(void *cookie, int64_t offset) {
    SmbStream *s = (SmbStream *)cookie;
    if (!s || offset < 0) return MPV_ERROR_GENERIC;
    pthread_mutex_lock(&s->mu);
    uint64_t old = s->pos;
    s->pos = (uint64_t)offset;
    s->seek_start_ms = now_ms();
    s->seek_pending = 1;
    reset_pipeline(s, s->pos);
    wake_worker(s);
    pthread_mutex_unlock(&s->mu);
    char tel[256];
    snprintf(tel, sizeof(tel),
             "{\"event\":\"StreamSeek\",\"from\":%llu,\"to\":%lld}",
             (unsigned long long)old, (long long)offset);
    emit_tel(tel);
    return offset;
}

static int64_t bpsmb_size(void *cookie) {
    SmbStream *s = (SmbStream *)cookie;
    return s ? (int64_t)s->size : MPV_ERROR_UNSUPPORTED;
}

/* Registry of live SmbStream cookies so mpv's asynchronous cancel_fn can
 * never lock a destroyed mutex or touch a freed stream when racing close_fn. */
#define MAX_ACTIVE_STREAMS 64
static pthread_mutex_t g_active_mu = PTHREAD_MUTEX_INITIALIZER;
static SmbStream *g_active_streams[MAX_ACTIVE_STREAMS];

static void active_register(SmbStream *s) {
    pthread_mutex_lock(&g_active_mu);
    for (int i = 0; i < MAX_ACTIVE_STREAMS; i++) {
        if (!g_active_streams[i]) { g_active_streams[i] = s; break; }
    }
    pthread_mutex_unlock(&g_active_mu);
}

static void active_unregister(SmbStream *s) {
    pthread_mutex_lock(&g_active_mu);
    for (int i = 0; i < MAX_ACTIVE_STREAMS; i++) {
        if (g_active_streams[i] == s) { g_active_streams[i] = NULL; break; }
    }
    pthread_mutex_unlock(&g_active_mu);
}

/* Called by mpv from any thread to interrupt a blocking read/seek. */
static void bpsmb_cancel(void *cookie) {
    SmbStream *s = (SmbStream *)cookie;
    if (!s) return;
    pthread_mutex_lock(&g_active_mu);
    int alive = 0;
    for (int i = 0; i < MAX_ACTIVE_STREAMS; i++) {
        if (g_active_streams[i] == s) { alive = 1; break; }
    }
    if (alive) {
        pthread_mutex_lock(&s->mu);
        s->cancelled = 1;
        pthread_cond_broadcast(&s->cv);
        pthread_mutex_unlock(&s->mu);
        wake_worker(s);
    }
    pthread_mutex_unlock(&g_active_mu);
}

static void bpsmb_close(void *cookie) {
    SmbStream *s = (SmbStream *)cookie;
    if (!s) return;
    active_unregister(s);
    pthread_mutex_lock(&s->mu);
    s->cancelled = 1;
    s->closing = 1;
    pthread_cond_broadcast(&s->cv);
    pthread_mutex_unlock(&s->mu);
    wake_worker(s);
    if (s->worker_started) pthread_join(s->worker, NULL);

    pthread_mutex_lock(&s->mu);
    int reusable = (s->inflight == 0 && !s->fatal && s->ctx && s->fh);
    if (reusable) {
        smb2_close(s->ctx, s->fh);
        s->fh = NULL;
        pool_release(s->ctx, &s->t, 1);
        s->ctx = NULL;
    } else {
        /* Destroy context BEFORE freeing slot buffers: smb2_destroy_context
         * cancels pending PDUs and invokes read_cb on in-flight chunks. */
        if (s->ctx) {
            pool_release(s->ctx, &s->t, 0);
            s->ctx = NULL;
        }
        s->fh = NULL;
    }
    ready_clear(s);
    for (int i = 0; i < MAX_SLOTS; i++) {
        if (s->slots[i].in_use) chunk_free(s, &s->slots[i]);
    }
    pthread_mutex_unlock(&s->mu);

    token_clear(&s->t);
    if (s->wake[0] >= 0) close(s->wake[0]);
    if (s->wake[1] >= 0) close(s->wake[1]);
    pthread_cond_destroy(&s->cv);
    pthread_mutex_destroy(&s->mu);
    free(s);
    SLOG("stream closed");
}

static int bpsmb_open(void *user_data, char *uri, mpv_stream_cb_info *info) {
    (void)user_data;
    const char *prefix = "bpsmb://";
    if (strncmp(uri, prefix, strlen(prefix)) != 0) {
        SLOGE("bad uri: %s", uri);
        return MPV_ERROR_LOADING_FAILED;
    }
    Token t;
    if (token_lookup(uri + strlen(prefix), &t) < 0) {
        SLOGE("unknown stream token");
        return MPV_ERROR_LOADING_FAILED;
    }

    SmbStream *s = (SmbStream *)calloc(1, sizeof(SmbStream));
    if (!s) { token_clear(&t); return MPV_ERROR_NOMEM; }
    s->t = t;
    s->depth = PIPELINE_DEPTH;
    s->wake[0] = s->wake[1] = -1;
    if (pipe(s->wake) != 0) {
        s->wake[0] = s->wake[1] = -1;
    } else {
        fcntl(s->wake[0], F_SETFL, O_NONBLOCK);
        fcntl(s->wake[1], F_SETFL, O_NONBLOCK);
    }
    pthread_mutex_init(&s->mu, NULL);
    pthread_cond_init(&s->cv, NULL);

    int64_t t0 = now_ms();
    if (smb_connect_stream(s) < 0) {
        bpsmb_close(s);
        return MPV_ERROR_LOADING_FAILED;
    }
    int64_t open_ms = now_ms() - t0;
    char tel[768];
    snprintf(tel, sizeof(tel),
             "{\"event\":\"StreamOpen\",\"scheme\":\"smb\",\"host\":\"%s\","
             "\"share\":\"%s\",\"pool\":\"%s\",\"size\":%llu,\"maxRead\":%u,"
             "\"openMs\":%lld,\"depth\":%d}",
             t.host, t.share, s->pool_hit ? "hit" : "miss",
             (unsigned long long)s->size, s->chunk, (long long)open_ms, s->depth);
    emit_tel(tel);
    if (pthread_create(&s->worker, NULL, read_worker, s) != 0) {
        SLOGE("pthread_create failed");
        bpsmb_close(s);
        return MPV_ERROR_LOADING_FAILED;
    }
    s->worker_started = 1;
    active_register(s);

    info->cookie = s;
    info->read_fn = bpsmb_read;
    info->seek_fn = bpsmb_seek;
    info->size_fn = bpsmb_size;
    info->close_fn = bpsmb_close;
    info->cancel_fn = bpsmb_cancel;
    return 0;
}

int bpsmb_stream_register(struct mpv_handle *mpv) {
    if (!mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_stream_cb_add_ro(mpv, "bpsmb", NULL, bpsmb_open);
    SLOG("mpv_stream_cb_add_ro(bpsmb) -> %d", rc);
    return rc;
}

int bpsmb_open_info(const char *uri, mpv_stream_cb_info *info) {
    if (!uri || !info) return MPV_ERROR_INVALID_PARAMETER;
    memset(info, 0, sizeof(*info));
    return bpsmb_open(NULL, (char *)uri, info);
}
