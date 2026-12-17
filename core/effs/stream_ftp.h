#ifndef BPLAY_STREAM_FTP_H
#define BPLAY_STREAM_FTP_H

#ifdef __cplusplus
extern "C" {
#endif

struct mpv_handle;

/* Register `bpftp://<token>` with libmpv. Tokens are added with bptok_add(). */
int bpftp_stream_register(struct mpv_handle *mpv);

struct mpv_stream_cb_info;
int bpftp_open_info(const char *uri, struct mpv_stream_cb_info *info);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_STREAM_FTP_H */
