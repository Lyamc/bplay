/*
 * bend_store — a tiny JNI bridge that appends bdb WAL records for the Android
 * settings/profiles store. The Bend core reads the same `bplay.wal` through
 * core/db.bend, so SharedPreferences is no longer the source of truth.
 *
 * WAL line format (bdb_storage): "<lsn>|<OP>|<table>|<payload>".
 * Row payload: "<rowid>|T<len>:<key>T<len>:<value>".
 */
#define _GNU_SOURCE
#include <jni.h>
#include "jni_utf8.h"
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct Entry {
    char *table;
    char *key;
    char *val;
    uint32_t rowid;
} Entry;

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static Entry *g_entries = NULL;
static int g_count = 0;
static int g_cap = 0;
static char g_path[2048];
static uint32_t g_lsn = 0;
static int g_loaded = 0;
static dev_t g_dev = 0;
static ino_t g_ino = 0;
static off_t g_size = 0;
static time_t g_mtime_sec = 0;
static long g_mtime_nsec = 0;
static int g_create_settings = 0;
static int g_create_profiles = 0;

/* Same schema db.bend uses: columns k (TEXT primary) and v (TEXT). */
static const char *SCHEMA_PAYLOAD =
    "T1:kT4:TEXTT4:1110T1:vT4:TEXTT4:0000";

static char *dup0(const char *s) {
    if (!s) s = "";
    size_t n = strlen(s) + 1;
    char *p = (char *)malloc(n);
    if (p) memcpy(p, s, n);
    return p;
}

static void entries_clear(void) {
    for (int i = 0; i < g_count; i++) {
        free(g_entries[i].table);
        free(g_entries[i].key);
        free(g_entries[i].val);
    }
    g_count = 0;
}

static Entry *entry_find(const char *table, const char *key) {
    for (int i = 0; i < g_count; i++) {
        if (strcmp(g_entries[i].table, table) == 0 &&
            strcmp(g_entries[i].key, key) == 0)
            return &g_entries[i];
    }
    return NULL;
}

static void entry_put(const char *table, const char *key, const char *val, uint32_t rowid) {
    Entry *e = entry_find(table, key);
    if (e) {
        free(e->val);
        e->val = dup0(val);
        e->rowid = rowid;
        return;
    }
    if (g_count == g_cap) {
        int cap = g_cap ? g_cap * 2 : 256;
        Entry *p = (Entry *)realloc(g_entries, sizeof(Entry) * (size_t)cap);
        if (!p) return;
        g_entries = p;
        g_cap = cap;
    }
    g_entries[g_count].table = dup0(table);
    g_entries[g_count].key = dup0(key);
    g_entries[g_count].val = dup0(val);
    g_entries[g_count].rowid = rowid;
    g_count++;
}

static void entry_del(const char *table, uint32_t rowid) {
    for (int i = 0; i < g_count; i++) {
        if (strcmp(g_entries[i].table, table) == 0 && g_entries[i].rowid == rowid) {
            free(g_entries[i].table);
            free(g_entries[i].key);
            free(g_entries[i].val);
            g_entries[i] = g_entries[g_count - 1];
            g_count--;
            return;
        }
    }
}

static void table_clear(const char *table) {
    for (int i = 0; i < g_count; ) {
        if (strcmp(g_entries[i].table, table) == 0) {
            free(g_entries[i].table);
            free(g_entries[i].key);
            free(g_entries[i].val);
            g_entries[i] = g_entries[g_count - 1];
            g_count--;
        } else {
            i++;
        }
    }
}

/* Parse "T<len>:<bytes>" and advance *p. */
static char *cell_parse(char **p) {
    char *s = *p;
    if (*s != 'T') return NULL;
    s++;
    long n = 0;
    while (*s >= '0' && *s <= '9') { n = n * 10 + (*s - '0'); s++; }
    if (*s != ':') return NULL;
    s++;
    char *out = (char *)malloc((size_t)n + 1);
    if (!out) return NULL;
    memcpy(out, s, (size_t)n);
    out[n] = '\0';
    *p = s + n;
    return out;
}

static void remember_stat(const char *path) {
    struct stat st;
    if (stat(path, &st) == 0) {
        g_dev = st.st_dev;
        g_ino = st.st_ino;
        g_size = st.st_size;
        g_mtime_sec = st.st_mtim.tv_sec;
        g_mtime_nsec = st.st_mtim.tv_nsec;
    } else {
        g_dev = 0; g_ino = 0; g_size = 0;
        g_mtime_sec = 0; g_mtime_nsec = 0;
    }
}

