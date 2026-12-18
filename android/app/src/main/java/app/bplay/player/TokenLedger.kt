package app.bplay.player

/** Ownership class for an opaque native stream token. */
enum class TokenScope {
    /** Token used by the active libmpv playback stream. */
    PLAYBACK,
    /** Token used by external subtitles attached to the active playback. */
    SUBTITLE,
    /** Short-lived token owned by cast, cover-art, or export work. */
    EPHEMERAL,
}

/**
 * Tracks native stream tokens by ownership. Playback changes may revoke the
 * active playback stream and its subtitles, but never unrelated cast/export
 * or cover-art tokens; those are released explicitly by their owner.
 */
internal class TokenLedger(private val revokeNative: (String) -> Unit = {}) {
    private var playbackToken: String? = null
    private val subtitleTokens = LinkedHashSet<String>()
    private val ephemeralTokens = LinkedHashSet<String>()

    @Synchronized
    fun record(token: String, scope: TokenScope) {
        if (token.isBlank()) return
        when (scope) {
            TokenScope.PLAYBACK -> {
                // Replacing the playing media invalidates its previous stream
                // and the subtitle tokens attached to that playback only.
                revokePlaybackLocked()
                playbackToken = token
            }
            TokenScope.SUBTITLE -> subtitleTokens.add(token)
            TokenScope.EPHEMERAL -> ephemeralTokens.add(token)
        }
    }

    @Synchronized
    fun release(token: String): Boolean {
        if (token.isBlank()) return false
        var found = false
        if (playbackToken == token) {
            playbackToken = null
            found = true
        }
        if (subtitleTokens.remove(token)) found = true
        if (ephemeralTokens.remove(token)) found = true
        if (found) runCatching { revokeNative(token) }
        return found
    }

    /** Revoke playback and its subtitles; leave ephemeral owners untouched. */
    @Synchronized
    fun revokePlayback() {
        revokePlaybackLocked()
    }

    /** Revoke cast/export/cover-art tokens (e.g. process shutdown). */
    @Synchronized
    fun revokeEphemeral() {
        ephemeralTokens.toList().forEach { runCatching { revokeNative(it) } }
        ephemeralTokens.clear()
    }

    @Synchronized
    fun revokeAll() {
        revokePlaybackLocked()
        revokeEphemeral()
    }

    @Synchronized
    internal fun snapshot(): Map<TokenScope, Set<String>> = mapOf(
        TokenScope.PLAYBACK to (playbackToken?.let { setOf(it) } ?: emptySet()),
        TokenScope.SUBTITLE to subtitleTokens.toSet(),
        TokenScope.EPHEMERAL to ephemeralTokens.toSet(),
    )

    private fun revokePlaybackLocked() {
        playbackToken?.let { runCatching { revokeNative(it) } }
        playbackToken = null
        subtitleTokens.toList().forEach { runCatching { revokeNative(it) } }
        subtitleTokens.clear()
    }
}
