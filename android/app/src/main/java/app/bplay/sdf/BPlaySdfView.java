package app.bplay.sdf;

import android.content.Context;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;

import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/**
 * Audio-reactive raymarched SDF diagnostic view for the SDF flavor.
 *
 * The SDF shell is intentionally a diagnostic surface, not a second full UI:
 * its only job is to exercise OpenGL ES 3.0 SDF rendering and the shared real
 * audio tap, reporting live FPS / GL info / shader errors to the Compose
 * diagnostic overlay. All browsing, playback and settings live in the shared
 * Compose shell (MainActivity).
 */
public final class BPlaySdfView extends GLSurfaceView {

    public interface StatsListener {
        default void onStats(float fps, String glRenderer, String glVersion, String error) {}
    }

    private final Renderer renderer = new Renderer();
    private volatile StatsListener statsListener;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    public BPlaySdfView(Context ctx) {
        super(ctx);
        setEGLContextClientVersion(3);
        setEGLConfigChooser(8, 8, 8, 8, 16, 0);
        setRenderer(renderer);
        setRenderMode(RENDERMODE_CONTINUOUSLY);
    }

    public void setStatsListener(StatsListener listener) {
        statsListener = listener;
    }

    /** Feed a real AudioTap frame (values from libmpv's AudioTrack session). */
    public void setAudioFrame(float level, float[] bands, float bass, float mid, float treble) {
        float[] copy = new float[32];
        if (bands != null) {
            System.arraycopy(bands, 0, copy, 0, Math.min(32, bands.length));
        }
        renderer.setAudio(level, copy, bass, mid, treble);
    }

    private static FloatBuffer createQuad() {
        FloatBuffer b = ByteBuffer.allocateDirect(8 * 4)
                .order(ByteOrder.nativeOrder()).asFloatBuffer();
        b.put(new float[]{-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f});
        b.position(0);
        return b;
    }

    private final class Renderer implements GLSurfaceView.Renderer {
        private final FloatBuffer quad = createQuad();
        private int program;
        private int posLoc;
        private int timeLoc, levelLoc, resLoc, bassLoc, midLoc, trebleLoc, bandsLoc;

        private volatile float level, bass, mid, treble;
        private volatile float[] bands = new float[32];
        private int width = 1, height = 1;
        private long startMs;
        private long frames;
        private long lastStatsMs;
        private float fps;
        private String glRenderer = "";
        private String glVersion = "";
        private String error = "";

        void setAudio(float level, float[] bands, float bass, float mid, float treble) {
            this.level = clamp(level);
            this.bass = clamp(bass);
            this.mid = clamp(mid);
            this.treble = clamp(treble);
            this.bands = bands;
        }

        @Override
        public void onSurfaceCreated(GL10 gl, EGLConfig config) {
            startMs = SystemClock.elapsedRealtime();
            frames = 0;
            lastStatsMs = startMs;
            glRenderer = GLES30.glGetString(GLES30.GL_RENDERER);
            if (glRenderer == null) glRenderer = "unknown";
            glVersion = GLES30.glGetString(GLES30.GL_VERSION);
            if (glVersion == null) glVersion = "unknown";
            program = buildProgram(VERTEX, FRAGMENT);
            if (program == 0) return;
            posLoc = GLES30.glGetAttribLocation(program, "a_pos");
            timeLoc = GLES30.glGetUniformLocation(program, "u_time");
            levelLoc = GLES30.glGetUniformLocation(program, "u_level");
            resLoc = GLES30.glGetUniformLocation(program, "u_resolution");
            bassLoc = GLES30.glGetUniformLocation(program, "u_bass");
            midLoc = GLES30.glGetUniformLocation(program, "u_mid");
            trebleLoc = GLES30.glGetUniformLocation(program, "u_treble");
            bandsLoc = GLES30.glGetUniformLocation(program, "u_bands");
            GLES30.glClearColor(0.015f, 0.02f, 0.035f, 1f);
        }

