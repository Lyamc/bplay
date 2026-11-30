package app.bplay.player

/**
 * Registers a native, seekable SMB protocol in libmpv.
 *
 * The bundled libmpv has no SMB access module, so network files used to be
 * played through the local HTTP Range proxy. That made every seek a new HTTP
 * request. The native bridge built from `android/native/bpstream.c` registers
 * `bpsmb://` via mpv_stream_cb_add_ro() and serves it from one long-lived
 * libsmb2 connection and file handle:
 *
 *  - seek is a local offset change (no network round trip)
 *  - reads are 256 KiB with an asynchronous read-ahead worker
 *  - mpv's demuxer owns the file pointer and parses MKV cues locally
 */
object NativeSmbStream {
    init {
        System.loadLibrary("bpstream")
    }

    /** @param handle the mpv_handle* owned by MPVLib (read by reflection). */
    external fun register(handle: Long): Int
}
