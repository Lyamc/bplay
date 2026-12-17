/*
 * bplay mpv_host — direct libmpv C API host.
 *
 * Replaces dev.jdtech.mpv:libmpv + Java reflection (`getDeclaredField(
 * "nativeInstance")` and `*(mpv_handle **)(intptr_t)`). The platform hands the
 * raw native window (ANativeWindow on Android, HWND/X11 id on desktop) to
 * bpm_attach_window(); the event thread delivers
 * coalesced events to the Bend engine. No Android types in this file.
 */
#define _GNU_SOURCE
#include "mpv_host.h"

#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <mpv/client.h>
#include <mpv/render.h>

#include "stream_smb.h"
#include "stream_fd.h"
#include "stream_ftp.h"
#include "stream_dav.h"

#ifdef __ANDROID__
#include <android/log.h>
#define MLOG(...) __android_log_print(ANDROID_LOG_INFO, "bpm", __VA_ARGS__)
#define MLOGE(...) __android_log_print(ANDROID_LOG_ERROR, "bpm", __VA_ARGS__)
#else
#define MLOG(...) do { fprintf(stderr, "[bpm] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#define MLOGE(...) do { fprintf(stderr, "[bpm!] " __VA_ARGS__); fputc('\n', stderr); } while (0)
#endif

struct BplayMpv {
    mpv_handle *mpv;
    pthread_t thread;
    int thread_started;
    int stop;
    BplayMpvCallbacks cb;
    pthread_mutex_t mu;
    mpv_render_context *render;
    void *window;
};

static void fill_event(const mpv_event *ev, BplayMpvEvent *out) {
    memset(out, 0, sizeof(*out));
    out->id = ev->event_id;
    out->error = ev->error;
    out->reply = ev->reply_userdata;
    if (ev->event_id == MPV_EVENT_PROPERTY_CHANGE && ev->data) {
        const mpv_event_property *p = (const mpv_event_property *)ev->data;
        out->name = p->name;
        /* A property-change event with format NONE (or a NULL payload) means
         * the property became unavailable. Never turn that into a numeric
         * zero: the UI would reset time-pos/duration to 0 mid-playback (AVI
         * demuxers emit this during index/cache transitions). */
        out->format = MPV_FORMAT_NONE;
        if (p->format == MPV_FORMAT_DOUBLE && p->data) {
            out->format = p->format;
            out->dbl = *(const double *)p->data;
        } else if (p->format == MPV_FORMAT_INT64 && p->data) {
            out->format = p->format;
            out->i64 = *(const int64_t *)p->data;
        } else if (p->format == MPV_FORMAT_FLAG && p->data) {
            out->format = p->format;
            out->flag = *(const int *)p->data;
        } else if (p->format == MPV_FORMAT_STRING && p->data &&
                   *(char *const *)p->data) {
            out->format = p->format;
            out->str = *(char *const *)p->data;
        }
    } else if (ev->event_id == MPV_EVENT_END_FILE && ev->data) {
        const mpv_event_end_file *e = (const mpv_event_end_file *)ev->data;
        out->error = e->error;
        out->i64 = e->reason;
    } else if (ev->event_id == MPV_EVENT_LOG_MESSAGE && ev->data) {
        const mpv_event_log_message *l = (const mpv_event_log_message *)ev->data;
        out->name = l->prefix;
        out->str = l->text;
        out->format = l->log_level;
    }
}

static void *event_thread(void *arg) {
    BplayMpv *m = (BplayMpv *)arg;
    while (!m->stop) {
        mpv_event *ev = mpv_wait_event(m->mpv, 0.25);
        if (!ev || ev->event_id == MPV_EVENT_NONE) continue;
        if (ev->event_id == MPV_EVENT_SHUTDOWN) break;
        if (m->cb.on_event) {
            BplayMpvEvent e;
            fill_event(ev, &e);
            m->cb.on_event(&e, m->cb.user);
        }
    }
    return NULL;
}

BplayMpv *bpm_create(const BplayMpvCallbacks *cb) {
    BplayMpv *m = (BplayMpv *)calloc(1, sizeof(BplayMpv));
    if (!m) return NULL;
    if (cb) m->cb = *cb;
    m->mpv = mpv_create();
    if (!m->mpv) {
        free(m);
        return NULL;
    }
    pthread_mutex_init(&m->mu, NULL);
    return m;
}

