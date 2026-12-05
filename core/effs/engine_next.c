#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

extern char *eb_pop(void);
extern void eb_emit_reply(const char *s);

Term engine_next_run(Env e, Term* f, IoWork* w) {
  (void)f; (void)w;
  char *s = eb_pop();
  Term t = io_str(e, s, strlen(s));
  free(s);
  return t;
}

static void __attribute__((constructor)) engine_next_use(void) {
  io_eff(CID(Engine.next), engine_next_run);
}
