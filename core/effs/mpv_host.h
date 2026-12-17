#ifndef BPLAY_MPV_HOST_H
#define BPLAY_MPV_HOST_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct BplayMpv BplayMpv;

/* Coalesced event delivered on the native event thread. The data pointer is
 * only valid during the callback; copy what you keep. */
typedef struct BplayMpvEvent {
    int id;            /* mpv_event_id */
    int error;         /* mpv_error for END_FILE / command replies */
    uint64_t reply;    /* reply_userdata */
    const char *name;  /* property name for MPV_EVENT_PROPERTY_CHANGE */
    int format;        /* mpv_format for the value */
    double dbl;
    int64_t i64;
    int flag;
    const char *str;
    const void *data;
    int data_size;
} BplayMpvEvent;

typedef void (*BplayMpvEventFn)(const BplayMpvEvent *ev, void *user);

typedef struct BplayMpvCallbacks {
    BplayMpvEventFn on_event;
    void *user;
} BplayMpvCallbacks;

/* Create a libmpv instance. No MPVLib AAR, no Java reflection. */
BplayMpv *bpm_create(const BplayMpvCallbacks *cb);
void bpm_destroy(BplayMpv *m);

int bpm_initialize(BplayMpv *m);
int bpm_set_option_string(BplayMpv *m, const char *name, const char *value);
int bpm_set_property_string(BplayMpv *m, const char *name, const char *value);
int bpm_set_property_double(BplayMpv *m, const char *name, double value);
int bpm_set_property_int64(BplayMpv *m, const char *name, int64_t value);
int bpm_set_property_flag(BplayMpv *m, const char *name, int value);
int bpm_get_property_string(BplayMpv *m, const char *name, char *out, int cap);
int bpm_get_property_double(BplayMpv *m, const char *name, double *out);
int bpm_get_property_int64(BplayMpv *m, const char *name, int64_t *out);
int bpm_get_property_flag(BplayMpv *m, const char *name, int *out);
int bpm_command(BplayMpv *m, const char *cmd, const char **args, int nargs);
int bpm_command_string(BplayMpv *m, const char *cmd);

int bpm_loadfile(BplayMpv *m, const char *url);
int bpm_stop(BplayMpv *m);
int bpm_observe_property(BplayMpv *m, uint64_t id, const char *name, int format);
int bpm_unobserve_property(BplayMpv *m, uint64_t id);

/* Attach a native window (ANativeWindow* on Android, HWND/X11 id on desktop).
 * Passing NULL detaches. This replaces the resize `seek 0` hack. */
int bpm_attach_window(BplayMpv *m, void *native_window, int width, int height);
int bpm_detach_window(BplayMpv *m);

/* Register all native stream protocols (bpsmb/bpftp/bpdav/bpfd). */
int bpm_register_streams(BplayMpv *m);

/* Decode the current video frame with mpv screenshot-raw. Returns 0 and sets
 * out to an RGBA/BGRA buffer owned by the caller (free()). */
int bpm_screenshot_raw(BplayMpv *m, unsigned char **out, int *w, int *h,
                       int *stride, char *format, int format_cap);

/* Raw mpv handle for host layers that still need the C API. */
void *bpm_handle(BplayMpv *m);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_MPV_HOST_H */
