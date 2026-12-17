/*
 * bplay host_abi — the in-process engine boundary.
 *
 * The platform shell calls bplay_dispatch(build a command) and receives one
 * coalesced UiSnapshot per 16 ms through a callback. Commands execute on the
 * engine thread, never on the UI thread, and there is no loopback HTTP.
 *
 * Snapshot payloads are JSON; the field set is intentionally small and stable.
 * The Bend engine (core/engine.bend) owns the domain state and calls this C
 * layer through effects; this file is also a working reference host so the
 * desktop runner and tests can drive libmpv without Gradle.
 */
#define _GNU_SOURCE
#include "bplay_engine.h"

#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "mpv_host.h"
#include "stream_smb.h"
#include "stream_tokens.h"

#include <mpv/client.h>

/* core/effs/engine_ipc.c */
extern int bplay_bend_start(const char *data_dir);
extern void bplay_bend_stop(void);
extern char *bplay_bend_call(const char *cmd, int timeout_ms);

char *bplay_call(const char *cmd, int timeout_ms) {
    return bplay_bend_call(cmd, timeout_ms);
}

#ifdef __ANDROID__
#include <android/log.h>
#define ELOG(...) __android_log_print(ANDROID_LOG_INFO, "bplay", __VA_ARGS__)
#define ELOGE(...) __android_log_print(ANDROID_LOG_ERROR, "bplay", __VA_ARGS__)
#else
#define ELOG(...) do { fprintf(stderr, "[bplay] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define ELOGE(...) do { fprintf(stderr, "[bplay!] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#endif

typedef struct QueuedCmd {
    char *json;
    struct QueuedCmd *next;
} QueuedCmd;

typedef struct Engine {
    int running;
    BplayMpv *mpv;
    BplayCallbacks cb;
    char data_dir[1024];
    char cache_dir[1024];

    pthread_t thread;
    pthread_mutex_t mu;
    pthread_cond_t cv;
    QueuedCmd *head;
    QueuedCmd *tail;
    int dirty;
    int stop;

    void *window;
    int win_w, win_h;
    char last_snapshot[8192];
} Engine;

static Engine g_engine;
static pthread_mutex_t g_lifecycle = PTHREAD_MUTEX_INITIALIZER;

/* ------------------------------------------------------------- tiny JSON */

static int json_str(const char *json, const char *key, char *out, size_t cap) {
    if (!json || !key || !out || cap == 0) return -1;
    char pat[128];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(json, pat);
    if (!p) return -1;
    p += strlen(pat);
    while (*p == ' ' || *p == '\t') p++;
    if (*p != ':') return -1;
    p++;
    while (*p == ' ' || *p == '\t') p++;
    if (*p == '"') {
        p++;
        size_t o = 0;
        while (*p && *p != '"' && o + 1 < cap) {
            if (*p == '\\' && p[1]) {
                p++;
                switch (*p) {
                    case 'n': out[o++] = '\n'; break;
                    case 't': out[o++] = '\t'; break;
                    case 'r': out[o++] = '\r'; break;
                    default: out[o++] = *p; break;
                }
                p++;
            } else {
                out[o++] = *p++;
            }
        }
        out[o] = '\0';
        return 0;
    }
    size_t o = 0;
    while (*p && *p != ',' && *p != '}' && *p != ']' && o + 1 < cap) out[o++] = *p++;
    while (o > 0 && (out[o - 1] == ' ' || out[o - 1] == '\t')) o--;
    out[o] = '\0';
    return o > 0 ? 0 : -1;
}

static double json_num(const char *json, const char *key, double def) {
    char buf[64];
    if (json_str(json, key, buf, sizeof(buf)) != 0) return def;
    return atof(buf);
}

static void json_escape(const char *in, char *out, size_t cap) {
    size_t o = 0;
    if (!in) in = "";
    for (const char *p = in; *p && o + 2 < cap; p++) {
        unsigned char c = (unsigned char)*p;
        if (c == '"' || c == '\\') { out[o++] = '\\'; out[o++] = (char)c; }
        else if (c == '\n') { out[o++] = '\\'; out[o++] = 'n'; }
        else if (c == '\r') { out[o++] = '\\'; out[o++] = 'r'; }
        else if (c == '\t') { out[o++] = '\\'; out[o++] = 't'; }
        else if (c < 0x20) { out[o++] = ' '; }
        else out[o++] = (char)c;
    }
    out[o] = '\0';
}