int bpm_initialize(BplayMpv *m) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_initialize(m->mpv);
    if (rc < 0) {
        MLOGE("mpv_initialize: %s", mpv_error_string(rc));
        return rc;
    }
    if (pthread_create(&m->thread, NULL, event_thread, m) == 0) m->thread_started = 1;
    mpv_request_log_messages(m->mpv, "info");
    return rc;
}

void bpm_destroy(BplayMpv *m) {
    if (!m) return;
    if (m->mpv) {
        pthread_mutex_lock(&m->mu);
        m->stop = 1;
        pthread_mutex_unlock(&m->mu);
        mpv_wakeup(m->mpv);
        if (m->thread_started) pthread_join(m->thread, NULL);
        if (m->render) mpv_render_context_free(m->render);
        m->render = NULL;
        mpv_terminate_destroy(m->mpv);
        m->mpv = NULL;
    }
    pthread_mutex_destroy(&m->mu);
    free(m);
}

int bpm_set_option_string(BplayMpv *m, const char *name, const char *value) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_set_option_string(m->mpv, name, value);
    if (rc < 0) MLOGE("option %s=%s: %s", name, value, mpv_error_string(rc));
    return rc;
}

int bpm_set_property_string(BplayMpv *m, const char *name, const char *value) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = mpv_set_property_string(m->mpv, name, value);
    if (rc < 0 && rc != MPV_ERROR_PROPERTY_UNAVAILABLE)
        MLOGE("property %s=%s: %s", name, value, mpv_error_string(rc));
    return rc;
}

int bpm_set_property_double(BplayMpv *m, const char *name, double value) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_set_property(m->mpv, name, MPV_FORMAT_DOUBLE, &value);
}

int bpm_set_property_int64(BplayMpv *m, const char *name, int64_t value) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_set_property(m->mpv, name, MPV_FORMAT_INT64, &value);
}

int bpm_set_property_flag(BplayMpv *m, const char *name, int value) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_set_property(m->mpv, name, MPV_FORMAT_FLAG, &value);
}

int bpm_get_property_string(BplayMpv *m, const char *name, char *out, int cap) {
    if (!m || !m->mpv || !out || cap <= 0) return MPV_ERROR_INVALID_PARAMETER;
    char *v = mpv_get_property_string(m->mpv, name);
    if (!v) return MPV_ERROR_PROPERTY_UNAVAILABLE;
    snprintf(out, (size_t)cap, "%s", v);
    mpv_free(v);
    return 0;
}

int bpm_get_property_double(BplayMpv *m, const char *name, double *out) {
    if (!m || !m->mpv || !out) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_get_property(m->mpv, name, MPV_FORMAT_DOUBLE, out);
}

int bpm_get_property_int64(BplayMpv *m, const char *name, int64_t *out) {
    if (!m || !m->mpv || !out) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_get_property(m->mpv, name, MPV_FORMAT_INT64, out);
}

int bpm_get_property_flag(BplayMpv *m, const char *name, int *out) {
    if (!m || !m->mpv || !out) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_get_property(m->mpv, name, MPV_FORMAT_FLAG, out);
}

int bpm_command(BplayMpv *m, const char *cmd, const char **args, int nargs) {
    if (!m || !m->mpv || !cmd) return MPV_ERROR_INVALID_PARAMETER;
    const char **argv = (const char **)calloc((size_t)nargs + 2, sizeof(char *));
    if (!argv) return MPV_ERROR_NOMEM;
    argv[0] = cmd;
    for (int i = 0; i < nargs; i++) argv[i + 1] = args[i];
    int rc = mpv_command(m->mpv, argv);
    free(argv);
    return rc;
}

int bpm_command_string(BplayMpv *m, const char *cmd) {
    if (!m || !m->mpv || !cmd) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_command_string(m->mpv, cmd);
}

int bpm_loadfile(BplayMpv *m, const char *url) {
    if (!url) return MPV_ERROR_INVALID_PARAMETER;
    const char *args[2] = {url, "replace"};
    return bpm_command(m, "loadfile", args, 2);
}

int bpm_stop(BplayMpv *m) {
    return bpm_command(m, "stop", NULL, 0);
}

int bpm_observe_property(BplayMpv *m, uint64_t id, const char *name, int format) {
    if (!m || !m->mpv || !name) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_observe_property(m->mpv, id, name, (mpv_format)format);
}

