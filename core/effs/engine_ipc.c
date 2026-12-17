#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

/*
 * Bridge between the Android/desktop host and the Bend engine loop.
 *
 * Every host call enqueues a Request with a unique 64-bit id and wakes the
 * Bend scheduler through a nonblocking pipe. Engine.next (engine_next.c) is
 * cooperative: when the queue is empty it parks the loop fiber on that pipe,
 * so spawned network fibers run while the host has no new command pending.
 * eb_try_pop hands the loop "<16 hex id>\n<command>" and the loop returns the
 * tag to Engine.emit, so replies are matched by id and concurrent network
 * fibers may complete out of order. A timed-out caller is removed from the
 * queue (or marked cancelled if its command is already running), so a late
 * reply can never be delivered to the next caller.
 *
 * The Bend loop holds a cross-process WAL lock around each storage command
 * (Engine.lock/Engine.unlock) so native settings writes (bend_store.c) and
 * engine store rewrites cannot interleave.
 */

typedef struct Request {
    uint64_t id;
    char *cmd;
    pthread_cond_t cv;
    char *reply;
    int done;
    int popped;
    int cancelled;
    struct Request *qnext;
    struct Request *anext;
} Request;

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static Request *g_head = NULL;
static Request *g_tail = NULL;
static Request *g_active = NULL;
static uint64_t g_next_id = 1;
static int g_wake[2] = {-1, -1};

extern int bend_engine_main(int argc, char **argv);

static int wake_ensure_locked(void) {
    if (g_wake[0] >= 0) return 0;
    if (pipe(g_wake) != 0) return -1;
    for (int i = 0; i < 2; i++) {
        int fl = fcntl(g_wake[i], F_GETFL, 0);
        if (fl >= 0) fcntl(g_wake[i], F_SETFL, fl | O_NONBLOCK);
        fcntl(g_wake[i], F_SETFD, FD_CLOEXEC);
    }
    return 0;
}

static void wake_notify_locked(void) {
    if (wake_ensure_locked() != 0) return;
    char b = 1;
    ssize_t n = write(g_wake[1], &b, 1);
    (void)n;
}

static void wake_drain_locked(void) {
    if (g_wake[0] < 0) return;
    char buf[64];
    while (read(g_wake[0], buf, sizeof(buf)) > 0) {}
}

static char *pop_tagged(Request *r) {
    size_t cn = strlen(r->cmd);
    char *out = (char *)malloc(17 + cn + 1);
    if (!out) return NULL;
    snprintf(out, 18, "%016" PRIx64 "\n", r->id);
    memcpy(out + 17, r->cmd, cn + 1);
    return out;
}

char *eb_try_pop(void) {
    pthread_mutex_lock(&g_mu);
    if (!g_head) {
        pthread_mutex_unlock(&g_mu);
        return NULL;
    }
    Request *r = g_head;
    g_head = r->qnext;
    if (!g_head) g_tail = NULL;
    r->qnext = NULL;
    r->popped = 1;
    r->anext = g_active;
    g_active = r;
    wake_drain_locked();
    char *out = pop_tagged(r);
    pthread_mutex_unlock(&g_mu);
    return out;
}

int eb_wake_fd(void) {
    pthread_mutex_lock(&g_mu);
    int rc = wake_ensure_locked();
    int fd = rc == 0 ? g_wake[0] : -1;
    pthread_mutex_unlock(&g_mu);
    return fd;
}

void eb_emit_reply(const char *tag, const char *s) {
    char *end = NULL;
    uint64_t id = tag ? strtoull(tag, &end, 16) : 0;
    pthread_mutex_lock(&g_mu);
    Request **pp = &g_active;
    Request *r = NULL;
    while (*pp) {
        if ((*pp)->id == id) {
            r = *pp;
            *pp = r->anext;
            break;
        }
        pp = &(*pp)->anext;
    }
    if (!r) {
        pthread_mutex_unlock(&g_mu);
        return;
    }
    r->anext = NULL;
    if (r->cancelled) {
        pthread_mutex_unlock(&g_mu);
        pthread_cond_destroy(&r->cv);
        free(r->cmd);
        free(r);
        return;
    }
    free(r->reply);
    r->reply = strdup(s ? s : "");
    r->done = 1;
    pthread_cond_signal(&r->cv);
    pthread_mutex_unlock(&g_mu);
}

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static void remove_queued(Request *r) {
    Request **pp = &g_head;
    Request *prev = NULL;
    while (*pp) {
        if (*pp == r) {
            *pp = r->qnext;
            if (g_tail == r) g_tail = prev;
            r->qnext = NULL;
            return;
        }
        prev = *pp;
        pp = &(*pp)->qnext;
    }
}