/* ------------------------------------------------------------- snapshots */

static void build_snapshot(Engine *e, char *out, size_t cap) {
    double pos = 0, dur = 0, vol = 0, speed = 1, cache_speed = 0, cache_dur = 0;
    int64_t pause = 0, mute = 0, eof = 0, idle = 1, core = 0;
    char title[512] = "", path[1024] = "", vid[256] = "", hwdec[128] = "";
    if (e->mpv) {
        bpm_get_property_double(e->mpv, "time-pos", &pos);
        bpm_get_property_double(e->mpv, "duration", &dur);
        bpm_get_property_double(e->mpv, "volume", &vol);
        bpm_get_property_double(e->mpv, "speed", &speed);
        bpm_get_property_double(e->mpv, "cache-speed", &cache_speed);
        bpm_get_property_double(e->mpv, "demuxer-cache-duration", &cache_dur);
        bpm_get_property_int64(e->mpv, "pause", &pause);
        bpm_get_property_int64(e->mpv, "mute", &mute);
        bpm_get_property_int64(e->mpv, "eof-reached", &eof);
        bpm_get_property_int64(e->mpv, "idle-active", &idle);
        bpm_get_property_int64(e->mpv, "core-idle", &core);
        bpm_get_property_string(e->mpv, "media-title", title, sizeof(title));
        bpm_get_property_string(e->mpv, "path", path, sizeof(path));
        bpm_get_property_string(e->mpv, "video-params/pixelformat", vid, sizeof(vid));
        bpm_get_property_string(e->mpv, "hwdec-current", hwdec, sizeof(hwdec));
    }

    char et[1024], ep[2048], ev[512], eh[256];
    json_escape(title, et, sizeof(et));
    json_escape(path, ep, sizeof(ep));
    json_escape(vid, ev, sizeof(ev));
    json_escape(hwdec, eh, sizeof(eh));

    snprintf(out, cap,
             "{\"type\":\"snapshot\",\"abi\":%d,"
             "\"timePos\":%.3f,\"duration\":%.3f,\"pause\":%s,"
             "\"volume\":%.1f,\"muted\":%s,\"speed\":%.3f,"
             "\"eof\":%s,\"idle\":%s,\"coreIdle\":%s,"
             "\"cacheSpeed\":%.0f,\"cacheDuration\":%.3f,"
             "\"title\":\"%s\",\"path\":\"%s\","
             "\"pixelFormat\":\"%s\",\"hwdec\":\"%s\"}",
             BPLAY_ABI_VERSION, pos, dur, pause ? "true" : "false",
             vol, mute ? "true" : "false", speed,
             eof ? "true" : "false", idle ? "true" : "false", core ? "true" : "false",
             cache_speed, cache_dur, et, ep, ev, eh);
}

static void emit_snapshot(Engine *e) {
    char snap[8192];
    build_snapshot(e, snap, sizeof(snap));
    if (strcmp(snap, e->last_snapshot) == 0) return;
    snprintf(e->last_snapshot, sizeof(e->last_snapshot), "%s", snap);
    if (e->cb.on_snapshot) e->cb.on_snapshot(snap, e->cb.user);
}

/* --------------------------------------------------------------- command */

static void emit_event(Engine *e, const char *json) {
    if (e->cb.on_event) e->cb.on_event(json, e->cb.user);
}

static void smb_telemetry(const char *json, void *user) {
    Engine *e = (Engine *)user;
    emit_event(e, json);
}

static int ensure_mpv(Engine *e);

