#ifndef BPLAY_IO_BUF_H
#define BPLAY_IO_BUF_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Native byte buffer handle used by the Bend bulk-transfer effects. It replaces
 * the `List<&2, U32>` representation (one heap node per byte) on hot paths:
 * protocol headers stay in pure Bend, payloads live in one malloc block. */
typedef struct BpBuf BpBuf;

BpBuf *bpbuf_new(size_t cap);
BpBuf *bpbuf_new_filled(const void *data, size_t len);
void bpbuf_free(BpBuf *b);

uint8_t *bpbuf_data(BpBuf *b);
size_t bpbuf_len(BpBuf *b);
size_t bpbuf_cap(BpBuf *b);
int bpbuf_reserve(BpBuf *b, size_t cap);
int bpbuf_append(BpBuf *b, const void *data, size_t len);
int bpbuf_write(BpBuf *b, uint64_t off, const void *data, size_t len);
int bpbuf_read(BpBuf *b, uint64_t off, void *out, size_t len);
int bpbuf_slice(BpBuf *b, uint64_t off, size_t len, BpBuf **out);
void bpbuf_clear(BpBuf *b);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_IO_BUF_H */
