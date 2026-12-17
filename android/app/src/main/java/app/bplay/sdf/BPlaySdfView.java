package app.bplay.sdf;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.graphics.PorterDuff;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.opengl.GLES30;
import android.opengl.GLSurfaceView;
import android.opengl.GLUtils;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.text.TextPaint;
import android.text.TextUtils;
import android.util.Log;
import android.view.KeyEvent;
import android.view.MotionEvent;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

import javax.microedition.khronos.egl.EGLConfig;
import javax.microedition.khronos.opengles.GL10;

/**
 * Native OpenGL ES 3.0 Hardware-Instanced SDF UI Engine for BPlay.
 *
 * Uses a translucent MediaOverlay surface so the live libmpv SurfaceView
 * renders directly underneath on the Player view with zero extra copy and
 * 0 Hz GPU idle sleep when the OSC is hidden or static.
 */
public final class BPlaySdfView extends GLSurfaceView {
    private static final String TAG = "BPlaySDF";

    /** Host bridge: lets the app feed real data and take over actions. */
    public interface Listener {
        /** Return true when the host handled the component's onClick itself. */
        boolean onAction(String id, String action);
        /** Called when the SDF UI switches to another view. */
        void onNavigate(String viewId);
        /** Called when a slider/toggle/dropdown commits its new value. */
        void onBind(String bind, Object value);
        /** Called while dragging a slider (for live brightness/volume/seek preview). */
        default void onSliderDrag(String bind, Object value) {}
        /** Called when the user taps an empty area of the active view (e.g. toggle OSC). */
        default void onBlankTap(String viewId) {}
        /** Called when the user vertically drags a list view by +/- row steps. */
        default void onScroll(String viewId, int deltaRows) {}
        /** Called when the user drags the right-hand fast-scrollbar to a fraction (0..1). */
        default void onScrollTo(String viewId, float fraction) {}
        /** Called on player surface gestures when Gesture Player Controls are enabled. */
        default void onPlayerGesture(String kind, float delta, boolean commit) {}
        /** Called while holding & sliding on the Play button for Time-Scale shuttle. */
        default void onTimeScale(float rate, boolean ended) {}
        /** Called on long-press (~460 ms) of an interactive component. */
        default void onLongPress(String id) {}
        /** Called when any touch interacts with the active view (resets OSC auto-hide). */
        default void onUserInteraction() {}
        /** Called when the live video surface should fill screen or shrink into a pinned well. */
        default void onVideoWellChanged(boolean fullScreen, int leftPx, int topPx, int widthPx, int heightPx) {}
    }

    // Component types matching builder/runtime.js TYPE_ID
    private static final int TY_PANEL = 0, TY_BUTTON = 1, TY_TOGGLE = 2, TY_SLIDER = 3;
    private static final int TY_KNOB = 4, TY_METER = 5, TY_LABEL = 6, TY_INPUT = 7;
    private static final int TY_DROPDOWN = 8, TY_BLOB = 9, TY_PAD2D = 10, TY_CHART = 11;

    static final class Comp {
        String id, label, bind, navigate, transition, onClick;
        int type, matId, blendMode, shape;
        float x, y, w, h, r, glow, blend, fontSize, strokeWidth, opacity, fillAlpha, strokeAlpha, rimGlow, edgeSoft;
        float min, max, transitionDuration;
        float[] fillRgba = new float[]{0.12f, 0.16f, 0.22f, 1f};
        float[] strokeRgba = new float[]{0.2f, 0.88f, 0.78f, 1f};
        String align = "center";
        String[] options = new String[0];
        boolean hidden;
        boolean layoutHidden;
        boolean hideAboveLabel;
        boolean scrollable;
        float toggleAnim = 1f;
        // Solved viewport rect (logical units)
        float rx, ry, rw, rh, rr, rglow, rfs, rscale = 1f;
    }

    static final class ViewDef {
        String id, name;
        boolean entry;
        float bgAlpha = 1f;
        final List<Comp> components = new ArrayList<>();
    }

    private final SdfRenderer renderer;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    private void runOnGl(Runnable r) {
        if (Thread.currentThread() == renderer.glThread) {
            r.run();
        } else {
            queueEvent(r);
        }
    }

    /** Run multiple SDF updates atomically on the GL thread before the next frame draws. */
    public void batch(Runnable r) {
        if (Thread.currentThread() == renderer.glThread) {
            r.run();
            requestRender();
        } else {
            queueEvent(() -> {
                r.run();
                requestRender();
            });
        }
    }

    public BPlaySdfView(Context ctx) {
        super(ctx);
        setEGLContextClientVersion(3);
        setEGLConfigChooser(8, 8, 8, 8, 0, 0);
        getHolder().setFormat(PixelFormat.TRANSLUCENT);
        setZOrderMediaOverlay(true);
        setPreserveEGLContextOnPause(true);
        renderer = new SdfRenderer(ctx, this, mainHandler);
        setRenderer(renderer);
        setRenderMode(RENDERMODE_WHEN_DIRTY);
        setFocusable(true);
        setFocusableInTouchMode(false);
    }

    public void setListener(Listener listener) {
        renderer.setListener(listener);
    }

    public String getActiveViewId() {
        return renderer.getActiveViewId();
    }

    /** Real app state overriding the spec's default values. */
    public void setState(String key, Object value) {
        runOnGl(() -> {
            if (renderer.setState(key, value)) requestRender();
        });
    }

    /** Replace a component label with real data. */
    public void setLabel(String id, String label) {
        runOnGl(() -> {
            if (renderer.setLabel(id, label)) requestRender();
        });
    }

    /** Hide components that have no real data behind them. */
    public void setHidden(String id, boolean hidden) {
        runOnGl(() -> {
            if (renderer.setHidden(id, hidden)) requestRender();
        });
    }

    /** Recolour accent-sensitive components (Teal / Amber / Violet). */
    public void setAccent(String name) {
        runOnGl(() -> {
            if (renderer.setAccent(name)) requestRender();
        });
    }

    /** Highlight one button in a segmented toggle group using the active accent. */
    public void setActiveSegment(String activeId, String... groupIds) {
        runOnGl(() -> {
            if (renderer.setActiveSegment(activeId, groupIds)) requestRender();
        });
    }

    /** Independently highlight or dim a single toggle-style pill button. */
    public void setButtonActive(String id, boolean active) {
        runOnGl(() -> {
            if (renderer.setButtonActive(id, active)) requestRender();
        });
    }

    /** Lock or unlock player controls (when locked, only the Unlock pill is interactive). */
    public void setControlsLocked(boolean locked) {
        queueEvent(() -> {
            if (renderer.setControlsLocked(locked)) requestRender();
        });
    }

    /** Switch view immediately without an animation. */
    public void showView(String viewId) {
        queueEvent(() -> renderer.showView(viewId));
        requestRender();
    }

    /** Switch view with transition animation. */
    public void navigateTo(String viewId, String transition, float duration) {
        queueEvent(() -> renderer.navigateTo(viewId, transition, duration));
        requestRender();
    }

    /** Configure live libmpv video overlay state on the Player view. */
    public void setVideoOverlay(boolean realVideo, boolean frameReady) {
        queueEvent(() -> {
            if (renderer.setVideoOverlay(realVideo, frameReady)) requestRender();
        });
    }

    /** Show or hide the player on-screen controls over live video. */
    public void setOscVisible(boolean visible) {
        queueEvent(() -> {
            if (renderer.setOscVisible(visible)) requestRender();
        });
    }

    /** Provide safe system-bar / cutout insets in physical pixels. */
    public void setSystemInsets(int leftPx, int topPx, int rightPx, int bottomPx) {
        queueEvent(() -> {
            if (renderer.setSystemInsets(leftPx, topPx, rightPx, bottomPx)) requestRender();
        });
    }

    public void setSystemInsets(int topPx, int bottomPx) {
        setSystemInsets(0, topPx, 0, bottomPx);
    }

    /** Feed audio-only visualizer level (0..1) from Bend core/viz.bend. */
    public void setVizLevel(float level) {
        queueEvent(() -> {
            if (renderer.setVizLevel(level)) requestRender();
        });
    }

    /** Report list scroll metrics so the right-hand fast-scrollbar can draw and scrub cleanly. */
    public void setScrollMetrics(String viewId, int offset, int visible, int total, String bubbleHint) {
        runOnGl(() -> {
            if (renderer.setScrollMetrics(viewId, offset, visible, total, bubbleHint)) requestRender();
        });
    }

    /** Switch the active Settings tab (0=Gen, 1=Ctrl, 2=Vid, 3=Aud, 4=Sub, 5=Net). */
    public void setSettingsTab(int tab) {
        queueEvent(() -> {
            if (renderer.setSettingsTab(tab)) requestRender();
        });
    }

    /** Display or clear a brief centered player HUD pill (e.g. gesture seek/volume/brightness). */
    public void setPlayerHint(String text) {
        queueEvent(() -> {
            if (renderer.setPlayerHint(text)) requestRender();
        });
    }

    /** Hide all SDF overlays while the Activity is in Android Picture-in-Picture mode. */
    public void setPipMode(boolean pip) {
        queueEvent(() -> {
            if (renderer.setPipMode(pip)) requestRender();
        });
    }

    public boolean handleBack() {
        if (!"home".equals(renderer.getActiveViewId())) {
            queueEvent(() -> renderer.navigateTo("home", "slide_right", 0.28f));
            requestRender();
            return true;
        }
        return false;
    }

