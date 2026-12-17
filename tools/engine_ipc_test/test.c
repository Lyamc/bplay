#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>

char *eb_try_pop(void);
int eb_wake_fd(void);
void eb_emit_reply(const char *tag, const char *s);
char *bplay_bend_call(const char *cmd, int timeout_ms);

static int fails = 0;
static void check(int ok, const char *name) {
  printf("%s %s\n", ok ? "PASS" : "FAIL", name);
  if (!ok) fails++;
}
static void msg_of(const char *tagged, char *out, size_t cap) {
  const char *nl = strchr(tagged, '\n');
  snprintf(out, cap, "%s", nl ? nl + 1 : "");
}
static void tag_of(const char *tagged, char *out, size_t cap) {
  snprintf(out, cap, "%.*s", 16, tagged);
}
static char *wait_pop(void) {
  for (int i = 0; i < 400; i++) {
    char *p = eb_try_pop();
    if (p) return p;
    Sleep(5);
  }
  return NULL;
}
static char *call_result;
static void slow_caller(void *arg) {
  (void)arg;
  call_result = bplay_bend_call("slow", 80);
}
static void fast_caller(void *arg) {
  (void)arg;
  call_result = bplay_bend_call("fast", 3000);
}
static void queued_caller(void *arg) {
  (void)arg;
  call_result = bplay_bend_call("queued", 40);
}
static void next_caller(void *arg) {
  (void)arg;
  call_result = bplay_bend_call("next", 3000);
}
static void e_caller(void *arg) { (void)arg; call_result = bplay_bend_call("e", 3000); }
static void f_caller(void *arg) { (void)arg; call_result = bplay_bend_call("f", 3000); }

int main(void) {
  char tag[32], cmd[128];
  HANDLE hA, hB;
  /* 1. Timed-out in-flight request must not deliver its late reply to the next caller. */
  hA = CreateThread(NULL, 0, (LPTHREAD_START_ROUTINE)slow_caller, NULL, 0, NULL);
  Sleep(10);
  char *tagged = wait_pop();
  check(tagged != NULL, "first command arrives");
  tag_of(tagged, tag, sizeof(tag)); msg_of(tagged, cmd, sizeof(cmd)); free(tagged);
  check(strcmp(cmd, "slow") == 0, "first command is slow");
  Sleep(60);
  hB = CreateThread(NULL, 0, (LPTHREAD_START_ROUTINE)fast_caller, NULL, 0, NULL);
  Sleep(60);
  eb_emit_reply(tag, "SLOW");
  WaitForSingleObject(hA, INFINITE);
  check(call_result == NULL, "slow caller timed out");
  tagged = wait_pop();
  check(tagged != NULL, "second command arrives");
  tag_of(tagged, tag, sizeof(tag)); msg_of(tagged, cmd, sizeof(cmd)); free(tagged);
  check(strcmp(cmd, "fast") == 0, "second command is fast after timeout");
  eb_emit_reply(tag, "FAST");
  WaitForSingleObject(hB, INFINITE);
  check(call_result != NULL && strcmp(call_result, "FAST") == 0,
        "next caller gets its own reply, not stale reply");
  free(call_result); call_result = NULL;
  /* 2. A queued request that times out before being popped must be discarded. */
  hA = CreateThread(NULL, 0, (LPTHREAD_START_ROUTINE)queued_caller, NULL, 0, NULL);
  WaitForSingleObject(hA, INFINITE);
  check(call_result == NULL, "queued timeout returns NULL");
  check(eb_try_pop() == NULL, "cancelled queued command never reaches loop");
  hB = CreateThread(NULL, 0, (LPTHREAD_START_ROUTINE)next_caller, NULL, 0, NULL);
  Sleep(20);
  tagged = wait_pop();
  check(tagged != NULL, "next command arrives");
  tag_of(tagged, tag, sizeof(tag)); msg_of(tagged, cmd, sizeof(cmd)); free(tagged);
  check(strcmp(cmd, "next") == 0, "cancelled queued command does not steal next");
  eb_emit_reply(tag, "NEXT");
  WaitForSingleObject(hB, INFINITE);
  check(call_result != NULL && strcmp(call_result, "NEXT") == 0,
        "queued timeout does not steal next reply");
  free(call_result); call_result = NULL;
  /* 3. Concurrent in-flight commands can reply out of order and are matched by tag. */
  hA = CreateThread(NULL, 0, (LPTHREAD_START_ROUTINE)e_caller, NULL, 0, NULL);
  Sleep(20);
  char *te = wait_pop();
  hB = CreateThread(NULL, 0, (LPTHREAD_START_ROUTINE)f_caller, NULL, 0, NULL);
  Sleep(20);
  char *tf = wait_pop();
  char tage[32], tagf[32], cmde[64], cmdf[64];
  check(te != NULL && tf != NULL, "both concurrent commands popped");
  if (te && tf) {
    tag_of(te, tage, sizeof(tage)); msg_of(te, cmde, sizeof(cmde));
    tag_of(tf, tagf, sizeof(tagf)); msg_of(tf, cmdf, sizeof(cmdf));
    check(strcmp(cmde, "e") == 0 && strcmp(cmdf, "f") == 0, "commands in order");
    eb_emit_reply(tagf, "F");
    Sleep(10);
    check(call_result != NULL && strcmp(call_result, "F") == 0, "out-of-order second reply delivered");
    free(call_result); call_result = NULL;
    eb_emit_reply(tage, "E");
    WaitForSingleObject(hA, INFINITE);
    WaitForSingleObject(hB, INFINITE);
    check(call_result != NULL && strcmp(call_result, "E") == 0, "first reply delivered after second");
    free(call_result); call_result = NULL;
  }
  free(te); free(tf);
  check(fails == 0, "all ipc checks");
  return fails ? 1 : 0;
}

int bend_engine_main(int argc, char **argv) { (void)argc; (void)argv; return 0; }
