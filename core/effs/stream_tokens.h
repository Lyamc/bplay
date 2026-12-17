#ifndef BPLAY_STREAM_TOKENS_H
#define BPLAY_STREAM_TOKENS_H

#ifdef __cplusplus
extern "C" {
#endif

/* Opaque stream target shared by the FTP and DAV effects. Credentials live in
 * this table, never in the URL handed to mpv. */
typedef struct BpToken {
    char *id;
    char *scheme;   /* "ftp" / "ftps" / "http" / "https" / "smb" */
    char *host;
    char *path;
    char *user;
    char *pass;
    char *domain;
    int port;
    int tls;
} BpToken;

/* Add or replace a token. Returns 0, -EINVAL or -ENOMEM. */
int bptok_add(const char *id, const char *scheme, const char *host, int port,
              const char *path, const char *user, const char *pass,
              const char *domain, int tls);

/* Copy a token into `out`. The caller frees it with bptok_free(). */
int bptok_get(const char *id, BpToken *out);
void bptok_free(BpToken *t);
void bptok_revoke(const char *id);
void bptok_clear(void);

#ifdef __cplusplus
}
#endif

#endif /* BPLAY_STREAM_TOKENS_H */
