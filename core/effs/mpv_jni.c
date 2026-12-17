/*
 * JNI bridge for app.bplay.player.MpvNative — a direct libmpv C host.
 *
 * This removes the `getDeclaredField("nativeInstance")` reflection hack:
 * Kotlin owns a native handle created by bpm_create(), and the platform passes
 * the Surface's ANativeWindow straight to bpm_attach_window(). No MPVLib object
 * is involved in the player path.
 */
#define _GNU_SOURCE
#include <jni.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <android/native_window_jni.h>

#include <mpv/client.h>

#include "mpv_host.h"
#include "stream_smb.h"
#include "stream_tokens.h"
#include "jni_utf8.h"

/* Implemented in tls_jni.c; caches TlsBridge on the Java thread. */
extern void bp_tls_init(JNIEnv *env);

typedef struct JniHost {
    BplayMpv *mpv;
    JavaVM *jvm;
    jobject self;
    jobject app_ctx;
    jmethodID on_event;
    jmethodID on_property;
    jmethodID on_log;
    jobject surface_ref;
    uint64_t next_obs;
} JniHost;

#define MPV_EVENT_NONE_ 0
#define MPV_EVENT_SHUTDOWN_ 1
#define MPV_EVENT_LOG_MESSAGE_ 2
#define MPV_EVENT_START_FILE_ 6
#define MPV_EVENT_END_FILE_ 7
#define MPV_EVENT_FILE_LOADED_ 8
#define MPV_EVENT_IDLE_ 11
#define MPV_EVENT_TICK_ 14
#define MPV_EVENT_CLIENT_MESSAGE_ 16
#define MPV_EVENT_VIDEO_RECONFIG_ 17
#define MPV_EVENT_AUDIO_RECONFIG_ 18
#define MPV_EVENT_SEEK_ 20
#define MPV_EVENT_PLAYBACK_RESTART_ 21
#define MPV_EVENT_PROPERTY_CHANGE_ 22
#define MPV_EVENT_QUEUE_OVERFLOW_ 24
#define MPV_EVENT_HOOK_ 25