    @Override
    public boolean onHoverEvent(MotionEvent e) {
        final int act = e.getActionMasked();
        final float hx = e.getX();
        final float hy = e.getY();
        queueEvent(() -> {
            if (renderer.onHover(act, hx, hy)) requestRender();
        });
        return true;
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_DPAD_UP || keyCode == KeyEvent.KEYCODE_DPAD_DOWN
            || keyCode == KeyEvent.KEYCODE_DPAD_LEFT || keyCode == KeyEvent.KEYCODE_DPAD_RIGHT
            || keyCode == KeyEvent.KEYCODE_TAB
            || keyCode == KeyEvent.KEYCODE_DPAD_CENTER || keyCode == KeyEvent.KEYCODE_ENTER
            || keyCode == KeyEvent.KEYCODE_SPACE) {
            final int kc = keyCode;
            queueEvent(() -> {
                if (renderer.onKeyNav(kc)) requestRender();
            });
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    @Override
    public boolean onTouchEvent(MotionEvent e) {
        final int act = e.getActionMasked();
        final float tx = e.getX();
        final float ty = e.getY();
        queueEvent(() -> renderer.onTouch(act, tx, ty));
        requestRender();
        return true;
    }

    private static final class SdfRenderer implements GLSurfaceView.Renderer {
        private final Context ctx;
        private final GLSurfaceView host;
        private final Handler mainHandler;
        private Listener listener;

        private float specW = 412f, specH = 844f;
        private float[] bg0 = new float[]{0.055f, 0.067f, 0.086f, 1f};
        private float[] bg1 = new float[]{0.075f, 0.094f, 0.125f, 1f};
        private final List<ViewDef> views = new ArrayList<>();
        private final Map<String, ViewDef> viewMap = new HashMap<>();
        private final Map<String, Object> state = new HashMap<>();
        private volatile ViewDef activeView;

        private int surfW = 720, surfH = 1520;
        private float dpr = 2f;
        private float logicalW = 360f, logicalH = 760f;
        private float insetLeftPx = 0f, insetTopPx = 0f, insetRightPx = 0f, insetBottomPx = 0f;
        private boolean layoutDirty = true;
        private boolean textDirty = true;
        private boolean continuousMode = false;

        // Live video overlay, pinned well & scrollable settings state
        private boolean realVideoActive = false;
        private boolean videoFrameReady = false;
        private boolean oscVisible = true;
        private boolean controlsLocked = false;
        private boolean pipMode = false;
        private String playerHintText = "";
        // Gesture player mode & hold-Play time-scale shuttle
        private int playerGestureMode = 0; // 0=none, 1=seek, 2=brightness, 3=volume
        private float gestureAccumX = 0f, gestureAccumY = 0f;
        private long lastBlankTapMs = 0L;
        private float lastBlankTapX = 0f;
        private Runnable pendingBlankTap = null;
        private boolean timeScaleActive = false;
        private float timeScaleStartX = 0f;
        private float timeScaleRate = 1.0f;
        private Runnable pendingTimeScale = null;
        private float vizLevel = 0.25f;
        private float holeX0 = 0f, holeY0 = 0f, holeX1 = 0f, holeY1 = 0f;
        private float clipX0 = 0f, clipY0 = 0f, clipX1 = 0f, clipY1 = 0f;
        private float settingsScrollY = 0f, settingsMaxScroll = 0f;
        private float settingsOverscrollY = 0f, settingsOverscrollVel = 0f;
        // Carousel smooth sub-row offset, item-settle spring & rubber-band rebound
        volatile Thread glThread = null;
        private float listOffsetPx = 0f;
        private float listSpringVel = 0f;
        private boolean listSettling = false;
        private int pendingScrollSteps = 0;
        private String listOffsetViewId = "";
        private final float[] listClipRect = new float[4];
        private final float[] feelScratch = new float[5];
        private int settingsTab = 0; // 0=General, 1=Video, 2=Audio, 3=Subtitles, 4=Network
        private final Map<String, int[]> scrollMetrics = new HashMap<>();
        private final Map<String, String> scrollHints = new HashMap<>();
        private boolean draggingScrollbar = false;
        private float sbTrackX = 0f, sbTrackTop = 0f, sbTrackBot = 0f, sbThumbH = 28f;
        private float sbFrac = 0f;
        private boolean sbActive = false;
        // Weighted fling inertia & multi-fling velocity stacking
        private float prevMoveLy = 0f;
        private long lastMoveNs = 0L;
        private float dragVelY = 0f;
        private float flingVelY = 0f;
        private float preTouchFlingVelY = 0f;
        private float flingCarryPx = 0f;
        private String flingViewId = "";
        private int flingBoostStreak = 0;
        private long lastFlingUpNs = 0L;
        private float lastFlingDir = 0f;
        private boolean caughtFling = false;
        private boolean lastWellFull = true;
        private int lastWellL = 0, lastWellT = 0, lastWellW = 0, lastWellH = 0;

        // Touch, hover, keyboard-focus, scroll & long-press tracking
        private Comp pressedComp = null;
        private Comp hoveredComp = null;
        private Comp focusedComp = null;
        private Comp dragSlider = null;
        private float downLx = 0f, downLy = 0f;
        private float scrollAccumY = 0f;
        private boolean isScrolling = false;
        private boolean longPressFired = false;
        private Runnable pendingLongPress = null;
        private int touchSeq = 0;

        // View transition state
        private boolean transActive = false;
        private String transToId = null;
        private String transType = "slide_left";
        private float transDur = 0.30f;
        private float transElapsed = 0f;
        private boolean transSwitched = false;

        // Live timing & telemetry
        private long lastNs = 0L;
        private float timeSec = 0f;
        private long framesDrawn = 0L;
        private String lastAccent = "Teal";
        private double cpuSumMs = 0.0, gpuSumMs = 0.0;
        private int perfSamples = 0;
        private float gpuMaxMs = 0f;

        // GLES 3.0 objects
        private int progBg, progInst, progVideo, progText;
        private int compTex, textTex;
        private final FloatBuffer texBuf;
        private final float[] texArr = new float[64 * 8 * 4];
        private Bitmap textBmp;
        private Canvas textCanvas;
        private final TextPaint txtPaint = new TextPaint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
        private final Paint iconFillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint iconStrokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Paint fadePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path iconPath = new Path();
        private final RectF iconRect = new RectF();

        // Cached uniform locations
        private int uBgSize, uBgRes, uBg0, uBg1, uBgAlpha, uBgHole;
        private int uInstTex, uInstSize, uInstRes, uInstT, uInstBase;
        private int uVidSize, uVidT, uVidProg, uVidBri, uVidHdr, uVidAnime, uVidLetterbox;
        private int uTxtTex, uTxtOffsetScaleAlpha;

        SdfRenderer(Context ctx, GLSurfaceView host, Handler mainHandler) {
            this.ctx = ctx;
            this.host = host;
            this.mainHandler = mainHandler;
            this.dpr = Math.max(1f, Math.min(2.5f, ctx.getResources().getDisplayMetrics().density));
            ByteBuffer bb = ByteBuffer.allocateDirect(texArr.length * 4).order(ByteOrder.nativeOrder());
            this.texBuf = bb.asFloatBuffer();
            loadSpec();
        }

        String getActiveViewId() {
            ViewDef v = activeView;
            return v != null ? v.id : "home";
        }

        void setListener(Listener l) {
            this.listener = l;
        }

        boolean setState(String key, Object value) {
            if (key == null || key.isEmpty()) return false;
            Object prev = state.get(key);
            if (Objects.equals(prev, value)) return false;
            if (value == null) state.remove(key);
            else state.put(key, value);
            if (("gesturePlayer".equals(key) || "showPlayerChips".equals(key))
                && activeView != null && "player".equals(activeView.id)) {
                layoutDirty = true;
            }
            textDirty = true;
            updateContinuousMode();
            return true;
        }

        boolean setLabel(String id, String label) {
            boolean changed = false;
            for (ViewDef v : views) {
                for (Comp c : v.components) {
                    if (id.equals(c.id)) {
                        String next = label != null ? label : "";
                        if (!next.equals(c.label)) {
                            c.label = next;
                            textDirty = true;
                            changed = true;
                        }
                    }
                }
            }
            return changed;
        }

        boolean setHidden(String id, boolean hidden) {
            boolean changed = false;
            for (ViewDef v : views) {
                for (Comp c : v.components) {
                    if (id.equals(c.id) && c.hidden != hidden) {
                        c.hidden = hidden;
                        layoutDirty = true;
                        textDirty = true;
                        changed = true;
                    }
                }
            }
            return changed;
        }

        boolean setAccent(String name) {
            if (name == null || name.equals(lastAccent)) return false;
            applyAccent(name);
            return true;
        }

        boolean setActiveSegment(String activeId, String... groupIds) {
            if (groupIds == null || groupIds.length == 0) return false;
            float[] pri, fill;
            if ("Amber".equals(lastAccent)) {
                pri = parseColor("#ffc65c"); fill = parseColor("#8c5c12");
            } else if ("Violet".equals(lastAccent)) {
                pri = parseColor("#b49bff"); fill = parseColor("#533b9e");
            } else {
                pri = parseColor("#35e0c8"); fill = parseColor("#136f63");
            }
            float[] offFill = parseColor("#161c24");
            float[] offStroke = parseColor("#2f3d4d");
            boolean changed = false;
            for (ViewDef v : views) {
                for (Comp c : v.components) {
                    for (String gid : groupIds) {
                        if (gid != null && gid.equals(c.id)) {
                            boolean on = gid.equals(activeId);
                            float[] nf = on ? fill : offFill;
                            float[] ns = on ? pri : offStroke;
                            float ng = on ? 3f : 1f;
                            if (!sameRgb(c.fillRgba, nf) || !sameRgb(c.strokeRgba, ns) || Math.abs(c.glow - ng) > 0.05f) {
                                c.fillRgba = nf.clone();
                                c.strokeRgba = ns.clone();
                                c.glow = ng;
                                c.rglow = ng * c.rscale;
                                changed = true;
                            }
                        }
                    }
                }
            }
            return changed;
        }

        boolean setButtonActive(String id, boolean active) {
            if (id == null) return false;
            float[] pri, fill;
            if ("Amber".equals(lastAccent)) {
                pri = parseColor("#ffc65c"); fill = parseColor("#8c5c12");
            } else if ("Violet".equals(lastAccent)) {
                pri = parseColor("#b49bff"); fill = parseColor("#533b9e");
            } else {
                pri = parseColor("#35e0c8"); fill = parseColor("#136f63");
            }
            float[] nf = active ? fill : parseColor("#161c24");
            float[] ns = active ? pri : parseColor("#2f3d4d");
            float ng = active ? 2.5f : 1f;
            boolean changed = false;
            for (ViewDef v : views) {
                for (Comp c : v.components) {
                    if (id.equals(c.id)) {
                        if (!sameRgb(c.fillRgba, nf) || !sameRgb(c.strokeRgba, ns) || Math.abs(c.glow - ng) > 0.05f) {
                            c.fillRgba = nf.clone();
                            c.strokeRgba = ns.clone();
                            c.glow = ng;
                            c.rglow = ng * c.rscale;
                            changed = true;
                        }
                    }
                }
            }
            return changed;
        }

        boolean setControlsLocked(boolean locked) {
            if (this.controlsLocked == locked) return false;
            this.controlsLocked = locked;
            pressedComp = null;
            dragSlider = null;
            cancelLongPress();
            layoutDirty = true;
            textDirty = true;
            updateContinuousMode();
            return true;
        }

        boolean setSettingsTab(int tab) {
            int clamped = Math.max(0, Math.min(5, tab));
            String[] ids = new String[]{"s_tab_gen", "s_tab_ctrl", "s_tab_vid", "s_tab_aud", "s_tab_sub", "s_tab_net"};
            boolean segChanged = setActiveSegment(ids[clamped], ids);
            if (this.settingsTab == clamped && !segChanged) return false;
            this.settingsTab = clamped;
            this.settingsScrollY = 0f;
            this.settingsOverscrollY = 0f;
            this.settingsOverscrollVel = 0f;
            this.flingVelY = 0f;
            this.flingCarryPx = 0f;
            this.listOffsetPx = 0f;
            this.listSpringVel = 0f;
            this.listSettling = false;
            this.pendingScrollSteps = 0;
            layoutDirty = true;
            textDirty = true;
            return true;
        }

        boolean setPlayerHint(String text) {
            String next = text != null ? text : "";
            if (next.equals(playerHintText)) return false;
            playerHintText = next;
            textDirty = true;
            return true;
        }

        boolean setPipMode(boolean pip) {
            if (this.pipMode == pip) return false;
            this.pipMode = pip;
            textDirty = true;
            return true;
        }

        boolean setVideoOverlay(boolean realVideo, boolean frameReady) {
            boolean realChanged = this.realVideoActive != realVideo;
            if (!realChanged && this.videoFrameReady == frameReady) return false;
            this.realVideoActive = realVideo;
            this.videoFrameReady = frameReady;
            if (realChanged && activeView != null && "settings".equals(activeView.id)) {
                layoutDirty = true;
                textDirty = true;
            }
            updateContinuousMode();
            return true;
        }

        boolean setOscVisible(boolean visible) {
            if (this.oscVisible == visible) return false;
            this.oscVisible = visible;
            if (!visible) {
                pressedComp = null;
                dragSlider = null;
                cancelLongPress();
                cancelTimeScale();
            }
            textDirty = true;
            updateContinuousMode();
            return true;
        }

        boolean setSystemInsets(int leftPx, int topPx, int rightPx, int bottomPx) {
            float l = Math.max(0f, leftPx);
            float t = Math.max(0f, topPx);
            float r = Math.max(0f, rightPx);
            float b = Math.max(0f, bottomPx);
            if (Math.abs(l - insetLeftPx) < 1f && Math.abs(t - insetTopPx) < 1f
                && Math.abs(r - insetRightPx) < 1f && Math.abs(b - insetBottomPx) < 1f) return false;
            insetLeftPx = l;
            insetTopPx = t;
            insetRightPx = r;
            insetBottomPx = b;
            layoutDirty = true;
            textDirty = true;
            return true;
        }

        boolean setVizLevel(float level) {
            float clamped = Math.max(0f, Math.min(1f, level));
            if (Math.abs(clamped - vizLevel) > 0.005f) {
                vizLevel = clamped;
                return !realVideoActive;
            }
            return false;
        }

        boolean setScrollMetrics(String viewId, int offset, int visible, int total, String bubbleHint) {
            if (viewId == null) return false;
            int[] prev = scrollMetrics.get(viewId);
            int prevOffset = prev != null ? prev[0] : offset;
            int clampedOffset = Math.max(0, offset);
            String hint = bubbleHint != null ? bubbleHint : "";
            String prevHint = scrollHints.get(viewId);
            boolean metricsSame = prev != null && prev[0] == clampedOffset && prev[1] == visible && prev[2] == total && hint.equals(prevHint);
            scrollMetrics.put(viewId, new int[]{clampedOffset, Math.max(1, visible), Math.max(0, total)});
            scrollHints.put(viewId, hint);

            // Atomically wrap listOffsetPx in lockstep with the newly applied row labels
            // so a row crossing the top/bottom snap boundary never flashes wrong text for 1 frame.
            if (viewId.equals(listOffsetViewId) && (pendingScrollSteps != 0 || isScrolling || Math.abs(flingVelY) > 18f || listSettling)) {
                int applied = clampedOffset - prevOffset;
                if (applied != 0) {
                    float pitch = listRowPitch(viewId);
                    listOffsetPx += applied * pitch;
                    if (pendingScrollSteps != 0) {
                        int rem = pendingScrollSteps - applied;
                        pendingScrollSteps = (Integer.signum(rem) == Integer.signum(pendingScrollSteps)) ? rem : 0;
                    }
                    textDirty = true;
                    return true;
                } else if (pendingScrollSteps != 0) {
                    pendingScrollSteps = 0;
                }
            }
            if (metricsSame) return false;
            if (activeView != null && viewId.equals(activeView.id)) {
                textDirty = true;
                return true;
            }
            return false;
        }

        private void refreshScrollbarGeometry(String vid) {
            sbActive = false;
            if (activeView == null || vid == null) return;
            if ("settings".equals(vid)) {
                if (settingsMaxScroll > 0.5f && clipY1 > clipY0 + 30f) {
                    float vpH = clipY1 - clipY0;
                    sbTrackX = Math.min(logicalW - 8f, clipX1 - 6.5f);
                    sbTrackTop = clipY0 + 6f;
                    sbTrackBot = clipY1 - 6f;
                    float visFrac = vpH / Math.max(1f, vpH + settingsMaxScroll);
                    float span = Math.max(1f, sbTrackBot - sbTrackTop);
                    sbThumbH = Math.max(28f, Math.min(span * 0.72f, span * visFrac));
                    sbFrac = Math.max(0f, Math.min(1f, settingsScrollY / settingsMaxScroll));
                    sbActive = true;
                }
                return;
            }
            int[] m = scrollMetrics.get(vid);
            if (m == null || m[2] <= m[1]) return;
            String panelId = "browser".equals(vid) ? "b_list"
                : "shares".equals(vid) ? "n_list"
                : "library".equals(vid) ? "l_card"
                : "home".equals(vid) ? "h_lib_card" : null;
            if (panelId == null) return;
            Comp card = null;
            for (Comp c : activeView.components) {
                if (panelId.equals(c.id)) { card = c; break; }
            }
            if (card == null || card.hidden || card.layoutHidden || card.rh < 60f) return;
            float sc = card.rscale;
            float topPad = "home".equals(vid) ? 38f * sc : 28f * sc;
            float botPad = "home".equals(vid) ? 32f * sc : 24f * sc;
            if (card.rh - topPad - botPad < 36f) return;
            sbTrackX = card.rx + card.rw - 6.5f;
            sbTrackTop = card.ry + topPad;
            sbTrackBot = card.ry + card.rh - botPad;
            float span = Math.max(1f, sbTrackBot - sbTrackTop);
            float visFrac = m[1] / (float) Math.max(1, m[2]);
            sbThumbH = Math.max(28f, Math.min(span * 0.72f, span * visFrac));
            int maxOff = Math.max(1, m[2] - m[1]);
            sbFrac = Math.max(0f, Math.min(1f, m[0] / (float) maxOff));
            sbActive = true;
        }

        private void applyScrollbarDrag(String vid, float ly) {
            if (!sbActive) return;
            float travel = Math.max(1f, (sbTrackBot - sbTrackTop) - sbThumbH);
            float frac = Math.max(0f, Math.min(1f, (ly - (sbTrackTop + sbThumbH * 0.5f)) / travel));
            sbFrac = frac;
            if ("settings".equals(vid) && settingsMaxScroll > 0.5f) {
                float nextScroll = frac * settingsMaxScroll;
                if (Math.abs(nextScroll - settingsScrollY) > 0.25f) {
                    settingsScrollY = nextScroll;
                    layoutDirty = true;
                }
                textDirty = true;
            } else if (listener != null) {
                textDirty = true;
                listener.onScrollTo(vid, frac);
            }
        }

        void showView(String viewId) {
            transActive = false;
            switchViewImmediate(viewId);
            if (listener != null) listener.onNavigate(viewId);
            updateContinuousMode();
            host.requestRender();
        }

        private void loadSpec() {
            try (InputStream is = ctx.getAssets().open("bplay.sdfui.json")) {
                ByteArrayOutputStream baos = new ByteArrayOutputStream();
                byte[] buf = new byte[4096];
                int n;
                while ((n = is.read(buf)) >= 0) baos.write(buf, 0, n);
                byte[] bytes = baos.toByteArray();
                JSONObject root = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
                specW = (float) root.optDouble("width", 412.0);
                specH = (float) root.optDouble("height", 844.0);
                JSONObject th = root.optJSONObject("theme");
                if (th != null) {
                    bg0 = parseColor(th.optString("bg0", "#0e1116"));
                    bg1 = parseColor(th.optString("bg1", "#131820"));
                }
                JSONObject stObj = root.optJSONObject("state");
                if (stObj != null) {
                    Iterator<String> it = stObj.keys();
                    while (it.hasNext()) {
                        String k = it.next();
                        state.put(k, stObj.get(k));
                    }
                }
                JSONArray vs = root.optJSONArray("views");
                if (vs != null) {
                    for (int i = 0; i < vs.length(); i++) {
                        JSONObject vo = vs.getJSONObject(i);
                        ViewDef v = new ViewDef();
                        v.id = vo.getString("id");
                        v.name = vo.optString("name", v.id);
                        v.entry = vo.optBoolean("entry", i == 0);
                        v.bgAlpha = (float) vo.optDouble("bgAlpha", 1.0);
                        JSONArray cs = vo.optJSONArray("components");
                        if (cs != null) {
                            for (int j = 0; j < cs.length(); j++) {
                                v.components.add(parseComp(cs.getJSONObject(j)));
                            }
                        }
                        views.add(v);
                        viewMap.put(v.id, v);
                    }
                }
                String initV = root.optString("activeViewId", "home");
                activeView = viewMap.containsKey(initV) ? viewMap.get(initV) : (views.isEmpty() ? null : views.get(0));
            } catch (Exception e) {
                Log.e(TAG, "Failed to load bplay.sdfui.json", e);
            }
        }

        private Comp parseComp(JSONObject o) {
            Comp c = new Comp();
            c.id = o.optString("id", "c");
            c.type = typeOf(o.optString("type", "panel"));
            c.x = (float) o.optDouble("x", 0);
            c.y = (float) o.optDouble("y", 0);
            c.w = (float) o.optDouble("w", 100);
            c.h = (float) o.optDouble("h", 40);
            c.r = (float) o.optDouble("r", c.type == TY_PANEL ? 14 : 10);
            c.label = o.optString("label", "");
            c.fillRgba = parseColor(o.optString("color", "#161c24"));
            c.strokeRgba = parseColor(o.optString("stroke", "#2a3542"));
            c.glow = (float) o.optDouble("glow", 2);
            c.blend = (float) o.optDouble("blend", 0);
            c.bind = o.optString("bind", "");
            c.navigate = o.optString("navigate", "");
            c.transition = o.optString("transition", "slide_left");
            c.transitionDuration = (float) o.optDouble("transitionDuration", 0.30);
            c.onClick = o.optString("onClick", "");
            c.fontSize = (float) o.optDouble("fontSize", c.type == TY_LABEL ? 15 : 13);
            c.align = o.optString("align", "center");
            c.min = (float) o.optDouble("min", 0);
            c.max = (float) o.optDouble("max", 1);
            c.strokeWidth = (float) o.optDouble("strokeWidth", 1.2);
            c.opacity = (float) o.optDouble("opacity", 1.0);
            c.fillAlpha = (float) o.optDouble("fillAlpha", 1.0);
            c.strokeAlpha = (float) o.optDouble("strokeAlpha", 1.0);
            c.rimGlow = (float) o.optDouble("rimGlow", 0.25);
            c.edgeSoft = (float) o.optDouble("edgeSoft", 0.5);
            c.matId = matOf(o.optString("material", "matte"));
            c.hidden = o.optBoolean("hidden", false);
            JSONArray opts = o.optJSONArray("options");
            if (opts != null) {
                c.options = new String[opts.length()];
                for (int i = 0; i < opts.length(); i++) c.options[i] = opts.optString(i, "");
            }
            if (c.type == TY_TOGGLE) c.toggleAnim = getBool(c.bind, true) ? 1f : 0f;
            return c;
        }

        private static int typeOf(String s) {
            switch (s) {
                case "panel": return TY_PANEL;
                case "button": return TY_BUTTON;
                case "toggle": return TY_TOGGLE;
                case "slider": return TY_SLIDER;
                case "knob": return TY_KNOB;
                case "meter": return TY_METER;
                case "label": return TY_LABEL;
                case "input": return TY_INPUT;
                case "dropdown": return TY_DROPDOWN;
                case "blob": return TY_BLOB;
                case "pad2d": return TY_PAD2D;
                case "chart": return TY_CHART;
                default: return TY_PANEL;
            }
        }

        private static int matOf(String s) {
            switch (s) {
                case "glass": return 1;
                case "neon": return 2;
                case "liquid": return 3;
                case "hologram": return 4;
                default: return 0;
            }
        }

        private static float[] parseColor(String hex) {
            try {
                int c = Color.parseColor(hex);
                return new float[]{Color.red(c) / 255f, Color.green(c) / 255f, Color.blue(c) / 255f, Color.alpha(c) / 255f};
            } catch (Exception ignored) {
                return new float[]{0.12f, 0.16f, 0.22f, 1f};
            }
        }

        private float getNum(String key, float def) {
            if (key == null || key.isEmpty()) return def;
            Object v = state.get(key);
            if (v instanceof Number) return ((Number) v).floatValue();
            if (v instanceof Boolean) return ((Boolean) v) ? 1f : 0f;
            return def;
        }

        private boolean getBool(String key, boolean def) {
            if (key == null || key.isEmpty()) return def;
            Object v = state.get(key);
            if (v instanceof Boolean) return (Boolean) v;
            if (v instanceof Number) return ((Number) v).floatValue() > 0.5f;
            return def;
        }

        private String getStr(String key, String def) {
            if (key == null || key.isEmpty()) return def;
            Object v = state.get(key);
            return v != null ? String.valueOf(v) : def;
        }

        private String formatTemplate(String s) {
            if (s == null || !s.contains("{{")) return s == null ? "" : s;
            StringBuilder out = new StringBuilder(s.length() + 16);
            int p = 0;
            while (p < s.length()) {
                int a = s.indexOf("{{", p);
                if (a < 0) { out.append(s, p, s.length()); break; }
                out.append(s, p, a);
                int b = s.indexOf("}}", a + 2);
                if (b < 0) { out.append(s, a, s.length()); break; }
                String key = s.substring(a + 2, b).trim();
                out.append(getStr(key, ""));
                p = b + 2;
            }
            return out.toString();
        }

        private void applyAccent(String name) {
            if (name == null || name.equals(lastAccent)) return;
            float[] pri, fill;
            if ("Amber".equals(name)) {
                pri = parseColor("#ffc65c"); fill = parseColor("#8c5c12");
            } else if ("Violet".equals(name)) {
                pri = parseColor("#b49bff"); fill = parseColor("#533b9e");
            } else {
                pri = parseColor("#35e0c8"); fill = parseColor("#136f63");
            }
            float[] tealP = parseColor("#35e0c8"), amberP = parseColor("#ffc65c"), violetP = parseColor("#b49bff");
            float[] tealF = parseColor("#136f63"), amberF = parseColor("#8c5c12"), violetF = parseColor("#533b9e");
            for (ViewDef v : views) {
                for (Comp c : v.components) {
                    if (!"p_vol".equals(c.id) && !"p_bri".equals(c.id) && !"s_sw_hdr".equals(c.id) && !"s_sl_aud".equals(c.id)) {
                        if (sameRgb(c.fillRgba, tealP) || sameRgb(c.fillRgba, amberP) || sameRgb(c.fillRgba, violetP)) {
                            c.fillRgba = pri.clone();
                        }
                        if (sameRgb(c.fillRgba, tealF) || sameRgb(c.fillRgba, amberF) || sameRgb(c.fillRgba, violetF)) {
                            c.fillRgba = fill.clone();
                        }
                    }
                    if (sameRgb(c.strokeRgba, tealP) || sameRgb(c.strokeRgba, amberP) || sameRgb(c.strokeRgba, violetP)) {
                        c.strokeRgba = pri.clone();
                    }
                }
            }
            lastAccent = name;
            textDirty = true;
        }

        private static boolean sameRgb(float[] a, float[] b) {
            return Math.abs(a[0] - b[0]) < 0.03f && Math.abs(a[1] - b[1]) < 0.03f && Math.abs(a[2] - b[2]) < 0.03f;
        }

        void navigateTo(String viewId, String transition, float dur) {
            if (!viewMap.containsKey(viewId)) return;
            if (activeView != null && viewId.equals(activeView.id)) return;
            if (listener != null) listener.onNavigate(viewId);
            transActive = true;
            transToId = viewId;
            transType = transition != null ? transition : "slide_left";
            transDur = Math.max(0.12f, Math.min(0.6f, dur));
            transElapsed = 0f;
            transSwitched = false;
            lastNs = SystemClock.elapsedRealtimeNanos();
            setContinuous(true);
        }

        private void switchViewImmediate(String viewId) {
            ViewDef next = viewMap.get(viewId);
            if (next == null) return;
            activeView = next;
            pressedComp = null;
            hoveredComp = null;
            focusedComp = null;
            dragSlider = null;
            listOffsetPx = 0f;
            listSpringVel = 0f;
            listSettling = false;
            pendingScrollSteps = 0;
            listOffsetViewId = "";
            settingsOverscrollY = 0f;
            settingsOverscrollVel = 0f;
            cancelLongPress();
            layoutDirty = true;
            textDirty = true;
        }

        private boolean runOnClick(Comp c) {
            if (listener != null && listener.onAction(c.id, c.onClick != null ? c.onClick : "")) {
                textDirty = true;
                return true;
            }
            if (c.onClick == null || c.onClick.isEmpty()) return false;
            String[] stmts = c.onClick.split(";");
            for (String raw : stmts) {
                String st = raw.trim();
                if (st.isEmpty()) continue;
                if (st.equals("state.playing = !state.playing")) {
                    state.put("playing", !getBool("playing", true));
                } else if (st.startsWith("state.playLbl = state.playing")) {
                    state.put("playLbl", getBool("playing", true) ? "PAUSE" : "PLAY");
                } else if (st.contains("state.progress - 0.05")) {
                    state.put("progress", Math.max(0f, getNum("progress", 0.0f) - 0.05f));
                } else if (st.contains("state.progress + 0.05")) {
                    state.put("progress", Math.min(1f, getNum("progress", 0.0f) + 0.05f));
                } else if (st.startsWith("state.")) {
                    int eq = st.indexOf('=');
                    if (eq > 6) {
                        String key = st.substring(6, eq).trim();
                        String rhs = st.substring(eq + 1).trim();
                        if ("true".equals(rhs)) state.put(key, Boolean.TRUE);
                        else if ("false".equals(rhs)) state.put(key, Boolean.FALSE);
                        else if ((rhs.startsWith("'") && rhs.endsWith("'")) || (rhs.startsWith("\"") && rhs.endsWith("\""))) {
                            state.put(key, rhs.substring(1, rhs.length() - 1));
                        } else {
                            try { state.put(key, Float.parseFloat(rhs)); } catch (Exception ignored) {}
                        }
                    }
                }
            }
            textDirty = true;
            return false;
        }

        private void place(Comp c, float x, float y, float w, float h, float scale, float fontSize) {
            if (c == null) return;
            c.layoutHidden = false;
            c.rx = x;
            c.ry = y;
            c.rw = Math.max(4f, w);
            c.rh = Math.max(4f, h);
            c.rscale = scale;
            c.rr = Math.min(c.r * scale, Math.min(c.rw, c.rh) * 0.48f);
            c.rglow = c.glow * scale;
            c.rfs = fontSize;
        }

        private Map<String, Comp> indexById(ViewDef v) {
            Map<String, Comp> m = new HashMap<>(v.components.size() * 2);
            for (Comp c : v.components) m.put(c.id, c);
            return m;
        }

        private void notifyVideoWell() {
            if (listener == null) return;
            boolean hasHole = holeX1 > holeX0 && holeY1 > holeY0;
            if (!hasHole) {
                if (!lastWellFull) {
                    lastWellFull = true;
                    lastWellL = 0; lastWellT = 0; lastWellW = 0; lastWellH = 0;
                    listener.onVideoWellChanged(true, 0, 0, 0, 0);
                }
                return;
            }
            float sx = surfW / Math.max(1f, logicalW);
            float sy = surfH / Math.max(1f, logicalH);
            int l = Math.round(holeX0 * sx);
            int t = Math.round(holeY0 * sy);
            int w = Math.max(2, Math.round((holeX1 - holeX0) * sx));
            int h = Math.max(2, Math.round((holeY1 - holeY0) * sy));
            if (lastWellFull || Math.abs(l - lastWellL) > 1 || Math.abs(t - lastWellT) > 1
                || Math.abs(w - lastWellW) > 1 || Math.abs(h - lastWellH) > 1) {
                lastWellFull = false;
                lastWellL = l; lastWellT = t; lastWellW = w; lastWellH = h;
                listener.onVideoWellChanged(false, l, t, w, h);
            }
        }

        private void solveLayout() {
            if (activeView == null) return;
            for (Comp c : activeView.components) {
                c.layoutHidden = false;
                c.hideAboveLabel = false;
                c.scrollable = false;
            }
            holeX0 = holeY0 = holeX1 = holeY1 = 0f;
            clipX0 = clipY0 = clipX1 = clipY1 = 0f;
            settingsMaxScroll = 0f;

            float safeLeft = insetLeftPx / Math.max(1f, dpr);
            float safeTop = insetTopPx / Math.max(1f, dpr);
            float safeRight = insetRightPx / Math.max(1f, dpr);
            float safeBottom = insetBottomPx / Math.max(1f, dpr);
            boolean landscape = logicalW > logicalH;

            if (landscape) {
                if ("player".equals(activeView.id)) {
                    solveLandscapePlayerLayout(safeLeft, safeTop, safeRight, safeBottom);
                } else if ("settings".equals(activeView.id)) {
                    solveLandscapeSettingsLayout(safeLeft, safeTop, safeRight, safeBottom, realVideoActive);
                } else {
                    solveLandscapeMenuLayout(safeLeft, safeTop, safeRight, safeBottom);
                }
                layoutDirty = false;
                notifyVideoWell();
                return;
            }

            if ("settings".equals(activeView.id)) {
                solvePortraitSettingsLayout(safeLeft, safeTop, safeRight, safeBottom, realVideoActive);
                layoutDirty = false;
                notifyVideoWell();
                return;
            }

            float availW = Math.max(200f, logicalW - safeLeft - safeRight);
            float availH = Math.max(200f, logicalH - safeTop - safeBottom);
            float sx = availW / Math.max(1f, specW);
            float sy = availH / Math.max(1f, specH);
            float sc = Math.min(sx, sy);
            for (Comp c : activeView.components) {
                c.rx = safeLeft + c.x * sx;
                c.ry = safeTop + c.y * sy;
                c.rw = c.w * sx;
                c.rh = c.h * sy;
                c.rscale = sc;
                c.rr = c.r * sc;
                c.rglow = c.glow * sc;
                c.rfs = c.fontSize * sc;
                if ("settings".equals(activeView.id) && c.id != null && c.id.startsWith("s_zm_")) {
                    c.layoutHidden = true;
                }
            }
            if ("player".equals(activeView.id)) {
                applyPortraitPlayerGestureLayout(safeLeft, safeRight, safeBottom, sc);
                layoutPlayerChips(indexById(activeView), sc);
                applyPlayerLockLayout(safeLeft, safeRight, safeBottom, sc);
            }
            layoutDirty = false;
            notifyVideoWell();
        }

        private void layoutPlayerChips(Map<String, Comp> m, float sc) {
            String[] ids = new String[]{"p_chip_3d", "p_chip_3df", "p_chip_asp", "p_chip_hdr", "p_chip_hw"};
            boolean show = getBool("showPlayerChips", true);
            Comp dock = m.get("p_osc_dock");
            if (!show || dock == null) {
                for (String id : ids) {
                    Comp c = m.get(id);
                    if (c != null) c.layoutHidden = true;
                }
                return;
            }
            java.util.List<Comp> visible = new java.util.ArrayList<>();
            for (String id : ids) {
                Comp c = m.get(id);
                if (c == null) continue;
                if (c.hidden || c.label == null || c.label.isEmpty()) {
                    c.layoutHidden = true;
                } else {
                    visible.add(c);
                }
            }
            if (visible.isEmpty()) return;
            float chipH = 25f * sc;
            float chipY = dock.ry - chipH - 6f * sc;
            float gap = 5f * sc;
            float[] widths = new float[visible.size()];
            float totalW = 0f;
            for (int i = 0; i < visible.size(); i++) {
                String lbl = visible.get(i).label;
                widths[i] = Math.max(44f * sc, (lbl.length() * 6.6f + 16f) * sc);
                totalW += widths[i];
            }
            totalW += gap * (visible.size() - 1);
            float maxW = Math.max(120f, dock.rw - 8f);
            if (totalW > maxW) {
                float shrink = (maxW - gap * (visible.size() - 1)) / Math.max(1f, totalW - gap * (visible.size() - 1));
                totalW = gap * (visible.size() - 1);
                for (int i = 0; i < widths.length; i++) {
                    widths[i] *= shrink;
                    totalW += widths[i];
                }
            }
            float cx = dock.rx + (dock.rw - totalW) * 0.5f;
            for (int i = 0; i < visible.size(); i++) {
                Comp c = visible.get(i);
                c.layoutHidden = false;
                place(c, cx, chipY, widths[i], chipH, sc * 0.92f, 10.0f * sc);
                cx += widths[i] + gap;
            }
        }

        private void applyPortraitPlayerGestureLayout(float safeLeft, float safeRight, float safeBottom, float sc) {
            if (!getBool("gesturePlayer", true)) return;
            Map<String, Comp> m = indexById(activeView);
            Comp vol = m.get("p_vol");
            Comp bri = m.get("p_bri");
            if (vol != null) vol.layoutHidden = true;
            if (bri != null) bri.layoutHidden = true;
            // Compact sleek dock like the non-SDF Compose player (no vol/bright slider row)
            Comp dock = m.get("p_osc_dock");
            if (dock != null) {
                float availW = Math.max(220f, logicalW - safeLeft - safeRight);
                float dockW = availW - 18f;
                float x0 = safeLeft + 9f;
                float dockH = 164f * sc;
                float dockY = logicalH - safeBottom - dockH - 8f;
                place(dock, x0, dockY, dockW, dockH, sc, 10f * sc);
                float pad = 10f * sc;
                float innerW = dockW - 2f * pad;
                place(m.get("p_seek"), x0 + pad, dockY + 10f * sc, innerW, 30f * sc, sc, 10f * sc);
                float r2Y = dockY + 50f * sc;
                float r2H = 44f * sc;
                float g = 5f * sc;
                float sideW = (innerW - 4f * g) * 0.145f;
                float playW = innerW - 4f * sideW - 4f * g;
                float tx = x0 + pad;
                place(m.get("p_btn_prev"), tx, r2Y, sideW, r2H, sc, 11f * sc); tx += sideW + g;
                place(m.get("p_btn_rw"), tx, r2Y, sideW, r2H, sc, 11f * sc); tx += sideW + g;
                place(m.get("p_btn_play"), tx, r2Y - 2f, playW, r2H + 4f, sc, 12f * sc); tx += playW + g;
                place(m.get("p_btn_ff"), tx, r2Y, sideW, r2H, sc, 11f * sc); tx += sideW + g;
                place(m.get("p_btn_next"), tx, r2Y, sideW, r2H, sc, 11f * sc);

                float r3Y = dockY + 112f * sc;
                float r3H = 38f * sc;
                float c5W = (innerW - 4f * g) / 5f;
                float cx = x0 + pad;
                Comp spd = m.get("p_dd_spd");
                Comp asp = m.get("p_dd_asp");
                place(spd, cx, r3Y, c5W, r3H, sc * 0.92f, 10.2f * sc); if (spd != null) spd.hideAboveLabel = true; cx += c5W + g;
                place(asp, cx, r3Y, c5W, r3H, sc * 0.92f, 10.2f * sc); if (asp != null) asp.hideAboveLabel = true; cx += c5W + g;
                place(m.get("p_btn_vid"), cx, r3Y, c5W, r3H, sc, 10f * sc); cx += c5W + g;
                place(m.get("p_btn_aud"), cx, r3Y, c5W, r3H, sc, 10f * sc); cx += c5W + g;
                place(m.get("p_btn_sub"), cx, r3Y, c5W, r3H, sc, 10f * sc);
            }
        }

        private void applyPlayerLockLayout(float safeLeft, float safeRight, float safeBottom, float sc) {
            Map<String, Comp> m = indexById(activeView);
            Comp unlock = m.get("p_btn_unlock");
            if (unlock != null) {
                float availW = Math.max(200f, logicalW - safeLeft - safeRight);
                float uw = Math.min(availW - 24f, 134f * Math.max(0.85f, sc));
                float uh = 38f * Math.max(0.85f, sc);
                float ux = safeLeft + (availW - uw) * 0.5f;
                float uy = logicalH - safeBottom - uh - 14f;
                place(unlock, ux, uy, uw, uh, Math.max(0.85f, sc), 11.2f * Math.max(0.85f, sc));
            }
            for (Comp c : activeView.components) {
                boolean isUnlock = "p_btn_unlock".equals(c.id);
                if (controlsLocked) {
                    c.layoutHidden = !isUnlock;
                } else if (isUnlock) {
                    c.layoutHidden = true;
                }
            }
        }

        private void placeScroll(Comp c, float x, float y, float w, float h, float scale, float fontSize) {
            place(c, x, y, w, h, scale, fontSize);
            if (c != null) c.scrollable = true;
        }

        /**
         * Unified portrait Settings layout with 5 icon tabs (General, Video,
         * Audio, Subtitles, Network). When live video is playing, pins a 16:9
         * video preview + Scaled/1x/2x/4x bar above the tab strip.
         */
        private void solvePortraitSettingsLayout(float safeLeft, float safeTop, float safeRight, float safeBottom, boolean pinnedVideo) {
            Map<String, Comp> m = indexById(activeView);
            float availW = Math.max(240f, logicalW - safeLeft - safeRight);
            float availH = Math.max(360f, logicalH - safeTop - safeBottom);
            float sc = Math.min(1.0f, Math.max(0.80f, availW / 400f));
            float x0 = safeLeft + 10f;
            float cw = availW - 20f;

            // Pinned top bar
            float topY = safeTop + 6f;
            float topH = 44f * sc;
            place(m.get("s_top"), x0, topY, cw, topH, sc, 11f * sc);
            place(m.get("s_back"), x0 + 8f, topY + 6f * sc, 48f * sc, topH - 12f * sc, sc, 11f * sc);
            place(m.get("s_title"), x0 + 64f * sc, topY + 6f * sc, 108f * sc, topH - 12f * sc, sc, 14.5f * sc);
            float plW = 46f * sc;
            float playW = 46f * sc;
            float undoW = 44f * sc;
            place(m.get("s_to_pl"), x0 + cw - plW - 8f, topY + 6f * sc, plW, topH - 12f * sc, sc, 11f * sc);
            place(m.get("s_mini_play"), x0 + cw - plW - playW - 14f, topY + 6f * sc, playW, topH - 12f * sc, sc, 11f * sc);
            float undoRight = pinnedVideo ? (x0 + cw - plW - playW - undoW - 20f) : (x0 + cw - plW - undoW - 14f);
            place(m.get("s_btn_undo"), undoRight, topY + 6f * sc, undoW, topH - 12f * sc, sc, 11f * sc);

            float nextY = topY + topH + 6f;
            if (pinnedVideo) {
                float wellH = Math.min(cw * 9f / 16f, availH * 0.23f);
                float wellW = Math.min(cw, wellH * 16f / 9f);
                float wellX = safeLeft + (availW - wellW) * 0.5f;
                holeX0 = wellX;
                holeY0 = nextY;
                holeX1 = wellX + wellW;
                holeY1 = nextY + wellH;
                float zoomY = nextY + wellH + 5f;
                float zoomH = 25f * sc;
                layoutPreviewZoomBar(m, wellX, zoomY, wellW, zoomH, sc);
                nextY = zoomY + zoomH + 6f;
            } else {
                hideZoomStrip(m);
            }

            // Pinned 5-tab icon strip
            float tabH = 34f * sc;
            layoutSettingsTabBar(m, x0, nextY, cw, tabH, sc, cw >= 310f);
            float vpTop = nextY + tabH + 6f;

            // Pinned bottom footer
            float footH = 52f * sc;
            float footY = logicalH - safeBottom - footH - 6f;
            place(m.get("s_foot"), x0, footY, cw, footH, sc, 11f * sc);
            float thirdFoot = (cw - 32f) / 3f;
            place(m.get("s_btn_done"), x0 + 8f, footY + 7f * sc, thirdFoot, footH - 14f * sc, sc, 11f * sc);
            place(m.get("s_btn_reset"), x0 + 16f + thirdFoot, footY + 7f * sc, thirdFoot, footH - 14f * sc, sc, 11f * sc);
            place(m.get("s_btn_play"), x0 + 24f + 2f * thirdFoot, footY + 7f * sc, thirdFoot, footH - 14f * sc, sc, 11f * sc);

            float vpBot = footY - 6f;
            clipX0 = safeLeft;
            clipY0 = vpTop;
            clipX1 = logicalW - safeRight;
            clipY1 = Math.max(vpTop + 40f, vpBot);

            layoutActiveSettingsTab(m, x0, cw, vpTop, clipY1 - vpTop, sc);
        }

        /**
         * Unified landscape Settings layout with 5 icon tabs. When live video
         * is playing, shows the 16:9 live video + preview zoom strip on the
         * left and the 5-tab bar + scrollable active tab on the right.
         */
        private void solveLandscapeSettingsLayout(float safeLeft, float safeTop, float safeRight, float safeBottom, boolean pinnedVideo) {
            Map<String, Comp> m = indexById(activeView);
            float availW = Math.max(420f, logicalW - safeLeft - safeRight);
            float availH = Math.max(240f, logicalH - safeTop - safeBottom);
            float contentW = Math.min(availW - 16f, 760f);
            float x0 = safeLeft + (availW - contentW) * 0.5f;
            float sc = Math.min(0.95f, Math.max(0.70f, availH / 340f));

            float topH = 38f * sc;
            float topY = safeTop + 4f;
            float navH = 40f * sc;
            float navY = logicalH - safeBottom - navH - 4f;
            float gap = 8f * sc;
            float midY = topY + topH + gap;
            float midH = Math.max(140f, navY - midY - gap);

            // Pinned top bar
            place(m.get("s_top"), x0, topY, contentW, topH, sc, 11f * sc);
            place(m.get("s_back"), x0 + 8f, topY + 5f * sc, 46f * sc, topH - 10f * sc, sc, 11f * sc);
            place(m.get("s_title"), x0 + 62f * sc, topY + 6f * sc, 160f * sc, topH - 12f * sc, sc, 14.5f * sc);
            float plW = 48f * sc;
            float playW = 48f * sc;
            float undoW = 46f * sc;
            place(m.get("s_to_pl"), x0 + contentW - plW - 8f, topY + 5f * sc, plW, topH - 10f * sc, sc, 11f * sc);
            place(m.get("s_mini_play"), x0 + contentW - plW - playW - 14f, topY + 5f * sc, playW, topH - 10f * sc, sc, 11f * sc);
            float undoRight = pinnedVideo ? (x0 + contentW - plW - playW - undoW - 20f) : (x0 + contentW - plW - undoW - 14f);
            place(m.get("s_btn_undo"), undoRight, topY + 5f * sc, undoW, topH - 10f * sc, sc, 11f * sc);

            // Pinned bottom footer
            place(m.get("s_foot"), x0, navY, contentW, navH, sc, 11f * sc);
            float thirdFoot = (contentW - 32f) / 3f;
            place(m.get("s_btn_done"), x0 + 8f, navY + 5f * sc, thirdFoot, navH - 10f * sc, sc, 11.2f * sc);
            place(m.get("s_btn_reset"), x0 + 16f + thirdFoot, navY + 5f * sc, thirdFoot, navH - 10f * sc, sc, 11.2f * sc);
            place(m.get("s_btn_play"), x0 + 24f + 2f * thirdFoot, navY + 5f * sc, thirdFoot, navH - 10f * sc, sc, 11.2f * sc);

            float paneX;
            float paneW;
            if (pinnedVideo) {
                float leftW = contentW * 0.43f;
                float zoomH = 26f * sc;
                float zoomGap = 6f * sc;
                float wellH = Math.min(leftW * 9f / 16f, Math.max(80f, midH - zoomH - zoomGap - 4f));
                float wellW = Math.min(leftW, wellH * 16f / 9f);
                float wellX = x0 + (leftW - wellW) * 0.5f;
                float totalLeftH = wellH + zoomGap + zoomH;
                float wellY = midY + Math.max(0f, (midH - totalLeftH) * 0.5f);
                holeX0 = wellX;
                holeY0 = wellY;
                holeX1 = wellX + wellW;
                holeY1 = wellY + wellH;
                layoutPreviewZoomBar(m, wellX, wellY + wellH + zoomGap, wellW, zoomH, sc);
                paneX = x0 + leftW + gap;
                paneW = contentW - leftW - gap;
            } else {
                hideZoomStrip(m);
                paneX = x0;
                paneW = contentW;
            }

            float tabH = 30f * sc;
            layoutSettingsTabBar(m, paneX, midY, paneW, tabH, sc, paneW >= 360f);
            float vpTop = midY + tabH + 6f * sc;
            float vpH = Math.max(60f, (midY + midH) - vpTop);
            clipX0 = paneX - 4f;
            clipY0 = vpTop;
            clipX1 = paneX + paneW + 4f;
            clipY1 = vpTop + vpH;

            layoutActiveSettingsTab(m, paneX, paneW, vpTop, vpH, sc * 0.96f);
        }

        private void hideZoomStrip(Map<String, Comp> m) {
            for (String zid : new String[]{"s_zm_scl", "s_zm_1x", "s_zm_2x", "s_zm_4x"}) {
                Comp zc = m.get(zid);
                if (zc != null) zc.layoutHidden = true;
            }
        }

        private void layoutSettingsTabBar(Map<String, Comp> m, float x, float y, float w, float h, float sc, boolean showLabels) {
            String[] ids = new String[]{"s_tab_gen", "s_tab_ctrl", "s_tab_vid", "s_tab_aud", "s_tab_sub", "s_tab_net"};
            String[] fullLabels = new String[]{"@settings Gen", "@tracks Ctrl", "@video Vid", "@audio Aud", "@sub Sub", "@scan Net"};
            String[] iconLabels = new String[]{"@settings", "@tracks", "@video", "@audio", "@sub", "@scan"};
            float g = 4f * sc;
            float bw = (w - 5f * g) / 6f;
            float fs = 9.4f * sc;
            boolean labels = showLabels && bw >= 52f;
            for (int i = 0; i < 6; i++) {
                Comp c = m.get(ids[i]);
                if (c != null) {
                    c.label = labels ? fullLabels[i] : iconLabels[i];
                    place(c, x + i * (bw + g), y, bw, h, sc, fs);
                }
            }
        }

        private void layoutPreviewZoomBar(Map<String, Comp> m, float x, float y, float w, float h, float sc) {
            float g = 5f * sc;
            float bw = (w - 3f * g) / 4f;
            float fs = 10.6f * sc;
            place(m.get("s_zm_scl"), x, y, bw, h, sc, fs);
            place(m.get("s_zm_1x"), x + (bw + g), y, bw, h, sc, fs);
            place(m.get("s_zm_2x"), x + 2f * (bw + g), y, bw, h, sc, fs);
            place(m.get("s_zm_4x"), x + 3f * (bw + g), y, bw, h, sc, fs);
        }

        private void layoutActiveSettingsTab(Map<String, Comp> m, float x, float w, float vpTop, float vpH, float sc) {
            // Hide all tab-body components first so only the selected tab renders and receives touches
            String[] allTabComps = new String[]{
                "s_app_card", "s_dd_acc", "s_dd_qual", "s_dd_res", "s_dd_seek", "s_sw_mom", "s_sw_car", "s_dd_feel", "s_sw_bg", "s_sw_mini", "s_lbl_p",
                "s_ctrl_card", "s_sw_gest", "s_sw_chips", "s_sw_ts", "s_sw_tsrev", "s_sw_tsstk", "s_dd_tsmax", "s_sl_tssens",
                "s_vid_card", "s_sw_hw", "s_sw_hdr", "s_dd_shd", "s_dd_tm", "s_sw_deb", "s_sw_int", "s_sl_vdel",
                "s_aud_card", "s_sl_aud", "s_sl_vmax", "s_dd_st", "s_dd_cmp", "s_sw_lip", "s_sw_eq", "s_sl_eqb", "s_sl_eqm", "s_sl_eqt",
                "s_sub_card", "s_sl_sdel", "s_sl_sfs", "s_sl_sout", "s_dd_scol", "s_sw_sbg", "s_sw_sbold", "s_sw_sauto",
                "s_net_card", "s_sl_smb", "s_dd_ncm", "s_dd_cm", "s_sw_smb1", "s_sw_ntlm", "s_lbl_wal"
            };
            for (String id : allTabComps) {
                Comp c = m.get(id);
                if (c != null) c.layoutHidden = true;
            }

            float cardH;
            switch (settingsTab) {
                case 1: cardH = 422f * sc; break; // Controls, Chips & Time-Scale
                case 2: cardH = 342f * sc; break; // Video
                case 3: cardH = 446f * sc; break; // Audio
                case 4: cardH = 382f * sc; break; // Subtitles
                case 5: cardH = 286f * sc; break; // Network
                default: cardH = 448f * sc; break; // General
            }
            float totalH = cardH + 8f * sc;
            settingsMaxScroll = Math.max(0f, totalH - vpH);
            if (settingsScrollY > settingsMaxScroll) settingsScrollY = settingsMaxScroll;
            if (settingsScrollY < 0f) settingsScrollY = 0f;

            float y = vpTop - settingsScrollY + settingsOverscrollY;
            float cw = w - 24f;
            float halfDd = (cw - 10f) * 0.5f;
            float padX = x + 10f;

            if (settingsTab == 0) {
                // General
                placeScroll(m.get("s_app_card"), x, y, w, cardH, sc, 11f * sc);
                placeScroll(m.get("s_dd_acc"), padX, y + 40f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_qual"), padX + halfDd + 10f, y + 40f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_res"), padX, y + 100f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_seek"), padX + halfDd + 10f, y + 100f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_mom"), padX, y + 156f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_car"), padX, y + 198f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_feel"), padX, y + 252f * sc, cw, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_bg"), padX, y + 306f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_mini"), padX, y + 348f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_lbl_p"), padX, y + cardH - 28f * sc, cw, 18f * sc, sc, 10.2f * sc);
            } else if (settingsTab == 1) {
                // Controls: Gesture Player, Status Chips, Scroll Momentum, Hold-Play Time-Scale Shuttle
                placeScroll(m.get("s_ctrl_card"), x, y, w, cardH, sc, 11f * sc);
                placeScroll(m.get("s_sw_gest"), padX, y + 36f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_chips"), padX, y + 76f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_mom"), padX, y + 116f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_ts"), padX, y + 156f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_tsrev"), padX, y + 196f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_tsstk"), padX, y + 236f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_tsmax"), padX, y + 292f * sc, cw, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sl_tssens"), padX, y + 352f * sc, cw, 34f * sc, sc, 10.5f * sc);
            } else if (settingsTab == 2) {
                // Video
                placeScroll(m.get("s_vid_card"), x, y, w, cardH, sc, 11f * sc);
                placeScroll(m.get("s_sw_hw"), padX, y + 36f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_hdr"), padX, y + 78f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_shd"), padX, y + 134f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_tm"), padX + halfDd + 10f, y + 134f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_deb"), padX, y + 190f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_int"), padX, y + 232f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sl_vdel"), padX, y + 280f * sc, cw, 34f * sc, sc, 10.5f * sc);
            } else if (settingsTab == 3) {
                // Audio
                placeScroll(m.get("s_aud_card"), x, y, w, cardH, sc, 11f * sc);
                placeScroll(m.get("s_sl_aud"), padX, y + 36f * sc, cw, 34f * sc, sc, 10.5f * sc);
                placeScroll(m.get("s_sl_vmax"), padX, y + 88f * sc, cw, 34f * sc, sc, 10.5f * sc);
                placeScroll(m.get("s_dd_st"), padX, y + 150f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_cmp"), padX + halfDd + 10f, y + 150f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_lip"), padX, y + 204f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_eq"), padX, y + 244f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sl_eqb"), padX, y + 288f * sc, cw, 32f * sc, sc, 10.2f * sc);
                placeScroll(m.get("s_sl_eqm"), padX, y + 338f * sc, cw, 32f * sc, sc, 10.2f * sc);
                placeScroll(m.get("s_sl_eqt"), padX, y + 388f * sc, cw, 32f * sc, sc, 10.2f * sc);
            } else if (settingsTab == 4) {
                // Subtitles
                placeScroll(m.get("s_sub_card"), x, y, w, cardH, sc, 11f * sc);
                placeScroll(m.get("s_sl_sdel"), padX, y + 36f * sc, cw, 34f * sc, sc, 10.5f * sc);
                placeScroll(m.get("s_sl_sfs"), padX, y + 88f * sc, cw, 34f * sc, sc, 10.5f * sc);
                placeScroll(m.get("s_sl_sout"), padX, y + 140f * sc, cw, 34f * sc, sc, 10.5f * sc);
                placeScroll(m.get("s_dd_scol"), padX, y + 202f * sc, cw, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_sbg"), padX, y + 254f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_sbold"), padX, y + 294f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_sauto"), padX, y + 334f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
            } else {
                // Network
                placeScroll(m.get("s_net_card"), x, y, w, cardH, sc, 11f * sc);
                placeScroll(m.get("s_sl_smb"), padX, y + 38f * sc, cw, 34f * sc, sc, 10.5f * sc);
                placeScroll(m.get("s_dd_ncm"), padX, y + 100f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_dd_cm"), padX + halfDd + 10f, y + 100f * sc, halfDd, 36f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_smb1"), padX, y + 156f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_sw_ntlm"), padX, y + 198f * sc, 54f * sc, 28f * sc, sc, 11.2f * sc);
                placeScroll(m.get("s_lbl_wal"), padX, y + cardH - 28f * sc, cw, 18f * sc, sc, 10.0f * sc);
            }
        }

        /**
         * Ultra-slim cinematic landscape player OSC: compact 36dp top bar +
         * 94dp bottom dock (~26% height), leaving >60% open unobstructed video.
         */
        private void solveLandscapePlayerLayout(float safeLeft, float safeTop, float safeRight, float safeBottom) {
            Map<String, Comp> m = indexById(activeView);
            float availW = Math.max(360f, logicalW - safeLeft - safeRight);
            float dockW = Math.min(availW - 20f, 680f);
            float x0 = safeLeft + (availW - dockW) * 0.5f;
            float sc = Math.min(0.95f, Math.max(0.72f, logicalH / 380f));

            // Slim top bar (36dp)
            float topH = 36f * sc;
            float topY = safeTop + 5f;
            place(m.get("p_top_bar"), x0, topY, dockW, topH, sc, 11f * sc);
            float bW = 38f * sc;
            float bg = 4.5f * sc;
            place(m.get("p_back"), x0 + 7f, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc);
            place(m.get("p_btn_home"), x0 + 7f + bW + bg, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc);
            float rxTop = x0 + dockW - 7f - bW;
            place(m.get("p_btn_set"), rxTop, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc); rxTop -= (bW + bg);
            place(m.get("p_btn_lock"), rxTop, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc); rxTop -= (bW + bg);
            place(m.get("p_btn_pip"), rxTop, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc); rxTop -= (bW + bg);
            place(m.get("p_btn_queue"), rxTop, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc); rxTop -= (bW + bg);
            place(m.get("p_btn_dir"), rxTop, topY + 5f * sc, bW, topH - 10f * sc, sc, 11f * sc);
            float titleX = x0 + 7f + 2f * (bW + bg) + 4f;
            float titleW = Math.max(80f, rxTop - titleX - 8f);
            place(m.get("p_title"), titleX, topY + 3f * sc, titleW, 16f * sc, sc, 12f * sc);
            place(m.get("p_sub"), titleX, topY + 19f * sc, titleW, 13f * sc, sc, 9.8f * sc);

            // Bottom dock: even slimmer 2-row non-SDF style when gesture controls are on (68dp vs 94dp)
            boolean gestMode = getBool("gesturePlayer", true);
            float dockH = (gestMode ? 68f : 94f) * sc;
            float dockY = Math.max(topY + topH + 10f, logicalH - safeBottom - dockH - 6f);
            place(m.get("p_osc_dock"), x0, dockY, dockW, dockH, sc, 10f * sc);
            layoutPlayerChips(m, sc);

            float pad = 10f * sc;
            float innerW = dockW - 2f * pad;

            // Row 1: full-width timeline scrubber (24dp)
            place(m.get("p_seek"), x0 + pad, dockY + 5f * sc, innerW, 24f * sc, sc * 0.92f, 10f * sc);

            // Row 2: transport on left + speed/aspect/vid/aud/sub on right (30dp)
            float row2Y = dockY + 33f * sc;
            float row2H = 30f * sc;
            float g = 4.5f * sc;
            float prevW = 36f * sc, rwW = 40f * sc, playW = 60f * sc, ffW = 40f * sc, nextW = 36f * sc;
            float tx = x0 + pad;
            place(m.get("p_btn_prev"), tx, row2Y, prevW, row2H, sc, 11f * sc); tx += prevW + g;
            place(m.get("p_btn_rw"), tx, row2Y, rwW, row2H, sc, 11f * sc); tx += rwW + g;
            place(m.get("p_btn_play"), tx, row2Y - 1f, playW, row2H + 2f, sc, 11.5f * sc); tx += playW + g;
            place(m.get("p_btn_ff"), tx, row2Y, ffW, row2H, sc, 11f * sc); tx += ffW + g;
            place(m.get("p_btn_next"), tx, row2Y, nextW, row2H, sc, 11f * sc);

            float trkW = 54f * sc;
            float aspW = 56f * sc;
            float spdW = 58f * sc;
            float rx = x0 + dockW - pad - trkW;
            place(m.get("p_btn_sub"), rx, row2Y, trkW, row2H, sc, 10f * sc);
            rx -= (trkW + g);
            place(m.get("p_btn_aud"), rx, row2Y, trkW, row2H, sc, 10f * sc);
            rx -= (trkW + g);
            place(m.get("p_btn_vid"), rx, row2Y, trkW, row2H, sc, 10f * sc);
            rx -= (aspW + g);
            Comp ddAsp = m.get("p_dd_asp");
            place(ddAsp, rx, row2Y, aspW, row2H, sc * 0.9f, 10.2f * sc);
            if (ddAsp != null) ddAsp.hideAboveLabel = true;
            rx -= (spdW + g);
            Comp ddSpd = m.get("p_dd_spd");
            place(ddSpd, rx, row2Y, spdW, row2H, sc * 0.9f, 10.2f * sc);
            if (ddSpd != null) ddSpd.hideAboveLabel = true;

            // Row 3: slim VOL + BRIGHT side-by-side (hidden when Gesture Player Controls are on)
            Comp vol = m.get("p_vol");
            Comp bri = m.get("p_bri");
            if (gestMode) {
                if (vol != null) vol.layoutHidden = true;
                if (bri != null) bri.layoutHidden = true;
            } else {
                float row3Y = dockY + 67f * sc;
                float row3H = 22f * sc;
                float halfW = (innerW - 12f * sc) * 0.5f;
                place(vol, x0 + pad, row3Y, halfW, row3H, sc * 0.88f, 9.5f * sc);
                place(bri, x0 + pad + halfW + 12f * sc, row3Y, halfW, row3H, sc * 0.88f, 9.5f * sc);
            }
            applyPlayerLockLayout(safeLeft, safeRight, safeBottom, sc);
        }

        /**
         * Widescreen 2-column landscape layout for Home, Library, Browser, and
         * Settings — fills the safe landscape area instead of a narrow portrait strip.
         */
        private void solveLandscapeMenuLayout(float safeLeft, float safeTop, float safeRight, float safeBottom) {
            Map<String, Comp> m = indexById(activeView);
            float availW = Math.max(420f, logicalW - safeLeft - safeRight);
            float availH = Math.max(240f, logicalH - safeTop - safeBottom);
            float contentW = Math.min(availW - 16f, 760f);
            float x0 = safeLeft + (availW - contentW) * 0.5f;
            float sc = Math.min(0.95f, Math.max(0.70f, availH / 340f));

            float topH = 38f * sc;
            float topY = safeTop + 4f;
            float navH = 40f * sc;
            float navY = logicalH - safeBottom - navH - 4f;
            float gap = 7f * sc;
            float midY = topY + topH + gap;
            float midH = Math.max(140f, navY - midY - gap);

            String vid = activeView.id;
            if ("home".equals(vid)) {
                place(m.get("h_top"), x0, topY, contentW, topH, sc, 11f * sc);
                place(m.get("h_brand"), x0 + 12f, topY + 6f * sc, 280f * sc, topH - 12f * sc, sc, 15f * sc);
                float setW = 44f * sc;
                place(m.get("h_btn_set"), x0 + contentW - setW - 8f, topY + 5f * sc, setW, topH - 10f * sc, sc, 11f * sc);

                // 2 columns: Left (Now Playing + Open + Libraries), Right (3 Recently Played)
                float leftW = contentW * 0.52f;
                float rightX = x0 + leftW + gap;
                float rightW = contentW - leftW - gap;

                float openH = 54f * sc;
                float npH = Math.max(82f * sc, (midH - openH - 2f * gap) * 0.48f);
                float openY = midY + npH + gap;
                float libY = openY + openH + gap;
                float libH = Math.max(66f * sc, midY + midH - libY);

                place(m.get("h_np_card"), x0, midY, leftW, npH, sc, 11f * sc);
                place(m.get("h_np_title"), x0 + 10f, midY + 21f * sc, leftW - 20f, 18f * sc, sc, 12.5f * sc);
                place(m.get("h_np_codec"), x0 + 10f, midY + 39f * sc, leftW - 20f, 14f * sc, sc, 9.8f * sc);
                place(m.get("h_np_hint"), x0 + 10f, midY + npH - 28f * sc, leftW - 20f, 22f * sc, sc, 10.0f * sc);
                place(m.get("h_np_meter"), x0 + 10f, midY + 55f * sc, leftW - 20f, 15f * sc, sc, 9.6f * sc);
                float btnRowY = midY + npH - 33f * sc;
                float btnH = 26f * sc;
                float bg = 4f * sc;
                float availBtns = leftW - 20f - 5f * bg;
                float prevW = availBtns * 0.125f;
                float playW = availBtns * 0.23f;
                float nextW = availBtns * 0.125f;
                float qW = availBtns * 0.125f;
                float stopW = availBtns * 0.125f;
                float openW = availBtns - prevW - playW - nextW - qW - stopW;
                float bx = x0 + 10f;
                place(m.get("h_np_prev"), bx, btnRowY, prevW, btnH, sc, 11f * sc); bx += prevW + bg;
                place(m.get("h_np_play"), bx, btnRowY, playW, btnH, sc, 11f * sc); bx += playW + bg;
                place(m.get("h_np_next"), bx, btnRowY, nextW, btnH, sc, 11f * sc); bx += nextW + bg;
                place(m.get("h_np_queue"), bx, btnRowY, qW, btnH, sc, 11f * sc); bx += qW + bg;
                place(m.get("h_np_stop"), bx, btnRowY, stopW, btnH, sc, 11f * sc); bx += stopW + bg;
                place(m.get("h_btn_resume"), bx, btnRowY, openW, btnH, sc, 11f * sc);

                // Dedicated OPEN card directly beneath Now Playing
                place(m.get("h_open_card"), x0, openY, leftW, openH, sc, 10.6f * sc);
                float openG = 5f * sc;
                float openBtnW = (leftW - 20f - 2f * openG) / 3f;
                float openBtnH = 28f * sc;
                float openBtnY = openY + openH - openBtnH - 6f * sc;
                place(m.get("h_np_open"), x0 + 10f, openBtnY, openBtnW, openBtnH, sc, 11.2f * sc);
                place(m.get("h_np_url"), x0 + 10f + (openBtnW + openG), openBtnY, openBtnW, openBtnH, sc, 11.2f * sc);
                place(m.get("h_np_net"), x0 + 10f + 2f * (openBtnW + openG), openBtnY, openBtnW, openBtnH, sc, 11.2f * sc);

                // Left-bottom: Libraries card (up to 2 visible in landscape)
                place(m.get("h_lib_card"), x0, libY, leftW, libH, sc, 10.6f * sc);
                place(m.get("h_btn_add_lib"), x0 + leftW - 92f * sc, libY + 4f * sc, 84f * sc, 20f * sc, sc, 9.4f * sc);
                float libRowStartY = libY + 26f * sc;
                float libAvailH = Math.max(24f * sc, libH - 40f * sc);
                float libRowH = (libAvailH - 4f * sc) / 2f;
                for (int i = 0; i < 4; i++) {
                    Comp c = m.get("h_lib" + i);
                    if (c == null) continue;
                    if (i < 2) {
                        place(c, x0 + 10f, libRowStartY + i * (libRowH + 4f * sc), leftW - 20f, libRowH, sc, 10.8f * sc);
                    } else {
                        c.layoutHidden = true;
                    }
                }
                place(m.get("h_lbl_lib"), x0 + 10f, libY + libH - 14f * sc, leftW - 20f, 12f * sc, sc, 9.0f * sc);

                // Right column: 3 Most Recently Played files
                place(m.get("h_rec_card"), rightX, midY, rightW, midH, sc, 11f * sc);
                float recStartY = midY + 30f * sc;
                float recAvailH = midH - 50f * sc;
                float recRowH = (recAvailH - 2f * 6f * sc) / 3f;
                for (int i = 0; i < 3; i++) {
                    place(m.get("h_rec" + i), rightX + 10f, recStartY + i * (recRowH + 6f * sc), rightW - 20f, recRowH, sc, 11.4f * sc);
                }
                place(m.get("h_lbl_rec"), rightX + 10f, midY + midH - 18f * sc, rightW - 20f, 14f * sc, sc, 9.6f * sc);

                layoutLandscapeNavBar(m, x0, navY, contentW, navH, sc, "h_nav", "h_nav_home", "h_nav_lib", "h_nav_br", "h_nav_pl");
            } else if ("library".equals(vid)) {
                place(m.get("l_top"), x0, topY, contentW, topH, sc, 11f * sc);
                place(m.get("l_back"), x0 + 8f, topY + 5f * sc, 46f * sc, topH - 10f * sc, sc, 11f * sc);
                place(m.get("l_title"), x0 + 62f * sc, topY + 6f * sc, 150f * sc, topH - 12f * sc, sc, 14.5f * sc);
                float lSetW = 44f * sc;
                float lAddW = 44f * sc;
                place(m.get("l_btn_set"), x0 + contentW - lSetW - 8f, topY + 5f * sc, lSetW, topH - 10f * sc, sc, 11f * sc);
                place(m.get("l_btn_add"), x0 + contentW - lSetW - lAddW - 14f, topY + 5f * sc, lAddW, topH - 10f * sc, sc, 11f * sc);
                Comp lFilt = m.get("l_filter");
                place(lFilt, x0 + contentW - lSetW - lAddW - 146f * sc - 20f, topY + 5f * sc, 140f * sc, topH - 10f * sc, sc, 11.5f * sc);
                if (lFilt != null) lFilt.hideAboveLabel = true;

                place(m.get("l_card"), x0, midY, contentW, midH, sc, 11f * sc);
                float rowStartY = midY + 28f * sc;
                float rowAvailH = midH - 48f * sc;
                float rowH = (rowAvailH - 4f * 5f * sc) / 5f;
                for (int i = 0; i < 8; i++) {
                    Comp c = m.get("l_item" + i);
                    if (c == null) continue;
                    if (i < 5) {
                        place(c, x0 + 10f, rowStartY + i * (rowH + 5f * sc), contentW - 20f, rowH, sc, 11.5f * sc);
                    } else {
                        c.layoutHidden = true;
                    }
                }
                place(m.get("l_lbl_info"), x0 + 10f, midY + midH - 18f * sc, contentW - 20f, 14f * sc, sc, 9.8f * sc);

                layoutLandscapeNavBar(m, x0, navY, contentW, navH, sc, "l_nav", "l_nav_home", "l_nav_lib", "l_nav_br", "l_nav_pl");
            } else if ("shares".equals(vid)) {
                place(m.get("n_top"), x0, topY, contentW, topH, sc, 11f * sc);
                float nBtnH = topH - 10f * sc;
                place(m.get("n_back"), x0 + 8f, topY + 5f * sc, 44f * sc, nBtnH, sc, 11f * sc);
                place(m.get("n_title"), x0 + 58f * sc, topY + 6f * sc, 140f * sc, topH - 12f * sc, sc, 14.5f * sc);
                float nSetW = 44f * sc;
                float nAddW = 92f * sc;
                float nDiscW = 92f * sc;
                place(m.get("n_btn_set"), x0 + contentW - nSetW - 8f, topY + 5f * sc, nSetW, nBtnH, sc, 11f * sc);
                place(m.get("n_btn_add"), x0 + contentW - nSetW - nAddW - 14f, topY + 5f * sc, nAddW, nBtnH, sc, 10.6f * sc);
                place(m.get("n_btn_disc"), x0 + contentW - nSetW - nAddW - nDiscW - 20f, topY + 5f * sc, nDiscW, nBtnH, sc, 10.6f * sc);

                // Protocol filter strip
                float fH = 26f * sc;
                float fG = 6f * sc;
                float fW = (contentW - 3f * fG) / 4f;
                place(m.get("n_f_all"), x0, midY, fW, fH, sc, 10.6f * sc);
                place(m.get("n_f_smb"), x0 + (fW + fG), midY, fW, fH, sc, 10.6f * sc);
                place(m.get("n_f_dav"), x0 + 2f * (fW + fG), midY, fW, fH, sc, 10.6f * sc);
                place(m.get("n_f_ftp"), x0 + 3f * (fW + fG), midY, fW, fH, sc, 10.6f * sc);

                float listY = midY + fH + 6f * sc;
                float listH = Math.max(100f, navY - listY - gap);
                place(m.get("n_list"), x0, listY, contentW, listH, sc, 11f * sc);
                float rowStartY = listY + 26f * sc;
                float rowAvailH = listH - 46f * sc;
                float rowH = (rowAvailH - 4f * 5f * sc) / 5f;
                for (int i = 0; i < 9; i++) {
                    Comp c = m.get("n_row" + i);
                    if (c == null) continue;
                    if (i < 5) {
                        place(c, x0 + 10f, rowStartY + i * (rowH + 5f * sc), contentW - 20f, rowH, sc, 11.4f * sc);
                    } else {
                        c.layoutHidden = true;
                    }
                }
                place(m.get("n_lbl_info"), x0 + 10f, listY + listH - 18f * sc, contentW - 20f, 14f * sc, sc, 9.8f * sc);

                layoutLandscapeNavBar(m, x0, navY, contentW, navH, sc, "n_nav", "n_nav_home", "n_nav_lib", "n_nav_sh", "n_nav_pl");
            } else if ("browser".equals(vid)) {
                place(m.get("b_top"), x0, topY, contentW, topH, sc, 11f * sc);
                float bBtnW = 42f * sc;
                place(m.get("b_back"), x0 + 8f, topY + 5f * sc, bBtnW, topH - 10f * sc, sc, 11f * sc);
                place(m.get("b_up"), x0 + 14f + bBtnW, topY + 5f * sc, bBtnW, topH - 10f * sc, sc, 11f * sc);
                place(m.get("b_btn_set"), x0 + contentW - bBtnW - 8f, topY + 5f * sc, bBtnW, topH - 10f * sc, sc, 11f * sc);
                place(m.get("b_ref"), x0 + contentW - 2f * bBtnW - 14f, topY + 5f * sc, bBtnW, topH - 10f * sc, sc, 11f * sc);
                float pathX = x0 + 22f + 2f * bBtnW;
                float pathW = Math.max(80f, contentW - 44f - 4f * bBtnW);
                place(m.get("b_path"), pathX, topY + 6f * sc, pathW, topH - 12f * sc, sc, 11.5f * sc);

                // Clickable breadcrumb bar directly below top bar
                float crH = 24f * sc;
                float crY = midY;
                float crG = 5f * sc;
                float crW = (contentW - 3f * crG) / 4f;
                for (int i = 0; i < 4; i++) {
                    place(m.get("b_cr" + i), x0 + i * (crW + crG), crY, crW, crH, sc, 10f * sc);
                }
                float bMidY = crY + crH + 5f * sc;
                float bMidH = Math.max(100f, navY - bMidY - gap);

                float leftW = contentW * 0.32f;
                float rightX = x0 + leftW + gap;
                float rightW = contentW - leftW - gap;

                place(m.get("b_bar"), x0, bMidY, leftW, bMidH, sc, 11f * sc);
                place(m.get("b_search"), x0 + 10f, bMidY + 24f * sc, leftW - 20f, 32f * sc, sc, 11.2f * sc);
                place(m.get("b_sort"), x0 + 10f, bMidY + 76f * sc, leftW - 20f, 32f * sc, sc, 11.2f * sc);
                place(m.get("b_lbl_tok"), x0 + 10f, bMidY + bMidH - 34f * sc, leftW - 20f, 24f * sc, sc, 9.5f * sc);

                place(m.get("b_list"), rightX, bMidY, rightW, bMidH, sc, 11f * sc);
                float rowStartY = bMidY + 26f * sc;
                float rowAvailH = bMidH - 34f * sc;
                float rowH = (rowAvailH - 4f * 5f * sc) / 5f;
                for (int i = 0; i < 8; i++) {
                    Comp c = m.get("b_f" + i);
                    if (c == null) continue;
                    if (i < 5) {
                        place(c, rightX + 10f, rowStartY + i * (rowH + 5f * sc), rightW - 20f, rowH, sc, 11.2f * sc);
                    } else {
                        c.layoutHidden = true;
                    }
                }

                layoutLandscapeNavBar(m, x0, navY, contentW, navH, sc, "b_nav", "b_nav_home", "b_nav_lib", "b_nav_br", "b_nav_pl");
            } else if ("settings".equals(vid)) {
                place(m.get("s_top"), x0, topY, contentW, topH, sc, 11f * sc);
                place(m.get("s_back"), x0 + 8f, topY + 5f * sc, 48f * sc, topH - 10f * sc, sc, 11f * sc);
                place(m.get("s_title"), x0 + 66f * sc, topY + 6f * sc, 200f * sc, topH - 12f * sc, sc, 14.5f * sc);
                place(m.get("s_to_pl"), x0 + contentW - 56f * sc, topY + 5f * sc, 48f * sc, topH - 10f * sc, sc, 11f * sc);
                place(m.get("s_btn_undo"), x0 + contentW - 110f * sc, topY + 5f * sc, 46f * sc, topH - 10f * sc, sc, 11f * sc);
                for (String zid : new String[]{"s_zm_scl", "s_zm_1x", "s_zm_2x", "s_zm_4x"}) {
                    Comp zc = m.get(zid);
                    if (zc != null) zc.layoutHidden = true;
                }

                float leftW = contentW * 0.49f;
                float rightX = x0 + leftW + gap;
                float rightW = contentW - leftW - gap;

                float appH = midH * 0.44f;
                float netY = midY + appH + gap;
                float netH = midH - appH - gap;

                place(m.get("s_app_card"), x0, midY, leftW, appH, sc, 10.5f * sc);
                float halfDd = (leftW - 28f) * 0.5f;
                place(m.get("s_dd_acc"), x0 + 10f, midY + 34f * sc, halfDd, 32f * sc, sc, 11f * sc);
                place(m.get("s_dd_qual"), x0 + 18f + halfDd, midY + 34f * sc, halfDd, 32f * sc, sc, 11f * sc);
                place(m.get("s_lbl_p"), x0 + 10f, midY + appH - 18f * sc, leftW - 20f, 14f * sc, sc, 9.8f * sc);

                place(m.get("s_net_card"), x0, netY, leftW, netH, sc, 10.5f * sc);
                place(m.get("s_sl_smb"), x0 + 10f, netY + 28f * sc, leftW - 20f, 28f * sc, sc * 0.92f, 10f * sc);
                place(m.get("s_sl_aud"), x0 + 10f, netY + 64f * sc, leftW - 20f, 28f * sc, sc * 0.92f, 10f * sc);
                place(m.get("s_lbl_wal"), x0 + 10f, netY + netH - 18f * sc, leftW - 20f, 14f * sc, sc, 9.5f * sc);

                place(m.get("s_vid_card"), rightX, midY, rightW, midH, sc, 10.5f * sc);
                place(m.get("s_sw_hw"), rightX + 12f, midY + 32f * sc, 52f * sc, 25f * sc, sc, 10.8f * sc);
                place(m.get("s_sw_hdr"), rightX + 12f, midY + 68f * sc, 52f * sc, 25f * sc, sc, 10.8f * sc);
                place(m.get("s_dd_shd"), rightX + 12f, midY + 118f * sc, rightW - 24f, 34f * sc, sc, 11.2f * sc);
                place(m.get("s_sw_mom"), rightX + 12f, midY + 166f * sc, 52f * sc, 25f * sc, sc, 10.6f * sc);

                place(m.get("s_foot"), x0, navY, contentW, navH, sc, 11f * sc);
                float thirdFoot = (contentW - 32f) / 3f;
                place(m.get("s_btn_done"), x0 + 8f, navY + 5f * sc, thirdFoot, navH - 10f * sc, sc, 11.2f * sc);
                place(m.get("s_btn_reset"), x0 + 16f + thirdFoot, navY + 5f * sc, thirdFoot, navH - 10f * sc, sc, 11.2f * sc);
                place(m.get("s_btn_play"), x0 + 24f + 2f * thirdFoot, navY + 5f * sc, thirdFoot, navH - 10f * sc, sc, 11.2f * sc);
            }
        }

        private void layoutLandscapeNavBar(
            Map<String, Comp> m, float x0, float navY, float contentW, float navH, float sc,
            String panelId, String b0, String b1, String b2, String b3
        ) {
            place(m.get(panelId), x0, navY, contentW, navH, sc, 10f * sc);
            float g = 8f * sc;
            int count = (b3 != null) ? 4 : 3;
            float btnW = (contentW - 16f - (count - 1) * g) / count;
            float btnH = navH - 10f * sc;
            float by = navY + 5f * sc;
            place(m.get(b0), x0 + 8f, by, btnW, btnH, sc, 11f * sc);
            place(m.get(b1), x0 + 8f + (btnW + g), by, btnW, btnH, sc, 11f * sc);
            place(m.get(b2), x0 + 8f + 2f * (btnW + g), by, btnW, btnH, sc, 11f * sc);
            if (b3 != null) {
                place(m.get(b3), x0 + 8f + 3f * (btnW + g), by, btnW, btnH, sc, 11f * sc);
            }
        }

        private Comp hitTest(float lx, float ly) {
            if (activeView == null) return null;
            if ("player".equals(activeView.id) && (controlsLocked || (realVideoActive && videoFrameReady)) && !oscVisible) {
                return null;
            }
            if (layoutDirty) solveLayout();
            boolean hasClip = clipX1 > clipX0 && clipY1 > clipY0;
            boolean inClip = !hasClip || (lx >= clipX0 && lx <= clipX1 && ly >= clipY0 && ly <= clipY1);
            // Pinned chrome wins over scrolled items underneath it
            for (int pass = 0; pass < 2; pass++) {
                boolean wantScrollable = (pass == 1);
                if (wantScrollable && !inClip) continue;
                for (int i = activeView.components.size() - 1; i >= 0; i--) {
                    Comp c = activeView.components.get(i);
                    if (c.hidden || c.layoutHidden || c.scrollable != wantScrollable) continue;
                    if (c.type == TY_PANEL || c.type == TY_LABEL || c.type == TY_METER) continue;
                    float pad = (c.type == TY_SLIDER || c.type == TY_TOGGLE) ? 8f : 2f;
                    if (lx >= c.rx - pad && lx <= c.rx + c.rw + pad && ly >= c.ry - pad && ly <= c.ry + c.rh + pad) {
                        return c;
                    }
                }
            }
            return null;
        }

        private boolean canScrollView(String viewId) {
            return "browser".equals(viewId) || "shares".equals(viewId) || "library".equals(viewId) || "home".equals(viewId);
        }

        private static boolean isListRowComp(String viewId, Comp c) {
            if (viewId == null || c == null || c.id == null) return false;
            if ("browser".equals(viewId)) return c.id.startsWith("b_f");
            if ("library".equals(viewId)) return c.id.startsWith("l_item");
            if ("shares".equals(viewId)) return c.id.startsWith("n_row");
            if ("home".equals(viewId)) return c.id.startsWith("h_lib") && !"h_lib_card".equals(c.id);
            return false;
        }

        private float listRowPitch(String viewId) {
            if (activeView == null || viewId == null) return 46f;
            float firstY = Float.NaN;
            for (Comp c : activeView.components) {
                if (c.hidden || c.layoutHidden || !isListRowComp(viewId, c)) continue;
                if (Float.isNaN(firstY)) {
                    firstY = c.ry;
                } else {
                    float pitch = c.ry - firstY;
                    if (pitch > 16f && pitch < 140f) return pitch;
                }
            }
            return 46f;
        }

        /** Compute inner clip rectangle [x0, y0, x1, y1] of the scrollable list card. */
        private boolean computeListClip(String viewId, float[] out) {
            if (activeView == null || viewId == null) return false;
            String panelId = "browser".equals(viewId) ? "b_list"
                : "shares".equals(viewId) ? "n_list"
                : "library".equals(viewId) ? "l_card"
                : "home".equals(viewId) ? "h_lib_card" : null;
            if (panelId == null) return false;
            Comp card = null;
            for (Comp c : activeView.components) {
                if (panelId.equals(c.id)) { card = c; break; }
            }
            if (card == null || card.hidden || card.layoutHidden || card.rh < 48f) return false;
            float sc = card.rscale;
            float topPad = "home".equals(viewId) ? 28f * sc : 26f * sc;
            float botPad = "home".equals(viewId) ? 22f * sc : 14f * sc;
            if (card.rh - topPad - botPad < 24f) return false;
            out[0] = card.rx + 2f;
            out[1] = card.ry + topPad;
            out[2] = card.rx + card.rw - 2f;
            out[3] = card.ry + card.rh - botPad;
            return true;
        }

        /**
         * Scroll rebound & carousel settle feel parameters:
         * [0]=maxOverMult (in row pitches), [1]=reboundK, [2]=reboundC, [3]=settleK, [4]=settleC.
         */
        private void feelParams(float[] out) {
            String feel = getStr("scrollFeel", "Plush");
            if ("Tight".equalsIgnoreCase(feel)) {
                out[0] = 0.65f; out[1] = 360f; out[2] = 34.0f; out[3] = 380f; out[4] = 38.0f;
            } else if ("Snappy".equalsIgnoreCase(feel)) {
                out[0] = 1.15f; out[1] = 240f; out[2] = 23.0f; out[3] = 280f; out[4] = 31.0f;
            } else {
                // Plush (default): smooth carousel settle + soft rubber-band overshoot rebound
                out[0] = 1.65f; out[1] = 150f; out[2] = 15.5f; out[3] = 190f; out[4] = 24.5f;
            }
        }

        private float listEdgeAlpha(Comp c, float dy, float[] clip) {
            float top = c.ry + dy;
            float bot = top + c.rh;
            float fade = Math.max(10f, c.rh * 0.45f);
            float a = 1f;
            if (top < clip[1]) {
                a = Math.min(a, Math.max(0.18f, 1f - (clip[1] - top) / fade));
            }
            if (bot > clip[3]) {
                a = Math.min(a, Math.max(0.18f, 1f - (bot - clip[3]) / fade));
            }
            return a;
        }

        private static float sliderDefaultNorm(String bind) {
            if ("audioDelay".equals(bind) || "videoDelay".equals(bind) || "subDelay".equals(bind)) return 0.5f; // 0 ms
            if ("eqBass".equals(bind) || "eqMid".equals(bind) || "eqTreble".equals(bind)) return 0.5f;         // 0 dB
            if ("volumeMax".equals(bind)) return 0.3f;                                                         // 130%
            if ("subFontSize".equals(bind)) return (38f - 20f) / 52f;                                          // 38 pt
            if ("subOutline".equals(bind)) return 1.65f / 4.0f;                                                // 1.65
            if ("smbPrefetch".equals(bind)) return 0.2f;                                                       // 2.0 s
            if ("timeScaleSens".equals(bind)) return 1f / 3f;                                                  // 1.0x
            if ("volume".equals(bind)) return 2f / 3f;                                                         // 100%
            return -1f;
        }

        private static float snapSliderValue(Comp c, float raw) {
            if ("audioDelay".equals(c.bind) || "videoDelay".equals(c.bind) || "subDelay".equals(c.bind)) {
                // Magnetic detent around 0 ms (0.5f) so sliding back to 0 is effortless,
                // with clean 10 ms increments across -500..+500 ms.
                if (Math.abs(raw - 0.5f) <= 0.025f) return 0.5f;
                return Math.round(raw * 100f) / 100f;
            }
            if ("eqBass".equals(c.bind) || "eqMid".equals(c.bind) || "eqTreble".equals(c.bind)) {
                // -12..+12 dB in 1 dB steps with magnetic snap to 0 dB.
                if (Math.abs(raw - 0.5f) <= 0.025f) return 0.5f;
                return Math.round(raw * 24f) / 24f;
            }
            if ("volumeMax".equals(c.bind)) {
                // 100%..200% in 5% steps (default 130% = 0.3f).
                return Math.round(raw * 20f) / 20f;
            }
            if ("subFontSize".equals(c.bind)) {
                // 20..72 in 2pt steps.
                return Math.round(raw * 26f) / 26f;
            }
            if ("subOutline".equals(c.bind)) {
                // 0.0..4.0 in 0.2 steps (with snap to 1.65 default).
                float def = 1.65f / 4.0f;
                if (Math.abs(raw - def) <= 0.015f) return def;
                return Math.round(raw * 20f) / 20f;
            }
            if ("smbPrefetch".equals(c.bind)) {
                // Clean 0.5 s steps across 0.5..8.0 s (2.0 s = 3/15 = 0.2f).
                return Math.round(raw * 15f) / 15f;
            }
            if ("timeScaleSens".equals(c.bind)) {
                // 0.5x..2.0x in 0.1x steps (default 1.0x = 5/15 = 1/3).
                return Math.round(raw * 15f) / 15f;
            }
            if ("volume".equals(c.bind)) {
                float def = 2f / 3f;
                if (Math.abs(raw - def) <= 0.02f) return def;
            }
            return raw;
        }

        private void updateSlider(Comp c, float lx) {
            float pad = Math.min(12f, c.rw * 0.08f);
            float frac = Math.max(0f, Math.min(1f, (lx - (c.rx + pad)) / Math.max(1f, c.rw - 2f * pad)));
            float raw = c.min + frac * (c.max - c.min);
            float val = snapSliderValue(c, raw);
            float prev = getNum(c.bind, -1f);
            if (!c.bind.isEmpty()) state.put(c.bind, val);
            if (Math.abs(prev - val) > 1e-4f) {
                textDirty = true;
                if (listener != null && !c.bind.isEmpty()) {
                    listener.onSliderDrag(c.bind, val);
                }
            }
        }

        private void cancelLongPress() {
            if (pendingLongPress != null) {
                mainHandler.removeCallbacks(pendingLongPress);
                pendingLongPress = null;
            }
        }

        private void cancelTimeScale() {
            if (pendingTimeScale != null) {
                mainHandler.removeCallbacks(pendingTimeScale);
                pendingTimeScale = null;
            }
        }

        private void cancelPendingBlankTap() {
            if (pendingBlankTap != null) {
                mainHandler.removeCallbacks(pendingBlankTap);
                pendingBlankTap = null;
            }
        }

        private float parseMaxTimeScale() {
            String s = getStr("timeScaleMax", "4.0x");
            if (s.startsWith("2")) return 2.0f;
            if (s.startsWith("3")) return 3.0f;
            if (s.startsWith("6")) return 6.0f;
            if (s.startsWith("8")) return 8.0f;
            return 4.0f;
        }

        private float computeTimeScaleRate(float dx) {
            float sens = 0.5f + getNum("timeScaleSens", 1f / 3f) * 1.5f;
            float scaled = dx * sens;
            boolean allowRev = getBool("timeScaleReverse", true);
            float maxSpd = parseMaxTimeScale();
            if (Math.abs(scaled) < 18f) return 1.0f;
            if (scaled < 0f) {
                if (scaled > -46f) return 0.75f;
                if (scaled > -74f) return 0.5f;
                if (scaled > -102f) return 0.25f;
                if (!allowRev) return 0.25f;
                if (scaled > -132f) return -0.5f;
                if (scaled > -162f) return -1.0f;
                if (scaled > -192f) return -1.5f;
                return -2.0f;
            }
            float rate;
            if (scaled < 46f) rate = 1.25f;
            else if (scaled < 74f) rate = 1.5f;
            else if (scaled < 102f) rate = 2.0f;
            else if (scaled < 130f) rate = 2.5f;
            else if (scaled < 158f) rate = 3.0f;
            else if (scaled < 188f) rate = 4.0f;
            else if (scaled < 218f) rate = 6.0f;
            else rate = 8.0f;
            return Math.min(maxSpd, rate);
        }

        boolean onHover(int action, float px, float py) {
            if (action == MotionEvent.ACTION_HOVER_EXIT) {
                if (hoveredComp != null) {
                    hoveredComp = null;
                    return true;
                }
                return false;
            }
            float lx = px * (logicalW / Math.max(1f, surfW));
            float ly = py * (logicalH / Math.max(1f, surfH));
            Comp hit = hitTest(lx, ly);
            if (hit != hoveredComp) {
                hoveredComp = hit;
                focusedComp = null; // mouse hover replaces keyboard focus
                return true;
            }
            return false;
        }

        boolean onKeyNav(int keyCode) {
            if (activeView == null) return false;
            if (layoutDirty) solveLayout();
            hoveredComp = null;
            if (keyCode == KeyEvent.KEYCODE_DPAD_CENTER || keyCode == KeyEvent.KEYCODE_ENTER || keyCode == KeyEvent.KEYCODE_SPACE) {
                Comp c = focusedComp;
                if (c != null && !c.hidden && !c.layoutHidden) {
                    if (c.type == TY_TOGGLE) {
                        boolean next = !getBool(c.bind, false);
                        if (!c.bind.isEmpty()) state.put(c.bind, next);
                        textDirty = true;
                        setContinuous(true);
                        notifyBind(c);
                    } else if (c.type == TY_DROPDOWN && c.options.length > 0) {
                        String cur = getStr(c.bind, c.options[0]);
                        int idx = 0;
                        for (int i = 0; i < c.options.length; i++) if (cur.equals(c.options[i])) { idx = i; break; }
                        String next = c.options[(idx + 1) % c.options.length];
                        if (!c.bind.isEmpty()) state.put(c.bind, next);
                        if ("accentName".equals(c.bind)) applyAccent(next);
                        textDirty = true;
                        notifyBind(c);
                    } else if (c.type == TY_BUTTON || c.type == TY_BLOB) {
                        boolean handled = runOnClick(c);
                        if (!handled && c.navigate != null && !c.navigate.isEmpty()) {
                            navigateTo(c.navigate, c.transition, c.transitionDuration);
                        }
                    } else if (c.type == TY_INPUT && listener != null) {
                        listener.onAction(c.id, "focus");
                    }
                    return true;
                }
                return false;
            }
            List<Comp> nav = new ArrayList<>();
            for (Comp c : activeView.components) {
                if (c.hidden || c.layoutHidden) continue;
                if (c.type == TY_PANEL || c.type == TY_LABEL || c.type == TY_METER) continue;
                nav.add(c);
            }
            if (nav.isEmpty()) return false;
            int idx = focusedComp != null ? nav.indexOf(focusedComp) : -1;
            int dir = (keyCode == KeyEvent.KEYCODE_DPAD_UP || keyCode == KeyEvent.KEYCODE_DPAD_LEFT) ? -1 : 1;
            int nextIdx = (idx < 0) ? (dir > 0 ? 0 : nav.size() - 1) : ((idx + dir + nav.size()) % nav.size());
            focusedComp = nav.get(nextIdx);
            return true;
        }

        void onTouch(int action, float px, float py) {
            float lx = px * (logicalW / Math.max(1f, surfW));
            float ly = py * (logicalH / Math.max(1f, surfH));
            String vid = getActiveViewId();

            if (action == MotionEvent.ACTION_DOWN) {
                if (listener != null) listener.onUserInteraction();
                // Touch input never needs persistent hover/keyboard focus highlights
                hoveredComp = null;
                focusedComp = null;
                downLx = lx;
                downLy = ly;
                prevMoveLy = ly;
                lastMoveNs = SystemClock.elapsedRealtimeNanos();
                dragVelY = 0f;
                preTouchFlingVelY = vid.equals(flingViewId) ? flingVelY : 0f;
                caughtFling = Math.abs(preTouchFlingVelY) > 200f
                    || (vid.equals(listOffsetViewId) && Math.abs(listOffsetPx) > 2.5f)
                    || ("settings".equals(vid) && Math.abs(settingsOverscrollY) > 2.5f);
                flingVelY = 0f;
                flingCarryPx = 0f;
                listSpringVel = 0f;
                listSettling = false;
                settingsOverscrollVel = 0f;
                scrollAccumY = 0f;
                isScrolling = false;
                draggingScrollbar = false;
                longPressFired = false;
                playerGestureMode = 0;
                gestureAccumX = lx;
                gestureAccumY = ly;
                cancelLongPress();
                cancelTimeScale();
                touchSeq++;
                final int seq = touchSeq;

                if (layoutDirty) solveLayout();
                refreshScrollbarGeometry(vid);
                if (sbActive && lx >= sbTrackX - 24f && lx <= sbTrackX + 14f
                    && ly >= sbTrackTop - 8f && ly <= sbTrackBot + 8f) {
                    draggingScrollbar = true;
                    pressedComp = null;
                    dragSlider = null;
                    listOffsetPx = 0f;
                    listSpringVel = 0f;
                    listSettling = false;
                    pendingScrollSteps = 0;
                    settingsOverscrollY = 0f;
                    settingsOverscrollVel = 0f;
                    applyScrollbarDrag(vid, ly);
                    updateContinuousMode();
                    return;
                }

                Comp c = hitTest(lx, ly);
                pressedComp = c;
                if (c != null && c.type == TY_SLIDER) {
                    float def = sliderDefaultNorm(c.bind);
                    float cur = getNum(c.bind, def >= 0f ? def : 0.5f);
                    boolean modified = def >= 0f && Math.abs(cur - def) > 0.004f;
                    boolean hitResetBadge = modified
                        && lx >= c.rx + c.rw - 92f * c.rscale
                        && ly <= c.ry + c.rh * 0.52f;
                    if (hitResetBadge) {
                        state.put(c.bind, def);
                        textDirty = true;
                        pressedComp = null;
                        dragSlider = null;
                        if (listener != null) {
                            listener.onLongPress(c.id);
                        }
                    } else {
                        dragSlider = c;
                        updateSlider(c, lx);
                        if (listener != null) {
                            final String compId = c.id;
                            pendingLongPress = () -> host.queueEvent(() -> {
                                if (touchSeq == seq && dragSlider != null && compId.equals(dragSlider.id) && !isScrolling) {
                                    longPressFired = true;
                                    pressedComp = null;
                                    dragSlider = null;
                                    host.requestRender();
                                    listener.onLongPress(compId);
                                }
                            });
                            mainHandler.postDelayed(pendingLongPress, 520L);
                        }
                    }
                } else if (c != null && "p_btn_play".equals(c.id) && !controlsLocked && getBool("playHoldTimeScale", true) && listener != null) {
                    pendingTimeScale = () -> host.queueEvent(() -> {
                        if (touchSeq == seq && pressedComp != null && "p_btn_play".equals(pressedComp.id) && !isScrolling) {
                            timeScaleActive = true;
                            timeScaleStartX = downLx;
                            timeScaleRate = 1.0f;
                            pressedComp = null;
                            textDirty = true;
                            host.requestRender();
                            listener.onTimeScale(1.0f, false);
                        }
                    });
                    mainHandler.postDelayed(pendingTimeScale, 280L);
                } else if (c != null && (c.type == TY_BUTTON || c.type == TY_DROPDOWN || c.type == TY_TOGGLE) && listener != null) {
                    final String compId = c.id;
                    pendingLongPress = () -> host.queueEvent(() -> {
                        if (touchSeq == seq && pressedComp != null && compId.equals(pressedComp.id) && !isScrolling) {
                            longPressFired = true;
                            pressedComp = null;
                            host.requestRender();
                            listener.onLongPress(compId);
                        }
                    });
                    mainHandler.postDelayed(pendingLongPress, 480L);
                }
            } else if (action == MotionEvent.ACTION_MOVE) {
                long moveNowNs = SystemClock.elapsedRealtimeNanos();
                float sampleDt = (moveNowNs - lastMoveNs) / 1e9f;
                float sampleDy = ly - prevMoveLy;
                if (sampleDt > 0.002f && sampleDt < 0.25f) {
                    float instVel = sampleDy / sampleDt;
                    dragVelY = (dragVelY == 0f) ? instVel : (dragVelY * 0.42f + instVel * 0.58f);
                } else if (sampleDt >= 0.25f) {
                    dragVelY = 0f;
                }
                prevMoveLy = ly;
                lastMoveNs = moveNowNs;

                if (timeScaleActive) {
                    float rate = computeTimeScaleRate(lx - timeScaleStartX);
                    if (Math.abs(rate - timeScaleRate) > 0.001f) {
                        timeScaleRate = rate;
                        textDirty = true;
                        if (listener != null) listener.onTimeScale(rate, false);
                    }
                } else if (draggingScrollbar) {
                    applyScrollbarDrag(vid, ly);
                } else if ("player".equals(vid) && !controlsLocked && !pipMode && getBool("gesturePlayer", true)
                    && pressedComp == null && dragSlider == null) {
                    if (playerGestureMode == 0) {
                        float dx = lx - downLx;
                        float dy = ly - downLy;
                        if (Math.abs(dx) > 14f && Math.abs(dx) > Math.abs(dy) * 1.15f) {
                            playerGestureMode = 1;
                            cancelPendingBlankTap();
                            if (listener != null) listener.onPlayerGesture("seek", dx / Math.max(120f, logicalW), false);
                        } else if (Math.abs(dy) > 14f && Math.abs(dy) > Math.abs(dx) * 1.15f) {
                            playerGestureMode = (downLx < logicalW * 0.5f) ? 2 : 3;
                            gestureAccumY = ly;
                            cancelPendingBlankTap();
                            float step = -dy / Math.max(180f, logicalH * 0.55f);
                            if (listener != null) listener.onPlayerGesture(playerGestureMode == 2 ? "brightness" : "volume", step, false);
                        }
                    } else if (playerGestureMode == 1) {
                        float totalDx = lx - downLx;
                        if (listener != null) listener.onPlayerGesture("seek", totalDx / Math.max(120f, logicalW), false);
                    } else {
                        float step = -(ly - gestureAccumY) / Math.max(180f, logicalH * 0.55f);
                        gestureAccumY = ly;
                        if (Math.abs(step) > 0.0005f && listener != null) {
                            listener.onPlayerGesture(playerGestureMode == 2 ? "brightness" : "volume", step, false);
                        }
                    }
                } else if ("settings".equals(vid) && (settingsMaxScroll > 0.5f || getBool("scrollCarousel", true)) && (isScrolling || (Math.abs(ly - downLy) > 10f && Math.abs(ly - downLy) > Math.abs(lx - downLx)))) {
                    boolean inClip = lx >= clipX0 && lx <= clipX1 && ly >= clipY0 && ly <= clipY1;
                    if (isScrolling || inClip) {
                        if (!isScrolling) {
                            isScrolling = true;
                            pressedComp = null;
                            dragSlider = null;
                            cancelLongPress();
                        }
                        float dy = ly - downLy;
                        downLy = ly;
                        downLx = lx;
                        boolean carousel = getBool("scrollCarousel", true);
                        float rawNext = settingsScrollY - dy;
                        if (carousel && (rawNext < 0f || rawNext > settingsMaxScroll)) {
                            feelParams(feelScratch);
                            float maxOver = 46f * feelScratch[0];
                            float excess;
                            if (rawNext < 0f) {
                                settingsScrollY = 0f;
                                excess = -rawNext;
                            } else {
                                settingsScrollY = settingsMaxScroll;
                                excess = -(rawNext - settingsMaxScroll);
                            }
                            float resist = 1f + Math.abs(settingsOverscrollY) / (maxOver * 0.75f);
                            float nextOver = Math.max(-maxOver, Math.min(maxOver, settingsOverscrollY + excess / resist));
                            if (Math.abs(nextOver - settingsOverscrollY) > 0.15f) {
                                settingsOverscrollY = nextOver;
                                layoutDirty = true;
                                textDirty = true;
                            }
                        } else {
                            float nextScroll = Math.max(0f, Math.min(settingsMaxScroll, rawNext));
                            if (Math.abs(nextScroll - settingsScrollY) > 0.25f || Math.abs(settingsOverscrollY) > 0.1f) {
                                settingsScrollY = nextScroll;
                                settingsOverscrollY = 0f;
                                layoutDirty = true;
                                textDirty = true;
                            }
                        }
                    }
                } else if (dragSlider != null) {
                    if (Math.hypot(lx - downLx, ly - downLy) > 8f) {
                        cancelLongPress();
                    }
                    updateSlider(dragSlider, lx);
                } else if (!longPressFired && canScrollView(vid)) {
                    float dy = ly - downLy;
                    boolean carousel = getBool("scrollCarousel", true);
                    if (!isScrolling && Math.abs(dy) > 14f && Math.abs(dy) > Math.abs(lx - downLx)) {
                        isScrolling = true;
                        pressedComp = null;
                        cancelLongPress();
                        downLy = ly;
                        downLx = lx;
                        if (carousel) {
                            listOffsetViewId = vid;
                            applyListDragDelta(vid, dy * 0.65f);
                        } else {
                            scrollAccumY = dy;
                        }
                    } else if (isScrolling) {
                        float stepDy = ly - downLy;
                        downLy = ly;
                        downLx = lx;
                        if (carousel) {
                            listOffsetViewId = vid;
                            applyListDragDelta(vid, stepDy);
                        } else {
                            scrollAccumY += stepDy;
                            float stepPx = 46f;
                            int steps = 0;
                            while (scrollAccumY <= -stepPx) {
                                scrollAccumY += stepPx;
                                steps += 1; // drag up -> scroll down (+row)
                            }
                            while (scrollAccumY >= stepPx) {
                                scrollAccumY -= stepPx;
                                steps -= 1; // drag down -> scroll up (-row)
                            }
                            if (steps != 0 && listener != null) {
                                listener.onScroll(vid, steps);
                            }
                        }
                    }
                } else if (pressedComp != null) {
                    if (Math.hypot(lx - downLx, ly - downLy) > 22f) {
                        cancelLongPress();
                        cancelTimeScale();
                    }
                }
            } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
                cancelLongPress();
                cancelTimeScale();
                if (timeScaleActive) {
                    float finalRate = timeScaleRate;
                    timeScaleActive = false;
                    pressedComp = null;
                    dragSlider = null;
                    textDirty = true;
                    if (listener != null) listener.onTimeScale(finalRate, true);
                    updateContinuousMode();
                    return;
                }
                if (playerGestureMode != 0) {
                    int gMode = playerGestureMode;
                    playerGestureMode = 0;
                    pressedComp = null;
                    dragSlider = null;
                    String gKind = gMode == 1 ? "seek" : (gMode == 2 ? "brightness" : "volume");
                    float finalDelta = gMode == 1 ? ((lx - downLx) / Math.max(120f, logicalW)) : 0f;
                    if (listener != null) listener.onPlayerGesture(gKind, finalDelta, true);
                    updateContinuousMode();
                    return;
                }
                Comp c = pressedComp;
                Comp slider = dragSlider;
                boolean wasScroll = isScrolling || draggingScrollbar;
                boolean wasDragScroll = isScrolling && !draggingScrollbar;
                boolean wasCaught = caughtFling;
                boolean wasLong = longPressFired;
                if (draggingScrollbar) textDirty = true;
                pressedComp = null;
                dragSlider = null;
                isScrolling = false;
                draggingScrollbar = false;
                longPressFired = false;
                caughtFling = false;

                boolean carouselOn = getBool("scrollCarousel", true);
                if (action == MotionEvent.ACTION_UP && wasDragScroll && getBool("scrollMomentum", true)) {
                    long upNowNs = SystemClock.elapsedRealtimeNanos();
                    boolean movingAtLift = (upNowNs - lastMoveNs) < 95_000_000L;
                    if (movingAtLift && Math.abs(dragVelY) > 130f) {
                        float dir = Math.signum(dragVelY);
                        boolean sameAsCoasting = Math.abs(preTouchFlingVelY) > 120f && Math.signum(preTouchFlingVelY) == dir;
                        boolean rapidSameDir = (upNowNs - lastFlingUpNs) < 700_000_000L && lastFlingDir == dir;
                        if (sameAsCoasting || rapidSameDir) {
                            flingBoostStreak = Math.min(6, flingBoostStreak + 1);
                            float carry = sameAsCoasting ? (preTouchFlingVelY * 0.85f) : (dir * 520f * flingBoostStreak);
                            float mult = 1.15f + 0.38f * flingBoostStreak;
                            flingVelY = Math.max(-16_000f, Math.min(16_000f, carry + dragVelY * mult));
                        } else {
                            flingBoostStreak = 0;
                            flingVelY = Math.max(-6_500f, Math.min(6_500f, dragVelY * 1.18f));
                        }
                        flingViewId = vid;
                        flingCarryPx = 0f;
                        lastFlingUpNs = upNowNs;
                        lastFlingDir = dir;
                    } else {
                        flingBoostStreak = 0;
                    }
                } else {
                    flingBoostStreak = 0;
                }
                if (carouselOn && Math.abs(flingVelY) <= 18f) {
                    if (canScrollView(vid) && vid.equals(listOffsetViewId) && Math.abs(listOffsetPx) > 0.35f) {
                        beginCarouselSettle(vid, dragVelY * 0.25f);
                    } else if ("settings".equals(vid) && Math.abs(settingsOverscrollY) > 0.35f) {
                        settingsOverscrollVel = dragVelY * 0.20f;
                    }
                }
                preTouchFlingVelY = 0f;
                dragVelY = 0f;

                if (action == MotionEvent.ACTION_UP && !wasScroll && !wasLong && !wasCaught) {
                    if (c == null) {
                        if (holeX1 > holeX0 && lx >= holeX0 && lx <= holeX1 && ly >= holeY0 && ly <= holeY1) {
                            navigateTo("player", "fade", 0.22f);
                        } else if ("player".equals(vid) && !controlsLocked && !pipMode && getBool("gesturePlayer", true) && listener != null) {
                            long nowMs = SystemClock.elapsedRealtime();
                            if (nowMs - lastBlankTapMs < 280L && Math.abs(lx - lastBlankTapX) < 96f) {
                                cancelPendingBlankTap();
                                lastBlankTapMs = 0L;
                                float side = lx < logicalW * 0.5f ? -1f : 1f;
                                listener.onPlayerGesture("dtap", side, true);
                            } else {
                                lastBlankTapMs = nowMs;
                                lastBlankTapX = lx;
                                cancelPendingBlankTap();
                                final String tapVid = vid;
                                pendingBlankTap = () -> host.queueEvent(() -> {
                                    pendingBlankTap = null;
                                    if (listener != null) listener.onBlankTap(tapVid);
                                });
                                mainHandler.postDelayed(pendingBlankTap, 240L);
                            }
                        } else if (listener != null) {
                            listener.onBlankTap(vid);
                        }
                    } else if (c.type == TY_SLIDER) {
                        if (slider != null) notifyBind(c);
                    } else if (c.type == TY_TOGGLE) {
                        boolean next = !getBool(c.bind, false);
                        if (!c.bind.isEmpty()) state.put(c.bind, next);
                        textDirty = true;
                        setContinuous(true);
                        notifyBind(c);
                    } else if (c.type == TY_DROPDOWN && c.options.length > 0) {
                        String cur = getStr(c.bind, c.options[0]);
                        int idx = 0;
                        for (int i = 0; i < c.options.length; i++) if (cur.equals(c.options[i])) { idx = i; break; }
                        String next = c.options[(idx + 1) % c.options.length];
                        if (!c.bind.isEmpty()) state.put(c.bind, next);
                        if ("accentName".equals(c.bind)) applyAccent(next);
                        textDirty = true;
                        notifyBind(c);
                    } else if (c.type == TY_BUTTON || c.type == TY_BLOB) {
                        boolean handled = runOnClick(c);
                        if (!handled && c.navigate != null && !c.navigate.isEmpty()) {
                            navigateTo(c.navigate, c.transition, c.transitionDuration);
                        }
                    } else if (c.type == TY_INPUT) {
                        if (listener != null) listener.onAction(c.id, "focus");
                    }
                }
            }
            updateContinuousMode();
        }

        private void applyListDragDelta(String vid, float dy) {
            if (Math.abs(dy) < 0.01f) return;
            float pitch = listRowPitch(vid);
            feelParams(feelScratch);
            float maxOver = pitch * feelScratch[0];
            int[] m = scrollMetrics.get(vid);
            int baseOffset = m != null ? m[0] : 0;
            int visible = m != null ? m[1] : 1;
            int total = m != null ? m[2] : 0;
            int maxOff = Math.max(0, total - visible);
            int effOffset = Math.max(0, Math.min(maxOff, baseOffset + pendingScrollSteps));
            float effPx = listOffsetPx + pendingScrollSteps * pitch;

            boolean pullingTop = (effOffset <= 0 && (effPx + dy) > 0f);
            boolean pullingBot = (effOffset >= maxOff && (effPx + dy) < 0f);
            if (pullingTop || pullingBot) {
                float resist = 1f + Math.abs(effPx) / (pitch * 1.15f);
                float nextEff = Math.max(-maxOver, Math.min(maxOver, effPx + dy / resist));
                listOffsetPx = nextEff - pendingScrollSteps * pitch;
            } else {
                listOffsetPx += dy;
                effPx += dy;
                int steps = 0;
                while (effPx <= -pitch && effOffset < maxOff) {
                    effPx += pitch;
                    steps += 1;
                    effOffset += 1;
                }
                while (effPx >= pitch && effOffset > 0) {
                    effPx -= pitch;
                    steps -= 1;
                    effOffset -= 1;
                }
                if (effOffset <= 0 && effPx > 0f) {
                    float clamped = Math.min(maxOver, effPx * 0.55f);
                    listOffsetPx += (clamped - effPx);
                } else if (effOffset >= maxOff && effPx < 0f) {
                    float clamped = Math.max(-maxOver, effPx * 0.55f);
                    listOffsetPx += (clamped - effPx);
                }
                if (steps != 0) {
                    pendingScrollSteps += steps;
                    if (listener != null) listener.onScroll(vid, steps);
                }
            }
            textDirty = true;
        }

        private void beginCarouselSettle(String vid, float initialVel) {
            float pitch = listRowPitch(vid);
            int[] m = scrollMetrics.get(vid);
            int baseOffset = m != null ? m[0] : 0;
            int visible = m != null ? m[1] : 1;
            int total = m != null ? m[2] : 0;
            int maxOff = Math.max(0, total - visible);
            int effOffset = Math.max(0, Math.min(maxOff, baseOffset + pendingScrollSteps));
            float effPx = listOffsetPx + pendingScrollSteps * pitch;

            // If we are mid-way between two items (not overshooting), snap to the nearest item
            boolean overshotTop = (effOffset <= 0 && effPx > 0f);
            boolean overshotBot = (effOffset >= maxOff && effPx < 0f);
            if (!overshotTop && !overshotBot) {
                if (effPx <= -pitch * 0.45f && effOffset < maxOff) {
                    pendingScrollSteps += 1;
                    if (listener != null) listener.onScroll(vid, 1);
                } else if (effPx >= pitch * 0.45f && effOffset > 0) {
                    pendingScrollSteps -= 1;
                    if (listener != null) listener.onScroll(vid, -1);
                }
            }
            listOffsetViewId = vid;
            listSpringVel = initialVel;
            listSettling = true;
            textDirty = true;
        }

        private void notifyBind(Comp c) {
            if (listener != null && !c.bind.isEmpty()) listener.onBind(c.bind, state.get(c.bind));
        }

        private void setContinuous(boolean on) {
            if (continuousMode != on) {
                continuousMode = on;
                host.setRenderMode(on ? RENDERMODE_CONTINUOUSLY : RENDERMODE_WHEN_DIRTY);
            }
        }

        private void updateContinuousMode() {
            boolean need = transActive || Math.abs(flingVelY) > 18f
                || listSettling || Math.abs(listOffsetPx) > 0.35f
                || Math.abs(settingsOverscrollY) > 0.35f || Math.abs(settingsOverscrollVel) > 4f;
            // Only animate continuously on the player when showing the GPU visualizer (audio-only / no real video)
            if (activeView != null && "player".equals(activeView.id) && !realVideoActive && getBool("playing", false)) {
                need = true;
            }
            if (activeView != null) {
                for (Comp c : activeView.components) {
                    if (c.type == TY_TOGGLE) {
                        float tgt = getBool(c.bind, false) ? 1f : 0f;
                        if (Math.abs(c.toggleAnim - tgt) > 0.005f) need = true;
                    }
                }
            }
            setContinuous(need);
        }

        @Override
        public void onSurfaceCreated(GL10 gl, EGLConfig config) {
            glThread = Thread.currentThread();
            Log.i(TAG, "GLES Renderer: " + GLES30.glGetString(GLES30.GL_RENDERER) + " | " + GLES30.glGetString(GLES30.GL_VERSION));
            progBg = linkProg(VS_FULL, FS_BG);
            progInst = linkProg(VS_INST, FS_INST);
            progVideo = linkProg(VS_FULL, FS_VIDEO);
            progText = linkProg(VS_FULL, FS_TEXT);

            uBgSize = GLES30.glGetUniformLocation(progBg, "uSize");
            uBgRes = GLES30.glGetUniformLocation(progBg, "uRes");
            uBg0 = GLES30.glGetUniformLocation(progBg, "uBg0");
            uBg1 = GLES30.glGetUniformLocation(progBg, "uBg1");
            uBgAlpha = GLES30.glGetUniformLocation(progBg, "uBgAlpha");
            uBgHole = GLES30.glGetUniformLocation(progBg, "uHole");

            uInstTex = GLES30.glGetUniformLocation(progInst, "uCompTex");
            uInstSize = GLES30.glGetUniformLocation(progInst, "uSize");
            uInstRes = GLES30.glGetUniformLocation(progInst, "uRes");
            uInstT = GLES30.glGetUniformLocation(progInst, "uT");
            uInstBase = GLES30.glGetUniformLocation(progInst, "uBase");

            uVidSize = GLES30.glGetUniformLocation(progVideo, "uSize");
            uVidT = GLES30.glGetUniformLocation(progVideo, "uT");
            uVidProg = GLES30.glGetUniformLocation(progVideo, "uProg");
            uVidBri = GLES30.glGetUniformLocation(progVideo, "uBri");
            uVidHdr = GLES30.glGetUniformLocation(progVideo, "uHdr");
            uVidAnime = GLES30.glGetUniformLocation(progVideo, "uAnime");
            uVidLetterbox = GLES30.glGetUniformLocation(progVideo, "uLetterbox");

            uTxtTex = GLES30.glGetUniformLocation(progText, "uTxtTex");
            uTxtOffsetScaleAlpha = GLES30.glGetUniformLocation(progText, "uTx");

            int[] texIds = new int[2];
            GLES30.glGenTextures(2, texIds, 0);
            compTex = texIds[0];
            textTex = texIds[1];

            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, compTex);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_NEAREST);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexImage2D(GLES30.GL_TEXTURE_2D, 0, GLES30.GL_RGBA32F, 64, 8, 0, GLES30.GL_RGBA, GLES30.GL_FLOAT, null);

            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, textTex);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MIN_FILTER, GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_MAG_FILTER, GLES30.GL_LINEAR);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_S, GLES30.GL_CLAMP_TO_EDGE);
            GLES30.glTexParameteri(GLES30.GL_TEXTURE_2D, GLES30.GL_TEXTURE_WRAP_T, GLES30.GL_CLAMP_TO_EDGE);

            lastNs = SystemClock.elapsedRealtimeNanos();
            textDirty = true;
            layoutDirty = true;
        }

        @Override
        public void onSurfaceChanged(GL10 gl, int width, int height) {
            surfW = Math.max(64, width);
            surfH = Math.max(64, height);
            logicalW = surfW / dpr;
            logicalH = surfH / dpr;
            GLES30.glViewport(0, 0, surfW, surfH);
            if (textBmp != null) { textBmp.recycle(); textBmp = null; textCanvas = null; }
            layoutDirty = true;
            textDirty = true;
            Log.i(TAG, "Surface " + surfW + "x" + surfH + " (logical " + Math.round(logicalW) + "x" + Math.round(logicalH) + ", dpr=" + dpr + ")");
        }

        private String sliderRightText(Comp c, float v) {
            if ("progress".equals(c.bind)) {
                String tl = getStr("timeLabel", "");
                if (!tl.isEmpty()) return tl;
            } else if ("audioDelay".equals(c.bind) || "videoDelay".equals(c.bind) || "subDelay".equals(c.bind)) {
                int ms = Math.round((v - 0.5f) * 1000f);
                return (ms > 0 ? "+" : "") + ms + " ms";
            } else if ("eqBass".equals(c.bind) || "eqMid".equals(c.bind) || "eqTreble".equals(c.bind)) {
                int db = Math.round((v - 0.5f) * 24f);
                return (db > 0 ? "+" : "") + db + " dB";
            } else if ("volumeMax".equals(c.bind)) {
                return Math.round(100f + v * 100f) + "%";
            } else if ("subFontSize".equals(c.bind)) {
                return Math.round(20f + v * 52f) + " pt";
            } else if ("subOutline".equals(c.bind)) {
                return String.format(Locale.US, "%.1f", v * 4.0f);
            } else if ("smbPrefetch".equals(c.bind)) {
                float secs = 0.5f + v * 7.5f;
                return String.format(Locale.US, "%.1f s", secs);
            } else if ("timeScaleSens".equals(c.bind)) {
                float sens = 0.5f + v * 1.5f;
                return String.format(Locale.US, "%.1fx", sens);
            } else if ("volume".equals(c.bind)) {
                return Math.round(v * 150f) + "%";
            }
            return Math.round(v * 100f) + "%";
        }

        private void drawCompText(Comp c, float sx, float sy) {
            if (c.hidden || c.layoutHidden) return;
            String lbl = formatTemplate(c.label);
            float cx = c.rx + c.rw * 0.5f;
            float cy = c.ry + c.rh * 0.5f;
            float fs = c.rscale;
            if (c.type == TY_PANEL && !lbl.isEmpty()) {
                drawTxt(lbl, c.rx + 14f * fs, c.ry + 16f * fs, 11.2f * fs, 0xFF8CA4C8, Paint.Align.LEFT, true, sx, sy, c.rw - 28f * fs);
            } else if (c.type == TY_BUTTON) {
                boolean leftAlign = "left".equals(c.align);
                if (lbl.startsWith("@")) {
                    int sp = lbl.indexOf(' ');
                    String icon = sp > 0 ? lbl.substring(1, sp) : lbl.substring(1);
                    String rest = sp > 0 ? lbl.substring(sp + 1).trim() : "";
                    int iconCol = iconColorFor(icon);
                    if (rest.isEmpty()) {
                        float sz = Math.min(Math.min(c.rw, c.rh) * 0.48f, 22f * fs);
                        drawIcon(icon, cx, cy, Math.max(11f * fs, sz), iconCol, sx, sy);
                    } else if (leftAlign) {
                        float iconSz = Math.min(c.rh * 0.36f, 15f * fs);
                        float ix = c.rx + 18f * fs;
                        drawIcon(icon, ix, cy, Math.max(10f * fs, iconSz), iconCol, sx, sy);
                        float tx = c.rx + 33f * fs;
                        drawTxt(rest, tx, cy, c.rfs, 0xFFF5FAFF, Paint.Align.LEFT, true, sx, sy, c.rw - 44f * fs);
                    } else {
                        float iconSz = Math.min(c.rh * 0.44f, 17f * fs);
                        float gap = 6.5f * fs;
                        txtPaint.setTypeface(Typeface.DEFAULT_BOLD);
                        txtPaint.setTextSize(Math.max(10f, c.rfs * sy));
                        float rawTxtW = txtPaint.measureText(rest) / Math.max(1f, sx);
                        float maxTxtW = Math.max(12f, c.rw - iconSz - gap - 14f * fs);
                        float drawnTxtW = Math.min(rawTxtW, maxTxtW);
                        float totalW = iconSz + gap + drawnTxtW;
                        float startX = cx - totalW * 0.5f;
                        drawIcon(icon, startX + iconSz * 0.5f, cy, iconSz, iconCol, sx, sy);
                        drawTxt(rest, startX + iconSz + gap, cy, c.rfs, 0xFFF5FAFF, Paint.Align.LEFT, true, sx, sy, maxTxtW);
                    }
                } else {
                    float tx = leftAlign ? (c.rx + 14f * fs) : cx;
                    Paint.Align al = leftAlign ? Paint.Align.LEFT : Paint.Align.CENTER;
                    float padW = leftAlign ? (24f * fs) : (10f * fs);
                    drawTxt(lbl, tx, cy, c.rfs, 0xFFF5FAFF, al, true, sx, sy, c.rw - padW);
                }
            } else if (c.type == TY_LABEL) {
                Paint.Align al = "left".equals(c.align) ? Paint.Align.LEFT : "right".equals(c.align) ? Paint.Align.RIGHT : Paint.Align.CENTER;
                float lx = "left".equals(c.align) ? c.rx + 4f : "right".equals(c.align) ? c.rx + c.rw - 4f : cx;
                int col = Color.argb(255, Math.round(c.fillRgba[0] * 255), Math.round(c.fillRgba[1] * 255), Math.round(c.fillRgba[2] * 255));
                drawTxt(lbl, lx, cy, c.rfs, col, al, true, sx, sy, c.rw - 8f);
            } else if (c.type == TY_SLIDER) {
                float v = getNum(c.bind, 0.5f);
                float def = sliderDefaultNorm(c.bind);
                boolean modified = def >= 0f && Math.abs(v - def) > 0.004f;
                // Subtle vertical tick on the track marking default / 0 position
                if (def >= 0f && textCanvas != null) {
                    float ax = c.rx + 10f;
                    float bx = c.rx + c.rw - 10f;
                    float tx = (ax + (bx - ax) * def) * sx;
                    float ty = (cy + 4f) * sy;
                    float tickH = Math.max(4f, 5.5f * fs * sy);
                    iconStrokePaint.setStyle(Paint.Style.STROKE);
                    iconStrokePaint.setColor(0x88E6F2FF);
                    iconStrokePaint.setStrokeWidth(Math.max(1.4f, 1.3f * sx));
                    textCanvas.drawLine(tx, ty - tickH, tx, ty + tickH, iconStrokePaint);
                }
                String vStr = sliderRightText(c, v);
                if (lbl.startsWith("@")) {
                    int sp = lbl.indexOf(' ');
                    String icon = sp > 0 ? lbl.substring(1, sp) : lbl.substring(1);
                    String rest = sp > 0 ? lbl.substring(sp + 1).trim() : "";
                    float isz = 11.5f * fs;
                    drawIcon(icon, c.rx + 14f, c.ry + 4f * fs, isz, 0xFF9BB4D6, sx, sy);
                    if (!rest.isEmpty()) {
                        drawTxt(rest, c.rx + 24f, c.ry + 4f * fs, 10.5f * fs, 0xFF9BB4D6, Paint.Align.LEFT, true, sx, sy, c.rw * 0.52f);
                    }
                } else {
                    drawTxt(lbl, c.rx + 10f, c.ry + 4f * fs, 10.5f * fs, 0xFF9BB4D6, Paint.Align.LEFT, true, sx, sy, c.rw * 0.54f);
                }
                if (modified) {
                    drawIcon("undo", c.rx + c.rw - 14f, c.ry + 4f * fs, 10.5f * fs, 0xFFFFC65C, sx, sy);
                    drawTxt(vStr, c.rx + c.rw - 24f, c.ry + 4f * fs, 10.5f * fs, 0xFFFFD88A, Paint.Align.RIGHT, true, sx, sy, c.rw * 0.40f);
                } else {
                    drawTxt(vStr, c.rx + c.rw - 10f, c.ry + 4f * fs, 10.5f * fs, 0xFFE6F2FF, Paint.Align.RIGHT, true, sx, sy, c.rw * 0.45f);
                }
            } else if (c.type == TY_METER) {
                float v = getNum(c.bind, 0.0f);
                String str = lbl.isEmpty() ? Math.round(v * 100f) + "%" : (lbl + "  " + Math.round(v * 100f) + "%");
                drawTxt(str, cx, cy, 11.5f * fs, 0xFFF5FCFF, Paint.Align.CENTER, true, sx, sy, c.rw - 16f);
            } else if (c.type == TY_TOGGLE && !lbl.isEmpty()) {
                if (lbl.startsWith("@")) {
                    int sp = lbl.indexOf(' ');
                    String icon = sp > 0 ? lbl.substring(1, sp) : lbl.substring(1);
                    String rest = sp > 0 ? lbl.substring(sp + 1).trim() : "";
                    drawIcon(icon, c.rx + c.rw + 15f * fs, cy, 14f * fs, 0xFFCFE0F8, sx, sy);
                    if (!rest.isEmpty()) {
                        drawTxt(rest, c.rx + c.rw + 27f * fs, cy, 11.5f * fs, 0xFFCFE0F8, Paint.Align.LEFT, true, sx, sy, 230f * fs);
                    }
                } else {
                    drawTxt(lbl, c.rx + c.rw + 9f * fs, cy, 11.5f * fs, 0xFFCFE0F8, Paint.Align.LEFT, true, sx, sy, 260f * fs);
                }
            } else if (c.type == TY_INPUT) {
                String val = getStr(c.bind, "");
                drawIcon("search", c.rx + 15f * fs, cy, 12.5f * fs, 0xFF7B93B2, sx, sy);
                drawTxt(val.isEmpty() ? "Search files…" : val, c.rx + 28f * fs, cy, 12.5f * fs, val.isEmpty() ? 0xFF677C99 : 0xFFEEF6FF, Paint.Align.LEFT, false, sx, sy, c.rw - 38f * fs);
                if (!lbl.isEmpty()) drawTxt(lbl, c.rx + 2f, c.ry - 9f * fs, 10f * fs, 0xFF8DA6C8, Paint.Align.LEFT, true, sx, sy, c.rw);
            } else if (c.type == TY_DROPDOWN) {
                drawTxt(getStr(c.bind, ""), c.rx + 12f, cy, 12.2f * fs, 0xFFE8F2FF, Paint.Align.LEFT, false, sx, sy, c.rw - 30f);
                if (!lbl.isEmpty() && !c.hideAboveLabel) drawTxt(lbl, c.rx + 2f, c.ry - 9f * fs, 10f * fs, 0xFF8DA6C8, Paint.Align.LEFT, true, sx, sy, c.rw);
            }
        }

        private static int iconColorFor(String icon) {
            if ("fav".equals(icon) || "favdir".equals(icon) || "undo".equals(icon) || "lock".equals(icon)) return 0xFFFFC65C;
            if ("dir".equals(icon) || "share".equals(icon) || "shares".equals(icon) || "video".equals(icon)
                || "refresh".equals(icon) || "queue".equals(icon) || "pip".equals(icon) || "link".equals(icon)) return 0xFF63E6D3;
            if ("audio".equals(icon)) return 0xFFC5B3FF;
            if ("stop".equals(icon) || "close".equals(icon)) return 0xFFFF8F9B;
            return 0xFFF5FAFF;
        }

        /**
         * Crisp geometric vector icon renderer drawn directly into the cached
         * high-DPI overlay canvas (zero emoji/font dependencies, 0 Hz idle).
         */
        private void drawIcon(String name, float lx, float ly, float sz, int color, float sx, float sy) {
            if (name == null || name.isEmpty() || textCanvas == null) return;
            float x = lx * sx;
            float y = ly * sy;
            float r = sz * 0.5f * Math.min(sx, sy);
            float sw = Math.max(1.8f, r * 0.22f);

            iconFillPaint.setStyle(Paint.Style.FILL);
            iconFillPaint.setColor(color);
            iconStrokePaint.setStyle(Paint.Style.STROKE);
            iconStrokePaint.setColor(color);
            iconStrokePaint.setStrokeWidth(sw);
            iconStrokePaint.setStrokeCap(Paint.Cap.ROUND);
            iconStrokePaint.setStrokeJoin(Paint.Join.ROUND);

            switch (name) {
                case "play": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.42f, y - r * 0.72f);
                    iconPath.lineTo(x + r * 0.78f, y);
                    iconPath.lineTo(x - r * 0.42f, y + r * 0.72f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "pause": {
                    float bw = r * 0.34f;
                    float bh = r * 1.32f;
                    float rr = bw * 0.35f;
                    iconRect.set(x - r * 0.52f, y - bh * 0.5f, x - r * 0.52f + bw, y + bh * 0.5f);
                    textCanvas.drawRoundRect(iconRect, rr, rr, iconFillPaint);
                    iconRect.set(x + r * 0.52f - bw, y - bh * 0.5f, x + r * 0.52f, y + bh * 0.5f);
                    textCanvas.drawRoundRect(iconRect, rr, rr, iconFillPaint);
                    break;
                }
                case "stop": {
                    float s = r * 0.60f;
                    iconRect.set(x - s, y - s, x + s, y + s);
                    textCanvas.drawRoundRect(iconRect, r * 0.22f, r * 0.22f, iconFillPaint);
                    break;
                }
                case "prev": {
                    float bw = r * 0.24f;
                    float bh = r * 1.18f;
                    iconRect.set(x - r * 0.68f, y - bh * 0.5f, x - r * 0.68f + bw, y + bh * 0.5f);
                    textCanvas.drawRoundRect(iconRect, bw * 0.4f, bw * 0.4f, iconFillPaint);
                    iconPath.reset();
                    iconPath.moveTo(x + r * 0.68f, y - r * 0.58f);
                    iconPath.lineTo(x - r * 0.24f, y);
                    iconPath.lineTo(x + r * 0.68f, y + r * 0.58f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "next": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.68f, y - r * 0.58f);
                    iconPath.lineTo(x + r * 0.24f, y);
                    iconPath.lineTo(x - r * 0.68f, y + r * 0.58f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    float bw = r * 0.24f;
                    float bh = r * 1.18f;
                    iconRect.set(x + r * 0.68f - bw, y - bh * 0.5f, x + r * 0.68f, y + bh * 0.5f);
                    textCanvas.drawRoundRect(iconRect, bw * 0.4f, bw * 0.4f, iconFillPaint);
                    break;
                }
                case "rw": {
                    // Double rewind triangles
                    iconPath.reset();
                    iconPath.moveTo(x, y - r * 0.54f);
                    iconPath.lineTo(x - r * 0.78f, y);
                    iconPath.lineTo(x, y + r * 0.54f);
                    iconPath.close();
                    iconPath.moveTo(x + r * 0.78f, y - r * 0.54f);
                    iconPath.lineTo(x, y);
                    iconPath.lineTo(x + r * 0.78f, y + r * 0.54f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "ff": {
                    // Double fast-forward triangles
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.78f, y - r * 0.54f);
                    iconPath.lineTo(x, y);
                    iconPath.lineTo(x - r * 0.78f, y + r * 0.54f);
                    iconPath.close();
                    iconPath.moveTo(x, y - r * 0.54f);
                    iconPath.lineTo(x + r * 0.78f, y);
                    iconPath.lineTo(x, y + r * 0.54f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "undo": {
                    // Counter-clockwise curved reset/undo arrow
                    iconRect.set(x - r * 0.62f, y - r * 0.62f, x + r * 0.62f, y + r * 0.62f);
                    textCanvas.drawArc(iconRect, -135f, 275f, false, iconStrokePaint);
                    float ax = x - r * 0.44f;
                    float ay = y - r * 0.44f;
                    iconPath.reset();
                    iconPath.moveTo(ax - r * 0.14f, ay - r * 0.34f);
                    iconPath.lineTo(ax - r * 0.16f, ay + r * 0.16f);
                    iconPath.lineTo(ax + r * 0.34f, ay + r * 0.14f);
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    break;
                }
                case "back": {
                    iconPath.reset();
                    iconPath.moveTo(x + r * 0.12f, y - r * 0.58f);
                    iconPath.lineTo(x - r * 0.56f, y);
                    iconPath.lineTo(x + r * 0.12f, y + r * 0.58f);
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    textCanvas.drawLine(x - r * 0.50f, y, x + r * 0.68f, y, iconStrokePaint);
                    break;
                }
                case "up": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.54f, y - r * 0.08f);
                    iconPath.lineTo(x, y - r * 0.62f);
                    iconPath.lineTo(x + r * 0.54f, y - r * 0.08f);
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    textCanvas.drawLine(x, y - r * 0.56f, x, y + r * 0.62f, iconStrokePaint);
                    break;
                }
                case "settings": {
                    // Crisp 8-tooth gear
                    textCanvas.drawCircle(x, y, r * 0.48f, iconStrokePaint);
                    for (int i = 0; i < 8; i++) {
                        double a = i * Math.PI * 0.25;
                        float ca = (float) Math.cos(a), sa = (float) Math.sin(a);
                        textCanvas.drawLine(x + ca * r * 0.58f, y + sa * r * 0.58f,
                            x + ca * r * 0.88f, y + sa * r * 0.88f, iconStrokePaint);
                    }
                    break;
                }
                case "fullscreen": {
                    float d = r * 0.66f;
                    float leg = r * 0.36f;
                    // Top-left
                    textCanvas.drawLine(x - d, y - d, x - d + leg, y - d, iconStrokePaint);
                    textCanvas.drawLine(x - d, y - d, x - d, y - d + leg, iconStrokePaint);
                    // Top-right
                    textCanvas.drawLine(x + d, y - d, x + d - leg, y - d, iconStrokePaint);
                    textCanvas.drawLine(x + d, y - d, x + d, y - d + leg, iconStrokePaint);
                    // Bottom-left
                    textCanvas.drawLine(x - d, y + d, x - d + leg, y + d, iconStrokePaint);
                    textCanvas.drawLine(x - d, y + d, x - d, y + d - leg, iconStrokePaint);
                    // Bottom-right
                    textCanvas.drawLine(x + d, y + d, x + d - leg, y + d, iconStrokePaint);
                    textCanvas.drawLine(x + d, y + d, x + d, y + d - leg, iconStrokePaint);
                    break;
                }
                case "tracks": {
                    float w = r * 0.72f;
                    textCanvas.drawLine(x - w, y - r * 0.45f, x + w, y - r * 0.45f, iconStrokePaint);
                    textCanvas.drawLine(x - w, y, x + w, y, iconStrokePaint);
                    textCanvas.drawLine(x - w, y + r * 0.45f, x + w, y + r * 0.45f, iconStrokePaint);
                    textCanvas.drawCircle(x - w * 0.35f, y - r * 0.45f, sw * 0.9f, iconFillPaint);
                    textCanvas.drawCircle(x + w * 0.35f, y, sw * 0.9f, iconFillPaint);
                    textCanvas.drawCircle(x - w * 0.15f, y + r * 0.45f, sw * 0.9f, iconFillPaint);
                    break;
                }
                case "vol": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.72f, y - r * 0.28f);
                    iconPath.lineTo(x - r * 0.30f, y - r * 0.28f);
                    iconPath.lineTo(x + r * 0.14f, y - r * 0.68f);
                    iconPath.lineTo(x + r * 0.14f, y + r * 0.68f);
                    iconPath.lineTo(x - r * 0.30f, y + r * 0.28f);
                    iconPath.lineTo(x - r * 0.72f, y + r * 0.28f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    iconRect.set(x + r * 0.05f, y - r * 0.38f, x + r * 0.56f, y + r * 0.38f);
                    textCanvas.drawArc(iconRect, -50f, 100f, false, iconStrokePaint);
                    iconRect.set(x + r * 0.15f, y - r * 0.64f, x + r * 0.85f, y + r * 0.64f);
                    textCanvas.drawArc(iconRect, -52f, 104f, false, iconStrokePaint);
                    break;
                }
                case "bright": {
                    textCanvas.drawCircle(x, y, r * 0.36f, iconFillPaint);
                    for (int i = 0; i < 8; i++) {
                        double a = i * Math.PI * 0.25;
                        float ca = (float) Math.cos(a), sa = (float) Math.sin(a);
                        textCanvas.drawLine(x + ca * r * 0.56f, y + sa * r * 0.56f,
                            x + ca * r * 0.86f, y + sa * r * 0.86f, iconStrokePaint);
                    }
                    break;
                }
                case "sub": {
                    iconRect.set(x - r * 0.82f, y - r * 0.58f, x + r * 0.82f, y + r * 0.58f);
                    textCanvas.drawRoundRect(iconRect, r * 0.22f, r * 0.22f, iconStrokePaint);
                    textCanvas.drawLine(x - r * 0.48f, y + r * 0.05f, x - r * 0.05f, y + r * 0.05f, iconStrokePaint);
                    textCanvas.drawLine(x + r * 0.14f, y + r * 0.05f, x + r * 0.48f, y + r * 0.05f, iconStrokePaint);
                    textCanvas.drawLine(x - r * 0.48f, y + r * 0.32f, x + r * 0.28f, y + r * 0.32f, iconStrokePaint);
                    break;
                }
                case "home": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.72f, y - r * 0.04f);
                    iconPath.lineTo(x, y - r * 0.70f);
                    iconPath.lineTo(x + r * 0.72f, y - r * 0.04f);
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.52f, y - r * 0.12f);
                    iconPath.lineTo(x - r * 0.52f, y + r * 0.64f);
                    iconPath.lineTo(x + r * 0.52f, y + r * 0.64f);
                    iconPath.lineTo(x + r * 0.52f, y - r * 0.12f);
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    break;
                }
                case "library": {
                    float s = r * 0.30f;
                    float off = r * 0.36f;
                    float cr = r * 0.12f;
                    iconRect.set(x - off - s, y - off - s, x - off + s, y - off + s);
                    textCanvas.drawRoundRect(iconRect, cr, cr, iconStrokePaint);
                    iconRect.set(x + off - s, y - off - s, x + off + s, y - off + s);
                    textCanvas.drawRoundRect(iconRect, cr, cr, iconStrokePaint);
                    iconRect.set(x - off - s, y + off - s, x - off + s, y + off + s);
                    textCanvas.drawRoundRect(iconRect, cr, cr, iconStrokePaint);
                    iconRect.set(x + off - s, y + off - s, x + off + s, y + off + s);
                    textCanvas.drawRoundRect(iconRect, cr, cr, iconStrokePaint);
                    break;
                }
                case "dir":
                case "shares":
                case "share": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.76f, y - r * 0.48f);
                    iconPath.lineTo(x - r * 0.18f, y - r * 0.48f);
                    iconPath.lineTo(x, y - r * 0.28f);
                    iconPath.lineTo(x + r * 0.76f, y - r * 0.28f);
                    iconPath.lineTo(x + r * 0.76f, y + r * 0.56f);
                    iconPath.lineTo(x - r * 0.76f, y + r * 0.56f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    break;
                }
                case "video": {
                    iconRect.set(x - r * 0.76f, y - r * 0.54f, x + r * 0.76f, y + r * 0.54f);
                    textCanvas.drawRoundRect(iconRect, r * 0.20f, r * 0.20f, iconStrokePaint);
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.18f, y - r * 0.26f);
                    iconPath.lineTo(x + r * 0.30f, y);
                    iconPath.lineTo(x - r * 0.18f, y + r * 0.26f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "audio": {
                    textCanvas.drawCircle(x - r * 0.22f, y + r * 0.44f, r * 0.26f, iconFillPaint);
                    textCanvas.drawLine(x + r * 0.02f, y + r * 0.40f, x + r * 0.02f, y - r * 0.64f, iconStrokePaint);
                    textCanvas.drawLine(x + r * 0.02f, y - r * 0.64f, x + r * 0.56f, y - r * 0.42f, iconStrokePaint);
                    break;
                }
                case "fav":
                case "favdir": {
                    iconPath.reset();
                    for (int i = 0; i < 10; i++) {
                        double a = -Math.PI * 0.5 + i * Math.PI * 0.2;
                        float rad = (i % 2 == 0) ? r * 0.78f : r * 0.34f;
                        float px = x + (float) Math.cos(a) * rad;
                        float py = y + (float) Math.sin(a) * rad;
                        if (i == 0) iconPath.moveTo(px, py); else iconPath.lineTo(px, py);
                    }
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "file": {
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.56f, y - r * 0.72f);
                    iconPath.lineTo(x + r * 0.16f, y - r * 0.72f);
                    iconPath.lineTo(x + r * 0.56f, y - r * 0.30f);
                    iconPath.lineTo(x + r * 0.56f, y + r * 0.72f);
                    iconPath.lineTo(x - r * 0.56f, y + r * 0.72f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconStrokePaint);
                    break;
                }
                case "scan": {
                    textCanvas.drawCircle(x, y + r * 0.36f, r * 0.16f, iconFillPaint);
                    iconRect.set(x - r * 0.44f, y - r * 0.08f, x + r * 0.44f, y + r * 0.80f);
                    textCanvas.drawArc(iconRect, -135f, 90f, false, iconStrokePaint);
                    iconRect.set(x - r * 0.76f, y - r * 0.40f, x + r * 0.76f, y + r * 1.12f);
                    textCanvas.drawArc(iconRect, -135f, 90f, false, iconStrokePaint);
                    break;
                }
                case "add": {
                    float d = r * 0.62f;
                    textCanvas.drawLine(x - d, y, x + d, y, iconStrokePaint);
                    textCanvas.drawLine(x, y - d, x, y + d, iconStrokePaint);
                    break;
                }
                case "search": {
                    float cr = r * 0.46f;
                    textCanvas.drawCircle(x - r * 0.14f, y - r * 0.14f, cr, iconStrokePaint);
                    textCanvas.drawLine(x + r * 0.20f, y + r * 0.20f, x + r * 0.66f, y + r * 0.66f, iconStrokePaint);
                    break;
                }
                case "player": {
                    textCanvas.drawCircle(x, y, r * 0.72f, iconStrokePaint);
                    iconPath.reset();
                    iconPath.moveTo(x - r * 0.22f, y - r * 0.34f);
                    iconPath.lineTo(x + r * 0.38f, y);
                    iconPath.lineTo(x - r * 0.22f, y + r * 0.34f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "lock": {
                    iconRect.set(x - r * 0.58f, y - r * 0.08f, x + r * 0.58f, y + r * 0.72f);
                    textCanvas.drawRoundRect(iconRect, r * 0.18f, r * 0.18f, iconStrokePaint);
                    iconRect.set(x - r * 0.36f, y - r * 0.72f, x + r * 0.36f, y + r * 0.02f);
                    textCanvas.drawArc(iconRect, 180f, 180f, false, iconStrokePaint);
                    textCanvas.drawLine(x - r * 0.36f, y - r * 0.35f, x - r * 0.36f, y - r * 0.08f, iconStrokePaint);
                    textCanvas.drawLine(x + r * 0.36f, y - r * 0.35f, x + r * 0.36f, y - r * 0.08f, iconStrokePaint);
                    textCanvas.drawCircle(x, y + r * 0.32f, r * 0.13f, iconFillPaint);
                    break;
                }
                case "unlock": {
                    iconRect.set(x - r * 0.58f, y - r * 0.08f, x + r * 0.58f, y + r * 0.72f);
                    textCanvas.drawRoundRect(iconRect, r * 0.18f, r * 0.18f, iconStrokePaint);
                    iconRect.set(x - r * 0.36f, y - r * 0.74f, x + r * 0.36f, y + r * 0.0f);
                    textCanvas.drawArc(iconRect, 180f, 145f, false, iconStrokePaint);
                    textCanvas.drawLine(x - r * 0.36f, y - r * 0.37f, x - r * 0.36f, y - r * 0.08f, iconStrokePaint);
                    textCanvas.drawCircle(x, y + r * 0.32f, r * 0.12f, iconFillPaint);
                    break;
                }
                case "refresh": {
                    float rr = r * 0.64f;
                    iconRect.set(x - rr, y - rr, x + rr, y + rr);
                    textCanvas.drawArc(iconRect, -40f, 290f, false, iconStrokePaint);
                    float ax = x + rr * 0.76f;
                    float ay = y - rr * 0.64f;
                    iconPath.reset();
                    iconPath.moveTo(ax, ay - r * 0.24f);
                    iconPath.lineTo(ax + r * 0.26f, ay + r * 0.16f);
                    iconPath.lineTo(ax - r * 0.22f, ay + r * 0.16f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "close": {
                    float d = r * 0.56f;
                    textCanvas.drawLine(x - d, y - d, x + d, y + d, iconStrokePaint);
                    textCanvas.drawLine(x + d, y - d, x - d, y + d, iconStrokePaint);
                    break;
                }
                case "queue": {
                    float lx0 = x - r * 0.72f;
                    float rx0 = x + r * 0.72f;
                    textCanvas.drawLine(lx0, y - r * 0.46f, rx0, y - r * 0.46f, iconStrokePaint);
                    textCanvas.drawLine(lx0, y, x + r * 0.14f, y, iconStrokePaint);
                    textCanvas.drawLine(lx0, y + r * 0.46f, x + r * 0.14f, y + r * 0.46f, iconStrokePaint);
                    iconPath.reset();
                    iconPath.moveTo(x + r * 0.34f, y - r * 0.04f);
                    iconPath.lineTo(x + r * 0.78f, y + r * 0.24f);
                    iconPath.lineTo(x + r * 0.34f, y + r * 0.52f);
                    iconPath.close();
                    textCanvas.drawPath(iconPath, iconFillPaint);
                    break;
                }
                case "pip": {
                    iconRect.set(x - r * 0.78f, y - r * 0.56f, x + r * 0.78f, y + r * 0.56f);
                    textCanvas.drawRoundRect(iconRect, r * 0.18f, r * 0.18f, iconStrokePaint);
                    iconRect.set(x + r * 0.04f, y + r * 0.02f, x + r * 0.62f, y + r * 0.42f);
                    textCanvas.drawRoundRect(iconRect, r * 0.10f, r * 0.10f, iconFillPaint);
                    break;
                }
                case "link": {
                    float gr = r * 0.72f;
                    textCanvas.drawCircle(x, y, gr, iconStrokePaint);
                    iconRect.set(x - gr * 0.46f, y - gr, x + gr * 0.46f, y + gr);
                    textCanvas.drawOval(iconRect, iconStrokePaint);
                    textCanvas.drawLine(x - gr, y, x + gr, y, iconStrokePaint);
                    break;
                }
                default:
                    break;
            }
        }

        private void rebuildTextTexture() {
            if (activeView == null || surfW <= 0 || surfH <= 0) return;
            if (textBmp == null || textBmp.isRecycled()) {
                textBmp = Bitmap.createBitmap(surfW, surfH, Bitmap.Config.ARGB_8888);
                textCanvas = new Canvas(textBmp);
            }
            textCanvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR);
            float sx = surfW / Math.max(1f, logicalW);
            float sy = surfH / Math.max(1f, logicalH);

            boolean isPlayer = "player".equals(activeView.id);
            boolean overlayOnly = isPlayer && realVideoActive && videoFrameReady && !transActive && !oscVisible;

            if (!overlayOnly) {
                boolean hasClip = clipX1 > clipX0 && clipY1 > clipY0;
                boolean hasListSlide = Math.abs(listOffsetPx) > 0.1f
                    && activeView.id.equals(listOffsetViewId)
                    && computeListClip(activeView.id, listClipRect);
                if (hasClip) {
                    textCanvas.save();
                    textCanvas.clipRect(clipX0 * sx, clipY0 * sy, clipX1 * sx, clipY1 * sy);
                    for (Comp c : activeView.components) {
                        if (c.scrollable) drawCompText(c, sx, sy);
                    }
                    textCanvas.restore();
                    for (Comp c : activeView.components) {
                        if (!c.scrollable) drawCompText(c, sx, sy);
                    }
                } else if (hasListSlide) {
                    for (Comp c : activeView.components) {
                        if (!isListRowComp(activeView.id, c)) drawCompText(c, sx, sy);
                    }
                    textCanvas.save();
                    textCanvas.clipRect(listClipRect[0] * sx, listClipRect[1] * sy, listClipRect[2] * sx, listClipRect[3] * sy);
                    textCanvas.translate(0f, listOffsetPx * sy);
                    for (Comp c : activeView.components) {
                        if (isListRowComp(activeView.id, c)) drawCompText(c, sx, sy);
                    }
                    textCanvas.restore();
                } else {
                    for (Comp c : activeView.components) {
                        drawCompText(c, sx, sy);
                    }
                }
                drawListEdgeFades(sx, sy);
                drawScrollbar(sx, sy);
            }
            drawPlayerOverlays(sx, sy);

            GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, textTex);
            GLUtils.texImage2D(GLES30.GL_TEXTURE_2D, 0, textBmp, 0);
            textDirty = false;
            if (dragSlider == null && !isScrolling && !draggingScrollbar && !timeScaleActive
                && playerHintText.isEmpty() && Math.abs(flingVelY) <= 18f
                && !listSettling && Math.abs(listOffsetPx) <= 0.35f
                && Math.abs(settingsOverscrollY) <= 0.35f && textBmp != null) {
                textBmp.recycle();
                textBmp = null;
                textCanvas = null;
            }
        }

        private void drawPlayerOverlays(float sx, float sy) {
            if (activeView == null || !"player".equals(activeView.id) || pipMode || textCanvas == null) return;
            int accentCol = "Amber".equals(lastAccent) ? 0xFFFFC65C
                : "Violet".equals(lastAccent) ? 0xFFB49BFF : 0xFF35E0C8;

            // 1. Centered gesture / feedback HUD pill
            if (!playerHintText.isEmpty() && !timeScaleActive) {
                float pillH = 38f;
                float pillW = Math.max(108f, Math.min(logicalW - 48f, playerHintText.length() * 8.6f + 34f));
                float px0 = (logicalW - pillW) * 0.5f;
                float py0 = logicalH * 0.36f - pillH * 0.5f;
                iconFillPaint.setStyle(Paint.Style.FILL);
                iconFillPaint.setColor(0xE60D131D);
                iconRect.set(px0 * sx, py0 * sy, (px0 + pillW) * sx, (py0 + pillH) * sy);
                textCanvas.drawRoundRect(iconRect, 14f * sx, 14f * sy, iconFillPaint);
                iconStrokePaint.setStyle(Paint.Style.STROKE);
                iconStrokePaint.setColor(accentCol);
                iconStrokePaint.setStrokeWidth(Math.max(1.8f, 1.5f * sx));
                textCanvas.drawRoundRect(iconRect, 14f * sx, 14f * sy, iconStrokePaint);
                drawTxt(playerHintText, logicalW * 0.5f, py0 + pillH * 0.5f, 13.5f, 0xFFF5FAFF, Paint.Align.CENTER, true, sx, sy, pillW - 18f);
            }

            // 2. Press-and-hold Play Time-Scale Shuttle Bar
            if (timeScaleActive) {
                boolean allowRev = getBool("timeScaleReverse", true);
                float maxSpd = parseMaxTimeScale();
                float barW = Math.min(logicalW - 36f, 340f);
                float barH = 66f;
                float bx0 = (logicalW - barW) * 0.5f;
                float by0 = Math.max(54f, logicalH * 0.54f - barH * 0.5f);
                iconFillPaint.setStyle(Paint.Style.FILL);
                iconFillPaint.setColor(0xF00B1018);
                iconRect.set(bx0 * sx, by0 * sy, (bx0 + barW) * sx, (by0 + barH) * sy);
                textCanvas.drawRoundRect(iconRect, 16f * sx, 16f * sy, iconFillPaint);

                int borderCol = timeScaleRate < 0f ? 0xFFFF8F9B : (timeScaleRate > 1.01f ? accentCol : 0xFFFFC65C);
                iconStrokePaint.setStyle(Paint.Style.STROKE);
                iconStrokePaint.setColor(borderCol);
                iconStrokePaint.setStrokeWidth(Math.max(2f, 1.6f * sx));
                textCanvas.drawRoundRect(iconRect, 16f * sx, 16f * sy, iconStrokePaint);

                String rateLbl;
                if (timeScaleRate < 0f) {
                    rateLbl = String.format(java.util.Locale.US, "REV  %.2gx", Math.abs(timeScaleRate));
                } else {
                    rateLbl = String.format(java.util.Locale.US, "%.2gx", timeScaleRate);
                }
                drawTxt(rateLbl, logicalW * 0.5f, by0 + 18f, 14.5f, borderCol, Paint.Align.CENTER, true, sx, sy, barW - 24f);
                drawTxt(allowRev ? "-2x" : "0.25x", bx0 + 14f, by0 + 18f, 10.2f, 0xFF9EB3CE, Paint.Align.LEFT, true, sx, sy, 48f);
                drawTxt(String.format(java.util.Locale.US, "%.0fx", maxSpd), bx0 + barW - 14f, by0 + 18f, 10.2f, 0xFF9EB3CE, Paint.Align.RIGHT, true, sx, sy, 48f);

                // Shuttle track & thumb
                float trX0 = bx0 + 20f;
                float trX1 = bx0 + barW - 20f;
                float trY = by0 + 44f;
                iconFillPaint.setColor(0xFF263345);
                iconRect.set(trX0 * sx, (trY - 3f) * sy, trX1 * sx, (trY + 3f) * sy);
                textCanvas.drawRoundRect(iconRect, 3f * sx, 3f * sy, iconFillPaint);

                // Center 1x notch
                float midX = (trX0 + trX1) * 0.5f;
                iconFillPaint.setColor(0xFF9FB4CE);
                iconRect.set((midX - 1.2f) * sx, (trY - 7f) * sy, (midX + 1.2f) * sx, (trY + 7f) * sy);
                textCanvas.drawRect(iconRect, iconFillPaint);

                // Map current rate to normalized [-1..+1] thumb position around center 1.0x
                float norm;
                if (timeScaleRate < 1.0f) {
                    if (allowRev) {
                        if (timeScaleRate >= 0.25f) norm = -((1.0f - timeScaleRate) / 0.75f) * 0.45f;
                        else norm = -0.45f - (Math.min(2.0f, Math.abs(timeScaleRate)) / 2.0f) * 0.55f;
                    } else {
                        norm = -((1.0f - Math.max(0.25f, timeScaleRate)) / 0.75f);
                    }
                } else {
                    norm = (timeScaleRate - 1.0f) / Math.max(1.0f, maxSpd - 1.0f);
                }
                norm = Math.max(-1f, Math.min(1f, norm));
                float thumbX = midX + norm * ((trX1 - trX0) * 0.5f);

                // Active fill from 1x center to thumb
                iconFillPaint.setColor(borderCol);
                iconRect.set(Math.min(midX, thumbX) * sx, (trY - 3.5f) * sy, Math.max(midX, thumbX) * sx, (trY + 3.5f) * sy);
                textCanvas.drawRoundRect(iconRect, 3.5f * sx, 3.5f * sy, iconFillPaint);
                textCanvas.drawCircle(thumbX * sx, trY * sy, 8.5f * Math.min(sx, sy), iconFillPaint);
                iconFillPaint.setColor(0xFF0A0F16);
                textCanvas.drawCircle(thumbX * sx, trY * sy, 3.5f * Math.min(sx, sy), iconFillPaint);
            }
        }

        /**
         * Seamless visual scroll-continuation cue: when there are more items above
         * or below the visible list window, smoothly fade the top half of the first
         * visible item and/or the bottom half of the last visible item into the card
         * background without shifting alignment or spacing.
         */
        private void drawListEdgeFades(float sx, float sy) {
            if (activeView == null || textCanvas == null) return;
            String vid = activeView.id;
            if (!canScrollView(vid)) return;
            int[] m = scrollMetrics.get(vid);
            if (m == null || m[2] <= m[1]) return;

            int offset = m[0];
            int visible = m[1];
            int total = m[2];
            int maxOff = Math.max(0, total - visible);
            float pitch = listRowPitch(vid);
            float slideRows = vid.equals(listOffsetViewId) ? (listOffsetPx / Math.max(1f, pitch)) : 0f;
            float virtPos = offset - slideRows;
            float topStrength = Math.max(0f, Math.min(1f, virtPos * 2f));
            float botStrength = Math.max(0f, Math.min(1f, (maxOff - virtPos) * 2f));
            if (topStrength <= 0.01f && botStrength <= 0.01f) return;

            Comp firstRow = null, lastRow = null;
            for (Comp c : activeView.components) {
                if (c.hidden || c.layoutHidden || !isListRowComp(vid, c)) continue;
                if (firstRow == null || c.ry < firstRow.ry) firstRow = c;
                if (lastRow == null || c.ry > lastRow.ry) lastRow = c;
            }
            if (firstRow == null || lastRow == null) return;

            float x0 = firstRow.rx - 2f;
            float x1 = firstRow.rx + firstRow.rw + 2f;
            fadePaint.setStyle(Paint.Style.FILL);

            if (topStrength > 0.01f) {
                float y0 = (firstRow.ry - 3f) * sy;
                float y1 = (firstRow.ry + firstRow.rh * 0.64f) * sy;
                int aEdge = Math.round(0xEE * topStrength);
                int aMid = Math.round(0x90 * topStrength);
                fadePaint.setShader(new LinearGradient(
                    0f, y0, 0f, y1,
                    new int[]{Color.argb(aEdge, 0x16, 0x1C, 0x24), Color.argb(aMid, 0x16, 0x1C, 0x24), Color.argb(0, 0x16, 0x1C, 0x24)},
                    new float[]{0f, 0.48f, 1f},
                    Shader.TileMode.CLAMP
                ));
                textCanvas.drawRect(x0 * sx, y0, x1 * sx, y1, fadePaint);
            }

            if (botStrength > 0.01f) {
                float y0 = (lastRow.ry + lastRow.rh * 0.36f) * sy;
                float y1 = (lastRow.ry + lastRow.rh + 3f) * sy;
                int aEdge = Math.round(0xEE * botStrength);
                int aMid = Math.round(0x90 * botStrength);
                fadePaint.setShader(new LinearGradient(
                    0f, y0, 0f, y1,
                    new int[]{Color.argb(0, 0x16, 0x1C, 0x24), Color.argb(aMid, 0x16, 0x1C, 0x24), Color.argb(aEdge, 0x16, 0x1C, 0x24)},
                    new float[]{0f, 0.52f, 1f},
                    Shader.TileMode.CLAMP
                ));
                textCanvas.drawRect(x0 * sx, y0, x1 * sx, y1, fadePaint);
            }
            fadePaint.setShader(null);
        }

        private void drawScrollbar(float sx, float sy) {
            if (activeView == null || textCanvas == null) return;
            String vid = activeView.id;
            refreshScrollbarGeometry(vid);
            if (!sbActive) return;

            float railW = 3.6f;
            float thumbW = draggingScrollbar ? 7.2f : 5.0f;
            float travel = Math.max(0f, (sbTrackBot - sbTrackTop) - sbThumbH);
            float thumbTop = sbTrackTop + sbFrac * travel;
            float thumbBot = thumbTop + sbThumbH;

            // Subtle track rail
            iconFillPaint.setStyle(Paint.Style.FILL);
            iconFillPaint.setColor(0x55304258);
            iconRect.set((sbTrackX - railW * 0.5f) * sx, sbTrackTop * sy, (sbTrackX + railW * 0.5f) * sx, sbTrackBot * sy);
            textCanvas.drawRoundRect(iconRect, railW * 0.5f * sx, railW * 0.5f * sy, iconFillPaint);

            // Accent-tinted draggable thumb
            int accentCol = "Amber".equals(lastAccent) ? 0xFFFFC65C
                : "Violet".equals(lastAccent) ? 0xFFB49BFF : 0xFF35E0C8;
            int thumbCol = draggingScrollbar ? accentCol : ((accentCol & 0x00FFFFFF) | 0xCC000000);
            iconFillPaint.setColor(thumbCol);
            iconRect.set((sbTrackX - thumbW * 0.5f) * sx, thumbTop * sy, (sbTrackX + thumbW * 0.5f) * sx, thumbBot * sy);
            textCanvas.drawRoundRect(iconRect, thumbW * 0.5f * sx, thumbW * 0.5f * sy, iconFillPaint);

            // Floating jump pill while actively scrubbing the scrollbar
            if (draggingScrollbar) {
                String label = "settings".equals(vid)
                    ? (Math.round(sbFrac * 100f) + "%")
                    : scrollHints.getOrDefault(vid, Math.round(sbFrac * 100f) + "%");
                if (label != null && !label.isEmpty()) {
                    float cy = (thumbTop + thumbBot) * 0.5f;
                    float pillH = 26f;
                    float pillW = Math.max(46f, label.length() * 7.6f + 18f);
                    float px1 = sbTrackX - 14f;
                    float px0 = px1 - pillW;
                    float py0 = Math.max(sbTrackTop, Math.min(sbTrackBot - pillH, cy - pillH * 0.5f));
                    iconFillPaint.setColor(0xEB101722);
                    iconRect.set(px0 * sx, py0 * sy, px1 * sx, (py0 + pillH) * sy);
                    textCanvas.drawRoundRect(iconRect, 9f * sx, 9f * sy, iconFillPaint);
                    iconStrokePaint.setStyle(Paint.Style.STROKE);
                    iconStrokePaint.setColor(accentCol);
                    iconStrokePaint.setStrokeWidth(Math.max(1.5f, 1.3f * sx));
                    textCanvas.drawRoundRect(iconRect, 9f * sx, 9f * sy, iconStrokePaint);
                    drawTxt(label, (px0 + px1) * 0.5f, py0 + pillH * 0.5f, 11.2f, 0xFFF4FAFF, Paint.Align.CENTER, true, sx, sy, pillW - 8f);
                }
            }
        }

        private void drawTxt(String s, float lx, float ly, float sz, int color, Paint.Align align, boolean bold, float sx, float sy, float maxLogicalW) {
            if (s == null || s.isEmpty()) return;
            txtPaint.setColor(color);
            txtPaint.setTextAlign(align);
            txtPaint.setTypeface(bold ? Typeface.DEFAULT_BOLD : Typeface.DEFAULT);
            txtPaint.setTextSize(Math.max(10f, sz * sy));
            CharSequence clipped = s;
            if (maxLogicalW > 12f) {
                clipped = TextUtils.ellipsize(s, txtPaint, maxLogicalW * sx, TextUtils.TruncateAt.END);
            }
            Paint.FontMetrics fm = txtPaint.getFontMetrics();
            float baseY = ly * sy - (fm.ascent + fm.descent) * 0.5f;
            textCanvas.drawText(clipped, 0, clipped.length(), lx * sx, baseY, txtPaint);
        }

        @Override
        public void onDrawFrame(GL10 gl) {
            glThread = Thread.currentThread();
            if (activeView == null) return;
            long drawStartNs = SystemClock.elapsedRealtimeNanos();
            long nowNs = drawStartNs;
            float dt = Math.min(0.05f, Math.max(0.001f, (nowNs - lastNs) / 1e9f));
            lastNs = nowNs;
            timeSec += dt;

            // Step view transition
            float vDx = 0f, vDy = 0f, vScale = 1f, vAlpha = 1f, vGlow = 0f;
            if (transActive) {
                transElapsed += dt;
                if (!transSwitched && transElapsed >= transDur * 0.5f) {
                    transSwitched = true;
                    switchViewImmediate(transToId);
                }
                if (transElapsed >= transDur) {
                    if (!transSwitched) switchViewImmediate(transToId);
                    transActive = false;
                } else {
                    float p = Math.max(0f, Math.min(1f, transElapsed / transDur));
                    boolean out = p < 0.5f;
                    float rawU = out ? (p * 2f) : (1f - (p - 0.5f) * 2f);
                    float u = rawU < 0.5f ? 4f * rawU * rawU * rawU : 1f - (float) Math.pow(-2f * rawU + 2f, 3) * 0.5f;
                    float dir = out ? -1f : 1f;
                    vAlpha = Math.max(0f, Math.min(1f, 1f - u));
                    if ("slide_left".equals(transType)) vDx = dir * logicalW * 0.48f * u;
                    else if ("slide_right".equals(transType)) vDx = -dir * logicalW * 0.48f * u;
                    else if ("zoom_bloom".equals(transType)) { vScale = 1f + (out ? 0.22f : -0.20f) * u; vGlow = 12f * u; }
                }
            }

            // Step weighted scroll fling inertia + carousel item settle + rubber-band overscroll rebound
            boolean flingActive = false;
            boolean carouselMode = getBool("scrollCarousel", true);
            if (!carouselMode && (Math.abs(listOffsetPx) > 0.01f || listSettling || pendingScrollSteps != 0 || Math.abs(settingsOverscrollY) > 0.01f)) {
                listOffsetPx = 0f;
                listSpringVel = 0f;
                listSettling = false;
                pendingScrollSteps = 0;
                settingsOverscrollY = 0f;
                settingsOverscrollVel = 0f;
                layoutDirty = true;
                textDirty = true;
            }
            if (Math.abs(flingVelY) > 18f) {
                if (!activeView.id.equals(flingViewId) || !getBool("scrollMomentum", true)) {
                    flingVelY = 0f;
                    flingCarryPx = 0f;
                    flingBoostStreak = 0;
                } else {
                    float stepDy = flingVelY * dt;
                    if ("settings".equals(flingViewId) && settingsMaxScroll > 0.5f) {
                        float rawNext = settingsScrollY - stepDy;
                        if (carouselMode && (rawNext < 0f || rawNext > settingsMaxScroll)) {
                            feelParams(feelScratch);
                            float maxOver = 46f * feelScratch[0];
                            if (rawNext < 0f) {
                                settingsScrollY = 0f;
                                settingsOverscrollY = Math.min(maxOver, settingsOverscrollY - rawNext);
                            } else {
                                settingsScrollY = settingsMaxScroll;
                                settingsOverscrollY = Math.max(-maxOver, settingsOverscrollY - (rawNext - settingsMaxScroll));
                            }
                            settingsOverscrollVel = Math.max(-maxOver * 9f, Math.min(maxOver * 9f, flingVelY * 0.42f));
                            flingVelY = 0f;
                            layoutDirty = true;
                            textDirty = true;
                            flingActive = true;
                        } else {
                            float nextScroll = Math.max(0f, Math.min(settingsMaxScroll, rawNext));
                            if (Math.abs(nextScroll - settingsScrollY) > 0.1f) {
                                settingsScrollY = nextScroll;
                                layoutDirty = true;
                                textDirty = true;
                            } else {
                                flingVelY = 0f;
                            }
                        }
                    } else if (canScrollView(flingViewId)) {
                        int[] m = scrollMetrics.get(flingViewId);
                        int offset = m != null ? m[0] : 0;
                        int visible = m != null ? m[1] : 1;
                        int total = m != null ? m[2] : 0;
                        int maxOff = Math.max(0, total - visible);
                        if (carouselMode) {
                            listOffsetViewId = flingViewId;
                            float pitch = listRowPitch(flingViewId);
                            feelParams(feelScratch);
                            float maxOver = pitch * feelScratch[0];
                            int effOffset = Math.max(0, Math.min(maxOff, offset + pendingScrollSteps));
                            float effPx = listOffsetPx + pendingScrollSteps * pitch;
                            boolean hitTop = (effOffset <= 0 && (effPx + stepDy) > 0f);
                            boolean hitBot = (effOffset >= maxOff && (effPx + stepDy) < 0f);
                            if (hitTop || hitBot) {
                                // Overshoot past first/last item and hand off to rubber-band rebound spring
                                float impVel = Math.max(-pitch * 13f, Math.min(pitch * 13f, flingVelY * 0.48f));
                                float nextEff = Math.max(-maxOver, Math.min(maxOver, effPx + impVel * dt));
                                listOffsetPx = nextEff - pendingScrollSteps * pitch;
                                listSpringVel = impVel;
                                listSettling = true;
                                flingVelY = 0f;
                                flingCarryPx = 0f;
                                textDirty = true;
                                flingActive = true;
                            } else {
                                listOffsetPx += stepDy;
                                effPx += stepDy;
                                int steps = 0;
                                while (effPx <= -pitch && effOffset < maxOff) {
                                    effPx += pitch;
                                    steps += 1;
                                    effOffset += 1;
                                }
                                while (effPx >= pitch && effOffset > 0) {
                                    effPx -= pitch;
                                    steps -= 1;
                                    effOffset -= 1;
                                }
                                if (steps != 0) {
                                    pendingScrollSteps += steps;
                                    if (listener != null) listener.onScroll(flingViewId, steps);
                                }
                                // Check if we just crossed into the top/bottom boundary during this tick
                                if ((effOffset <= 0 && effPx > 0f) || (effOffset >= maxOff && effPx < 0f)) {
                                    float impVel = Math.max(-pitch * 13f, Math.min(pitch * 13f, flingVelY * 0.48f));
                                    float clampedEff = Math.max(-maxOver, Math.min(maxOver, effPx));
                                    listOffsetPx = clampedEff - pendingScrollSteps * pitch;
                                    listSpringVel = impVel;
                                    listSettling = true;
                                    flingVelY = 0f;
                                }
                                textDirty = true;
                            }
                        } else {
                            boolean atTop = m != null && m[0] <= 0 && flingVelY > 0f;
                            boolean atBot = m != null && (m[0] >= maxOff) && flingVelY < 0f;
                            if (atTop || atBot || m == null || m[2] <= m[1]) {
                                flingVelY = 0f;
                                flingCarryPx = 0f;
                            } else {
                                flingCarryPx += stepDy;
                                float stepPx = 44f;
                                int steps = 0;
                                while (flingCarryPx <= -stepPx) {
                                    flingCarryPx += stepPx;
                                    steps += 1;
                                }
                                while (flingCarryPx >= stepPx) {
                                    flingCarryPx -= stepPx;
                                    steps -= 1;
                                }
                                if (steps != 0 && listener != null) {
                                    listener.onScroll(flingViewId, steps);
                                }
                            }
                        }
                    } else {
                        flingVelY = 0f;
                    }
                    if (Math.abs(flingVelY) > 0f) {
                        // Lighter friction at high multi-fling speeds so stacked flicks glide far
                        double friction = Math.abs(flingVelY) > 2800f ? 2.0 : 3.0;
                        flingVelY *= (float) Math.exp(-friction * dt);
                        if (carouselMode && canScrollView(flingViewId) && Math.abs(flingVelY) <= 115f) {
                            // Coasting slowed down -> smoothly settle onto nearest carousel item
                            beginCarouselSettle(flingViewId, flingVelY * 0.45f);
                            flingVelY = 0f;
                            flingCarryPx = 0f;
                            flingActive = true;
                        } else if (Math.abs(flingVelY) <= 18f) {
                            flingVelY = 0f;
                            flingCarryPx = 0f;
                        } else {
                            flingActive = true;
                        }
                    }
                }
            }

            // Step carousel settle / rubber-band rebound spring for list views
            if (carouselMode && !isScrolling && (listSettling || Math.abs(listOffsetPx) > 0.35f || pendingScrollSteps != 0)) {
                if (!activeView.id.equals(listOffsetViewId)) {
                    listOffsetPx = 0f;
                    listSpringVel = 0f;
                    listSettling = false;
                    pendingScrollSteps = 0;
                } else {
                    float pitch = listRowPitch(listOffsetViewId);
                    feelParams(feelScratch);
                    float maxOver = pitch * feelScratch[0];
                    int[] m = scrollMetrics.get(listOffsetViewId);
                    int offset = m != null ? m[0] : 0;
                    int visible = m != null ? m[1] : 1;
                    int total = m != null ? m[2] : 0;
                    int maxOff = Math.max(0, total - visible);
                    int effOffset = Math.max(0, Math.min(maxOff, offset + pendingScrollSteps));
                    float effPx = listOffsetPx + pendingScrollSteps * pitch;
                    boolean isOvershoot = (effOffset <= 0 && effPx > 0f) || (effOffset >= maxOff && effPx < 0f);
                    float k = isOvershoot ? feelScratch[1] : feelScratch[3];
                    float c = isOvershoot ? feelScratch[2] : feelScratch[4];
                    float accel = -k * effPx - c * listSpringVel;
                    listSpringVel += accel * dt;
                    effPx += listSpringVel * dt;
                    if (effPx > maxOver) {
                        effPx = maxOver;
                        if (listSpringVel > 0f) listSpringVel = 0f;
                    } else if (effPx < -maxOver) {
                        effPx = -maxOver;
                        if (listSpringVel < 0f) listSpringVel = 0f;
                    }
                    listOffsetPx = effPx - pendingScrollSteps * pitch;
                    textDirty = true;
                    if (pendingScrollSteps == 0 && Math.abs(listOffsetPx) < 0.35f && Math.abs(listSpringVel) < 4.5f) {
                        listOffsetPx = 0f;
                        listSpringVel = 0f;
                        listSettling = false;
                    } else {
                        flingActive = true;
                    }
                }
            }

            // Step rubber-band rebound spring for Settings view
            if (carouselMode && !isScrolling && "settings".equals(activeView.id)
                && (Math.abs(settingsOverscrollY) > 0.35f || Math.abs(settingsOverscrollVel) > 4f)) {
                feelParams(feelScratch);
                float maxOver = 46f * feelScratch[0];
                float accel = -feelScratch[1] * settingsOverscrollY - feelScratch[2] * settingsOverscrollVel;
                settingsOverscrollVel += accel * dt;
                settingsOverscrollY += settingsOverscrollVel * dt;
                if (settingsOverscrollY > maxOver) {
                    settingsOverscrollY = maxOver;
                    if (settingsOverscrollVel > 0f) settingsOverscrollVel = 0f;
                } else if (settingsOverscrollY < -maxOver) {
                    settingsOverscrollY = -maxOver;
                    if (settingsOverscrollVel < 0f) settingsOverscrollVel = 0f;
                }
                layoutDirty = true;
                textDirty = true;
                if (Math.abs(settingsOverscrollY) < 0.35f && Math.abs(settingsOverscrollVel) < 4.5f) {
                    settingsOverscrollY = 0f;
                    settingsOverscrollVel = 0f;
                } else {
                    flingActive = true;
                }
            }

            if (layoutDirty) solveLayout();

            boolean isPlayer = "player".equals(activeView.id);
            boolean transparentVideo = isPlayer && realVideoActive && videoFrameReady && !transActive;
            boolean loadingVideo = isPlayer && realVideoActive && !videoFrameReady;
            boolean hasPlayerOverlay = isPlayer && !pipMode && (timeScaleActive || !playerHintText.isEmpty());
            boolean overlayOnly = transparentVideo && !oscVisible && hasPlayerOverlay;
            boolean drawChrome = !pipMode && (controlsLocked && isPlayer ? oscVisible : (!transparentVideo || oscVisible || hasPlayerOverlay));

            // Step toggle springs
            boolean animNeedsNext = transActive || flingActive || (isPlayer && !realVideoActive && getBool("playing", false));
            for (Comp c : activeView.components) {
                if (c.type == TY_TOGGLE) {
                    float tgt = getBool(c.bind, false) ? 1f : 0f;
                    if (Math.abs(c.toggleAnim - tgt) > 0.003f) {
                        c.toggleAnim += (tgt - c.toggleAnim) * Math.min(1f, dt * 16f);
                        animNeedsNext = true;
                    } else {
                        c.toggleAnim = tgt;
                    }
                }
            }

            if (drawChrome && textDirty) rebuildTextTexture();

            // 1. Clear & Background pass
            if (transparentVideo) {
                // Transparent GL overlay: live libmpv hardware video shines straight through!
                GLES30.glClearColor(0f, 0f, 0f, 0f);
                GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT);
                GLES30.glDisable(GLES30.GL_BLEND);
            } else if (loadingVideo) {
                // Solid black curtain until the first frame of the new video renders.
                GLES30.glClearColor(0f, 0f, 0f, 1f);
                GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT);
                GLES30.glDisable(GLES30.GL_BLEND);
            } else if (isPlayer) {
                // Audio-only / idle ambient GPU backdrop modulated by Bend core/viz.bend
                GLES30.glClearColor(0f, 0f, 0f, 1f);
                GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT);
                GLES30.glDisable(GLES30.GL_BLEND);
                GLES30.glUseProgram(progVideo);
                GLES30.glUniform2f(uVidSize, logicalW, logicalH);
                GLES30.glUniform1f(uVidT, timeSec);
                GLES30.glUniform1f(uVidProg, getNum("progress", 0.0f));
                GLES30.glUniform1f(uVidBri, getNum("brightness", 0.85f));
                GLES30.glUniform1f(uVidHdr, (getBool("hdr", true) ? 1.05f : 0.85f) + vizLevel * 0.45f);
                GLES30.glUniform1i(uVidAnime, "Anime4K".equals(getStr("shader", "FSR")) ? 1 : 0);
                GLES30.glUniform1i(uVidLetterbox, "21:9".equals(getStr("aspect", "Fit")) ? 1 : 0);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 3);
            } else {
                boolean hasHole = holeX1 > holeX0 && holeY1 > holeY0 && !transActive;
                GLES30.glClearColor(0f, 0f, 0f, hasHole ? 0f : 1f);
                GLES30.glClear(GLES30.GL_COLOR_BUFFER_BIT);
                GLES30.glDisable(GLES30.GL_BLEND);
                if (activeView.bgAlpha > 0.001f) {
                    GLES30.glUseProgram(progBg);
                    GLES30.glUniform2f(uBgSize, logicalW, logicalH);
                    GLES30.glUniform2f(uBgRes, surfW, surfH);
                    GLES30.glUniform3f(uBg0, bg0[0], bg0[1], bg0[2]);
                    GLES30.glUniform3f(uBg1, bg1[0], bg1[1], bg1[2]);
                    GLES30.glUniform1f(uBgAlpha, activeView.bgAlpha);
                    if (hasHole) {
                        GLES30.glUniform4f(uBgHole, holeX0, holeY0, holeX1, holeY1);
                    } else {
                        GLES30.glUniform4f(uBgHole, 0f, 0f, 0f, 0f);
                    }
                    GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 3);
                }
            }

            // 2. Hardware-Instanced SDF Draw Call (split into scissored scrollable + unclipped pinned when scrolling)
            if (drawChrome) {
                boolean hasClip = clipX1 > clipX0 && clipY1 > clipY0 && !transActive;
                boolean hasListSlide = !hasClip && !transActive
                    && Math.abs(listOffsetPx) > 0.1f
                    && activeView.id.equals(listOffsetViewId)
                    && computeListClip(activeView.id, listClipRect);
                int rowStride = 64 * 4;
                int totalCount = 0;
                int scrollCount = 0;
                int nonListCount = 0;
                if (overlayOnly) {
                    totalCount = 0;
                } else if (hasClip) {
                    for (int pass = 0; pass < 2; pass++) {
                        boolean wantScroll = (pass == 0);
                        for (int k = 0; k < activeView.components.size() && totalCount < 60; k++) {
                            Comp c = activeView.components.get(k);
                            if (c.hidden || c.layoutHidden || c.scrollable != wantScroll) continue;
                            packComp(totalCount, c, rowStride, vDx, vDy, vScale, vAlpha, vGlow);
                            totalCount++;
                            if (wantScroll) scrollCount++;
                        }
                    }
                } else if (hasListSlide) {
                    // Draw non-list chrome (including list card panel) first, then scissored sliding list rows on top
                    for (int k = 0; k < activeView.components.size() && totalCount < 60; k++) {
                        Comp c = activeView.components.get(k);
                        if (c.hidden || c.layoutHidden || isListRowComp(activeView.id, c)) continue;
                        packComp(totalCount, c, rowStride, vDx, vDy, vScale, vAlpha, vGlow);
                        totalCount++;
                        nonListCount++;
                    }
                    for (int k = 0; k < activeView.components.size() && totalCount < 60; k++) {
                        Comp c = activeView.components.get(k);
                        if (c.hidden || c.layoutHidden || !isListRowComp(activeView.id, c)) continue;
                        float edgeAlpha = listEdgeAlpha(c, listOffsetPx, listClipRect);
                        packComp(totalCount, c, rowStride, vDx, vDy + listOffsetPx, vScale, vAlpha * edgeAlpha, vGlow);
                        totalCount++;
                    }
                } else {
                    for (int i = 0; i < activeView.components.size() && totalCount < 60; i++) {
                        Comp c = activeView.components.get(i);
                        if (c.hidden || c.layoutHidden) continue;
                        packComp(totalCount, c, rowStride, vDx, vDy, vScale, vAlpha, vGlow);
                        totalCount++;
                    }
                }

                if (totalCount > 0) {
                    texBuf.clear();
                    texBuf.put(texArr);
                    texBuf.position(0);
                    GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
                    GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, compTex);
                    GLES30.glPixelStorei(GLES30.GL_UNPACK_ROW_LENGTH, 64);
                    GLES30.glTexSubImage2D(GLES30.GL_TEXTURE_2D, 0, 0, 0, totalCount, 8, GLES30.GL_RGBA, GLES30.GL_FLOAT, texBuf);
                    GLES30.glPixelStorei(GLES30.GL_UNPACK_ROW_LENGTH, 0);

                    GLES30.glEnable(GLES30.GL_BLEND);
                    GLES30.glBlendFunc(GLES30.GL_ONE, GLES30.GL_ONE_MINUS_SRC_ALPHA);
                    GLES30.glUseProgram(progInst);
                    GLES30.glUniform1i(uInstTex, 0);
                    GLES30.glUniform2f(uInstSize, logicalW, logicalH);
                    GLES30.glUniform2f(uInstRes, surfW, surfH);
                    GLES30.glUniform1f(uInstT, timeSec);

                    if (hasClip) {
                        if (scrollCount > 0) {
                            float sx = surfW / Math.max(1f, logicalW);
                            float sy = surfH / Math.max(1f, logicalH);
                            int scX = Math.max(0, Math.round(clipX0 * sx));
                            int scW = Math.max(1, Math.round((clipX1 - clipX0) * sx));
                            int scYTop = Math.round(clipY0 * sy);
                            int scYBot = Math.round(clipY1 * sy);
                            int scY = Math.max(0, surfH - scYBot);
                            int scH = Math.max(1, scYBot - scYTop);
                            GLES30.glEnable(GLES30.GL_SCISSOR_TEST);
                            GLES30.glScissor(scX, scY, scW, scH);
                            GLES30.glUniform1i(uInstBase, 0);
                            GLES30.glDrawArraysInstanced(GLES30.GL_TRIANGLE_STRIP, 0, 4, scrollCount);
                            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                        }
                        int pinnedCount = totalCount - scrollCount;
                        if (pinnedCount > 0) {
                            GLES30.glUniform1i(uInstBase, scrollCount);
                            GLES30.glDrawArraysInstanced(GLES30.GL_TRIANGLE_STRIP, 0, 4, pinnedCount);
                        }
                    } else if (hasListSlide) {
                        if (nonListCount > 0) {
                            GLES30.glUniform1i(uInstBase, 0);
                            GLES30.glDrawArraysInstanced(GLES30.GL_TRIANGLE_STRIP, 0, 4, nonListCount);
                        }
                        int listCount = totalCount - nonListCount;
                        if (listCount > 0) {
                            float sx = surfW / Math.max(1f, logicalW);
                            float sy = surfH / Math.max(1f, logicalH);
                            int scX = Math.max(0, Math.round(listClipRect[0] * sx));
                            int scW = Math.max(1, Math.round((listClipRect[2] - listClipRect[0]) * sx));
                            int scYTop = Math.round(listClipRect[1] * sy);
                            int scYBot = Math.round(listClipRect[3] * sy);
                            int scY = Math.max(0, surfH - scYBot);
                            int scH = Math.max(1, scYBot - scYTop);
                            GLES30.glEnable(GLES30.GL_SCISSOR_TEST);
                            GLES30.glScissor(scX, scY, scW, scH);
                            GLES30.glUniform1i(uInstBase, nonListCount);
                            GLES30.glDrawArraysInstanced(GLES30.GL_TRIANGLE_STRIP, 0, 4, listCount);
                            GLES30.glDisable(GLES30.GL_SCISSOR_TEST);
                        }
                    } else {
                        GLES30.glUniform1i(uInstBase, 0);
                        GLES30.glDrawArraysInstanced(GLES30.GL_TRIANGLE_STRIP, 0, 4, totalCount);
                    }
                }

                GLES30.glEnable(GLES30.GL_BLEND);
                GLES30.glBlendFunc(GLES30.GL_ONE, GLES30.GL_ONE_MINUS_SRC_ALPHA);
                GLES30.glActiveTexture(GLES30.GL_TEXTURE0);
                GLES30.glBindTexture(GLES30.GL_TEXTURE_2D, textTex);
                GLES30.glUseProgram(progText);
                GLES30.glUniform1i(uTxtTex, 0);
                GLES30.glUniform4f(uTxtOffsetScaleAlpha, vDx / Math.max(1f, logicalW), vDy / Math.max(1f, logicalH), vScale, vAlpha);
                GLES30.glDrawArrays(GLES30.GL_TRIANGLES, 0, 3);
                GLES30.glDisable(GLES30.GL_BLEND);
            }

            long afterSubmitNs = SystemClock.elapsedRealtimeNanos();
            float cpuMs = (afterSubmitNs - drawStartNs) / 1e6f;
            framesDrawn++;
            if ((framesDrawn % 30L) == 0L || framesDrawn == 2L) {
                GLES30.glFinish();
                float gpuMs = (SystemClock.elapsedRealtimeNanos() - drawStartNs) / 1e6f;
                cpuSumMs += cpuMs;
                gpuSumMs += gpuMs;
                if (gpuMs > gpuMaxMs) gpuMaxMs = gpuMs;
                perfSamples++;
                Log.i(TAG, String.format("PERF view=%s frames=%d cpuMs=%.2f gpuMs=%.2f avgGpuMs=%.2f maxGpuMs=%.2f",
                    activeView.id, framesDrawn, cpuMs, gpuMs, gpuSumMs / perfSamples, gpuMaxMs));
            }
            if (!animNeedsNext) setContinuous(false);
        }

        private void packComp(int idx, Comp c, int rowStride, float vDx, float vDy, float vScale, float vAlpha, float vGlow) {
            int o = idx * 4;
            float cx = c.rx + c.rw * 0.5f + vDx;
            float cy = c.ry + c.rh * 0.5f + vDy;
            float hw = c.rw * 0.5f * vScale;
            float hh = c.rh * 0.5f * vScale;
            texArr[o] = cx; texArr[o + 1] = cy; texArr[o + 2] = hw; texArr[o + 3] = hh;
            int r1 = rowStride + o;
            texArr[r1] = c.rr; texArr[r1 + 1] = c.type; texArr[r1 + 2] = 0f; texArr[r1 + 3] = c.blend;
            boolean highlighted = (c == hoveredComp || c == focusedComp);
            int r2 = rowStride * 2 + o;
            texArr[r2] = c.fillRgba[0]; texArr[r2 + 1] = c.fillRgba[1]; texArr[r2 + 2] = c.fillRgba[2]; texArr[r2 + 3] = c.rglow + vGlow + (highlighted ? 3.0f : 0f);
            int r3 = rowStride * 3 + o;
            if (highlighted) {
                float[] hi = "Amber".equals(lastAccent) ? parseColor("#ffc65c")
                    : "Violet".equals(lastAccent) ? parseColor("#b49bff") : parseColor("#35e0c8");
                texArr[r3] = hi[0]; texArr[r3 + 1] = hi[1]; texArr[r3 + 2] = hi[2]; texArr[r3 + 3] = c.shape;
            } else {
                texArr[r3] = c.strokeRgba[0]; texArr[r3 + 1] = c.strokeRgba[1]; texArr[r3 + 2] = c.strokeRgba[2]; texArr[r3 + 3] = c.shape;
            }
            int r4 = rowStride * 4 + o;
            float normVal = 0f;
            if (c.type == TY_TOGGLE) normVal = c.toggleAnim;
            else if (c.type == TY_SLIDER || c.type == TY_METER) normVal = (getNum(c.bind, 0.5f) - c.min) / Math.max(1e-5f, c.max - c.min);
            int fl = (pressedComp == c ? 2 : 0) | ((c.hidden || c.layoutHidden) ? 16 : 0);
            texArr[r4] = normVal; texArr[r4 + 1] = 0f; texArr[r4 + 2] = fl; texArr[r4 + 3] = 0f;
            int r5 = rowStride * 5 + o;
            texArr[r5] = 0f; texArr[r5 + 1] = 0f; texArr[r5 + 2] = 0f; texArr[r5 + 3] = 0.08f;
            int r6 = rowStride * 6 + o;
            texArr[r6] = c.matId; texArr[r6 + 1] = c.rimGlow; texArr[r6 + 2] = c.edgeSoft; texArr[r6 + 3] = c.opacity * vAlpha;
            int r7 = rowStride * 7 + o;
            texArr[r7] = c.strokeWidth; texArr[r7 + 1] = 2.2f; texArr[r7 + 2] = c.fillAlpha * c.fillRgba[3]; texArr[r7 + 3] = c.strokeAlpha * c.strokeRgba[3];
        }

        private static int compileShader(int type, String src) {
            int s = GLES30.glCreateShader(type);
            GLES30.glShaderSource(s, src);
            GLES30.glCompileShader(s);
            int[] ok = new int[1];
            GLES30.glGetShaderiv(s, GLES30.GL_COMPILE_STATUS, ok, 0);
            if (ok[0] == 0) {
                throw new RuntimeException("GLES30 shader error: " + GLES30.glGetShaderInfoLog(s));
            }
            return s;
        }

        private static int linkProg(String vs, String fs) {
            int p = GLES30.glCreateProgram();
            GLES30.glAttachShader(p, compileShader(GLES30.GL_VERTEX_SHADER, vs));
            GLES30.glAttachShader(p, compileShader(GLES30.GL_FRAGMENT_SHADER, fs));
            GLES30.glLinkProgram(p);
            int[] ok = new int[1];
            GLES30.glGetProgramiv(p, GLES30.GL_LINK_STATUS, ok, 0);
            if (ok[0] == 0) {
                throw new RuntimeException("GLES30 link error: " + GLES30.glGetProgramInfoLog(p));
            }
            return p;
        }

        private static final String VS_FULL =
            "#version 300 es\n" +
            "out vec2 vUv;\n" +
            "void main() {\n" +
            "  vec2 p = vec2((gl_VertexID == 1) ? 3.0 : -1.0, (gl_VertexID == 2) ? 3.0 : -1.0);\n" +
            "  vUv = 0.5 * (p + 1.0);\n" +
            "  gl_Position = vec4(p, 0.0, 1.0);\n" +
            "}\n";

        private static final String FS_BG =
            "#version 300 es\n" +
            "precision highp float;\n" +
            "in vec2 vUv;\n" +
            "out vec4 fragColor;\n" +
            "uniform vec2 uSize;\n" +
            "uniform vec2 uRes;\n" +
            "uniform vec3 uBg0;\n" +
            "uniform vec3 uBg1;\n" +
            "uniform float uBgAlpha;\n" +
            "uniform vec4 uHole;\n" +
            "void main() {\n" +
            "  vec3 bg = mix(uBg0, uBg1, clamp(1.0 - vUv.y, 0.0, 1.0));\n" +
            "  float a = clamp(uBgAlpha, 0.0, 1.0);\n" +
            "  if (uHole.z > uHole.x && uHole.w > uHole.y) {\n" +
            "    vec2 lpx = vec2(vUv.x * uSize.x, (1.0 - vUv.y) * uSize.y);\n" +
            "    vec2 hc = 0.5 * (uHole.xy + uHole.zw);\n" +
            "    vec2 hh = 0.5 * (uHole.zw - uHole.xy);\n" +
            "    float rr = min(12.0, min(hh.x, hh.y));\n" +
            "    vec2 q = abs(lpx - hc) - (hh - vec2(rr));\n" +
            "    float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rr;\n" +
            "    float ps = uSize.x / max(1.0, uRes.x);\n" +
            "    float outCov = clamp(0.5 + d / max(0.5, ps), 0.0, 1.0);\n" +
            "    float rim = clamp(0.5 - (abs(d) - 0.9) / max(0.5, ps), 0.0, 1.0);\n" +
            "    vec3 col = mix(bg, vec3(0.21, 0.88, 0.78), rim * 0.7);\n" +
            "    float outA = max(outCov * a, rim * 0.85);\n" +
            "    if (outA <= 0.002) { fragColor = vec4(0.0); return; }\n" +
            "    fragColor = vec4(col * outA, outA);\n" +
            "    return;\n" +
            "  }\n" +
            "  fragColor = vec4(bg * a, a);\n" +
            "}\n";

        private static final String FS_VIDEO =
            "#version 300 es\n" +
            "precision highp float;\n" +
            "in vec2 vUv;\n" +
            "out vec4 fragColor;\n" +
            "uniform vec2 uSize;\n" +
            "uniform float uT;\n" +
            "uniform float uProg;\n" +
            "uniform float uBri;\n" +
            "uniform float uHdr;\n" +
            "uniform int uAnime;\n" +
            "uniform int uLetterbox;\n" +
            "void main() {\n" +
            "  vec2 uv = vec2(vUv.x, 1.0 - vUv.y);\n" +
            "  if (uLetterbox == 1 && (uv.y < 0.14 || uv.y > 0.86)) { fragColor = vec4(0.0, 0.0, 0.0, 1.0); return; }\n" +
            "  vec3 sky0 = (uAnime == 1) ? vec3(0.05, 0.09, 0.22) : vec3(0.055, 0.075, 0.11);\n" +
            "  vec3 sky1 = (uAnime == 1) ? vec3(0.24, 0.13, 0.36) : vec3(0.09, 0.25, 0.28);\n" +
            "  vec3 col = mix(sky0, sky1, smoothstep(0.0, 0.72, uv.y));\n" +
            "  float ph = uProg * 6.283 + uT * 0.45;\n" +
            "  vec2 sun = vec2(0.5 + 0.12 * sin(ph * 0.4), 0.38);\n" +
            "  vec2 asp = vec2(uSize.x / max(1.0, uSize.y), 1.0);\n" +
            "  float sd = length((uv - sun) * asp);\n" +
            "  col += vec3(0.21, 0.88, 0.78) * exp(-sd * 4.8) * 0.42 * uHdr;\n" +
            "  float d1 = 0.56 + 0.025 * sin(uv.x * 7.0 + ph * 0.5);\n" +
            "  float d2 = 0.65 + 0.022 * sin(uv.x * 9.5 + ph * 0.9 + 2.1);\n" +
            "  if (uv.y > d1) col = mix(col, vec3(0.04, 0.07, 0.10), smoothstep(d1, d1 + 0.008, uv.y));\n" +
            "  if (uv.y > d2) col = mix(col, vec3(0.02, 0.035, 0.055), smoothstep(d2, d2 + 0.008, uv.y));\n" +
            "  col *= clamp(uBri, 0.2, 1.0);\n" +
            "  fragColor = vec4(col, 1.0);\n" +
            "}\n";

        private static final String FS_TEXT =
            "#version 300 es\n" +
            "precision highp float;\n" +
            "in vec2 vUv;\n" +
            "out vec4 fragColor;\n" +
            "uniform sampler2D uTxtTex;\n" +
            "uniform vec4 uTx;\n" +
            "void main() {\n" +
            "  vec2 uv = vec2(vUv.x, 1.0 - vUv.y);\n" +
            "  vec2 c = (uv - vec2(0.5) - uTx.xy) / max(0.01, uTx.z) + vec2(0.5);\n" +
            "  if (c.x < 0.0 || c.x > 1.0 || c.y < 0.0 || c.y > 1.0) discard;\n" +
            "  vec4 t = texture(uTxtTex, c);\n" +
            "  float a = t.a * uTx.w;\n" +
            "  if (a <= 0.002) discard;\n" +
            "  fragColor = vec4(t.rgb * uTx.w, a);\n" +
            "}\n";

        private static final String VS_INST =
            "#version 300 es\n" +
            "precision highp float;\n" +
            "precision highp int;\n" +
            "uniform vec2 uSize;\n" +
            "uniform sampler2D uCompTex;\n" +
            "uniform int uBase;\n" +
            "flat out int vIdx;\n" +
            "out vec2 vPx;\n" +
            "void main() {\n" +
            "  int i = gl_InstanceID + uBase;\n" +
            "  vIdx = i;\n" +
            "  vec4 r0 = texelFetch(uCompTex, ivec2(i, 0), 0);\n" +
            "  vec4 r1 = texelFetch(uCompTex, ivec2(i, 1), 0);\n" +
            "  vec4 r4 = texelFetch(uCompTex, ivec2(i, 4), 0);\n" +
            "  vec4 r6 = texelFetch(uCompTex, ivec2(i, 6), 0);\n" +
            "  int flags = int(r4.z + 0.5);\n" +
            "  int ty = int(r1.y + 0.5);\n" +
            "  if ((flags & 16) != 0 || ty == 6 || r6.w <= 0.002) {\n" +
            "    gl_Position = vec4(2.0, 2.0, 0.0, 1.0);\n" +
            "    vPx = vec2(0.0);\n" +
            "    return;\n" +
            "  }\n" +
            "  vec4 r2 = texelFetch(uCompTex, ivec2(i, 2), 0);\n" +
            "  float margin = r2.a * 1.9 + r6.z + 10.0;\n" +
            "  vec2 ext = r0.zw + vec2(margin);\n" +
            "  vec2 corner = vec2((gl_VertexID & 1) == 0 ? -1.0 : 1.0, (gl_VertexID & 2) == 0 ? -1.0 : 1.0);\n" +
            "  vec2 px = r0.xy + corner * ext;\n" +
            "  vPx = px;\n" +
            "  vec2 ndc = vec2((px.x / max(1.0, uSize.x)) * 2.0 - 1.0, 1.0 - (px.y / max(1.0, uSize.y)) * 2.0);\n" +
            "  gl_Position = vec4(ndc, 0.0, 1.0);\n" +
            "}\n";

        private static final String FS_INST =
            "#version 300 es\n" +
            "precision highp float;\n" +
            "precision highp int;\n" +
            "flat in int vIdx;\n" +
            "in vec2 vPx;\n" +
            "out vec4 fragColor;\n" +
            "uniform vec2 uSize;\n" +
            "uniform vec2 uRes;\n" +
            "uniform float uT;\n" +
            "uniform sampler2D uCompTex;\n" +
            "float sdRoundBox(vec2 p, vec2 c, vec2 h, float r) {\n" +
            "  float rr = min(r, min(h.x, h.y));\n" +
            "  vec2 q = abs(p - c) - (h - vec2(rr));\n" +
            "  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rr;\n" +
            "}\n" +
            "float sdCircle(vec2 p, vec2 c, float r) { return length(p - c) - r; }\n" +
            "float sdCapsule(vec2 p, vec2 a, vec2 b, float r) {\n" +
            "  vec2 pa = p - a, ba = b - a;\n" +
            "  float h = clamp(dot(pa, ba) / max(1e-5, dot(ba, ba)), 0.0, 1.0);\n" +
            "  return length(pa - ba * h) - r;\n" +
            "}\n" +
            "float covPx(float d, float ps) { return clamp(0.5 - d / max(0.35, ps), 0.0, 1.0); }\n" +
            "float covSoft(float d, float r) { return clamp(1.0 - max(d, 0.0) / max(0.5, r), 0.0, 1.0); }\n" +
            "vec4 over(vec4 dst, vec3 src, float a) {\n" +
            "  a = clamp(a, 0.0, 1.0);\n" +
            "  if (a <= 0.0005) return dst;\n" +
            "  return vec4(src * a + dst.rgb * (1.0 - a), a + dst.a * (1.0 - a));\n" +
            "}\n" +
            "vec4 shadeSurface(vec4 dst, vec2 px, float d, vec4 r0, vec3 fill, vec3 stroke, float glow, int matId, float edgeSoft, float strokeW, float opacity, float fillA, float stkA, float ps, float baseA) {\n" +
            "  float aa = max(ps, edgeSoft);\n" +
            "  float bodyCov = covPx(d, aa) * opacity * fillA;\n" +
            "  float rimCov = covPx(abs(d) - 0.5 * strokeW, max(ps, 0.45)) * opacity * stkA;\n" +
            "  if (glow > 0.1) dst = over(dst, (matId == 0 && baseA < 0.96) ? stroke : fill, 0.24 * opacity * max(fillA, stkA) * covSoft(d, glow * 1.45));\n" +
            "  if (matId == 1) {\n" +
            "    float diag = smoothstep(-0.6, 0.7, ((px.x - r0.x) * 0.65 - (px.y - r0.y)) / max(20.0, r0.z + r0.w));\n" +
            "    vec3 gCol = mix(fill, vec3(0.82, 0.92, 1.0), 0.14 + 0.16 * diag);\n" +
            "    dst = over(dst, gCol, 0.68 * bodyCov);\n" +
            "    float topLip = clamp(1.0 - (px.y - (r0.y - r0.w)) / max(6.0, r0.w * 0.45), 0.0, 1.0);\n" +
            "    dst = over(dst, mix(stroke, vec3(0.95, 0.98, 1.0), 0.45), (0.35 + 0.42 * topLip) * rimCov);\n" +
            "    return dst;\n" +
            "  }\n" +
            "  dst = over(dst, fill, baseA * bodyCov);\n" +
            "  dst = over(dst, stroke, (baseA < 0.96 ? 0.90 : 0.75) * rimCov);\n" +
            "  return dst;\n" +
            "}\n" +
            "void main() {\n" +
            "  vec2 px = vPx;\n" +
            "  float ps = uSize.x / max(1.0, uRes.x);\n" +
            "  int i = vIdx;\n" +
            "  vec4 r0 = texelFetch(uCompTex, ivec2(i, 0), 0);\n" +
            "  vec4 r1 = texelFetch(uCompTex, ivec2(i, 1), 0);\n" +
            "  vec4 r2 = texelFetch(uCompTex, ivec2(i, 2), 0);\n" +
            "  vec4 r3 = texelFetch(uCompTex, ivec2(i, 3), 0);\n" +
            "  vec4 r4 = texelFetch(uCompTex, ivec2(i, 4), 0);\n" +
            "  vec4 r6 = texelFetch(uCompTex, ivec2(i, 6), 0);\n" +
            "  vec4 r7 = texelFetch(uCompTex, ivec2(i, 7), 0);\n" +
            "  int ty = int(r1.y + 0.5);\n" +
            "  int flags = int(r4.z + 0.5);\n" +
            "  bool isPrs = (flags & 2) != 0;\n" +
            "  float rad = r1.x, glow = r2.a, val = r4.x;\n" +
            "  vec3 fill = r2.rgb, stroke = r3.rgb;\n" +
            "  int matId = int(r6.x + 0.5);\n" +
            "  float edgeSoft = r6.z, opacity = r6.w, strokeW = r7.x, fillA = r7.z, stkA = r7.w;\n" +
            "  vec4 col = vec4(0.0);\n" +
            "  if (ty == 0) {\n" +
            "    float d = sdRoundBox(px, r0.xy, r0.zw, rad);\n" +
            "    col = over(col, vec3(0.01, 0.02, 0.04), 0.44 * opacity * fillA * covSoft(d + 3.0, 9.0));\n" +
            "    col = shadeSurface(col, px, d, r0, fill, stroke, glow, matId, edgeSoft, strokeW, opacity, fillA, stkA, ps, 0.94);\n" +
            "  } else if (ty == 1) {\n" +
            "    vec4 b0 = vec4(r0.x, r0.y + (isPrs ? 1.2 : 0.0), r0.zw * (isPrs ? 0.97 : 1.0));\n" +
            "    float d = sdRoundBox(px, b0.xy, b0.zw, rad);\n" +
            "    col = over(col, vec3(0.01, 0.02, 0.05), 0.46 * opacity * fillA * covSoft(d + 2.5, 7.0));\n" +
            "    col = shadeSurface(col, px, d, b0, isPrs ? fill * 0.85 : fill, mix(stroke, vec3(1.0), 0.14), glow, matId, edgeSoft, strokeW, opacity, fillA, stkA, ps, 1.0);\n" +
            "  } else if (ty == 2) {\n" +
            "    float tr = min(r0.z, r0.w);\n" +
            "    float d = sdRoundBox(px, r0.xy, r0.zw, tr);\n" +
            "    vec3 tCol = mix(vec3(0.14, 0.19, 0.28), fill, clamp(val, 0.0, 1.0));\n" +
            "    if (glow > 0.1 && val > 0.2) col = over(col, fill, 0.26 * val * opacity * fillA * covSoft(d, glow * 1.4));\n" +
            "    col = over(col, tCol, opacity * fillA * covPx(d, ps));\n" +
            "    col = over(col, mix(vec3(0.32, 0.42, 0.56), vec3(1.0), 0.35 * val), opacity * stkA * covPx(abs(d) - 0.65, ps));\n" +
            "    float travel = max(0.0, r0.z - tr);\n" +
            "    float kx = r0.x - travel + 2.0 * travel * clamp(val, 0.0, 1.0);\n" +
            "    float kd = sdCircle(px, vec2(kx, r0.y), tr * 0.74);\n" +
            "    col = over(col, vec3(0.96, 0.98, 1.0), opacity * covPx(kd, ps));\n" +
            "  } else if (ty == 3) {\n" +
            "    float th = max(3.5, min(6.0, r0.w * 0.24));\n" +
            "    vec2 a = vec2(r0.x - r0.z + 10.0, r0.y + 4.0);\n" +
            "    vec2 b = vec2(r0.x + r0.z - 10.0, r0.y + 4.0);\n" +
            "    float trk = sdCapsule(px, a, b, th);\n" +
            "    col = over(col, vec3(0.11, 0.15, 0.23), opacity * covPx(trk, ps));\n" +
            "    float tx = mix(a.x, b.x, clamp(val, 0.0, 1.0));\n" +
            "    float fil = sdCapsule(px, a, vec2(tx, a.y), th);\n" +
            "    if (glow > 0.1) col = over(col, fill, 0.28 * opacity * fillA * covSoft(fil, glow * 1.3));\n" +
            "    col = over(col, fill, opacity * fillA * covPx(fil, ps));\n" +
            "    float kd = sdCircle(px, vec2(tx, a.y), max(7.0, th * 1.75) * (isPrs ? 1.12 : 1.0));\n" +
            "    col = over(col, vec3(0.96, 0.98, 1.0), opacity * covPx(kd, ps));\n" +
            "    col = over(col, fill, opacity * stkA * covPx(abs(kd) - 0.9, ps));\n" +
            "  } else if (ty == 5) {\n" +
            "    float d = sdRoundBox(px, r0.xy, r0.zw, rad);\n" +
            "    col = over(col, vec3(0.09, 0.13, 0.20), opacity * covPx(d, ps));\n" +
            "    float fw = max(4.0, 2.0 * r0.z * clamp(val, 0.0, 1.0));\n" +
            "    float fb = max(d, sdRoundBox(px, vec2(r0.x - r0.z + 0.5 * fw, r0.y), vec2(0.5 * fw, r0.w), rad));\n" +
            "    if (glow > 0.1) col = over(col, fill, 0.28 * opacity * fillA * covSoft(fb, glow * 1.4));\n" +
            "    col = over(col, fill, opacity * fillA * covPx(fb, ps));\n" +
            "    col = over(col, stroke, 0.65 * opacity * stkA * covPx(abs(d) - 0.7, ps));\n" +
            "  } else if (ty == 7 || ty == 8) {\n" +
            "    float d = sdRoundBox(px, r0.xy, r0.zw, rad);\n" +
            "    col = over(col, fill, opacity * fillA * covPx(d, ps));\n" +
            "    col = over(col, stroke, opacity * stkA * covPx(abs(d) - 0.75, ps));\n" +
            "    if (ty == 8) {\n" +
            "      vec2 ch = vec2(r0.x + r0.z - 14.0, r0.y);\n" +
            "      float chev = min(sdCapsule(px, ch + vec2(-4.0, -1.8), ch + vec2(0.0, 2.2), 1.0),\n" +
            "                       sdCapsule(px, ch + vec2(0.0, 2.2), ch + vec2(4.0, -1.8), 1.0));\n" +
            "      col = over(col, vec3(0.72, 0.84, 0.98), opacity * covPx(chev, ps));\n" +
            "    }\n" +
            "  }\n" +
            "  if (col.a <= 0.0005) discard;\n" +
            "  fragColor = col;\n" +
            "}\n";
    }
}