static void cmd_exec(Engine *e, const char *json) {
    char cmd[64];
    if (json_str(json, "cmd", cmd, sizeof(cmd)) != 0) return;

    if (strcmp(cmd, "emit") == 0) {
        char what[256];
        if (json_str(json, "what", what, sizeof(what)) == 0) emit_event(e, what);
        e->dirty = 1;
        return;
    }
    if (ensure_mpv(e) != 0) return;

    if (strcmp(cmd, "load") == 0) {
        char url[2048];
        if (json_str(json, "url", url, sizeof(url)) == 0) bpm_loadfile(e->mpv, url);
    } else if (strcmp(cmd, "play") == 0) {
        bpm_set_property_string(e->mpv, "pause", "no");
    } else if (strcmp(cmd, "pause") == 0) {
        bpm_set_property_string(e->mpv, "pause", "yes");
    } else if (strcmp(cmd, "toggle") == 0) {
        int64_t p = 0;
        bpm_get_property_int64(e->mpv, "pause", &p);
        bpm_set_property_string(e->mpv, "pause", p ? "no" : "yes");
    } else if (strcmp(cmd, "stop") == 0) {
        bpm_stop(e->mpv);
    } else if (strcmp(cmd, "seek") == 0 || strcmp(cmd, "seek-abs") == 0) {
        char val[64];
        snprintf(val, sizeof(val), "%.3f", json_num(json, "value", 0));
        const char *args[2] = {val, "absolute"};
        bpm_command(e->mpv, "seek", args, 2);
    } else if (strcmp(cmd, "seek-rel") == 0) {
        char val[64];
        snprintf(val, sizeof(val), "%.3f", json_num(json, "value", 0));
        const char *args[2] = {val, "relative"};
        bpm_command(e->mpv, "seek", args, 2);
    } else if (strcmp(cmd, "volume") == 0) {
        char val[64];
        snprintf(val, sizeof(val), "%.1f", json_num(json, "value", 100));
        bpm_set_property_string(e->mpv, "volume", val);
    } else if (strcmp(cmd, "speed") == 0) {
        char val[64];
        snprintf(val, sizeof(val), "%.3f", json_num(json, "value", 1));
        bpm_set_property_string(e->mpv, "speed", val);
    } else if (strcmp(cmd, "mute") == 0) {
        bpm_set_property_string(e->mpv, "mute", json_num(json, "value", 0) != 0 ? "yes" : "no");
    } else if (strcmp(cmd, "set") == 0) {
        char name[256], value[2048];
        if (json_str(json, "name", name, sizeof(name)) == 0 &&
            json_str(json, "value", value, sizeof(value)) == 0)
            bpm_set_property_string(e->mpv, name, value);
    } else if (strcmp(cmd, "raw") == 0) {
        char line[2048];
        if (json_str(json, "line", line, sizeof(line)) == 0)
            bpm_command_string(e->mpv, line);
    } else if (strcmp(cmd, "observe") == 0) {
        char name[256];
        if (json_str(json, "name", name, sizeof(name)) == 0)
            bpm_observe_property(e->mpv, (uint64_t)json_num(json, "id", 1), name, 0);
    } else if (strcmp(cmd, "emit") == 0) {
        char what[256];
        if (json_str(json, "what", what, sizeof(what)) == 0) emit_event(e, what);
    } else {
        ELOG("unknown command: %s", cmd);
    }
    e->dirty = 1;
}

static void *engine_thread(void *arg) {
    Engine *e = (Engine *)arg;
    for (;;) {
        pthread_mutex_lock(&e->mu);
        while (!e->head && !e->stop)
            pthread_cond_wait(&e->cv, &e->mu);
        if (e->stop) {
            pthread_mutex_unlock(&e->mu);
            break;
        }
        QueuedCmd *q = e->head;
        e->head = q->next;
        if (!e->head) e->tail = NULL;
        pthread_mutex_unlock(&e->mu);

        cmd_exec(e, q->json);
        free(q->json);
        free(q);

        pthread_mutex_lock(&e->mu);
        emit_snapshot(e);
        e->dirty = 0;
        pthread_mutex_unlock(&e->mu);
    }
    return NULL;
}

