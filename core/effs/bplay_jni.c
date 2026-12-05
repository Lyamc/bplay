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

#include "stream_smb.h"
#include "stream_tokens.h"

static char *jstr(JNIEnv *env, jstring s) {
    if (!s) return strdup("");
    const char *chars = (*env)->GetStringUTFChars(env, s, NULL);
    if (!chars) return strdup("");
    char *out = strdup(chars);
    (*env)->ReleaseStringUTFChars(env, s, chars);
    return out ? out : strdup("");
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
