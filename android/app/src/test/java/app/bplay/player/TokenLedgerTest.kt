package app.bplay.player

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TokenLedgerTest {
    private val revoked = mutableListOf<String>()
    private val ledger = TokenLedger { revoked += it }

    @Test
    fun playbackSwitchRevokesOnlyPlaybackAndSubtitles() {
        ledger.record("ephemeral-cast", TokenScope.EPHEMERAL)
        ledger.record("ephemeral-export", TokenScope.EPHEMERAL)
        ledger.record("play-1", TokenScope.PLAYBACK)
        ledger.record("sub-1", TokenScope.SUBTITLE)
        ledger.record("play-2", TokenScope.PLAYBACK)

        assertEquals(listOf("play-1", "sub-1"), revoked)
        val snap = ledger.snapshot()
        assertEquals(setOf("play-2"), snap[TokenScope.PLAYBACK])
        assertTrue(snap[TokenScope.SUBTITLE].isNullOrEmpty())
        assertEquals(setOf("ephemeral-cast", "ephemeral-export"), snap[TokenScope.EPHEMERAL])
    }

    @Test
    fun releaseTokenOnlyRevokesThatToken() {
        ledger.record("play", TokenScope.PLAYBACK)
        ledger.record("cast", TokenScope.EPHEMERAL)
        revoked.clear()

        assertTrue(ledger.release("cast"))
        assertEquals(listOf("cast"), revoked)
        assertEquals(emptySet<String>(), ledger.snapshot()[TokenScope.EPHEMERAL])
        assertEquals(setOf("play"), ledger.snapshot()[TokenScope.PLAYBACK])

        assertFalse(ledger.release("missing"))
        assertEquals(1, revoked.size)
    }

    @Test
    fun revokePlaybackLeavesEphemeralAlive() {
        ledger.record("play", TokenScope.PLAYBACK)
        ledger.record("sub", TokenScope.SUBTITLE)
        ledger.record("cover", TokenScope.EPHEMERAL)
        revoked.clear()

        ledger.revokePlayback()
        assertEquals(setOf("play", "sub"), revoked.toSet())
        assertEquals(setOf("cover"), ledger.snapshot()[TokenScope.EPHEMERAL])

        revoked.clear()
        ledger.revokeAll()
        assertEquals(listOf("cover"), revoked)
        assertTrue(ledger.snapshot().values.all { it.isEmpty() })
    }
}
