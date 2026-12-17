/*
 * Native engine smoke harness stub (Phase 3 runtime validation, no Android).
 *
 * Appended to the C generated from core/engine_loop.bend before compiling. Bend
 * emits a normal `main` that runs the module's own main, so this file fills in
 * the IPC effects the loop imports:
 *
 *   eb_try_pop    returns "<16 hex tag>\n<command>" from BPLAY_SMOKE_CMDS, or
 *                 NULL when no command is left (the loop then parks on a timer
 *                 so spawned network fibers can run)
 *   eb_emit_reply records the reply for a tag and prints replies in command
 *                 order once every command has answered
 *   bplay_store_lock/unlock are no-ops in this single-writer desktop harness
 *
 * Sticks to stdio/stdlib/string: Bend's Windows shim provides no <unistd.h>.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static char **g_cmds = NULL;
static int g_count = 0;
static int g_idx = 0;
static char **g_replies = NULL;
static int g_replied = 0;

static void smoke_load(void) {
  if (g_cmds != NULL) return;
  g_cmds = (char **)calloc(1, sizeof(char *));
  const char *path = getenv("BPLAY_SMOKE_CMDS");
  if (path == NULL) return;
  FILE *f = fopen(path, "rb");
  if (f == NULL) return;
  char line[8192];
  while (fgets(line, sizeof(line), f) != NULL) {
    size_t n = strlen(line);
    while (n > 0 && (line[n - 1] == '\n' || line[n - 1] == '\r')) line[--n] = '\0';
    if (n == 0) continue;
    g_cmds = (char **)realloc(g_cmds, sizeof(char *) * (size_t)(g_count + 1));
    g_cmds[g_count++] = strdup(line);
  }
  fclose(f);
  g_replies = (char **)calloc((size_t)(g_count ? g_count : 1), sizeof(char *));
}

static void smoke_flush(void) {
  if (g_replied < g_count) return;
  for (int i = 0; i < g_count; i++) {
    printf("REPLY %s\n", g_replies[i] ? g_replies[i] : "");
  }
  fflush(stdout);
  exit(0);
}

char *eb_try_pop(void) {
  smoke_load();
  if (g_idx < g_count) {
    int id = g_idx++;
    size_t cn = strlen(g_cmds[id]);
    char *out = (char *)malloc(17 + cn + 1);
    snprintf(out, 18, "%016x\n", (unsigned)id);
    memcpy(out + 17, g_cmds[id], cn + 1);
    return out;
  }
  smoke_flush();
  return NULL;
}

int eb_wake_fd(void) { return -1; }

void eb_emit_reply(const char *tag, const char *s) {
  smoke_load();
  unsigned id = tag ? (unsigned)strtoul(tag, NULL, 16) : 0;
  if ((int)id < g_count && !g_replies[id]) {
    g_replies[id] = strdup(s ? s : "");
    g_replied++;
  }
  smoke_flush();
}

void bplay_store_lock(void) {}
void bplay_store_unlock(void) {}
