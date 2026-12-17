#define _GNU_SOURCE
#include "io_buf.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>

struct BpBuf {
    uint8_t *data;
    size_t len;
    size_t cap;
};

BpBuf *bpbuf_new(size_t cap) {
    BpBuf *b = (BpBuf *)calloc(1, sizeof(BpBuf));
    if (!b) return NULL;
    if (cap) {
        b->data = (uint8_t *)malloc(cap);
        if (!b->data) { free(b); return NULL; }
        b->cap = cap;
    }
    return b;
}

BpBuf *bpbuf_new_filled(const void *data, size_t len) {
    BpBuf *b = bpbuf_new(len);
    if (!b) return NULL;
    if (len && data) memcpy(b->data, data, len);
    b->len = len;
    return b;
}

void bpbuf_free(BpBuf *b) {
    if (!b) return;
    free(b->data);
    free(b);
}

uint8_t *bpbuf_data(BpBuf *b) { return b ? b->data : NULL; }
size_t bpbuf_len(BpBuf *b) { return b ? b->len : 0; }
size_t bpbuf_cap(BpBuf *b) { return b ? b->cap : 0; }

int bpbuf_reserve(BpBuf *b, size_t cap) {
    if (!b) return -EINVAL;
    if (cap <= b->cap) return 0;
    size_t next = b->cap ? b->cap : 4096;
    while (next < cap) next *= 2;
    uint8_t *p = (uint8_t *)realloc(b->data, next);
    if (!p) return -ENOMEM;
    b->data = p;
    b->cap = next;
    return 0;
}

int bpbuf_append(BpBuf *b, const void *data, size_t len) {
    if (!b) return -EINVAL;
    if (bpbuf_reserve(b, b->len + len) != 0) return -ENOMEM;
    if (len && data) memcpy(b->data + b->len, data, len);
    b->len += len;
    return 0;
}

int bpbuf_write(BpBuf *b, uint64_t off, const void *data, size_t len) {
    if (!b || off > SIZE_MAX - len) return -EINVAL;
    size_t end = (size_t)off + len;
    if (bpbuf_reserve(b, end) != 0) return -ENOMEM;
    if (len && data) memcpy(b->data + (size_t)off, data, len);
    if (end > b->len) b->len = end;
    return 0;
}

int bpbuf_read(BpBuf *b, uint64_t off, void *out, size_t len) {
    if (!b || off > b->len) return -EINVAL;
    size_t avail = b->len - (size_t)off;
    if (len > avail) len = avail;
    if (len) memcpy(out, b->data + (size_t)off, len);
    return (int)len;
}

int bpbuf_slice(BpBuf *b, uint64_t off, size_t len, BpBuf **out) {
    if (!b || !out || off > b->len) return -EINVAL;
    size_t avail = b->len - (size_t)off;
    if (len > avail) len = avail;
    *out = bpbuf_new_filled(b->data + (size_t)off, len);
    return *out ? 0 : -ENOMEM;
}

void bpbuf_clear(BpBuf *b) {
    if (b) b->len = 0;
}
