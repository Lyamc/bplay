package app.bplay.player

/**
 * Opaque stream-token registration for the native stream effects.
 *
 * `core/effs/stream_smb.c` (and `stream_ftp.c` / `stream_dav.c`) register
 * `bpsmb://`, `bpftp://` and `bpdav://` on the mpv handle through
 * `mpv_host.c`; this object only stores credentials under a token so the URL
 * handed to mpv never contains a password.
 *
 *  - `bpsmb://<token>`: async pipelined libsmb2, local seeks, pooled sessions
 *  - `bpftp://<token>` / `bpdav://<token>`: 64-bit seekable FTP/WebDAV
 */
object NativeSmbStream {
    init {
        System.loadLibrary("bplay_engine")
    }

    /**
     * Register credentials under an opaque token. The playback URL becomes
     * `bpsmb://<token>`, so passwords never appear in UI state or mpv logs.
     * Returns 0 on success.
     */
    external fun addToken(
        token: String,
        host: String,
        port: Int,
        share: String,
        path: String,
        user: String,
        pass: String,
        domain: String,
    ): Int

    external fun revokeToken(token: String)

    external fun addFtpToken(
        token: String,
        host: String,
        port: Int,
        path: String,
        user: String,
        pass: String,
        tls: Boolean,
    ): Int

    external fun addDavToken(
        token: String,
        host: String,
        port: Int,
        path: String,
        user: String,
        pass: String,
        tls: Boolean,
    ): Int

    /** Open a native stream token URI (`bpsmb://`, `bpftp://`, `bpdav://`)
     *  without a libmpv handle. Returns 0 on failure; used by casting. */
    external fun openStream(uri: String): Long
    external fun streamSize(handle: Long): Long
    external fun streamSeek(handle: Long, offset: Long): Long
    external fun streamRead(handle: Long, dst: ByteArray, offset: Int, length: Int): Int
    external fun streamClose(handle: Long)

    /**
     * Resolve a logical share URI (`smb://<id>/path`, `ftp://...`,
     * `http(s)://...`) into an opaque native stream URL. Credentials are
     * resolved and registered entirely in native code and never cross JNI
     * back to Kotlin. Returns null when the share is unknown or invalid.
     */
    external fun resolveShareToken(uri: String): String?
}
