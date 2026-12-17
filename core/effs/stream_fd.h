#ifndef BPLAY_STREAM_FD_H
#define BPLAY_STREAM_FD_H

#ifdef __cplusplus
extern "C" {
#endif

struct mpv_handle;

/* Register `bpfd://<fd>` with libmpv. */
int bpfd_stream_register(struct mpv_handle *mpv);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_STREAM_FD_H */