        @Override
        public void onSurfaceChanged(GL10 gl, int w, int h) {
            width = Math.max(1, w);
            height = Math.max(1, h);
            GLES30.glViewport(0, 0, width, height);
        }

        @Override
        public void onDrawFrame(GL10 gl) {
            long now = SystemClock.elapsedRealtime();
            frames++;
            if (now - lastStatsMs >= 500L) {
                long dt = Math.max(1L, now - lastStatsMs);
                fps = frames * 1000f / dt;
                frames = 0;
                lastStatsMs = now;
                StatsListener l = statsListener;
                if (l != null) {
                    float f = fps;
                    String gr = glRenderer, gv = glVersion, err = error;
                    mainHandler.post(() -> l.onStats(f, gr, gv, err));
                }
            }
            GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT | GLES30.GL_DEPTH_BUFFER_BIT);
            if (program == 0) return;
            GLES30.glUseProgram(program);
            float t = (now - startMs) / 1000f;
            GLES30.glUniform1f(timeLoc, t);
            GLES30.glUniform1f(levelLoc, level);
            GLES30.glUniform1f(bassLoc, bass);
            GLES30.glUniform1f(midLoc, mid);
            GLES30.glUniform1f(trebleLoc, treble);
            GLES30.glUniform2f(resLoc, width, height);
            GLES30.glUniform1fv(bandsLoc, 32, bands, 0);
            GLES30.glEnableVertexAttribArray(posLoc);
            GLES30.glVertexAttribPointer(posLoc, 2, GLES30.GL_FLOAT, false, 0, quad);
            GLES30.glDrawArrays(GLES30.GL_TRIANGLE_STRIP, 0, 4);
            GLES30.glDisableVertexAttribArray(posLoc);
        }

        private int buildProgram(String vsSrc, String fsSrc) {
            int vs = compile(GLES30.GL_VERTEX_SHADER, vsSrc);
            int fs = compile(GLES30.GL_FRAGMENT_SHADER, fsSrc);
            if (vs == 0 || fs == 0) {
                if (vs != 0) GLES30.glDeleteShader(vs);
                if (fs != 0) GLES30.glDeleteShader(fs);
                return 0;
            }
            int p = GLES30.glCreateProgram();
            GLES30.glAttachShader(p, vs);
            GLES30.glAttachShader(p, fs);
            GLES30.glLinkProgram(p);
            GLES30.glDeleteShader(vs);
            GLES30.glDeleteShader(fs);
            int[] ok = new int[1];
            GLES30.glGetProgramiv(p, GLES30.GL_LINK_STATUS, ok, 0);
            if (ok[0] == 0) {
                error = "SDF link error: " + GLES30.glGetProgramInfoLog(p);
                GLES30.glDeleteProgram(p);
                return 0;
            }
            return p;
        }

