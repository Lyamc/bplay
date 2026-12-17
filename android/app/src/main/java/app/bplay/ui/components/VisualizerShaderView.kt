package app.bplay.ui.components

import android.content.Context
import android.opengl.GLES20
import android.opengl.GLSurfaceView
import android.os.SystemClock
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10

/** A GLSurfaceView renderer that compiles a user fragment shader and feeds it
 *  simulated audio uniforms (time, level). This is the "simulated parameters"
 *  mode for visualizer shaders. */
class VisualizerShaderView(context: Context, private val source: String, private val level: () -> Float) :
    GLSurfaceView(context) {

    private val renderer = ShaderRenderer(source, level)

    init {
        setEGLContextClientVersion(2)
        setRenderer(renderer)
        renderMode = RENDERMODE_CONTINUOUSLY
    }

    /** Supply a lyric texture (RGBA bitmap) for shaders that sample u_lyric. */
    fun setLyricTexture(bitmap: android.graphics.Bitmap?) {
        queueEvent { renderer.setLyricBitmap(bitmap) }
    }

    private class ShaderRenderer(
        private val source: String,
        private val level: () -> Float,
    ) : Renderer {
        private var program = 0
        private var timeLoc = -1
        private var levelLoc = -1
        private var resLoc = -1
        private var lyricLoc = -1
        private var lyricTex = IntArray(1)
        private var hasLyric = false
        private var lyricBitmap: android.graphics.Bitmap? = null
        private var start = SystemClock.elapsedRealtime()
        private var viewW = 1f
        private var viewH = 1f
        private val vertices: FloatBuffer = ByteBuffer.allocateDirect(8 * 4)
            .order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
                put(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)); position(0)
            }

        override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
            GLES20.glClearColor(0f, 0f, 0f, 1f)
            program = buildProgram(source)
            if (program != 0) {
                timeLoc = GLES20.glGetUniformLocation(program, "u_time")
                levelLoc = GLES20.glGetUniformLocation(program, "u_level")
                resLoc = GLES20.glGetUniformLocation(program, "u_resolution")
                lyricLoc = GLES20.glGetUniformLocation(program, "u_lyric")
                GLES20.glGenTextures(1, lyricTex, 0)
            }
        }

        override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) {
            GLES20.glViewport(0, 0, w, h)
            viewW = w.toFloat(); viewH = h.toFloat()
        }

        override fun onDrawFrame(gl: GL10?) {
            GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT)
            if (program == 0) return
            GLES20.glUseProgram(program)
            val t = (SystemClock.elapsedRealtime() - start) / 1000f
            if (timeLoc >= 0) GLES20.glUniform1f(timeLoc, t)
            if (levelLoc >= 0) GLES20.glUniform1f(levelLoc, level())
            if (resLoc >= 0) GLES20.glUniform2f(resLoc, viewW, viewH)

            if (lyricBitmap != null && lyricLoc >= 0) {
                GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, lyricTex[0])
                if (!hasLyric) {
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                    hasLyric = true
                }
                android.opengl.GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, lyricBitmap, 0)
                GLES20.glUniform1i(lyricLoc, 0)
                lyricBitmap = null
            }

            val pos = GLES20.glGetAttribLocation(program, "a_pos")
            if (pos >= 0) {
                GLES20.glEnableVertexAttribArray(pos)
                GLES20.glVertexAttribPointer(pos, 2, GLES20.GL_FLOAT, false, 0, vertices)
                GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                GLES20.glDisableVertexAttribArray(pos)
            }
        }

        fun setLyricBitmap(bitmap: android.graphics.Bitmap?) {
            lyricBitmap = bitmap
            hasLyric = false
        }

        private fun buildProgram(frag: String): Int {
            val vertex = """
                attribute vec2 a_pos;
                void main() { gl_Position = vec4(a_pos, 0.0, 1.0); }
            """.trimIndent()
            // Provide common uniforms; if the shader declares its own, compilation
            // will fail gracefully and the view stays black.
            val header = """
                precision mediump float;
                uniform float u_time;
                uniform float u_level;
                uniform vec2 u_resolution;
            """.trimIndent()
            val compiledFrag = if (frag.contains("void main")) frag.replace("precision", "// precision") else "$header\n$frag"
            val vs = compile(GLES20.GL_VERTEX_SHADER, vertex)
            val fs = compile(GLES20.GL_FRAGMENT_SHADER, compiledFrag)
            if (vs == 0 || fs == 0) return 0
            val p = GLES20.glCreateProgram()
            GLES20.glAttachShader(p, vs)
            GLES20.glAttachShader(p, fs)
            GLES20.glLinkProgram(p)
            val ok = IntArray(1)
            GLES20.glGetProgramiv(p, GLES20.GL_LINK_STATUS, ok, 0)
            return if (ok[0] != 0) p else 0
        }

        private fun compile(type: Int, src: String): Int {
            val s = GLES20.glCreateShader(type)
            GLES20.glShaderSource(s, src)
            GLES20.glCompileShader(s)
            val ok = IntArray(1)
            GLES20.glGetShaderiv(s, GLES20.GL_COMPILE_STATUS, ok, 0)
            if (ok[0] == 0) {
                android.util.Log.w("VisualizerShader", GLES20.glGetShaderInfoLog(s))
                GLES20.glDeleteShader(s)
                return 0
            }
            return s
        }
    }
}