static int lock_wal(const char *path) {
    char lp[2100];
    snprintf(lp, sizeof(lp), "%s.lock", path);
    int fd = open(lp, O_RDWR | O_CREAT, 0600);
    if (fd < 0) return -1;
    while (flock(fd, LOCK_EX) != 0) {
        if (errno == EINTR) continue;
        close(fd);
        return -1;
    }
    return fd;
}

static void unlock_wal(int fd) {
    if (fd < 0) return;
    flock(fd, LOCK_UN);
    close(fd);
}

static void load_file(const char *path) {
    struct stat st;
    int have = (stat(path, &st) == 0);
    int same = g_loaded && strcmp(g_path, path) == 0 && have &&
               g_dev == st.st_dev && g_ino == st.st_ino &&
               g_size == st.st_size && g_mtime_sec == st.st_mtim.tv_sec &&
               g_mtime_nsec == st.st_mtim.tv_nsec;
    if (same) return;
    entries_clear();
    g_lsn = 0;
    g_create_settings = 0;
    g_create_profiles = 0;
    snprintf(g_path, sizeof(g_path), "%s", path);
    g_loaded = 1;
    remember_stat(path);

    FILE *f = fopen(path, "rb");
    if (!f) return;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0 || sz > 64 * 1024 * 1024) { fclose(f); return; }
    char *text = (char *)malloc((size_t)sz + 1);
    if (!text) { fclose(f); return; }
    size_t rd = fread(text, 1, (size_t)sz, f);
    fclose(f);
    text[rd] = '\0';

    char *save = NULL;
    for (char *line = strtok_r(text, "\n", &save); line; line = strtok_r(NULL, "\n", &save)) {
        char *p1 = strchr(line, '|');
        if (!p1) continue;
        char *p2 = strchr(p1 + 1, '|');
        if (!p2) continue;
        char *p3 = strchr(p2 + 1, '|');
        if (!p3) continue;
        *p1 = '\0'; *p2 = '\0'; *p3 = '\0';
        uint32_t lsn = (uint32_t)strtoul(line, NULL, 10);
        if (lsn > g_lsn) g_lsn = lsn;
        const char *op = p1 + 1;
        const char *table = p2 + 1;
        char *payload = p3 + 1;
        if (strcmp(op, "CREATE") == 0) {
            if (strcmp(table, "settings") == 0) g_create_settings = 1;
            if (strcmp(table, "profiles") == 0) g_create_profiles = 1;
            continue;
        }
        if (strcmp(op, "TRUNCATE") == 0) { table_clear(table); continue; }        if (strcmp(op, "DELETE") == 0) {
            entry_del(table, (uint32_t)strtoul(payload, NULL, 10));
            continue;
        }
        char *bar = strchr(payload, '|');
        if (!bar) continue;
        *bar = '\0';
        uint32_t rowid = (uint32_t)strtoul(payload, NULL, 10);
        char *cp = bar + 1;
        char *key = cell_parse(&cp);
        char *val = cell_parse(&cp);
        if (key && val) entry_put(table, key, val, rowid);
        free(key);
        free(val);
    }
    free(text);
}

static uint32_t rowid_for(const char *key) {
    uint32_t h = 2166136261u;
    for (const unsigned char *p = (const unsigned char *)key; *p; p++) {
        h ^= *p;
        h *= 16777619u;
    }
    h &= 0x7fffffffu;
    return h ? h : 1u;
}

static int append_line(const char *path, const char *line) {
    int fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0600);
    if (fd < 0) return -1;
    // Terminate every record, including the last one. Without a trailing
    // newline the next append used to land on the same line, and the loader
    // only applies the first record of a line, silently dropping settings.
    int rc = 0;
    size_t n = strlen(line);
    if (write(fd, "\n", 1) != 1) rc = -1;
    if (rc == 0 && write(fd, line, n) != (ssize_t)n) rc = -1;
    if (rc == 0 && write(fd, "\n", 1) != 1) rc = -1;
    close(fd);
    return rc;
}

static void make_payload(char *out, size_t cap, uint32_t rowid, const char *key, const char *val) {
    snprintf(out, cap, "%u|T%zu:%sT%zu:%s", rowid, strlen(key), key, strlen(val), val);
}

static int ensure_created(const char *path, const char *table) {
    int *flag = NULL;
    if (strcmp(table, "settings") == 0) flag = &g_create_settings;
    else if (strcmp(table, "profiles") == 0) flag = &g_create_profiles;
    if (!flag || *flag) return 0;
    char line[512];
    g_lsn++;
    snprintf(line, sizeof(line), "%u|CREATE|%s|%s", g_lsn, table, SCHEMA_PAYLOAD);
    if (append_line(path, line) != 0) return -1;
    *flag = 1;
    return 0;
}