static JNIEnv *attach_env(JniHost *h, int *attached) {
    *attached = 0;
    JNIEnv *env = NULL;
    if ((*h->jvm)->GetEnv(h->jvm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) return env;
    if ((*h->jvm)->AttachCurrentThread(h->jvm, &env, NULL) == JNI_OK) {
        *attached = 1;
        return env;
    }
    return NULL;
}

static void native_event_cb(const BplayMpvEvent *ev, void *user) {
    JniHost *h = (JniHost *)user;
    int attached = 0;
    JNIEnv *env = attach_env(h, &attached);
    if (!env) return;

    if (ev->id == MPV_EVENT_PROPERTY_CHANGE_ && h->on_property) {
        jstring name = ev->name ? bp_utf8_to_jstr(env, ev->name) : NULL;
        jstring str = NULL;
        if (ev->format == MPV_FORMAT_STRING && ev->str) str = bp_utf8_to_jstr(env, ev->str);
        (*env)->CallVoidMethod(env, h->self, h->on_property, name, (jint)ev->format,
                               (jdouble)ev->dbl, (jlong)ev->i64,
                               (jboolean)(ev->flag != 0), str);
        if (name) (*env)->DeleteLocalRef(env, name);
        if (str) (*env)->DeleteLocalRef(env, str);
    } else if (ev->id == MPV_EVENT_LOG_MESSAGE_ && h->on_log) {
        jstring prefix = ev->name ? bp_utf8_to_jstr(env, ev->name) : NULL;
        jstring text = ev->str ? bp_utf8_to_jstr(env, ev->str) : NULL;
        (*env)->CallVoidMethod(env, h->self, h->on_log, prefix, (jint)ev->format, text);
        if (prefix) (*env)->DeleteLocalRef(env, prefix);
        if (text) (*env)->DeleteLocalRef(env, text);
    } else if (h->on_event) {
        (*env)->CallVoidMethod(env, h->self, h->on_event, (jint)ev->id);
    }

    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (attached) (*h->jvm)->DetachCurrentThread(h->jvm);
}

static char *jstr_dup(JNIEnv *env, jstring s) {
    return bp_jstr_to_utf8(env, s);
}

JNIEXPORT jlong JNICALL
Java_app_bplay_player_MpvNative_nativeCreate(JNIEnv *env, jobject thiz, jobject context) {
    (void)context;
    JniHost *h = (JniHost *)calloc(1, sizeof(JniHost));
    if (!h) return 0;
    (*env)->GetJavaVM(env, &h->jvm);
    bp_tls_init(env);
    /* MPVLib did this in nativeCreate; MediaCodec hwdec and asset access need
     * the JavaVM and the Android app context in libavcodec. Resolve them at
     * runtime so this library has no hard link-time dependency on libavcodec. */
    void *av = dlopen("libavcodec.so", RTLD_NOW | RTLD_GLOBAL);
    if (av) {
        int (*set_vm)(void *, void *) = (int (*)(void *, void *))dlsym(av, "av_jni_set_java_vm");
        int (*set_ctx)(void *, void *) = (int (*)(void *, void *))dlsym(av, "av_jni_set_android_app_ctx");
        if (set_vm) set_vm(h->jvm, NULL);
        if (set_ctx && context) {
            h->app_ctx = (*env)->NewGlobalRef(env, context);
            set_ctx(h->app_ctx, NULL);
        }
    }
    h->self = (*env)->NewGlobalRef(env, thiz);
    jclass cls = (*env)->GetObjectClass(env, thiz);
    h->on_event = (*env)->GetMethodID(env, cls, "onNativeEvent", "(I)V");
    h->on_property = (*env)->GetMethodID(env, cls, "onNativeProperty",
        "(Ljava/lang/String;IDJZLjava/lang/String;)V");
    h->on_log = (*env)->GetMethodID(env, cls, "onNativeLog",
        "(Ljava/lang/String;ILjava/lang/String;)V");
    (*env)->DeleteLocalRef(env, cls);
    h->next_obs = 1;
    if (!h->on_event || !h->on_property || !h->on_log) {
        if (h->self) (*env)->DeleteGlobalRef(env, h->self);
        free(h);
        return 0;
    }
    BplayMpvCallbacks cb;
    cb.on_event = native_event_cb;
    cb.user = h;
    h->mpv = bpm_create(&cb);
    if (!h->mpv) {
        (*env)->DeleteGlobalRef(env, h->self);
        free(h);
        return 0;
    }
    return (jlong)(intptr_t)h;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeInit(JNIEnv *env, jobject thiz, jlong handle) {
    (void)env; (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    if (!h) return MPV_ERROR_INVALID_PARAMETER;
    /* mpv_stream_cb_add_ro() must run before mpv_initialize(). */
    bpm_register_streams(h->mpv);
    return bpm_initialize(h->mpv);
}

JNIEXPORT void JNICALL
Java_app_bplay_player_MpvNative_nativeDestroy(JNIEnv *env, jobject thiz, jlong handle) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    if (!h) return;
    if (h->surface_ref) {
        bpm_detach_window(h->mpv);
        (*env)->DeleteGlobalRef(env, h->surface_ref);
        h->surface_ref = NULL;
    }
    if (h->mpv) bpm_destroy(h->mpv);
    if (h->self) (*env)->DeleteGlobalRef(env, h->self);
    if (h->app_ctx) (*env)->DeleteGlobalRef(env, h->app_ctx);
    free(h);
}

JNIEXPORT void JNICALL
Java_app_bplay_player_MpvNative_nativeAttachSurface(JNIEnv *env, jobject thiz, jlong handle, jobject surface) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    if (!h || !surface) return;
    /* libmpv's Android wid option expects a Java Surface jobject global ref
     * (libmpv calls ANativeWindow_fromSurface internally), not ANativeWindow*. */
    jobject ref = (*env)->NewGlobalRef(env, surface);
    if (!ref) return;
    if (h->surface_ref) {
        bpm_detach_window(h->mpv);
        (*env)->DeleteGlobalRef(env, h->surface_ref);
    }
    h->surface_ref = ref;
    bpm_attach_window(h->mpv, (void *)ref, 0, 0);
}

JNIEXPORT void JNICALL
Java_app_bplay_player_MpvNative_nativeDetachSurface(JNIEnv *env, jobject thiz, jlong handle) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    if (!h) return;
    if (h->surface_ref) {
        bpm_detach_window(h->mpv);
        (*env)->DeleteGlobalRef(env, h->surface_ref);
        h->surface_ref = NULL;
    }
}

JNIEXPORT void JNICALL
Java_app_bplay_player_MpvNative_nativeCommand(JNIEnv *env, jobject thiz, jlong handle, jobjectArray argv) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    if (!h || !argv) return;
    jsize n = (*env)->GetArrayLength(env, argv);
    if (n <= 0) return;
    const char **args = (const char **)calloc((size_t)n, sizeof(char *));
    if (!args) return;
    for (jsize i = 0; i < n; i++) {
        jstring s = (jstring)(*env)->GetObjectArrayElement(env, argv, i);
        args[i] = jstr_dup(env, s);
        if (s) (*env)->DeleteLocalRef(env, s);
    }
    if (args[0]) bpm_command(h->mpv, args[0], args + 1, (int)n - 1);
    for (jsize i = 0; i < n; i++) free((void *)args[i]);
    free(args);
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeSetOptionString(JNIEnv *env, jobject thiz, jlong handle, jstring name, jstring value) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    char *v = jstr_dup(env, value);
    int rc = (h && n && v) ? bpm_set_option_string(h->mpv, n, v) : MPV_ERROR_INVALID_PARAMETER;
    free(n); free(v);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeSetPropertyString(JNIEnv *env, jobject thiz, jlong handle, jstring name, jstring value) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    char *v = jstr_dup(env, value);
    int rc = (h && n && v) ? bpm_set_property_string(h->mpv, n, v) : MPV_ERROR_INVALID_PARAMETER;
    free(n); free(v);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeSetPropertyDouble(JNIEnv *env, jobject thiz, jlong handle, jstring name, jdouble value) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    int rc = (h && n) ? bpm_set_property_double(h->mpv, n, value) : MPV_ERROR_INVALID_PARAMETER;
    free(n);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeSetPropertyInt(JNIEnv *env, jobject thiz, jlong handle, jstring name, jint value) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    int rc = (h && n) ? bpm_set_property_int64(h->mpv, n, (int64_t)value) : MPV_ERROR_INVALID_PARAMETER;
    free(n);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeSetPropertyBoolean(JNIEnv *env, jobject thiz, jlong handle, jstring name, jboolean value) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    int rc = (h && n) ? bpm_set_property_flag(h->mpv, n, value ? 1 : 0) : MPV_ERROR_INVALID_PARAMETER;
    free(n);
    return rc;
}

