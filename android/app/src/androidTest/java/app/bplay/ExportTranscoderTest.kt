package app.bplay

import android.content.Context
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.bplay.player.CropRegion
import app.bplay.player.ExportOptions
import app.bplay.player.ExportWorker
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

/**
 * Exercises the MediaCodec export path against every distinct AVC/HEVC
 * encoder exposed by the device (software and hardware encoders). Requires at
 * least two usable encoders so vendor/software paths are both covered.
 */
@RunWith(AndroidJUnit4::class)
class ExportTranscoderTest {
    @Test
    fun transcodeCropAndTrimWithAvailableEncoders() = runBlocking {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val source = File(context.cacheDir, "export_test_source.mp4")
        instrumentation.context.assets.open("av_test.mp4").use { input ->
            source.outputStream().use { output -> input.copyTo(output) }
        }

        val encoders = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { info ->
                info.isEncoder && info.supportedTypes.any {
                    it.equals(MediaFormat.MIMETYPE_VIDEO_AVC, true) ||
                        it.equals(MediaFormat.MIMETYPE_VIDEO_HEVC, true)
                }
            }
            .map { it.name }
            .distinct()
        assertTrue("Device exposes no AVC/HEVC encoders", encoders.isNotEmpty())

        val successes = mutableListOf<String>()
        val failures = mutableListOf<String>()
        for (encoder in encoders) {
            val output = File(context.cacheDir, "export_${encoder.replace('.', '_')}.mp4")
            val worker = ExportWorker(context)
            val result = worker.export(
                ExportOptions(
                    sourceUrl = source.absolutePath,
                    outputPath = output.absolutePath,
                    start = 0.5,
                    end = 2.0,
                    reencode = true,
                    crop = CropRegion(x = 40, y = 20, width = 320, height = 180),
                    videoBitrateKbps = 700,
                    preferredVideoEncoder = encoder,
                ),
            )
            if (result.isSuccess) {
                val info = inspectOutput(output)
                assertNotNull("$encoder produced no video track", info.videoFormat)
                assertEquals("$encoder crop width", 320, info.videoFormat!!.getInteger(MediaFormat.KEY_WIDTH))
                assertEquals("$encoder crop height", 180, info.videoFormat!!.getInteger(MediaFormat.KEY_HEIGHT))
                assertNotNull("$encoder produced no audio track", info.audioFormat)
                successes += encoder
            } else {
                failures += "$encoder: ${result.exceptionOrNull()?.message}"
            }
            output.delete()
        }
        assertTrue(
            "Expected at least two working encoders, got $successes; failures=$failures",
            successes.size >= 2,
        )
    }

    private data class OutputInfo(
        val videoFormat: MediaFormat?,
        val audioFormat: MediaFormat?,
    )

    private fun inspectOutput(file: File): OutputInfo {
        assertTrue("output exists", file.isFile && file.length() > 0)
        val ex = MediaExtractor()
        try {
            ex.setDataSource(file.absolutePath)
            var video: MediaFormat? = null
            var audio: MediaFormat? = null
            for (i in 0 until ex.trackCount) {
                val fmt = ex.getTrackFormat(i)
                val mime = fmt.getString(MediaFormat.KEY_MIME).orEmpty()
                if (mime.startsWith("video/") && video == null) video = fmt
                if (mime.startsWith("audio/") && audio == null) audio = fmt
            }
            return OutputInfo(video, audio)
        } finally {
            ex.release()
        }
    }
}