JNIEXPORT jobjectArray JNICALL
Java_app_bplay_data_BendPrefs_nativeLoad(JNIEnv *env, jclass cls, jstring path, jstring table) {
    (void)cls;
    char *p = bp_jstr_to_utf8_or_empty(env, path);
    char *t = bp_jstr_to_utf8_or_empty(env, table);
    pthread_mutex_lock(&g_mu);
    int lfd = lock_wal(p);
    /* Explicit loads always re-read under the lock so another writer's
       atomic rewrite is picked up even if its timestamp is coarse. */
    g_loaded = 0;
    load_file(p);
    int n = 0;
    for (int i = 0; i < g_count; i++) if (strcmp(g_entries[i].table, t) == 0) n++;
    jclass scls = (*env)->FindClass(env, "java/lang/String");
    jobjectArray arr = (*env)->NewObjectArray(env, n * 2, scls, NULL);
    int k = 0;
    for (int i = 0; i < g_count; i++) {
        if (strcmp(g_entries[i].table, t) != 0) continue;
        jstring jk = bp_utf8_to_jstr(env, g_entries[i].key);
        jstring jv = bp_utf8_to_jstr(env, g_entries[i].val);
        (*env)->SetObjectArrayElement(env, arr, k++, jk);
        (*env)->SetObjectArrayElement(env, arr, k++, jv);
        (*env)->DeleteLocalRef(env, jk);
        (*env)->DeleteLocalRef(env, jv);
    }
    pthread_mutex_unlock(&g_mu);
    unlock_wal(lfd);
    free(p);
    free(t);
    return arr;
}

JNIEXPORT void JNICALL
Java_app_bplay_data_BendPrefs_nativePut(JNIEnv *env, jclass cls, jstring path, jstring table, jstring key, jstring value) {
    (void)cls;
    char *p = bp_jstr_to_utf8_or_empty(env, path);
    char *t = bp_jstr_to_utf8_or_empty(env, table);
    char *k = bp_jstr_to_utf8_or_empty(env, key);
    char *v = bp_jstr_to_utf8_or_empty(env, value);
    pthread_mutex_lock(&g_mu);
    int lfd = lock_wal(p);
    load_file(p);
    if (ensure_created(p, t) != 0) {
        unlock_wal(lfd);
        pthread_mutex_unlock(&g_mu);
        free(p); free(t); free(k); free(v);
        return;
    }
    Entry *e = entry_find(t, k);
    uint32_t rowid = e ? e->rowid : rowid_for(k);
    char payload[16384];
    make_payload(payload, sizeof(payload), rowid, k, v);
    char line[16600];
    g_lsn++;
    snprintf(line, sizeof(line), "%u|UPDATE|%s|%s", g_lsn, t, payload);
    if (append_line(p, line) == 0) {
        entry_put(t, k, v, rowid);
        remember_stat(p);
    }
    unlock_wal(lfd);
    pthread_mutex_unlock(&g_mu);
    free(p); free(t); free(k); free(v);
}

JNIEXPORT void JNICALL
Java_app_bplay_data_BendPrefs_nativeRemove(JNIEnv *env, jclass cls, jstring path, jstring table, jstring key) {
    (void)cls;
    char *p = bp_jstr_to_utf8_or_empty(env, path);
    char *t = bp_jstr_to_utf8_or_empty(env, table);
    char *k = bp_jstr_to_utf8_or_empty(env, key);
    pthread_mutex_lock(&g_mu);
    int lfd = lock_wal(p);
    load_file(p);
    Entry *e = entry_find(t, k);
    if (e) {
        char line[256];
        g_lsn++;
        snprintf(line, sizeof(line), "%u|DELETE|%s|%u", g_lsn, t, e->rowid);
        if (append_line(p, line) == 0) {
            entry_del(t, e->rowid);
            remember_stat(p);
        }
    }
    unlock_wal(lfd);
    pthread_mutex_unlock(&g_mu);
    free(p); free(t); free(k);
}

JNIEXPORT void JNICALL
Java_app_bplay_data_BendPrefs_nativeClear(JNIEnv *env, jclass cls, jstring path, jstring table) {
    (void)cls;
    char *p = bp_jstr_to_utf8_or_empty(env, path);
    char *t = bp_jstr_to_utf8_or_empty(env, table);
    pthread_mutex_lock(&g_mu);
    int lfd = lock_wal(p);
    load_file(p);
    char line[256];
    g_lsn++;
    snprintf(line, sizeof(line), "%u|TRUNCATE|%s|", g_lsn, t);
    if (append_line(p, line) == 0) {
        table_clear(t);
        remember_stat(p);
    }
    unlock_wal(lfd);
    pthread_mutex_unlock(&g_mu);
    free(p); free(t);
}