static void mpv_event_cb(const BplayMpvEvent *ev, void *user) {
    Engine *e = (Engine *)user;
    if (ev->id == MPV_EVENT_PROPERTY_CHANGE) {
        pthread_mutex_lock(&e->mu);
        e->dirty = 1;
        pthread_cond_signal(&e->cv);
        pthread_mutex_unlock(&e->mu);
    } else if (ev->id == MPV_EVENT_END_FILE) {
        char buf[256];
        snprintf(buf, sizeof(buf), "{\"type\":\"event\",\"event\":\"end-file\",\"reason\":%lld,\"error\":%d}",
                 (long long)ev->i64, ev->error);
        emit_event(e, buf);
        pthread_mutex_lock(&e->mu);
        e->dirty = 1;
        pthread_mutex_unlock(&e->mu);
    } else if (ev->id == MPV_EVENT_FILE_LOADED) {
        emit_event(e, "{\"type\":\"event\",\"event\":\"file-loaded\"}");
        pthread_mutex_lock(&e->mu);
        e->dirty = 1;
        pthread_mutex_unlock(&e->mu);
    } else if (ev->id == MPV_EVENT_LOG_MESSAGE) {
        /* Structured telemetry is the Bend engine's job; keep the native log
         * path quiet to avoid a per-message allocation storm. */
    }
}

/* ------------------------------------------------------------------ API */

int bplay_abi_version(void) { return BPLAY_ABI_VERSION; }
int bplay_running(void) { return g_engine.running; }

static int ensure_mpv(Engine *e) {
    if (e->mpv) return 0;
    pthread_mutex_lock(&g_lifecycle);
    if (e->mpv) {
        pthread_mutex_unlock(&g_lifecycle);
        return 0;
    }
    BplayMpvCallbacks mcb;
    mcb.on_event = mpv_event_cb;
    mcb.user = e;
    BplayMpv *m = bpm_create(&mcb);
    if (!m) {
        pthread_mutex_unlock(&g_lifecycle);
        return -ENOMEM;
    }
    bpm_set_option_string(m, "idle", "yes");
    bpm_set_option_string(m, "keep-open", "yes");
    bpm_set_option_string(m, "cache", "yes");
    bpm_set_option_string(m, "cache-secs", "15");
    bpm_set_option_string(m, "demuxer-cache-wait", "no");
    bpm_set_option_string(m, "cache-pause-wait", "1");
    bpm_set_option_string(m, "audio-buffer", "1.0");
    bpm_set_option_string(m, "stream-buffer-size", "262144");
    bpm_set_option_string(m, "vo", "gpu");
    bpm_register_streams(m);
    if (bpm_initialize(m) < 0) {
        bpm_destroy(m);
        pthread_mutex_unlock(&g_lifecycle);
        return -EIO;
    }
    static const char *obs[] = {
        "time-pos", "duration", "pause", "volume", "mute", "speed",
        "eof-reached", "idle-active", "core-idle", "cache-speed",
        "demuxer-cache-duration", "media-title", "path", "hwdec-current",
        "video-params/pixelformat",
    };
    for (unsigned i = 0; i < sizeof(obs) / sizeof(obs[0]); i++)
        bpm_observe_property(m, 100 + i, obs[i], MPV_FORMAT_NONE);
    e->mpv = m;
    pthread_mutex_unlock(&g_lifecycle);
    return 0;
}

int bplay_init(const char *data_dir, const char *cache_dir, const BplayCallbacks *cb) {
    pthread_mutex_lock(&g_lifecycle);
    if (g_engine.running) {
        pthread_mutex_unlock(&g_lifecycle);
        return 0;
    }
    memset(&g_engine, 0, sizeof(g_engine));
    if (data_dir) snprintf(g_engine.data_dir, sizeof(g_engine.data_dir), "%s", data_dir);
    if (cache_dir) snprintf(g_engine.cache_dir, sizeof(g_engine.cache_dir), "%s", cache_dir);
    if (cb) g_engine.cb = *cb;

    pthread_mutex_init(&g_engine.mu, NULL);
    pthread_cond_init(&g_engine.cv, NULL);
    bpsmb_set_telemetry(smb_telemetry, &g_engine);

    g_engine.running = 1;
    g_engine.stop = 0;
    bplay_bend_start(g_engine.data_dir);
    if (pthread_create(&g_engine.thread, NULL, engine_thread, &g_engine) != 0) {
        g_engine.running = 0;
        pthread_mutex_destroy(&g_engine.mu);
        pthread_cond_destroy(&g_engine.cv);
        pthread_mutex_unlock(&g_lifecycle);
        return -EIO;
    }
    pthread_mutex_unlock(&g_lifecycle);
    ELOG("engine started (abi %d)", BPLAY_ABI_VERSION);
    return 0;
}

