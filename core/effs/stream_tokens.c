#define _GNU_SOURCE
#include "stream_tokens.h"

#include <errno.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

typedef struct Entry {
    BpToken t;
    struct Entry *next;
} Entry;

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static Entry *g_head = NULL;

static char *dup0(const char *s) {
    if (!s) return NULL;
    size_t n = strlen(s) + 1;
    char *p = (char *)malloc(n);
    if (p) memcpy(p, s, n);
    return p;
}

void bptok_free(BpToken *t) {
    if (!t) return;
    free(t->id); free(t->scheme); free(t->host); free(t->path);
    free(t->user); free(t->pass); free(t->domain);
    memset(t, 0, sizeof(*t));
}

static void entry_free(Entry *e) {
    if (!e) return;
    bptok_free(&e->t);
    free(e);
}

int bptok_add(const char *id, const char *scheme, const char *host, int port,
              const char *path, const char *user, const char *pass,
              const char *domain, int tls) {
    if (!id || !*id || !host || !*host) return -EINVAL;
    Entry *e = (Entry *)calloc(1, sizeof(Entry));
    if (!e) return -ENOMEM;
    e->t.id = dup0(id);
    e->t.scheme = dup0(scheme ? scheme : "ftp");
    e->t.host = dup0(host);
    e->t.path = dup0(path ? path : "");
    e->t.user = dup0(user ? user : "");
    e->t.pass = dup0(pass ? pass : "");
    e->t.domain = dup0(domain ? domain : "");
    e->t.port = port;
    e->t.tls = tls;
    if (!e->t.id || !e->t.scheme || !e->t.host || !e->t.path ||
        !e->t.user || !e->t.pass || !e->t.domain) {
        entry_free(e);
        return -ENOMEM;
    }
    pthread_mutex_lock(&g_mu);
    Entry **pp = &g_head;
    while (*pp) {
        if (strcmp((*pp)->t.id, id) == 0) {
            Entry *old = *pp;
            *pp = old->next;
            entry_free(old);
            break;
        }
        pp = &(*pp)->next;
    }
    e->next = g_head;
    g_head = e;
    pthread_mutex_unlock(&g_mu);
    return 0;
}

int bptok_get(const char *id, BpToken *out) {
    memset(out, 0, sizeof(*out));
    if (!id) return -EINVAL;
    int rc = -ENOENT;
    pthread_mutex_lock(&g_mu);
    for (Entry *e = g_head; e; e = e->next) {
        if (strcmp(e->t.id, id) == 0) {
            out->id = dup0(e->t.id);
            out->scheme = dup0(e->t.scheme);
            out->host = dup0(e->t.host);
            out->path = dup0(e->t.path);
            out->user = dup0(e->t.user);
            out->pass = dup0(e->t.pass);
            out->domain = dup0(e->t.domain);
            out->port = e->t.port;
            out->tls = e->t.tls;
            rc = 0;
            break;
        }
    }
    pthread_mutex_unlock(&g_mu);
    if (rc == 0 && (!out->id || !out->scheme || !out->host || !out->path ||
                    !out->user || !out->pass || !out->domain)) {
        bptok_free(out);
        rc = -ENOMEM;
    }
    return rc;
}

void bptok_revoke(const char *id) {
    if (!id) return;
    pthread_mutex_lock(&g_mu);
    Entry **pp = &g_head;
    while (*pp) {
        if (strcmp((*pp)->t.id, id) == 0) {
            Entry *old = *pp;
            *pp = old->next;
            entry_free(old);
            break;
        }
        pp = &(*pp)->next;
    }
    pthread_mutex_unlock(&g_mu);
}

void bptok_clear(void) {
    pthread_mutex_lock(&g_mu);
    Entry *e = g_head;
    g_head = NULL;
    pthread_mutex_unlock(&g_mu);
    while (e) {
        Entry *n = e->next;
        entry_free(e);
        e = n;
    }
}
