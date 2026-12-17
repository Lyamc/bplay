/*
 * Android platform TLS provider for bpdav:// (HTTPS WebDAV).
 *
 * The native DAV effect speaks the same bp_tls_* API as a desktop OpenSSL/
 * mbedTLS provider would. On Android we call app.bplay.player.TlsBridge to
 * create an SSLSocket backed by the system trust store, then use its streams
 * from the stream worker thread. This is why stream_dav.c has no hard TLS
 * library dependency.
 */
#define _GNU_SOURCE
#include <jni.h>
#include "jni_utf8.h"
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct TlsConn {
    JavaVM *jvm;
    jobject sock;
    jobject in;
    jobject out;
    jmethodID read;
    jmethodID write;
    jmethodID close;
    jmethodID set_timeout;
    jbyteArray buf;
    jsize cap;
} TlsConn;

static JavaVM *g_jvm = NULL;
static jobject g_bridge = NULL;
static jmethodID g_connect = NULL;

/* Called from MpvNative.nativeCreate on a Java thread: FindClass needs the
 * app class loader, which a later native worker thread would not have. */
void bp_tls_init(JNIEnv *env) {
    if (!env) return;
    (*env)->GetJavaVM(env, &g_jvm);
    if (g_bridge) return;
    jclass c = (*env)->FindClass(env, "app/bplay/player/TlsBridge");
    if (!c) {
        if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
        return;
    }
    g_bridge = (*env)->NewGlobalRef(env, c);
    g_connect = (*env)->GetStaticMethodID(env, c, "connect",
        "(Ljava/lang/String;ILjava/lang/String;)Ljavax/net/ssl/SSLSocket;");
    (*env)->DeleteLocalRef(env, c);
}

static int64_t now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static JNIEnv *attach(JavaVM *jvm, int *attached) {
    *attached = 0;
    JNIEnv *env = NULL;
    if ((*jvm)->GetEnv(jvm, (void **)&env, JNI_VERSION_1_6) == JNI_OK) return env;
    if ((*jvm)->AttachCurrentThread(jvm, &env, NULL) == JNI_OK) {
        *attached = 1;
        return env;
    }
    return NULL;
}

static void detach(JavaVM *jvm, int attached) {
    if (attached) (*jvm)->DetachCurrentThread(jvm);
}

int bp_tls_connect(const char *host, int port, int timeout_ms, const char *sni, void **out) {
    (void)timeout_ms;
    if (!out) return -1;
    *out = NULL;
    if (!g_jvm || !g_bridge || !g_connect) return -1;

    JavaVM *jvm = g_jvm;
    int attached = 0;
    JNIEnv *env = attach(jvm, &attached);
    if (!env) return -1;

    int rc = -1;
    jstring jhost = bp_utf8_to_jstr(env, host);
    jstring jsni = bp_utf8_to_jstr(env, sni ? sni : host);
    jobject sock = (*env)->CallStaticObjectMethod(env, g_bridge, g_connect, jhost, (jint)port, jsni);
    if (jhost) (*env)->DeleteLocalRef(env, jhost);
    if (jsni) (*env)->DeleteLocalRef(env, jsni);
    if ((*env)->ExceptionCheck(env)) {
        (*env)->ExceptionClear(env);
        goto done;
    }
    if (!sock) goto done;

    jobject in = NULL, out_s = NULL;
    jmethodID read = NULL, write = NULL, close = NULL, set_timeout = NULL;
    jclass scls = (*env)->GetObjectClass(env, sock);
    jmethodID get_in = (*env)->GetMethodID(env, scls, "getInputStream", "()Ljava/io/InputStream;");
    jmethodID get_out = (*env)->GetMethodID(env, scls, "getOutputStream", "()Ljava/io/OutputStream;");
    set_timeout = (*env)->GetMethodID(env, scls, "setSoTimeout", "(I)V");
    close = (*env)->GetMethodID(env, scls, "close", "()V");
    if (get_in) in = (*env)->CallObjectMethod(env, sock, get_in);
    if (get_out) out_s = (*env)->CallObjectMethod(env, sock, get_out);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    if (!in || !out_s) {
        if (sock) (*env)->DeleteLocalRef(env, sock);
        goto done;
    }
    if (set_timeout) (*env)->CallVoidMethod(env, sock, set_timeout, (jint)500);
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);

    jclass icls = (*env)->GetObjectClass(env, in);
    jclass ocls = (*env)->GetObjectClass(env, out_s);
    read = (*env)->GetMethodID(env, icls, "read", "([BII)I");
    write = (*env)->GetMethodID(env, ocls, "write", "([BII)V");
    jbyteArray buf = (*env)->NewByteArray(env, 65536);
    if (!read || !write || !buf) {
        (*env)->DeleteLocalRef(env, sock);
        goto done;
    }

    TlsConn *c = (TlsConn *)calloc(1, sizeof(TlsConn));
    if (!c) {
        (*env)->DeleteLocalRef(env, sock);
        goto done;
    }
    c->jvm = jvm;
    c->sock = (*env)->NewGlobalRef(env, sock);
    c->in = (*env)->NewGlobalRef(env, in);
    c->out = (*env)->NewGlobalRef(env, out_s);
    c->read = read;
    c->write = write;
    c->close = close;
    c->set_timeout = set_timeout;
    c->buf = (jbyteArray)(*env)->NewGlobalRef(env, buf);
    c->cap = 65536;
    (*env)->DeleteLocalRef(env, sock);
    *out = c;
    rc = 0;

