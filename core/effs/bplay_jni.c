/*
 * JNI bindings for the thin Android shell.
 *
 * Only OS-boundary calls live here: install the native stream protocols on an
 * existing mpv handle (kept for the in-flight MPVLib migration), and register
 * opaque stream tokens. No business logic.
 */
#define _GNU_SOURCE
#include <ctype.h>
#include <jni.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <mpv/stream_cb.h>

#include "bplay_engine.h"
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

/* ---------------------------------------------------------------- share resolution
 *
 * Resolve a logical share URI to an opaque native stream token without ever
 * returning the share password to Kotlin. The in-process Bend engine's
 * `smbinfo` reply is parsed inside this native frame and immediately handed to
 * the native token table; only the `bpsmb://`/`bpftp://`/`bpdav://` URL crosses
 * back over JNI.
 */

static int jhex(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static size_t append_utf8(char *out, size_t o, size_t cap, unsigned cp) {
    if (cp <= 0x7f) {
        if (o + 1 < cap) out[o++] = (char)cp;
    } else if (cp <= 0x7ff) {
        if (o + 2 < cap) {
            out[o++] = (char)(0xc0 | (cp >> 6));
            out[o++] = (char)(0x80 | (cp & 0x3f));
        }
    } else if (cp <= 0xffff) {
        if (o + 3 < cap) {
            out[o++] = (char)(0xe0 | (cp >> 12));
            out[o++] = (char)(0x80 | ((cp >> 6) & 0x3f));
            out[o++] = (char)(0x80 | (cp & 0x3f));
        }
    } else {
        if (o + 4 < cap) {
            out[o++] = (char)(0xf0 | (cp >> 18));
            out[o++] = (char)(0x80 | ((cp >> 12) & 0x3f));
            out[o++] = (char)(0x80 | ((cp >> 6) & 0x3f));
            out[o++] = (char)(0x80 | (cp & 0x3f));
        }
    }
    return o;
}

/* Minimal JSON string extractor for the flat smbinfo reply. Returns 0 on
 * success (including an empty string) and puts an empty string in out when
 * the key is absent or non-string, so optional fields can use the same path. */
static int json_get_str(const char *json, const char *key, char *out, size_t cap) {
    if (!out || cap == 0) return -1;
    out[0] = '\0';
    if (!json || !key) return -1;
    size_t klen = strlen(key);
    const char *scan = json;
    while ((scan = strchr(scan, '"')) != NULL) {
        const char *k = scan + 1;
        if (strncmp(k, key, klen) == 0 && k[klen] == '"') {
            const char *q = k + klen + 1;
            while (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n') q++;
            if (*q == ':') { scan = q + 1; break; }
        }
        scan++;
    }
    if (!scan) return -1;
    while (*scan == ' ' || *scan == '\t' || *scan == '\r' || *scan == '\n') scan++;
    if (*scan != '"') return -1;
    scan++;
    size_t o = 0;
    while (*scan && *scan != '"') {
        unsigned char c = (unsigned char)*scan++;
        if (c == '\\') {
            if (!*scan) return -1;
            char esc = *scan++;
            switch (esc) {
                case '"': c = '"'; break;
                case '\\': c = '\\'; break;
                case '/': c = '/'; break;
                case 'b': c = '\b'; break;
                case 'f': c = '\f'; break;
                case 'n': c = '\n'; break;
                case 'r': c = '\r'; break;
                case 't': c = '\t'; break;
                case 'u': {
                    int a = jhex(scan[0]), b = jhex(scan[1]), d = jhex(scan[2]), e = jhex(scan[3]);
                    if (a < 0 || b < 0 || d < 0 || e < 0) return -1;
                    unsigned cp = (unsigned)((a << 12) | (b << 8) | (d << 4) | e);
                    scan += 4;
                    if (cp >= 0xd800 && cp <= 0xdbff && scan[0] == '\\' && scan[1] == 'u') {
                        int a2 = jhex(scan[2]), b2 = jhex(scan[3]), d2 = jhex(scan[4]), e2 = jhex(scan[5]);
                        if (a2 >= 0 && b2 >= 0 && d2 >= 0 && e2 >= 0) {
                            unsigned lo = (unsigned)((a2 << 12) | (b2 << 8) | (d2 << 4) | e2);
                            if (lo >= 0xdc00 && lo <= 0xdfff) {
                                cp = 0x10000u + ((cp - 0xd800u) << 10) + (lo - 0xdc00u);
                                scan += 6;
                            }
                        }
                    }
                    o = append_utf8(out, o, cap, cp);
                    continue;
                }
                default: c = (unsigned char)esc; break;
            }
        }
        if (o + 1 >= cap) return -1;
        out[o++] = (char)c;
    }
    if (*scan != '"') return -1;
    out[o] = '\0';
    return 0;
}

static int split_host_port(const char *raw, int default_port, char *host, size_t cap, int *port) {
    if (!host || cap == 0 || !port) return -1;
    host[0] = '\0';
    *port = default_port;
    if (!raw || !*raw) return -1;
    if (raw[0] == '[') {
        const char *end = strchr(raw, ']');
        if (!end) return -1;
        size_t n = (size_t)(end - raw - 1);
        if (n >= cap) return -1;
        memcpy(host, raw + 1, n);
        host[n] = '\0';
        if (end[1] == ':') {
            int p = atoi(end + 2);
            if (p > 0 && p < 65536) *port = p;
        }
        return 0;
    }
    const char *colon = strrchr(raw, ':');
    if (colon && colon[1] && !strchr(colon + 1, ':')) {
        int digits = 1;
        for (const char *q = colon + 1; *q; q++) {
            if (!isdigit((unsigned char)*q)) { digits = 0; break; }
        }
        if (digits) {
            size_t n = (size_t)(colon - raw);
            if (n >= cap) return -1;
            memcpy(host, raw, n);
            host[n] = '\0';
            int p = atoi(colon + 1);
            if (p > 0 && p < 65536) *port = p;
            return 0;
        }
    }
    size_t n = strlen(raw);
    if (n >= cap) return -1;
    memcpy(host, raw, n + 1);
    return 0;
}

static void make_native_path(const char *share, const char *path, char *out, size_t cap) {
    if (!out || cap == 0) return;
    const char *s = share ? share : "";
    while (*s == '/') s++;
    const char *p = path ? path : "";
    while (*p == '/') p++;
    if (*s) snprintf(out, cap, "/%s/%s", s, p);
    else snprintf(out, cap, "/%s", p);
}

JNIEXPORT jstring JNICALL
Java_app_bplay_player_NativeSmbStream_resolveShareToken(JNIEnv *env, jclass cls, jstring juri) {
    (void)cls;
    char *uri = jstr(env, juri);
    if (!uri || !*uri) { free(uri); return NULL; }
    int kind = 0;
    int uri_tls = 0;
    const char *url_prefix = NULL;
    if (strncmp(uri, "smb://", 6) == 0 || strncmp(uri, "smbs://", 7) == 0) {
        kind = 1;
        url_prefix = "bpsmb://";
    } else if (strncmp(uri, "ftp://", 6) == 0 || strncmp(uri, "ftps://", 7) == 0) {
        kind = 2;
        uri_tls = strncmp(uri, "ftps://", 7) == 0;
        url_prefix = "bpftp://";
    } else if (strncmp(uri, "http://", 7) == 0 || strncmp(uri, "https://", 8) == 0) {
        kind = 3;
        uri_tls = strncmp(uri, "https://", 8) == 0;
        url_prefix = "bpdav://";
    } else {
        free(uri);
        return NULL;
    }
    size_t cmd_cap = strlen(uri) + 16;
    char *cmd = (char *)malloc(cmd_cap);
    if (!cmd) { free(uri); return NULL; }
    snprintf(cmd, cmd_cap, "smbinfo\t%s", uri);
    free(uri);
    char *reply = bplay_call(cmd, 8000);
    free(cmd);
    if (!reply) return NULL;

    char info_scheme[32], host_raw[512], share[512], path[4096], user[512], pass[1024], domain[256];
    if (json_get_str(reply, "scheme", info_scheme, sizeof(info_scheme)) != 0 ||
        json_get_str(reply, "host", host_raw, sizeof(host_raw)) != 0) {
        free(reply);
        return NULL;
    }
    (void)json_get_str(reply, "share", share, sizeof(share));
    (void)json_get_str(reply, "path", path, sizeof(path));
    (void)json_get_str(reply, "user", user, sizeof(user));
    (void)json_get_str(reply, "pass", pass, sizeof(pass));
    (void)json_get_str(reply, "domain", domain, sizeof(domain));
    free(reply);

    int tls = uri_tls || strcmp(info_scheme, "ftps") == 0 || strcmp(info_scheme, "https") == 0;
    int default_port = kind == 1 ? 445 : (kind == 2 ? (tls ? 990 : 21) : (tls ? 443 : 80));
    char host[512];
    int port = default_port;
    if (split_host_port(host_raw, default_port, host, sizeof(host), &port) != 0) {
        memset(pass, 0, sizeof(pass));
        return NULL;
    }
    char native_path[6144];
    make_native_path(share, path, native_path, sizeof(native_path));

    static unsigned long long token_seq = 0;
    token_seq++;
    char token[96];
    const char *kind_name = kind == 1 ? "smb" : (kind == 2 ? "ftp" : "dav");
    snprintf(token, sizeof(token), "%s%llx%llx", kind_name,
             (unsigned long long)time(NULL), token_seq);
    int rc;
    if (kind == 1) {
        /* SMB2 paths are relative to the share (bpsmb_token_add strips a
         * leading slash); only FTP/WebDAV need share + path combined. */
        rc = bpsmb_token_add(token, host, share, path, user, pass, domain, port);
    } else if (kind == 2) {
        rc = bptok_add(token, tls ? "ftps" : "ftp", host, port,
                       native_path, user, pass, "", tls ? 1 : 0);
    } else {
        rc = bptok_add(token, tls ? "https" : "http", host, port,
                       native_path, user, pass, "", tls ? 1 : 0);
    }
    memset(pass, 0, sizeof(pass));
    if (rc != 0) return NULL;
    char url[160];
    snprintf(url, sizeof(url), "%s%s", url_prefix, token);
    return (*env)->NewStringUTF(env, url);
}