static jobject box_int(JNIEnv *env, int value, int ok) {
    if (!ok) return NULL;
    jclass c = (*env)->FindClass(env, "java/lang/Integer");
    jmethodID m = (*env)->GetStaticMethodID(env, c, "valueOf", "(I)Ljava/lang/Integer;");
    return (*env)->CallStaticObjectMethod(env, c, m, (jint)value);
}

static jobject box_double(JNIEnv *env, double value, int ok) {
    if (!ok) return NULL;
    jclass c = (*env)->FindClass(env, "java/lang/Double");
    jmethodID m = (*env)->GetStaticMethodID(env, c, "valueOf", "(D)Ljava/lang/Double;");
    return (*env)->CallStaticObjectMethod(env, c, m, (jdouble)value);
}

static jobject box_bool(JNIEnv *env, int value, int ok) {
    if (!ok) return NULL;
    jclass c = (*env)->FindClass(env, "java/lang/Boolean");
    jmethodID m = (*env)->GetStaticMethodID(env, c, "valueOf", "(Z)Ljava/lang/Boolean;");
    return (*env)->CallStaticObjectMethod(env, c, m, (jboolean)(value != 0));
}

JNIEXPORT jobject JNICALL
Java_app_bplay_player_MpvNative_nativeGetPropertyInt(JNIEnv *env, jobject thiz, jlong handle, jstring name) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    int64_t v = 0;
    int ok = (h && n && bpm_get_property_int64(h->mpv, n, &v) >= 0);
    free(n);
    return box_int(env, (int)v, ok);
}

JNIEXPORT jobject JNICALL
Java_app_bplay_player_MpvNative_nativeGetPropertyDouble(JNIEnv *env, jobject thiz, jlong handle, jstring name) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    double v = 0;
    int ok = (h && n && bpm_get_property_double(h->mpv, n, &v) >= 0);
    free(n);
    return box_double(env, v, ok);
}

JNIEXPORT jobject JNICALL
Java_app_bplay_player_MpvNative_nativeGetPropertyBoolean(JNIEnv *env, jobject thiz, jlong handle, jstring name) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    int v = 0;
    int ok = (h && n && bpm_get_property_flag(h->mpv, n, &v) >= 0);
    free(n);
    return box_bool(env, v, ok);
}

JNIEXPORT jstring JNICALL
Java_app_bplay_player_MpvNative_nativeGetPropertyString(JNIEnv *env, jobject thiz, jlong handle, jstring name) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    char buf[8192];
    int ok = (h && n && bpm_get_property_string(h->mpv, n, buf, sizeof(buf)) == 0);
    free(n);
    return ok ? bp_utf8_to_jstr(env, buf) : NULL;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeObserveProperty(JNIEnv *env, jobject thiz, jlong handle, jstring name, jint format) {
    (void)thiz;
    JniHost *h = (JniHost *)(intptr_t)handle;
    char *n = jstr_dup(env, name);
    int rc = (h && n) ? bpm_observe_property(h->mpv, h->next_obs++, n, format) : MPV_ERROR_INVALID_PARAMETER;
    free(n);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_MpvNative_nativeTokenSmb(JNIEnv *env, jobject thiz,
    jstring token, jstring host, jint port, jstring share, jstring path,
    jstring user, jstring pass, jstring domain) {
    (void)thiz;
    char *t = jstr_dup(env, token);
    char *h = jstr_dup(env, host);
    char *s = jstr_dup(env, share);
    char *p = jstr_dup(env, path);
    char *u = jstr_dup(env, user);
    char *pw = jstr_dup(env, pass);
    char *d = jstr_dup(env, domain);
    int rc = bpsmb_token_add(t, h, s, p, u, pw, d, (int)port);
    free(t); free(h); free(s); free(p); free(u); free(pw); free(d);
    return rc;
}

JNIEXPORT void JNICALL
Java_app_bplay_player_MpvNative_nativeTokenRevoke(JNIEnv *env, jobject thiz, jstring token) {
    (void)thiz;
    char *t = jstr_dup(env, token);
    bpsmb_token_revoke(t);
    bptok_revoke(t);
    free(t);
}