char *bplay_bend_call(const char *cmd, int timeout_ms) {
    Request *r = (Request *)calloc(1, sizeof(Request));
    if (!r) return NULL;
    r->cmd = strdup(cmd ? cmd : "");
    if (!r->cmd) {
        free(r);
        return NULL;
    }
    pthread_cond_init(&r->cv, NULL);

    pthread_mutex_lock(&g_mu);
    r->id = g_next_id++;
    if (g_tail) g_tail->qnext = r;
    else g_head = r;
    g_tail = r;
    wake_notify_locked();

    int64_t deadline = timeout_ms > 0 ? now_ms() + timeout_ms : 0;
    while (!r->done) {
        if (deadline) {
            int64_t rem = deadline - now_ms();
            if (rem <= 0) break;
            struct timespec ts;
            clock_gettime(CLOCK_REALTIME, &ts);
            ts.tv_sec += (time_t)(rem / 1000);
            ts.tv_nsec += (long)((rem % 1000) * 1000000);
            if (ts.tv_nsec >= 1000000000L) {
                ts.tv_sec++;
                ts.tv_nsec -= 1000000000L;
            }
            pthread_cond_timedwait(&r->cv, &g_mu, &ts);
        } else {
            pthread_cond_wait(&r->cv, &g_mu);
        }
    }

    if (r->done) {
        char *out = r->reply ? strdup(r->reply) : NULL;
        pthread_mutex_unlock(&g_mu);
        pthread_cond_destroy(&r->cv);
        free(r->reply);
        free(r->cmd);
        free(r);
        return out;
    }

    /* Timed out. If still queued, remove and free it; if the loop already
     * popped it, mark it cancelled and let eb_emit_reply discard the late
     * reply and free the record. */
    if (!r->popped) {
        remove_queued(r);
        pthread_mutex_unlock(&g_mu);
        pthread_cond_destroy(&r->cv);
        free(r->cmd);
        free(r);
    } else {
        r->cancelled = 1;
        pthread_mutex_unlock(&g_mu);
    }
    return NULL;
}

/* ---------------------------------------------------------- cross-writer WAL lock */

static pthread_mutex_t g_lk_mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t g_lk_cv = PTHREAD_COND_INITIALIZER;
static pthread_t g_lk_owner;
static int g_lk_depth = 0;
static int g_lk_held = 0;
static int g_lk_fd = -1;

static void lock_path(char *out, size_t cap) {
    const char *data = getenv("BPLAY_DATA");
    if (!data || !*data) data = ".";
    snprintf(out, cap, "%s/bplay.wal.lock", data);
}

void bplay_store_lock(void) {
    pthread_t self = pthread_self();
    pthread_mutex_lock(&g_lk_mu);
    while (g_lk_held && !pthread_equal(g_lk_owner, self))
        pthread_cond_wait(&g_lk_cv, &g_lk_mu);
    if (!g_lk_held) {
        if (g_lk_fd < 0) {
            char lp[2048];
            lock_path(lp, sizeof(lp));
            g_lk_fd = open(lp, O_RDWR | O_CREAT, 0600);
        }
        if (g_lk_fd >= 0) {
            while (flock(g_lk_fd, LOCK_EX) != 0 && errno == EINTR) {}
        }
        g_lk_held = 1;
    }
    g_lk_owner = self;
    g_lk_depth++;
    pthread_mutex_unlock(&g_lk_mu);
}

void bplay_store_unlock(void) {
    pthread_t self = pthread_self();
    pthread_mutex_lock(&g_lk_mu);
    if (g_lk_held && pthread_equal(g_lk_owner, self)) {
        g_lk_depth--;
        if (g_lk_depth <= 0) {
            g_lk_depth = 0;
            g_lk_held = 0;
            if (g_lk_fd >= 0) flock(g_lk_fd, LOCK_UN);
            pthread_cond_broadcast(&g_lk_cv);
        }
    }
    pthread_mutex_unlock(&g_lk_mu);
}

/* ---------------------------------------------------------- engine thread */

static pthread_t engine_thread;
static int engine_started = 0;

static void *engine_run(void *arg) {
    (void)arg;
    char *argv[2];
    argv[0] = "bplay-engine";
    argv[1] = NULL;
    bend_engine_main(1, argv);
    return NULL;
}

int bplay_bend_start(const char *data_dir) {
    if (engine_started) return 0;
    if (data_dir) setenv("BPLAY_DATA", data_dir, 1);
    pthread_mutex_lock(&g_mu);
    wake_ensure_locked();
    pthread_mutex_unlock(&g_mu);
    pthread_attr_t attr;
    int have_attr = (pthread_attr_init(&attr) == 0);
    if (have_attr) {
        /* Bend's C runtime uses deep recursion; Android Bionic defaults to a
         * 1 MiB pthread stack. Reserve 32 MiB (demand-paged virtual memory)
         * with an 8 MiB fallback. */
        if (pthread_attr_setstacksize(&attr, 32u * 1024u * 1024u) != 0) {
            (void)pthread_attr_setstacksize(&attr, 8u * 1024u * 1024u);
        }
    }
    int rc = pthread_create(&engine_thread, have_attr ? &attr : NULL, engine_run, NULL);
    if (have_attr) pthread_attr_destroy(&attr);
    if (rc != 0) return -1;
    engine_started = 1;
    return 0;
}

void bplay_bend_stop(void) {
    if (!engine_started) return;
    /* The Bend loop parks on the wake pipe; the process exit ends it. Do not
     * join a parked thread here. */
    engine_started = 0;
}