int bplay_dispatch(const char *cmd_json) {
    if (!cmd_json) return -EINVAL;
    Engine *e = &g_engine;
    if (!e->running) return -EPIPE;
    QueuedCmd *q = (QueuedCmd *)calloc(1, sizeof(QueuedCmd));
    if (!q) return -ENOMEM;
    q->json = strdup(cmd_json);
    if (!q->json) { free(q); return -ENOMEM; }
    pthread_mutex_lock(&e->mu);
    if (e->tail) e->tail->next = q;
    else e->head = q;
    e->tail = q;
    pthread_cond_signal(&e->cv);
    pthread_mutex_unlock(&e->mu);
    return 0;
}

int bplay_attach_window(void *native_window, int width, int height) {
    Engine *e = &g_engine;
    if (!e->running) return -EPIPE;
    e->window = native_window;
    e->win_w = width;
    e->win_h = height;
    if (native_window) {
        if (ensure_mpv(e) != 0) return -EIO;
    }
    if (e->mpv) bpm_attach_window(e->mpv, native_window, width, height);
    pthread_mutex_lock(&e->mu);
    e->dirty = 1;
    pthread_cond_signal(&e->cv);
    pthread_mutex_unlock(&e->mu);
    return 0;
}

int bplay_detach_window(void) {
    return bplay_attach_window(NULL, 0, 0);
}

int bplay_open_fd(int fd, const char *display_name, const char *kind) {
    (void)kind;
    Engine *e = &g_engine;
    if (!e->running) return -EPIPE;
    if (fd < 0) return -EINVAL;
    if (ensure_mpv(e) != 0) return -EIO;
    char url[64];
    snprintf(url, sizeof(url), "bpfd://%d", fd);
    if (display_name && *display_name)
        bpm_set_property_string(e->mpv, "force-media-title", display_name);
    return bpm_loadfile(e->mpv, url);
}

int bplay_token_smb(const char *token, const char *host, int port,
                    const char *share, const char *path, const char *user,
                    const char *pass, const char *domain) {
    return bpsmb_token_add(token, host, share, path, user, pass, domain, port);
}

int bplay_token_ftp(const char *token, const char *host, int port,
                    const char *path, const char *user, const char *pass, int tls) {
    return bptok_add(token, tls ? "ftps" : "ftp", host, port, path, user, pass, "", tls);
}

int bplay_token_dav(const char *token, const char *host, int port,
                    const char *path, const char *user, const char *pass, int tls) {
    return bptok_add(token, tls ? "https" : "http", host, port, path, user, pass, "", tls);
}

void bplay_token_revoke(const char *token) {
    bpsmb_token_revoke(token);
    bptok_revoke(token);
}

void bplay_pump_snapshot(void) {
    Engine *e = &g_engine;
    if (!e->running) return;
    pthread_mutex_lock(&e->mu);
    emit_snapshot(e);
    e->dirty = 0;
    pthread_mutex_unlock(&e->mu);
}

void bplay_shutdown(void) {
    pthread_mutex_lock(&g_lifecycle);
    Engine *e = &g_engine;
    if (!e->running) {
        pthread_mutex_unlock(&g_lifecycle);
        return;
    }
    pthread_mutex_lock(&e->mu);
    e->stop = 1;
    pthread_cond_broadcast(&e->cv);
    pthread_mutex_unlock(&e->mu);
    pthread_join(e->thread, NULL);

    QueuedCmd *q = e->head;
    while (q) {
        QueuedCmd *n = q->next;
        free(q->json);
        free(q);
        q = n;
    }
    e->head = e->tail = NULL;
    if (e->mpv) bpm_destroy(e->mpv);
    e->mpv = NULL;
    bplay_bend_stop();
    bpsmb_token_clear();
    bptok_clear();
    bpsmb_set_telemetry(NULL, NULL);
    pthread_mutex_destroy(&e->mu);
    pthread_cond_destroy(&e->cv);
    e->running = 0;
    pthread_mutex_unlock(&g_lifecycle);
    ELOG("engine stopped");
}
