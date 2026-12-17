/*
 * BPlay desktop runner (Phase 5.2).
 *
 * The same core/effs effects used on Android are linked here: bplay_init starts
 * the in-process engine, bplay_dispatch sends commands, and snapshots come back
 * through the callback. No Gradle, no APK, no wireless ADB.
 *
 * Build (Linux example):
 *   clang -O2 -o bplay-desktop desktop/main.c core/effs/stream_smb.c \
 *     core/effs/stream_fd.c core/effs/stream_ftp.c core/effs/stream_dav.c \
 *     core/effs/mpv_host.c core/effs/host_abi.c core/effs/io_buf.c \
 *     core/effs/net_sys.c core/effs/stream_tokens.c \
 *     -Icore/effs -I/path/to/mpv/include -lsmb2 -lmpv -lpthread -ldl -lm
 *
 * Run:
 *   ./bplay-desktop <data-dir> <cache-dir> [url] [seconds]
 */
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "bplay_engine.h"

static volatile int g_stop = 0;

static void on_snapshot(const char *json, void *user) {
  (void)user;
  printf("%s\n", json);
  fflush(stdout);
}

static void on_event(const char *json, void *user) {
  (void)user;
  fprintf(stderr, "[event] %s\n", json);
}

static void on_sigint(int sig) {
  (void)sig;
  g_stop = 1;
}

static void msleep(int ms) {
  struct timespec ts;
  ts.tv_sec = ms / 1000;
  ts.tv_nsec = (long)(ms % 1000) * 1000000L;
  nanosleep(&ts, NULL);
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: %s <data-dir> <cache-dir> [url] [seconds]\n", argv[0]);
    return 2;
  }
  signal(SIGINT, on_sigint);
  signal(SIGTERM, on_sigint);

  BplayCallbacks cb;
  cb.on_snapshot = on_snapshot;
  cb.on_event = on_event;
  cb.user = NULL;

  int rc = bplay_init(argv[1], argv[2], &cb);
  if (rc != 0) {
    fprintf(stderr, "bplay_init failed: %d\n", rc);
    return 1;
  }

  /* Headless by default; a desktop window host can attach before load. */
  bplay_dispatch("{\"cmd\":\"raw\",\"line\":\"set vo null\"}");
  bplay_dispatch("{\"cmd\":\"raw\",\"line\":\"set ao null\"}");

  if (argc >= 4 && argv[3][0]) {
    char cmd[4096];
    snprintf(cmd, sizeof(cmd), "{\"cmd\":\"load\",\"url\":\"%s\"}", argv[3]);
    bplay_dispatch(cmd);
  }

  int seconds = argc >= 5 ? atoi(argv[4]) : 10;
  if (seconds <= 0) seconds = 10;
  for (int i = 0; i < seconds * 10 && !g_stop; i++) {
    bplay_pump_snapshot();
    msleep(100);
  }

  bplay_shutdown();
  return 0;
}
