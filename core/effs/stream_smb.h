/*
 * bplay stream_smb — async, pipelined, pooled SMB2 stream for mpv.
 *
 * Public C API (the Android/JNI and Bend host layers call these; credentials
 * never appear in a URL):
 *
 *   bpsmb_stream_register(mpv)                     install the protocols
 *   bpsmb_token_add(token, host, share, path, ...)  register an opaque target
 *   bpsmb_token_revoke(token)                       drop it
 *
 * The stream URL is `bpsmb://<token>`. It resolves through an in-memory table,
 * so passwords stay out of mpv logs, UI state and saved playlists.
 */
#ifndef BPLAY_STREAM_SMB_H
#define BPLAY_STREAM_SMB_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct mpv_handle;

/* Register `bpsmb` with libmpv. Returns 0 on success, mpv error otherwise. */
int bpsmb_stream_register(struct mpv_handle *mpv);

/* Open a bpsmb:// URI through the normal stream pipeline and return its
 * callbacks. Used by JNI range readers/casting without a libmpv handle. */
struct mpv_stream_cb_info;
int bpsmb_open_info(const char *uri, struct mpv_stream_cb_info *info);

/* Register an opaque stream target. `token` is caller-chosen and unique.
 * Returns 0 on success, -EINVAL/-ENOMEM on failure. */
int bpsmb_token_add(const char *token, const char *host, const char *share,
                    const char *path, const char *user, const char *pass,
                    const char *domain, int port);

/* Drop a token. Safe when absent. */
void bpsmb_token_revoke(const char *token);

/* Revoke every token (engine shutdown / tests). */
void bpsmb_token_clear(void);

/* Pooled session count and pipeline depth (diagnostics). */
int bpsmb_pool_size(void);
int bpsmb_pipeline_depth(void);

/* Structured telemetry hook. The engine registers a callback that stores the
 * JSON event in the Bend telemetry ring or forwards it to the debug HUD. */
typedef void (*BpsmbTelemetryFn)(const char *json, void *user);
void bpsmb_set_telemetry(BpsmbTelemetryFn cb, void *user);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_STREAM_SMB_H */
