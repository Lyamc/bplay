package app.bplay.player

import android.graphics.Rect
import android.media.AudioFormat
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaCodecList
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer

internal data class TranscodedVideo(
    val file: File,
    val firstPtsUs: Long,
)

/**
 * MediaCodec-backed track transcoding for clip export. Used when the user asks
 * for a re-encode (and therefore cropping or codecs the bundled decoder-only
 * libavcodec cannot mux). Video goes through flexible-YUV Image buffers so a
 * crop is applied without a GL pipeline; audio is decoded to PCM and encoded
 * as AAC-LC. The resulting elementary tracks are muxed into temporary MP4
 * files and then copied (stream-copy) into the final destination.
 */
internal class MediaTranscoder(
    private val isCancelled: () -> Boolean,
    private val onProgress: (String) -> Unit,
    private val preferredVideoEncoder: String? = null,
) {

    fun transcodeVideo(
        extractor: MediaExtractor,
        sourceFormat: MediaFormat,
        crop: Rect,
        startUs: Long,
        endUs: Long?,
        bitrate: Int,
        tempFile: File,
        durationUs: Long,
    ): TranscodedVideo {
        val srcMime = sourceFormat.getString(MediaFormat.KEY_MIME)
            ?: throw IOException("Video track has no codec")
        val srcW = sourceFormat.getInteger(MediaFormat.KEY_WIDTH)
        val srcH = sourceFormat.getInteger(MediaFormat.KEY_HEIGHT)
        if (srcW <= 0 || srcH <= 0) throw IOException("Video track has no dimensions")
        val outW = crop.width() and -2
        val outH = crop.height() and -2
        if (outW <= 0 || outH <= 0) throw IOException("Crop region is too small to encode")
        val fps = if (sourceFormat.containsKey(MediaFormat.KEY_FRAME_RATE)) {
            sourceFormat.getInteger(MediaFormat.KEY_FRAME_RATE).coerceIn(1, 120)
        } else {
            30
        }
        if (tempFile.exists()) tempFile.delete()

        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxStarted = false
        try {
            decoder = MediaCodec.createDecoderByType(srcMime)
            decoder.configure(sourceFormat, null, null, 0)
            decoder.start()
            encoder = createVideoEncoder(outW, outH, fps, bitrate)

            val decInfo = MediaCodec.BufferInfo()
            val encInfo = MediaCodec.BufferInfo()
            var decoderInputEos = false
            var decoderDone = false
            var encoderInputEos = false
            var encoderDone = false
            var pendingIndex = -1
            var pendingPts = 0L
            var firstPts = -1L
            var muxTrack = -1
            var wrote = false
            val rowBuffer = ByteArray(maxOf(outW, outW / 2) * 2 + 4)
            var lastProgressPct = -1

            while (!encoderDone) {
                checkCancelled()
                var progressed = false

                if (!decoderInputEos) {
                    val inIndex = decoder.dequeueInputBuffer(0)
                    if (inIndex >= 0) {
                        val input = decoder.getInputBuffer(inIndex)
                            ?: throw IOException("Video decoder returned no input buffer")
                        val sampleSize = extractor.readSampleData(input, 0)
                        if (sampleSize < 0) {
                            decoder.queueInputBuffer(
                                inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            decoderInputEos = true
                        } else {
                            val pts = extractor.sampleTime
                            if (endUs != null && pts > endUs) {
                                decoder.queueInputBuffer(
                                    inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                decoderInputEos = true
                            } else {
                                decoder.queueInputBuffer(inIndex, 0, sampleSize, pts, 0)
                                extractor.advance()
                            }
                        }
                        progressed = true
                    }
                }

                if (pendingIndex < 0 && !decoderDone) {
                    val outIndex = decoder.dequeueOutputBuffer(decInfo, 0)
                    if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        progressed = true
                    } else if (outIndex >= 0) {
                        val eos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        if (eos) {
                            decoder.releaseOutputBuffer(outIndex, false)
                            decoderDone = true
                        } else if (decInfo.size == 0) {
                            decoder.releaseOutputBuffer(outIndex, false)
                        } else {
                            pendingIndex = outIndex
                            pendingPts = decInfo.presentationTimeUs
                        }
                        progressed = true
                    }
                }

                if (pendingIndex >= 0) {
                    val inRange = pendingPts >= startUs && (endUs == null || pendingPts <= endUs)
                    if (!inRange) {
                        decoder.releaseOutputBuffer(pendingIndex, false)
                        pendingIndex = -1
                        progressed = true
                    } else {
                        val encIn = encoder.dequeueInputBuffer(0)
                        if (encIn >= 0) {
                            val srcImage = decoder.getOutputImage(pendingIndex)
                            if (srcImage == null) {
                                decoder.releaseOutputBuffer(pendingIndex, false)
                                pendingIndex = -1
                                throw IOException("Decoder does not expose YUV image output for $srcMime")
                            }
                            val dstImage = encoder.getInputImage(encIn)
                            if (dstImage == null) {
                                srcImage.close()
                                decoder.releaseOutputBuffer(pendingIndex, false)
                                pendingIndex = -1
                                throw IOException("Encoder does not accept YUV image input")
                            }
                            if (firstPts < 0) firstPts = pendingPts
                            val outPts = (pendingPts - firstPts).coerceAtLeast(0L)
                            copyCroppedImage(srcImage, crop, dstImage, outW, outH, rowBuffer)
                            srcImage.close()
                            val imageSize = outW * outH * 3 / 2
                            encoder.queueInputBuffer(encIn, 0, imageSize, outPts, 0)
                            decoder.releaseOutputBuffer(pendingIndex, false)
                            pendingIndex = -1
                            progressed = true
                            val pct = progressPct(pendingPts, startUs, endUs, durationUs)
                            if (pct != lastProgressPct) {
                                lastProgressPct = pct
                                onProgress("Encoding video $pct%")
                            }
                        }
                    }
                }

                if (decoderDone && pendingIndex < 0 && !encoderInputEos) {
                    val encIn = encoder.dequeueInputBuffer(0)
                    if (encIn >= 0) {
                        encoder.queueInputBuffer(
                            encIn, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                        )
                        encoderInputEos = true
                        progressed = true
                    }
                }

                val encOut = encoder.dequeueOutputBuffer(encInfo, 0)
                if (encOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    muxer?.release()
                    val mux = MediaMuxer(tempFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                    muxer = mux
                    muxTrack = mux.addTrack(encoder.outputFormat)
                    mux.start()
                    muxStarted = true
                    progressed = true
                } else if (encOut >= 0) {
                    val outBuf = encoder.getOutputBuffer(encOut)
                    if (encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                        encInfo.size = 0
                    }
                    if (encInfo.size > 0 && outBuf != null && muxStarted) {
                        outBuf.position(encInfo.offset)
                        outBuf.limit(encInfo.offset + encInfo.size)
                        muxer?.writeSampleData(muxTrack, outBuf, encInfo)
                        wrote = true
                    }
                    val eos = (encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    encoder.releaseOutputBuffer(encOut, false)
                    if (eos) encoderDone = true
                    progressed = true
                }

                if (!progressed) Thread.sleep(2)
            }
            if (!wrote || firstPts < 0) {
                throw IOException("Nothing to encode in the selected range")
            }
            muxer?.stop()
            muxStarted = false
            return TranscodedVideo(tempFile, firstPts)
        } finally {
            if (muxStarted) runCatching { muxer?.stop() }
            runCatching { muxer?.release() }
            runCatching { encoder?.stop() }
            runCatching { encoder?.release() }
            runCatching { decoder?.stop() }
            runCatching { decoder?.release() }
        }
    }

    fun transcodeAudio(
        extractor: MediaExtractor,
        sourceFormat: MediaFormat,
        baseUs: Long,
        endUs: Long?,
        bitrate: Int,
        tempFile: File,
        durationUs: Long,
    ): File {
        val srcMime = sourceFormat.getString(MediaFormat.KEY_MIME)
            ?: throw IOException("Audio track has no codec")
        val sampleRate = sourceFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val channels = sourceFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        if (sampleRate <= 0 || channels <= 0) throw IOException("Audio track has no channel layout")
        if (tempFile.exists()) tempFile.delete()

        var decoder: MediaCodec? = null
        var encoder: MediaCodec? = null
        var muxer: MediaMuxer? = null
        var muxStarted = false
        try {
            decoder = MediaCodec.createDecoderByType(srcMime)
            decoder.configure(sourceFormat, null, null, 0)
            decoder.start()

            encoder = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            val encFormat = MediaFormat.createAudioFormat(
                MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, channels,
            )
            encFormat.setInteger(
                MediaFormat.KEY_AAC_PROFILE,
                MediaCodecInfo.CodecProfileLevel.AACObjectLC,
            )
            encFormat.setInteger(MediaFormat.KEY_BIT_RATE, bitrate.coerceIn(32_000, 512_000))
            encFormat.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 64 * 1024)
            encoder.configure(encFormat, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            encoder.start()

            val decInfo = MediaCodec.BufferInfo()
            val encInfo = MediaCodec.BufferInfo()
            var decoderInputEos = false
            var decoderDone = false
            var encoderInputEos = false
            var encoderDone = false
            var pendingIndex = -1
            var pendingPts = 0L
            var pendingSize = 0
            var pendingOffset = 0
            var sawFrame = false
            var muxTrack = -1
            var wrote = false
            var lastProgressPct = -1

            while (!encoderDone) {
                checkCancelled()
                var progressed = false

                if (!decoderInputEos) {
                    val inIndex = decoder.dequeueInputBuffer(0)
                    if (inIndex >= 0) {
                        val input = decoder.getInputBuffer(inIndex)
                            ?: throw IOException("Audio decoder returned no input buffer")
                        val sampleSize = extractor.readSampleData(input, 0)
                        if (sampleSize < 0) {
                            decoder.queueInputBuffer(
                                inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                            )
                            decoderInputEos = true
                        } else {
                            val pts = extractor.sampleTime
                            if (endUs != null && pts > endUs) {
                                decoder.queueInputBuffer(
                                    inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                                )
                                decoderInputEos = true
                            } else {
                                decoder.queueInputBuffer(inIndex, 0, sampleSize, pts, 0)
                                extractor.advance()
                            }
                        }
                        progressed = true
                    }
                }

                if (pendingIndex < 0 && !decoderDone) {
                    val outIndex = decoder.dequeueOutputBuffer(decInfo, 0)
                    if (outIndex == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val pcm = decoder.outputFormat
                        val encoding = if (pcm.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
                            pcm.getInteger(MediaFormat.KEY_PCM_ENCODING)
                        } else {
                            AudioFormat.ENCODING_PCM_16BIT
                        }
                        if (encoding != AudioFormat.ENCODING_PCM_16BIT) {
                            throw IOException("Audio decoder produced unsupported PCM encoding")
                        }
                        progressed = true
                    } else if (outIndex >= 0) {
                        val eos = (decInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                        val pts = decInfo.presentationTimeUs
                        val inRange = !eos && decInfo.size > 0 &&
                            pts >= baseUs && (endUs == null || pts <= endUs)
                        if (!inRange) {
                            decoder.releaseOutputBuffer(outIndex, false)
                            if (eos) decoderDone = true
                        } else {
                            pendingIndex = outIndex
                            pendingPts = pts
                            pendingSize = decInfo.size
                            pendingOffset = decInfo.offset
                        }
                        progressed = true
                    }
                }

                if (pendingIndex >= 0) {
                    val encIn = encoder.dequeueInputBuffer(0)
                    if (encIn >= 0) {
                        val src = decoder.getOutputBuffer(pendingIndex)
                        val dst = encoder.getInputBuffer(encIn)
                        if (src == null || dst == null) {
                            throw IOException("Audio codec returned no buffer")
                        }
                        val start = pendingOffset.coerceAtLeast(src.position())
                        val limit = (pendingOffset + pendingSize).coerceAtMost(src.capacity())
                        val count = (limit - start).coerceAtLeast(0)
                        src.position(start)
                        src.limit(start + count)
                        dst.clear()
                        if (count > dst.capacity()) {
                            throw IOException("Audio frame is larger than encoder input buffer")
                        }
                        dst.put(src)
                        val outPts = (pendingPts - baseUs).coerceAtLeast(0L)
                        encoder.queueInputBuffer(encIn, 0, count, outPts, 0)
                        decoder.releaseOutputBuffer(pendingIndex, false)
                        pendingIndex = -1
                        if (!sawFrame) {
                            sawFrame = true
                            onProgress("Encoding audio 0%")
                        }
                        progressed = true
                        val pct = progressPct(pendingPts, baseUs, endUs, durationUs)
                        if (pct != lastProgressPct) {
                            lastProgressPct = pct
                            onProgress("Encoding audio $pct%")
                        }
                    }
                }

                if (decoderDone && pendingIndex < 0 && !encoderInputEos) {
                    val encIn = encoder.dequeueInputBuffer(0)
                    if (encIn >= 0) {
                        encoder.queueInputBuffer(
                            encIn, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM,
                        )
                        encoderInputEos = true
                        progressed = true
                    }
                }

                val encOut = encoder.dequeueOutputBuffer(encInfo, 0)
                if (encOut == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    muxer?.release()
                    val mux = MediaMuxer(tempFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                    muxer = mux
                    muxTrack = mux.addTrack(encoder.outputFormat)
                    mux.start()
                    muxStarted = true
                    progressed = true
                } else if (encOut >= 0) {
                    val outBuf = encoder.getOutputBuffer(encOut)
                    if (encInfo.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) {
                        encInfo.size = 0
                    }
                    if (encInfo.size > 0 && outBuf != null && muxStarted) {
                        outBuf.position(encInfo.offset)
                        outBuf.limit(encInfo.offset + encInfo.size)
                        muxer?.writeSampleData(muxTrack, outBuf, encInfo)
                        wrote = true
                    }
                    val eos = (encInfo.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0
                    encoder.releaseOutputBuffer(encOut, false)
                    if (eos) encoderDone = true
                    progressed = true
                }

                if (!progressed) Thread.sleep(2)
            }
            if (!sawFrame || !wrote) throw IOException("Nothing to encode in the selected range")
            muxer?.stop()
            muxStarted = false
            return tempFile
        } finally {
            if (muxStarted) runCatching { muxer?.stop() }
            runCatching { muxer?.release() }
            runCatching { encoder?.stop() }
            runCatching { encoder?.release() }
            runCatching { decoder?.stop() }
            runCatching { decoder?.release() }
        }
    }

    /**
     * Copies the encoded video/audio tracks produced by [transcodeVideo] and
     * [transcodeAudio] into the final destination without re-encoding again.
     */
    fun combineEncoded(
        parts: List<File>,
        destination: File,
        rotation: Int,
        startUs: Long,
        endUs: Long?,
        durationUs: Long,
    ) {
        if (parts.isEmpty()) throw IOException("Nothing to export in the selected range")
        val extractors = mutableListOf<MediaExtractor>()
        val muxTracks = mutableListOf<Int>()
        var muxer: MediaMuxer? = null
        var muxStarted = false
        try {
            val mux = MediaMuxer(destination.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = mux
            runCatching { if (rotation != 0) mux.setOrientationHint(rotation) }
            for (file in parts) {
                val ex = MediaExtractor()
                ex.setDataSource(file.absolutePath)
                if (ex.trackCount <= 0) {
                    ex.release()
                    throw IOException("Encoded track is empty")
                }
                val fmt = ex.getTrackFormat(0)
                ex.selectTrack(0)
                extractors += ex
                muxTracks += mux.addTrack(fmt)
            }
            mux.start()
            muxStarted = true
            val buffer = ByteBuffer.allocateDirect(8 * 1024 * 1024)
            val info = MediaCodec.BufferInfo()
            val targetUs = ((endUs ?: durationUs) - startUs).coerceAtLeast(1L)
            var lastPct = -1
            while (true) {
                checkCancelled()
                var best = -1
                var bestTime = Long.MAX_VALUE
                for (i in extractors.indices) {
                    if (extractors[i].sampleTrackIndex < 0) continue
                    val t = extractors[i].sampleTime
                    if (t >= 0 && t < bestTime) {
                        best = i
                        bestTime = t
                    }
                }
                if (best < 0) break
                val ex = extractors[best]
                val size = ex.readSampleData(buffer, 0)
                if (size < 0) {
                    ex.advance()
                    continue
                }
                buffer.position(0)
                buffer.limit(size)
                val flags = ex.sampleFlags
                val codecFlags = if ((flags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                    MediaCodec.BUFFER_FLAG_KEY_FRAME
                } else {
                    0
                }
                info.set(0, size, bestTime.coerceAtLeast(0L), codecFlags)
                mux.writeSampleData(muxTracks[best], buffer, info)
                val pct = ((bestTime * 100L) / targetUs).toInt().coerceIn(0, 100)
                if (pct != lastPct) {
                    lastPct = pct
                    onProgress("Finalizing $pct%")
                }
                ex.advance()
            }
            mux.stop()
            muxStarted = false
        } finally {
            if (muxStarted) runCatching { muxer?.stop() }
            runCatching { muxer?.release() }
            extractors.forEach { runCatching { it.release() } }
        }
    }

    private fun createVideoEncoder(
        width: Int,
        height: Int,
        fps: Int,
        bitrate: Int,
    ): MediaCodec {
        val list = MediaCodecList(MediaCodecList.REGULAR_CODECS)
        val failures = mutableListOf<String>()
        val candidates = mutableListOf<Pair<MediaCodecInfo, String>>()
        for (mime in listOf(MediaFormat.MIMETYPE_VIDEO_AVC, MediaFormat.MIMETYPE_VIDEO_HEVC)) {
            for (info in list.codecInfos) {
                if (!info.isEncoder) continue
                if (!info.supportedTypes.any { it.equals(mime, true) }) continue
                if (candidates.any { it.first.name == info.name }) continue
                candidates += info to mime
            }
        }
        val preferred = preferredVideoEncoder?.takeIf { it.isNotBlank() }
        val ordered = if (preferred != null) {
            val exact = candidates.filter { it.first.name == preferred }
            if (exact.isEmpty()) {
                throw IOException("Requested video encoder is not available: $preferred")
            }
            exact
        } else {
            candidates.sortedBy { (info, _) ->
                val soft = info.name.contains("google", true) || info.name.contains("android", true)
                if (soft) 0 else 1
            }
        }
        for ((info, mime) in ordered) {
            val codec = runCatching { MediaCodec.createByCodecName(info.name) }.getOrNull()
                ?: continue
            val fmt = MediaFormat.createVideoFormat(mime, width, height)
            fmt.setInteger(
                MediaFormat.KEY_COLOR_FORMAT,
                MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible,
            )
            fmt.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            fmt.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            fmt.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
            val ok = runCatching {
                codec.configure(fmt, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
                codec.start()
            }
            if (ok.isSuccess) {
                android.util.Log.i(
                    "BPlayExport",
                    "video encoder selected: ${info.name} ($mime, ${width}x${height}, ${bitrate}bps)",
                )
                return codec
            }
            val message = "${info.name}: ${ok.exceptionOrNull()?.message}"
            failures += message
            android.util.Log.w("BPlayExport", "video encoder rejected: $message")
            runCatching { codec.release() }
        }
        throw IOException(
            "No H.264/HEVC encoder accepts ${width}x${height} YUV420 input" +
                if (failures.isNotEmpty()) " (${failures.first()})" else "",
        )
    }

    private fun copyCroppedImage(
        src: Image,
        crop: Rect,
        dst: Image,
        outW: Int,
        outH: Int,
        rowBuffer: ByteArray,
    ) {
        val sPlanes = src.planes
        val dPlanes = dst.planes
        if (sPlanes.size < 3 || dPlanes.size < 3) {
            throw IOException("Unsupported YUV image layout")
        }
        val visible = src.cropRect
        val visLeft = if (visible != null) visible.left else 0
        val visTop = if (visible != null) visible.top else 0
        val sx = visLeft + crop.left
        val sy = visTop + crop.top
        val sw = crop.width()
        val sh = crop.height()
        val maxW = src.width.coerceAtLeast(1)
        val maxH = src.height.coerceAtLeast(1)
        val chromaOutW = maxOf(1, outW / 2)
        val chromaOutH = maxOf(1, outH / 2)
        val chromaSx = sx / 2
        val chromaSy = sy / 2
        val chromaSw = maxOf(1, sw / 2)
        val chromaSh = maxOf(1, sh / 2)
        val chromaMaxW = maxOf(1, maxW / 2)
        val chromaMaxH = maxOf(1, maxH / 2)

        copyPlane(
            sPlanes[0], dPlanes[0], sx, sy, sw, sh, outW, outH,
            maxW, maxH, rowBuffer,
        )
        copyPlane(
            sPlanes[1], dPlanes[1], chromaSx, chromaSy, chromaSw, chromaSh,
            chromaOutW, chromaOutH, chromaMaxW, chromaMaxH, rowBuffer,
        )
        copyPlane(
            sPlanes[2], dPlanes[2], chromaSx, chromaSy, chromaSw, chromaSh,
            chromaOutW, chromaOutH, chromaMaxW, chromaMaxH, rowBuffer,
        )
    }

    private fun copyPlane(
        src: Image.Plane,
        dst: Image.Plane,
        srcX: Int,
        srcY: Int,
        srcW: Int,
        srcH: Int,
        dstW: Int,
        dstH: Int,
        maxSrcW: Int,
        maxSrcH: Int,
        rowBuffer: ByteArray,
    ) {
        val sb = src.buffer
        val db = dst.buffer
        val sBase = sb.position()
        val dBase = db.position()
        val sRow = src.rowStride
        val sPix = src.pixelStride
        val dRow = dst.rowStride
        val dPix = dst.pixelStride
        val maxX = (maxSrcW - 1).coerceAtLeast(0)
        val maxY = (maxSrcH - 1).coerceAtLeast(0)
        val sameScale = srcW == dstW && srcH == dstH
        val rowBytes = when {
            sameScale && sPix == 1 && dPix == 1 -> dstW
            sameScale && sPix == 2 && dPix == 2 -> dstW * 2 - 1
            else -> -1
        }
        if (rowBytes > 0 && rowBytes <= rowBuffer.size &&
            sRow >= srcX * sPix + rowBytes &&
            dRow >= rowBytes
        ) {
            for (y in 0 until dstH) {
                val sy = (srcY + y).coerceIn(0, maxY)
                val sRowAbs = sBase + sy * sRow + srcX * sPix
                sb.position(sRowAbs)
                sb.get(rowBuffer, 0, rowBytes)
                db.position(dBase + y * dRow)
                db.put(rowBuffer, 0, rowBytes)
            }
            return
        }
        for (y in 0 until dstH) {
            val sy = (srcY + ((y.toLong() * srcH) / dstH).toInt()).coerceIn(0, maxY)
            val sRowBase = sBase + sy * sRow
            val dRowBase = dBase + y * dRow
            for (x in 0 until dstW) {
                val sx = (srcX + ((x.toLong() * srcW) / dstW).toInt()).coerceIn(0, maxX)
                db.put(dRowBase + x * dPix, sb.get(sRowBase + sx * sPix))
            }
        }
    }

    private fun progressPct(ptsUs: Long, baseUs: Long, endUs: Long?, durationUs: Long): Int {
        val total = ((endUs ?: durationUs) - baseUs).coerceAtLeast(1L)
        return (((ptsUs - baseUs).coerceAtLeast(0L) * 100L) / total).toInt().coerceIn(0, 100)
    }

    private fun checkCancelled() {
        if (isCancelled()) throw IOException("Export cancelled")
    }
}