done:
    if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
    detach(jvm, attached);
    return rc;
}

int bp_tls_send(void *tls, const void *buf, size_t n) {
    TlsConn *c = (TlsConn *)tls;
    if (!c || !c->out) return -1;
    int attached = 0;
    JNIEnv *env = attach(c->jvm, &attached);
    if (!env) return -1;
    const uint8_t *p = (const uint8_t *)buf;
    int rc = 0;
    while (n > 0) {
        jsize chunk = (jsize)(n > (size_t)c->cap ? (size_t)c->cap : n);
        (*env)->SetByteArrayRegion(env, c->buf, 0, chunk, (const jbyte *)p);
        (*env)->CallVoidMethod(env, c->out, c->write, c->buf, (jint)0, chunk);
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            rc = -1;
            break;
        }
        p += chunk;
        n -= (size_t)chunk;
    }
    detach(c->jvm, attached);
    return rc;
}

int bp_tls_recv(void *tls, void *buf, size_t n, int timeout_ms, const volatile int *cancel) {
    TlsConn *c = (TlsConn *)tls;
    if (!c || !c->in) return -1;
    if (cancel && *cancel) return -2;
    int attached = 0;
    JNIEnv *env = attach(c->jvm, &attached);
    if (!env) return -1;
    int64_t deadline = timeout_ms > 0 ? now_ms() + timeout_ms : 0;
    int rc = -1;
    for (;;) {
        if (cancel && *cancel) { rc = -2; break; }
        if (deadline && now_ms() > deadline) { rc = -2; break; }
        jsize want = (jsize)(n > (size_t)c->cap ? (size_t)c->cap : n);
        jint r = (*env)->CallIntMethod(env, c->in, c->read, c->buf, (jint)0, want);
        if ((*env)->ExceptionCheck(env)) {
            jthrowable ex = (*env)->ExceptionOccurred(env);
            (*env)->ExceptionClear(env);
            jclass toc = (*env)->FindClass(env, "java/net/SocketTimeoutException");
            int is_timeout = toc && ex && (*env)->IsInstanceOf(env, ex, toc);
            if (toc) (*env)->DeleteLocalRef(env, toc);
            if (ex) (*env)->DeleteLocalRef(env, ex);
            if (is_timeout) continue;
            rc = -1;
            break;
        }
        if (r < 0) { rc = 0; break; } /* EOF */
        (*env)->GetByteArrayRegion(env, c->buf, 0, r, (jbyte *)buf);
        rc = (int)r;
        break;
    }
    detach(c->jvm, attached);
    return rc;
}

void bp_tls_close(void *tls) {
    TlsConn *c = (TlsConn *)tls;
    if (!c) return;
    int attached = 0;
    JNIEnv *env = attach(c->jvm, &attached);
    if (env) {
        if (c->close && c->sock) (*env)->CallVoidMethod(env, c->sock, c->close);
        if ((*env)->ExceptionCheck(env)) (*env)->ExceptionClear(env);
        if (c->sock) (*env)->DeleteGlobalRef(env, c->sock);
        if (c->in) (*env)->DeleteGlobalRef(env, c->in);
        if (c->out) (*env)->DeleteGlobalRef(env, c->out);
        if (c->buf) (*env)->DeleteGlobalRef(env, c->buf);
    }
    detach(c->jvm, attached);
    free(c);
}
