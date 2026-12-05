#define _GNU_SOURCE
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t cv = PTHREAD_COND_INITIALIZER;
static char *pending = NULL;
static char *reply = NULL;
static int reply_ready = 0;

extern int bend_engine_main(int argc, char **argv);

void eb_push(const char *s) {
    pthread_mutex_lock(&mu);
    free(pending);
    pending = strdup(s ? s : "");
    pthread_cond_broadcast(&cv);
    pthread_mutex_unlock(&mu);
}

char *eb_pop(void) {
    pthread_mutex_lock(&mu);
    while (!pending) pthread_cond_wait(&cv, &mu);
    char *out = pending;
    pending = NULL;
    pthread_mutex_unlock(&mu);
    return out;
}

void eb_emit_reply(const char *s) {
    pthread_mutex_lock(&mu);
    free(reply);
    reply = strdup(s ? s : "");
    reply_ready = 1;
    pthread_cond_broadcast(&cv);
    pthread_mutex_unlock(&mu);
}

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

char *bplay_bend_call(const char *cmd, int timeout_ms) {
    pthread_mutex_lock(&mu);
    free(pending);
    pending = strdup(cmd ? cmd : "");
    reply_ready = 0;
    pthread_cond_broadcast(&cv);
    int64_t deadline = timeout_ms > 0 ? now_ms() + timeout_ms : 0;
    while (!reply_ready) {
        if (deadline) {
            int64_t rem = deadline - now_ms();
            if (rem <= 0) break;
            struct timespec ts;
            clock_gettime(CLOCK_REALTIME, &ts);
            ts.tv_sec += (time_t)(rem / 1000);
            ts.tv_nsec += (long)((rem % 1000) * 1000000);
            if (ts.tv_nsec >= 1000000000L) { ts.tv_sec++; ts.tv_nsec -= 1000000000L; }
            pthread_cond_timedwait(&cv, &mu, &ts);
        } else {
            pthread_cond_wait(&cv, &mu);
        }
    }
    char *out = reply_ready ? strdup(reply) : NULL;
    pthread_mutex_unlock(&mu);
    return out;
}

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
    if (pthread_create(&engine_thread, NULL, engine_run, NULL) != 0) return -1;
    engine_started = 1;
    return 0;
}

void bplay_bend_stop(void) {
    if (!engine_started) return;
    /* The Bend loop parks on eb_pop; the process exit ends it. Do not join a
     * parked thread here. */
    engine_started = 0;
}
