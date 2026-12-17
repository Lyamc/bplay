#ifndef BPLAY_ENGINE_H
#define BPLAY_ENGINE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* The stable, versioned C ABI between the platform shell and the in-process
 * BPlay engine. Android (JNI) and the desktop runner both use this; there is
 * no child process and no loopback HTTP. */

#define BPLAY_ABI_VERSION 1

typedef struct BplayCallbacks {
    /* One coalesced UiSnapshot JSON at most every 16 ms when state changes. */
    void (*on_snapshot)(const char *json, void *user);
    /* Sparse events that are not part of the periodic snapshot. */
    void (*on_event)(const char *json, void *user);
    void *user;
} BplayCallbacks;

/* Start the engine on a native thread. Returns 0 or -errno. */
int bplay_init(const char *data_dir, const char *cache_dir, const BplayCallbacks *cb);

/* Enqueue a typed command (JSON) and return immediately. */
int bplay_dispatch(const char *cmd_json);

/* Native window lifecycle. Call attach before the first snapshot. */
int bplay_attach_window(void *native_window, int width, int height);
int bplay_detach_window(void);

/* Open a detached POSIX/SAF descriptor without copying it. The engine owns the
 * descriptor and closes it when the stream closes. */
int bplay_open_fd(int fd, const char *display_name, const char *kind);

/* Register opaque stream tokens (credentials stay out of URLs). */
int bplay_token_smb(const char *token, const char *host, int port,
                    const char *share, const char *path, const char *user,
                    const char *pass, const char *domain);
int bplay_token_ftp(const char *token, const char *host, int port,
                    const char *path, const char *user, const char *pass, int tls);
int bplay_token_dav(const char *token, const char *host, int port,
                    const char *path, const char *user, const char *pass, int tls);
void bplay_token_revoke(const char *token);

/* Force a snapshot now (used after a synchronous command in tests). */
void bplay_pump_snapshot(void);

int bplay_abi_version(void);
int bplay_running(void);
void bplay_shutdown(void);

/* In-process Bend storage/engine command bridge (core/engine_loop.bend).
 * Returns a malloc'd JSON response; the caller frees it. NULL on timeout. */
char *bplay_call(const char *cmd, int timeout_ms);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_ENGINE_H */
