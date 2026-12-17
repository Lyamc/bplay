package app.bplay.ui.components

import android.content.Context
import android.graphics.Bitmap
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.opengl.GLUtils
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import app.bplay.player.AudioFrame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

/**
 * A GLSurfaceView renderer that compiles a user fragment shader and feeds it
 * real audio analysis from [app.bplay.player.AudioTap]:
 *
 *   uniform float u_time;
 *   uniform float u_level;      // 0..1 RMS envelope
 *   uniform float u_bass;       // 0..1 low bands
 *   uniform float u_mid;        // 0..1 mid bands
 *   uniform float u_treble;     // 0..1 high bands
 *   uniform float u_bands[32];  // log-spaced FFT bands (40 Hz .. 16 kHz)
 *   uniform vec2  u_resolution;
 *   uniform sampler2D u_lyric;  // optional lyric bitmap
 *   uniform float u_lyric_alpha;
 *
 * Missing header declarations are injected automatically; compile/link errors
 * are reported through [onError] instead of silently leaving a black view.
 */
class VisualizerShaderView(
    context: Context,
    private val source: String,
    private val audioProvider: () -> AudioFrame = { AudioFrame() },
    private val onError: (String?) -> Unit = {},
) : GLSurfaceView(context) {

    private val renderer = ShaderRenderer(source, audioProvider, onError)
    @Volatile
    private var lastLyric: Bitmap? = null

    init {
        setEGLContextClientVersion(2)
        setRenderer(renderer)
        renderMode = RENDERMODE_CONTINUOUSLY
    }

    /** Supply a lyric texture (RGBA bitmap) for shaders that sample u_lyric. */
    fun setLyricTexture(bitmap: Bitmap?) {
        if (bitmap === lastLyric) return
        lastLyric = bitmap
        queueEvent { renderer.setLyricBitmap(bitmap) }
    }

    private class ShaderRenderer(
        private val source: String,
        private val audioProvider: () -> AudioFrame,
        private val onError: (String?) -> Unit,
    ) : Renderer {
        private var program = 0
        private var timeLoc = -1
        private var levelLoc = -1
        private var resLoc = -1
        private var bassLoc = -1
        private var midLoc = -1
        private var trebleLoc = -1
        private var bandsLoc = -1
        private var lyricLoc = -1
        private var lyricAlphaLoc = -1
        private val lyricTex = IntArray(1)
        private var lyricBitmap: Bitmap? = null
        private var lyricDirty = false
        private var hasLyric = false
        private var start = SystemClock.elapsedRealtime()
        private var viewW = 1f
        private var viewH = 1f
        private val mainHandler = Handler(Looper.getMainLooper())
        private val vertices: FloatBuffer = ByteBuffer.allocateDirect(8 * 4)
            .order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
                put(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)); position(0)
            }

        private fun reportError(msg: String?) {
            mainHandler.post { onError(msg) }
        }

        override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
            GLES20.glClearColor(0f, 0f, 0f, 1f)
            program = buildProgram(source)
            if (program != 0) {
                timeLoc = GLES20.glGetUniformLocation(program, "u_time")
                levelLoc = GLES20.glGetUniformLocation(program, "u_level")
                resLoc = GLES20.glGetUniformLocation(program, "u_resolution")
                bassLoc = GLES20.glGetUniformLocation(program, "u_bass")
                midLoc = GLES20.glGetUniformLocation(program, "u_mid")
                trebleLoc = GLES20.glGetUniformLocation(program, "u_treble")
                bandsLoc = GLES20.glGetUniformLocation(program, "u_bands")
                if (bandsLoc < 0) bandsLoc = GLES20.glGetUniformLocation(program, "u_bands[0]")
                lyricLoc = GLES20.glGetUniformLocation(program, "u_lyric")
                lyricAlphaLoc = GLES20.glGetUniformLocation(program, "u_lyric_alpha")
                GLES20.glGenTextures(1, lyricTex, 0)
                hasLyric = false
                if (lyricBitmap != null) lyricDirty = true
            }
        }

        override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) {
            GLES20.glViewport(0, 0, w, h)
            viewW = w.toFloat()
            viewH = h.toFloat()
        }

        override fun onDrawFrame(gl: GL10?) {
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            if (program == 0) return
            GLES20.glUseProgram(program)
            val frame = audioProvider()
            val t = (SystemClock.elapsedRealtime() - start) / 1000f
            if (timeLoc >= 0) GLES20.glUniform1f(timeLoc, t)
            if (levelLoc >= 0) GLES20.glUniform1f(levelLoc, frame.level)
            if (resLoc >= 0) GLES20.glUniform2f(resLoc, viewW, viewH)
            if (bassLoc >= 0) GLES20.glUniform1f(bassLoc, frame.bass)
            if (midLoc >= 0) GLES20.glUniform1f(midLoc, frame.mid)
            if (trebleLoc >= 0) GLES20.glUniform1f(trebleLoc, frame.treble)
            if (bandsLoc >= 0) {
                val bands = frame.bands
                val padded = if (bands.size == AudioTapBands) bands else FloatArray(AudioTapBands)
                GLES20.glUniform1fv(bandsLoc, AudioTapBands, padded, 0)
            }

            if (lyricDirty && lyricTex[0] != 0) {
                lyricDirty = false
                val bmp = lyricBitmap
                if (bmp != null && !bmp.isRecycled) {
                    GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
                    GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, lyricTex[0])
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                    runCatching { GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, bmp, 0) }
                    hasLyric = true
                } else {
                    hasLyric = false
                }
            }
            if (lyricLoc >= 0) {
                GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, lyricTex[0])
                GLES20.glUniform1i(lyricLoc, 0)
            }
            if (lyricAlphaLoc >= 0) GLES20.glUniform1f(lyricAlphaLoc, if (hasLyric) 1f else 0f)

            val pos = GLES20.glGetAttribLocation(program, "a_pos")
            if (pos >= 0) {
                GLES20.glEnableVertexAttribArray(pos)
                GLES20.glVertexAttribPointer(pos, 2, GLES20.GL_FLOAT, false, 0, vertices)
                GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                GLES20.glDisableVertexAttribArray(pos)
            }
        }

        fun setLyricBitmap(bitmap: Bitmap?) {
            if (lyricBitmap === bitmap) return
            lyricBitmap = bitmap
            lyricDirty = true
        }

        private fun prepareFragment(frag: String): String {
            val sb = StringBuilder()
            if (!Regex("""precision\s+(lowp|mediump|highp)\s+float\s*;""").containsMatchIn(frag)) {
                sb.append("precision mediump float;\n")
            }
            fun hasUniform(name: String): Boolean =
                Regex("""\buniform\b[^;]*\b${Regex.escape(name)}\b[^;]*;""").containsMatchIn(frag)
            val required = listOf(
                "u_time" to "float u_time",
                "u_level" to "float u_level",
                "u_bass" to "float u_bass",
                "u_mid" to "float u_mid",
                "u_treble" to "float u_treble",
                "u_resolution" to "vec2 u_resolution",
                "u_bands" to "float u_bands[$AudioTapBands]",
                "u_lyric" to "sampler2D u_lyric",
                "u_lyric_alpha" to "float u_lyric_alpha",
            )
            for ((name, decl) in required) {
                if (!hasUniform(name)) sb.append("uniform ").append(decl).append(";\n")
            }
            sb.append(frag)
            return sb.toString()
        }

        private fun buildProgram(frag: String): Int {
            val vertex = """
                attribute vec2 a_pos;
                void main() { gl_Position = vec4(a_pos, 0.0, 1.0); }
            """.trimIndent()
            val compiledFrag = prepareFragment(frag)
            val vs = compile(GLES20.GL_VERTEX_SHADER, vertex)
            val fs = compile(GLES20.GL_FRAGMENT_SHADER, compiledFrag)
            if (vs == 0 || fs == 0) {
                if (vs != 0) GLES20.glDeleteShader(vs)
                if (fs != 0) GLES20.glDeleteShader(fs)
                return 0
            }
            val p = GLES20.glCreateProgram()
            GLES20.glAttachShader(p, vs)
            GLES20.glAttachShader(p, fs)
            GLES20.glLinkProgram(p)
            GLES20.glDeleteShader(vs)
            GLES20.glDeleteShader(fs)
            val ok = IntArray(1)
            GLES20.glGetProgramiv(p, GLES20.GL_LINK_STATUS, ok, 0)
            if (ok[0] == 0) {
                val log = GLES20.glGetProgramInfoLog(p).ifBlank { "link failed" }
                reportError("Shader link error: ${log.trim()}")
                GLES20.glDeleteProgram(p)
                return 0
            }
            reportError(null)
            return p
        }

        private fun compile(type: Int, src: String): Int {
            val s = GLES20.glCreateShader(type)
            GLES20.glShaderSource(s, src)
            GLES20.glCompileShader(s)
            val ok = IntArray(1)
            GLES20.glGetShaderiv(s, GLES20.GL_COMPILE_STATUS, ok, 0)
            if (ok[0] == 0) {
                val log = GLES20.glGetShaderInfoLog(s).ifBlank { "compile failed" }
                val kind = if (type == GLES20.GL_VERTEX_SHADER) "Vertex" else "Fragment"
                reportError("$kind shader error: ${log.trim()}")
                GLES20.glDeleteShader(s)
                return 0
            }
            return s
        }

        companion object {
            private const val AudioTapBands = app.bplay.player.AudioTap.BAND_COUNT
        }
    }
}