int bpm_unobserve_property(BplayMpv *m, uint64_t id) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    return mpv_unobserve_property(m->mpv, id);
}

int bpm_attach_window(BplayMpv *m, void *native_window, int width, int height) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    pthread_mutex_lock(&m->mu);
    m->window = native_window;
    pthread_mutex_unlock(&m->mu);
    if (!native_window) {
        mpv_set_property_string(m->mpv, "wid", "0");
        return 0;
    }
    int64_t wid = (int64_t)(intptr_t)native_window;
    int rc = mpv_set_option(m->mpv, "wid", MPV_FORMAT_INT64, &wid);
    if (rc < 0) MLOGE("wid: %s", mpv_error_string(rc));
    if (width > 0 && height > 0) {
        char sz[64];
        snprintf(sz, sizeof(sz), "%dx%d", width, height);
        mpv_set_property_string(m->mpv, "android-surface-size", sz);
    }
    return rc;
}

int bpm_detach_window(BplayMpv *m) {
    return bpm_attach_window(m, NULL, 0, 0);
}

int bpm_register_streams(BplayMpv *m) {
    if (!m || !m->mpv) return MPV_ERROR_INVALID_PARAMETER;
    int rc = 0;
    int r;
    r = bpsmb_stream_register(m->mpv); if (r < 0 && rc == 0) rc = r;
    r = bpftp_stream_register(m->mpv); if (r < 0 && rc == 0) rc = r;
    r = bpdav_stream_register(m->mpv); if (r < 0 && rc == 0) rc = r;
    r = bpfd_stream_register(m->mpv);  if (r < 0 && rc == 0) rc = r;
    return rc;
}

int bpm_screenshot_raw(BplayMpv *m, unsigned char **out, int *w, int *h,
                       int *stride, char *format, int format_cap) {
    if (!m || !m->mpv || !out || !w || !h || !stride) return MPV_ERROR_INVALID_PARAMETER;
    mpv_node args[2];
    args[0].format = MPV_FORMAT_STRING;
    args[0].u.string = (char *)"screenshot-raw";
    args[1].format = MPV_FORMAT_STRING;
    args[1].u.string = (char *)"video";
    mpv_node res;
    memset(&res, 0, sizeof(res));
    int rc = mpv_command_node(m->mpv, args, &res);
    if (rc < 0) {
        MLOGE("screenshot-raw: %s", mpv_error_string(rc));
        return rc;
    }
    if (res.format != MPV_FORMAT_NODE_MAP) {
        mpv_free_node_contents(&res);
        return MPV_ERROR_GENERIC;
    }
    int iw = 0, ih = 0, istride = 0;
    char ifmt[32] = "bgr0";
    unsigned char *data = NULL;
    for (int i = 0; i < res.u.list->num; i++) {
        const char *key = res.u.list->keys[i];
        mpv_node *v = &res.u.list->values[i];
        if (strcmp(key, "w") == 0 && v->format == MPV_FORMAT_INT64) iw = (int)v->u.int64;
        else if (strcmp(key, "h") == 0 && v->format == MPV_FORMAT_INT64) ih = (int)v->u.int64;
        else if (strcmp(key, "stride") == 0 && v->format == MPV_FORMAT_INT64) istride = (int)v->u.int64;
        else if (strcmp(key, "format") == 0 && v->format == MPV_FORMAT_STRING)
            snprintf(ifmt, sizeof(ifmt), "%s", v->u.string ? v->u.string : "bgr0");
        else if (strcmp(key, "data") == 0 && v->format == MPV_FORMAT_BYTE_ARRAY) {
            data = (unsigned char *)malloc((size_t)v->u.ba->size);
            if (data) memcpy(data, v->u.ba->data, (size_t)v->u.ba->size);
        }
    }
    mpv_free_node_contents(&res);
    if (!data || iw <= 0 || ih <= 0 || istride <= 0) {
        free(data);
        return MPV_ERROR_GENERIC;
    }
    *out = data;
    *w = iw;
    *h = ih;
    *stride = istride;
    if (format && format_cap > 0) snprintf(format, (size_t)format_cap, "%s", ifmt);
    return 0;
}

void *bpm_handle(BplayMpv *m) { return m ? (void *)m->mpv : NULL; }
