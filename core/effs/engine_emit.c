#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

extern void eb_emit_reply(const char *s);

Term engine_emit_run(Env e, Term* f, IoWork* w) {
  (void)w;
  size_t n = 0;
  char *s = io_cstr(e, f[0], &n);
  if (s) {
    eb_emit_reply(s);
    free(s);
  }
  return term_pak(CID(Unit), 0);
}

static void __attribute__((constructor)) engine_emit_use(void) {
  io_eff(CID(Engine.emit), engine_emit_run);
}
