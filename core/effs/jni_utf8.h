/*
 * Standard RFC-3629 UTF-8 <-> JNI UTF-16 conversion helpers.
 *
 * JNI's GetStringUTFChars / NewStringUTF use Java's "Modified UTF-8" (CESU-8),
 * which encodes supplementary-plane code points (U+10000+, e.g. emojis) as
 * 6-byte surrogate pairs instead of 4-byte UTF-8 and causes Android CheckJNI
 * to abort when NewStringUTF receives a real 4-byte UTF-8 sequence.
 *
 * Using GetStringChars / NewString converts cleanly between Java UTF-16
 * surrogate pairs and standard 4-byte UTF-8 for every Unicode filename.
 */
#ifndef BPLAY_JNI_UTF8_H
#define BPLAY_JNI_UTF8_H

#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

static inline char *bp_jstr_to_utf8(JNIEnv *env, jstring s) {
    if (!s) return NULL;
    jsize u16len = (*env)->GetStringLength(env, s);
    if (u16len <= 0) {
        char *empty = (char *)malloc(1);
        if (empty) empty[0] = '\0';
        return empty;
    }
    const jchar *chars = (*env)->GetStringChars(env, s, NULL);
    if (!chars) return NULL;

    /* Worst case: each UTF-16 code unit produces 3 UTF-8 bytes (or 2 units -> 4 bytes). */
    size_t cap = (size_t)u16len * 3 + 1;
    char *out = (char *)malloc(cap);
    if (!out) {
        (*env)->ReleaseStringChars(env, s, chars);
        return NULL;
    }

    size_t w = 0;
    for (jsize i = 0; i < u16len; i++) {
        uint32_t cp = (uint32_t)chars[i];
        if (cp >= 0xD800u && cp <= 0xDBFFu && i + 1 < u16len) {
            uint32_t lo = (uint32_t)chars[i + 1];
            if (lo >= 0xDC00u && lo <= 0xDFFFu) {
                cp = 0x10000u + (((cp - 0xD800u) << 10) | (lo - 0xDC00u));
                i++;
            } else {
                cp = 0xFFFDu;
            }
        } else if (cp >= 0xD800u && cp <= 0xDFFFu) {
            cp = 0xFFFDu;
        }

        if (cp < 0x80u) {
            out[w++] = (char)cp;
        } else if (cp < 0x800u) {
            out[w++] = (char)(0xC0u | (cp >> 6));
            out[w++] = (char)(0x80u | (cp & 0x3Fu));
        } else if (cp < 0x10000u) {
            out[w++] = (char)(0xE0u | (cp >> 12));
            out[w++] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
            out[w++] = (char)(0x80u | (cp & 0x3Fu));
        } else {
            out[w++] = (char)(0xF0u | (cp >> 18));
            out[w++] = (char)(0x80u | ((cp >> 12) & 0x3Fu));
            out[w++] = (char)(0x80u | ((cp >> 6) & 0x3Fu));
            out[w++] = (char)(0x80u | (cp & 0x3Fu));
        }
    }
    out[w] = '\0';
    (*env)->ReleaseStringChars(env, s, chars);
    return out;
}

static inline char *bp_jstr_to_utf8_or_empty(JNIEnv *env, jstring s) {
    char *p = bp_jstr_to_utf8(env, s);
    if (p) return p;
    char *empty = (char *)malloc(1);
    if (empty) empty[0] = '\0';
    return empty;
}

static inline jstring bp_utf8_to_jstr(JNIEnv *env, const char *s) {
    if (!s) return NULL;
    size_t blen = strlen(s);
    if (blen == 0) {
        jchar z = 0;
        return (*env)->NewString(env, &z, 0);
    }

    /* Each UTF-8 byte produces at most 1 UTF-16 code unit (4 bytes -> 2 units). */
    jchar stack_buf[512];
    jchar *buf = (blen <= 512) ? stack_buf : (jchar *)malloc(blen * sizeof(jchar));
    if (!buf) return NULL;

    const unsigned char *p = (const unsigned char *)s;
    size_t i = 0;
    jsize w = 0;
    while (i < blen) {
        uint32_t b0 = p[i];
        uint32_t cp = 0xFFFDu;
        if (b0 < 0x80u) {
            cp = b0;
            i += 1;
        } else if ((b0 & 0xE0u) == 0xC0u && i + 1 < blen &&
                   (p[i + 1] & 0xC0u) == 0x80u) {
            uint32_t v = ((b0 & 0x1Fu) << 6) | (p[i + 1] & 0x3Fu);
            if (v >= 0x80u) cp = v;
            i += 2;
        } else if ((b0 & 0xF0u) == 0xE0u && i + 2 < blen &&
                   (p[i + 1] & 0xC0u) == 0x80u &&
                   (p[i + 2] & 0xC0u) == 0x80u) {
            uint32_t v = ((b0 & 0x0Fu) << 12) | ((p[i + 1] & 0x3Fu) << 6) | (p[i + 2] & 0x3Fu);
            if (v >= 0x800u && !(v >= 0xD800u && v <= 0xDFFFu)) cp = v;
            i += 3;
        } else if ((b0 & 0xF8u) == 0xF0u && i + 3 < blen &&
                   (p[i + 1] & 0xC0u) == 0x80u &&
                   (p[i + 2] & 0xC0u) == 0x80u &&
                   (p[i + 3] & 0xC0u) == 0x80u) {
            uint32_t v = ((b0 & 0x07u) << 18) | ((p[i + 1] & 0x3Fu) << 12) |
                         ((p[i + 2] & 0x3Fu) << 6) | (p[i + 3] & 0x3Fu);
            if (v >= 0x10000u && v <= 0x10FFFFu) cp = v;
            i += 4;
        } else {
            i += 1;
        }

        if (cp <= 0xFFFFu) {
            buf[w++] = (jchar)cp;
        } else {
            uint32_t adj = cp - 0x10000u;
            buf[w++] = (jchar)(0xD800u + (adj >> 10));
            buf[w++] = (jchar)(0xDC00u + (adj & 0x3FFu));
        }
    }

    jstring out = (*env)->NewString(env, buf, w);
    if (buf != stack_buf) free(buf);
    return out;
}

#endif /* BPLAY_JNI_UTF8_H */
