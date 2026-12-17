#ifndef BPLAY_STREAM_DAV_H
#define BPLAY_STREAM_DAV_H

#ifdef __cplusplus
extern "C" {
#endif

struct mpv_handle;

/* Register `bpdav://<token>` with libmpv. Tokens are added with bptok_add().
 * Plain HTTP works out of the box. HTTPS needs a TLS provider; when the build
 * defines BPLAY_HAVE_TLS, stream_dav.c uses the bp_tls_* hooks below. */
int bpdav_stream_register(struct mpv_handle *mpv);

struct mpv_stream_cb_info;
int bpdav_open_info(const char *uri, struct mpv_stream_cb_info *info);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_STREAM_DAV_H */