        private int compile(int type, String src) {
            int s = GLES30.glCreateShader(type);
            GLES30.glShaderSource(s, src);
            GLES30.glCompileShader(s);
            int[] ok = new int[1];
            GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0);
            if (ok[0] == 0) {
                error = "SDF shader error: " + GLES30.glGetShaderInfoLog(s);
                GLES30.glDeleteShader(s);
                return 0;
            }
            return s;
        }

        private float clamp(float v) {
            return Math.max(0f, Math.min(1f, v));
        }
    }

    private static final String VERTEX =
            "#version 300 es\n" +
            "in vec2 a_pos;\n" +
            "void main() { gl_Position = vec4(a_pos, 0.0, 1.0); }\n";

    private static final String FRAGMENT =
            "#version 300 es\n" +
            "precision highp float;\n" +
            "uniform float u_time;\n" +
            "uniform float u_level;\n" +
            "uniform float u_bass;\n" +
            "uniform float u_mid;\n" +
            "uniform float u_treble;\n" +
            "uniform float u_bands[32];\n" +
            "uniform vec2 u_resolution;\n" +
            "out vec4 fragColor;\n" +
            "float bandAt(float theta) {\n" +
            "  int i = int(clamp(floor((theta / 6.2831853 + 0.5) * 32.0), 0.0, 31.0));\n" +
            "  return u_bands[i];\n" +
            "}\n" +
            "float map(vec3 p) {\n" +
            "  float theta = atan(p.z, p.x);\n" +
            "  float b = bandAt(theta);\n" +
            "  float pulse = 0.08 + 0.22 * b + 0.18 * u_bass;\n" +
            "  float lump = 0.05 * sin(theta * 8.0 + u_time * 2.0) * b;\n" +
            "  float d = length(p) - (0.62 + pulse + lump + 0.12 * u_level);\n" +
            "  vec2 q = vec2(length(p.xz) - 1.42, p.y);\n" +
            "  float ring = length(q) - (0.045 + 0.09 * u_mid + 0.04 * u_treble);\n" +
            "  return min(d, ring);\n" +
            "}\n" +
            "vec3 normalAt(vec3 p) {\n" +
            "  vec2 e = vec2(0.0015, 0.0);\n" +
            "  return normalize(vec3(\n" +
            "    map(p + e.xyy) - map(p - e.xyy),\n" +
            "    map(p + e.yxy) - map(p - e.yxy),\n" +
            "    map(p + e.yyx) - map(p - e.yyx)));\n" +
            "}\n" +
            "void main() {\n" +
            "  vec2 uv = (gl_FragCoord.xy - 0.5 * u_resolution.xy) / u_resolution.y;\n" +
            "  float ang = u_time * 0.22;\n" +
            "  vec3 ro = vec3(sin(ang) * 3.4, 0.9 + 0.2 * u_bass, cos(ang) * 3.4);\n" +
            "  vec3 ta = vec3(0.0, 0.0, 0.0);\n" +
            "  vec3 f = normalize(ta - ro);\n" +
            "  vec3 r = normalize(cross(f, vec3(0.0, 1.0, 0.0)));\n" +
            "  vec3 u = cross(r, f);\n" +
            "  vec3 rd = normalize(f * 1.55 + r * uv.x + u * uv.y);\n" +
            "  float t = 0.0;\n" +
            "  bool hit = false;\n" +
            "  for (int i = 0; i < 72; i++) {\n" +
            "    float d = map(ro + rd * t);\n" +
            "    if (d < 0.0015) { hit = true; break; }\n" +
            "    t += d;\n" +
            "    if (t > 14.0) break;\n" +
            "  }\n" +
            "  vec3 col = vec3(0.015, 0.022, 0.04) + 0.05 * vec3(uv.y + 0.5, uv.x * 0.4, 0.6);\n" +
            "  if (hit) {\n" +
            "    vec3 p = ro + rd * t;\n" +
            "    vec3 n = normalAt(p);\n" +
            "    float diff = max(dot(n, normalize(vec3(0.6, 0.8, 0.3))), 0.0);\n" +
            "    float rim = pow(1.0 - max(dot(n, -rd), 0.0), 2.5);\n" +
            "    vec3 base = mix(vec3(0.08, 0.72, 0.64), vec3(0.45, 0.25, 0.85), u_treble);\n" +
            "    col = base * (0.18 + 0.82 * diff) + vec3(0.9, 0.65, 0.25) * rim * (0.35 + 0.65 * u_level);\n" +
            "    col *= exp(-0.08 * t);\n" +
            "  }\n" +
            "  col += vec3(0.95, 0.65, 0.25) * 0.08 * u_level * smoothstep(1.0, 0.0, length(uv));\n" +
            "  col = pow(max(col, 0.0), vec3(0.4545));\n" +
            "  fragColor = vec4(col, 1.0);\n" +
            "}\n";
}
