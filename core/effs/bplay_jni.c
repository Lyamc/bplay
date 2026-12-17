/*
 * JNI bindings for the thin Android shell.
 *
 * Only OS-boundary calls live here: install the native stream protocols on an
 * existing mpv handle (kept for the in-flight MPVLib migration), and register
 * opaque stream tokens. No business logic.
 */
#define _GNU_SOURCE
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include <mpv/stream_cb.h>

#include "stream_smb.h"
#include "stream_ftp.h"
#include "stream_dav.h"
#include "stream_tokens.h"
#include "jni_utf8.h"

static char *jstr(JNIEnv *env, jstring s) {
    return bp_jstr_to_utf8_or_empty(env, s);
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_NativeSmbStream_addToken(JNIEnv *env, jclass cls,
    jstring token, jstring host, jint port, jstring share, jstring path,
    jstring user, jstring pass, jstring domain) {
    (void)cls;
    char *t = jstr(env, token);
    char *h = jstr(env, host);
    char *s = jstr(env, share);
    char *p = jstr(env, path);
    char *u = jstr(env, user);
    char *pw = jstr(env, pass);
    char *d = jstr(env, domain);
    int rc = bpsmb_token_add(t, h, s, p, u, pw, d, (int)port);
    free(t); free(h); free(s); free(p); free(u); free(pw); free(d);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_NativeSmbStream_addFtpToken(JNIEnv *env, jclass cls,
    jstring token, jstring host, jint port, jstring path, jstring user,
    jstring pass, jboolean tls) {
    (void)cls;
    char *t = jstr(env, token);
    char *h = jstr(env, host);
    char *p = jstr(env, path);
    char *u = jstr(env, user);
    char *pw = jstr(env, pass);
    int rc = bptok_add(t, tls ? "ftps" : "ftp", h, (int)port, p, u, pw, "", tls ? 1 : 0);
    free(t); free(h); free(p); free(u); free(pw);
    return rc;
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_NativeSmbStream_addDavToken(JNIEnv *env, jclass cls,
    jstring token, jstring host, jint port, jstring path, jstring user,
    jstring pass, jboolean tls) {
    (void)cls;
    char *t = jstr(env, token);
    char *h = jstr(env, host);
    char *p = jstr(env, path);
    char *u = jstr(env, user);
    char *pw = jstr(env, pass);
    int rc = bptok_add(t, tls ? "https" : "http", h, (int)port, p, u, pw, "", tls ? 1 : 0);
    free(t); free(h); free(p); free(u); free(pw);
    return rc;
}

JNIEXPORT void JNICALL
Java_app_bplay_player_NativeSmbStream_revokeToken(JNIEnv *env, jclass cls, jstring token) {
    (void)cls;
    char *t = jstr(env, token);
    bpsmb_token_revoke(t);
    bptok_revoke(t);
    free(t);
}

typedef struct RemoteReader {
    mpv_stream_cb_info info;
} RemoteReader;

JNIEXPORT jlong JNICALL
Java_app_bplay_player_NativeSmbStream_openStream(JNIEnv *env, jclass cls, jstring uri) {
    (void)cls;
    char *u = jstr(env, uri);
    if (!u || !*u) { free(u); return 0; }
    RemoteReader *r = (RemoteReader *)calloc(1, sizeof(RemoteReader));
    if (!r) { free(u); return 0; }
    int rc = -1;
    if (strncmp(u, "bpsmb://", 8) == 0) rc = bpsmb_open_info(u, &r->info);
    else if (strncmp(u, "bpftp://", 8) == 0) rc = bpftp_open_info(u, &r->info);
    else if (strncmp(u, "bpdav://", 8) == 0) rc = bpdav_open_info(u, &r->info);
    free(u);
    if (rc < 0 || !r->info.cookie || !r->info.read_fn) {
        if (r->info.cookie && r->info.close_fn) r->info.close_fn(r->info.cookie);
        free(r);
        return 0;
    }
    return (jlong)(intptr_t)r;
}

JNIEXPORT jlong JNICALL
Java_app_bplay_player_NativeSmbStream_streamSize(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    RemoteReader *r = (RemoteReader *)(intptr_t)handle;
    if (!r || !r->info.cookie || !r->info.size_fn) return -1;
    return (jlong)r->info.size_fn(r->info.cookie);
}

JNIEXPORT jlong JNICALL
Java_app_bplay_player_NativeSmbStream_streamSeek(JNIEnv *env, jclass cls, jlong handle, jlong offset) {
    (void)env; (void)cls;
    RemoteReader *r = (RemoteReader *)(intptr_t)handle;
    if (!r || !r->info.cookie || !r->info.seek_fn) return -1;
    return (jlong)r->info.seek_fn(r->info.cookie, (int64_t)offset);
}

JNIEXPORT jint JNICALL
Java_app_bplay_player_NativeSmbStream_streamRead(JNIEnv *env, jclass cls, jlong handle,
                                                 jbyteArray dst, jint off, jint len) {
    (void)cls;
    RemoteReader *r = (RemoteReader *)(intptr_t)handle;
    if (!r || !r->info.cookie || !r->info.read_fn || !dst || len <= 0) return -1;
    char *buf = (char *)malloc((size_t)len);
    if (!buf) return -2;
    int64_t n = r->info.read_fn(r->info.cookie, buf, (uint64_t)len);
    if (n > 0) {
        (*env)->SetByteArrayRegion(env, dst, off, (jsize)n, (const jbyte *)buf);
    }
    free(buf);
    return (jint)n;
}

JNIEXPORT void JNICALL
Java_app_bplay_player_NativeSmbStream_streamClose(JNIEnv *env, jclass cls, jlong handle) {
    (void)env; (void)cls;
    RemoteReader *r = (RemoteReader *)(intptr_t)handle;
    if (!r) return;
    if (r->info.cookie && r->info.close_fn) r->info.close_fn(r->info.cookie);
    free(r);
}
