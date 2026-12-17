/*
 * JNI bridge for the in-process Bend engine ABI (core/effs/bplay_engine.h).
 *
 * This is the Android side of bplay_init/dispatch/attach_window/open_fd. It
 * does not fork a core process and does not open a loopback socket: commands
 * go into the engine queue and snapshots/events come back through the static
 * BPlayEngine callbacks.
 */
#define _GNU_SOURCE
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <android/native_window_jni.h>
#include <mpv/client.h>

#include "bplay_engine.h"
#include "jni_utf8.h"

typedef struct JniEngine {
    JavaVM *jvm;
    jobject self;
    jmethodID on_snapshot;
    jmethodID on_event;
    jobject surface_ref;
} JniEngine;

static JniEngine *g_engine = NULL;

static JNIEnv *attach_env(JniEngine *e, int *attached) {
    *attached = 0;
    JNIEnv *env = NULL;
    if ((*e->jvm)->GetEnv(e->jvm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) return env;
    if ((*e->jvm)->AttachCurrentThread(e->jvm, &env, NULL) == JNI_OK) {
        *attached = 1;
        return env;
    }
    return NULL;
}

static void snapshot_cb(const char *json, void *user) {
    JniEngine *e = (JniEngine *)user;
    if (!e || !e->on_snapshot || !json) return;
    int attached = 0;
    JNIEnv *env = attach_env(e, &attached);
    if (!env) return;
    jstring s = bp_utf8_to_jstr(env, json);
    (*env)->CallStaticVoidMethod(env, e->self, e->on_snapshot, s);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (s) (*env)->DeleteLocalRef(env, s);
    if (attached) (*e->jvm)->DetachCurrentThread(e->jvm);
}

static void event_cb(const char *json, void *user) {
    JniEngine *e = (JniEngine *)user;
    if (!e || !e->on_event || !json) return;
    int attached = 0;
    JNIEnv *env = attach_env(e, &attached);
    if (!env) return;
    jstring s = bp_utf8_to_jstr(env, json);
    (*env)->CallStaticVoidMethod(env, e->self, e->on_event, s);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (s) (*env)->DeleteLocalRef(env, s);
    if (attached) (*e->jvm)->DetachCurrentThread(e->jvm);
}

static char *jstr_dup(JNIEnv *env, jstring s) {
    return bp_jstr_to_utf8(env, s);
}

JNIEXPORT jint JNICALL
Java_app_bplay_engine_BPlayEngine_nativeInit(JNIEnv *env, jobject thiz, jstring data, jstring cache) {
    if (g_engine) return 0;
    JniEngine *e = (JniEngine *)calloc(1, sizeof(JniEngine));
    if (!e) return -1;
    (*env)->GetJavaVM(env, &e->jvm);
    jclass cls = (*env)->GetObjectClass(env, thiz);
    if (!cls) {
        free(e);
        return -2;
    }
    e->self = (*env)->NewGlobalRef(env, cls);
    e->on_snapshot = (*env)->GetStaticMethodID(env, cls, "onSnapshot", "(Ljava/lang/String;)V");
    e->on_event = (*env)->GetStaticMethodID(env, cls, "onEvent", "(Ljava/lang/String;)V");
    (*env)->DeleteLocalRef(env, cls);
    if (!e->on_snapshot || !e->on_event) {
        if (e->self) (*env)->DeleteGlobalRef(env, e->self);
        free(e);
        return -2;
    }
    char *d = jstr_dup(env, data);
    char *c = jstr_dup(env, cache);
    BplayCallbacks cb;
    cb.on_snapshot = snapshot_cb;
    cb.on_event = event_cb;
    cb.user = e;
    int rc = bplay_init(d, c, &cb);
    free(d);
    free(c);
    if (rc != 0) {
        if (e->self) (*env)->DeleteGlobalRef(env, e->self);
        free(e);
        return rc;
    }
    g_engine = e;
    return 0;
}

JNIEXPORT void JNICALL
Java_app_bplay_engine_BPlayEngine_nativeSetEnv(JNIEnv *env, jclass cls, jstring name, jstring value) {
    (void)cls;
    char *n = jstr_dup(env, name);
    char *v = jstr_dup(env, value);
    if (n && v) setenv(n, v, 1);
    free(n);
    free(v);
}

JNIEXPORT jint JNICALL
Java_app_bplay_engine_BPlayEngine_nativeDispatch(JNIEnv *env, jclass cls, jstring json) {
    (void)cls;
    char *s = jstr_dup(env, json);
    int rc = s ? bplay_dispatch(s) : -1;
    free(s);
    return rc;
}

JNIEXPORT jstring JNICALL
Java_app_bplay_engine_BPlayEngine_nativeCall(JNIEnv *env, jclass cls, jstring cmd, jint timeout_ms) {
    (void)cls;
    char *c = jstr_dup(env, cmd);
    char *r = c ? bplay_call(c, (int)timeout_ms) : NULL;
    free(c);
    if (!r) return NULL;
    jstring out = bp_utf8_to_jstr(env, r);
    free(r);
    return out;
}

JNIEXPORT jint JNICALL
Java_app_bplay_engine_BPlayEngine_nativeAttachSurface(JNIEnv *env, jobject thiz, jobject surface) {
    (void)thiz;
    if (!g_engine) return -1;
    if (!surface) {
        int rc = bplay_detach_window();
        if (g_engine->surface_ref) {
            (*env)->DeleteGlobalRef(env, g_engine->surface_ref);
            g_engine->surface_ref = NULL;
        }
        return rc;
    }
    jobject ref = (*env)->NewGlobalRef(env, surface);
    if (!ref) return -2;
    if (g_engine->surface_ref) {
        bplay_detach_window();
        (*env)->DeleteGlobalRef(env, g_engine->surface_ref);
    }
    g_engine->surface_ref = ref;
    return bplay_attach_window((void *)ref, 0, 0);
}

JNIEXPORT jint JNICALL
Java_app_bplay_engine_BPlayEngine_nativeDetachSurface(JNIEnv *env, jobject thiz) {
    (void)thiz;
    if (!g_engine) return -1;
    int rc = bplay_detach_window();
    if (g_engine->surface_ref) {
        (*env)->DeleteGlobalRef(env, g_engine->surface_ref);
        g_engine->surface_ref = NULL;
    }
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_engine_BPlayEngine_nativeOpenFd(JNIEnv *env, jclass cls, jint fd, jstring name, jstring kind) {
    (void)cls;
    char *n = jstr_dup(env, name);
    char *k = jstr_dup(env, kind);
    int rc = bplay_open_fd((int)fd, n, k);
    free(n);
    free(k);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_engine_BPlayEngine_nativeTokenSmb(JNIEnv *env, jclass cls,
    jstring token, jstring host, jint port, jstring share, jstring path,
    jstring user, jstring pass, jstring domain) {
    (void)cls;
    char *t = jstr_dup(env, token);
    char *h = jstr_dup(env, host);
    char *s = jstr_dup(env, share);
    char *p = jstr_dup(env, path);
    char *u = jstr_dup(env, user);
    char *pw = jstr_dup(env, pass);
    char *d = jstr_dup(env, domain);
    int rc = bplay_token_smb(t, h, (int)port, s, p, u, pw, d);
    free(t); free(h); free(s); free(p); free(u); free(pw); free(d);
    return rc;
}

JNIEXPORT void JNICALL
Java_app_bplay_engine_BPlayEngine_nativeShutdown(JNIEnv *env, jobject thiz) {
    (void)thiz;
    if (!g_engine) return;
    bplay_shutdown();
    if (g_engine->surface_ref) {
        (*env)->DeleteGlobalRef(env, g_engine->surface_ref);
        g_engine->surface_ref = NULL;
    }
    if (g_engine->self) (*env)->DeleteGlobalRef(env, g_engine->self);
    free(g_engine);
    g_engine = NULL;
}
