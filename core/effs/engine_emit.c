#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

extern void eb_emit_reply(const char *tag, const char *s);

Term engine_emit_run(Env e, Term* f, IoWork* w) {
  (void)w;
  size_t tn = 0;
  size_t n = 0;
  char *tag = io_cstr(e, f[0], &tn);
  char *s = io_cstr(e, f[1], &n);
  if (s) {
    eb_emit_reply(tag ? tag : "", s);
    free(s);
  }
  free(tag);
  return term_pak(CID(Unit), 0);
}

static void __attribute__((constructor)) engine_emit_use(void) {
  io_eff(CID(Engine.emit), engine_emit_run);
}
