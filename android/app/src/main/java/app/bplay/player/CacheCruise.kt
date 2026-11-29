package app.bplay.player

/**
 * Holds a playback buffer by ramping the download rate, the way cruise
 * control holds a speed. The rate starts wide open so the cache fills
 * before playback starves, then eases toward the media bitrate as the
 * buffer reaches the read-ahead target.
 *
 * A fixed test bitrate does not use this. [FULL] is the core's "no limit"
 * pace, not a bitrate the user picked.
 */
class CacheCruise {
    private var rateKb = FULL.toDouble()
    private var integral = 0.0
    private var prevError = 0.0
    private var haveSample = false

    fun reset() {
        rateKb = FULL.toDouble()
        integral = 0.0
        prevError = 0.0
        haveSample = false
    }

    /**
     * @param targetSec read-ahead to hold
     * @param bufferedSec demuxer cache duration
     * @param consumeKbPerSec media bitrate times playback speed, or 0 if unknown
     * @param dtSec seconds since the previous step
     * @return pace in kB/s for the core
     */
    fun step(targetSec: Double, bufferedSec: Double, consumeKbPerSec: Double, dtSec: Double): Int {
        val target = targetSec.coerceIn(0.5, 120.0)
        val buffered = if (bufferedSec.isFinite()) bufferedSec.coerceIn(0.0, 600.0) else 0.0
        val dt = dtSec.coerceIn(0.05, 2.0)
        val consume = if (consumeKbPerSec.isFinite()) consumeKbPerSec.coerceAtLeast(0.0) else 0.0
        val error = target - buffered

        // Open, seek, or no bitrate yet. A low guess here is a rebuffer.
        if (consume < 32.0 || buffered < 0.35) {
            rateKb = FULL.toDouble()
            integral = 0.0
            prevError = error
            haveSample = false
            return FULL
        }

        integral = (integral + error * dt).coerceIn(-3.0, 3.0)
        val dedt = ((error - prevError) / dt).coerceIn(-4.0, 4.0)
        prevError = error
        // 1x at the setpoint. Positive error (buffer low) adds rate.
        // The derivative term cuts rate when the buffer is already rising.
        val fraction = 1.0 + 0.9 * (error / target) + 0.25 * integral + 0.2 * dedt
        val desired = consume * fraction
        if (!haveSample) {
            rateKb = (consume * 4.0).coerceIn(consume, FULL.toDouble())
            haveSample = true
        }
        val close = error < 0.5
        val down = (if (close) 10_000.0 else 2_500.0) * dt
        val up = (if (error > 0.5) 10_000.0 else 2_500.0) * dt
        rateKb = (rateKb + (desired - rateKb).coerceIn(-down, up))
            .coerceIn(consume * 0.35, FULL.toDouble())
        return rateKb.toInt().coerceIn(64, FULL)
    }

    companion object {
        /** Top of the core's 15-bit pace field. Full speed. */
        const val FULL = 32767
    }
}
