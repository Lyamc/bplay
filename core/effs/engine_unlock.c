#define _GNU_SOURCE
#include <stdlib.h>

/* Release the cross-writer WAL file lock. */
extern void bplay_store_unlock(void);

Term engine_unlock_run(Env e, Term* f, IoWork* w) {
  (void)e; (void)f; (void)w;
  bplay_store_unlock();
  return term_pak(CID(Unit), 0);
}

static void __attribute__((constructor)) engine_unlock_use(void) {
  io_eff(CID(Engine.unlock), engine_unlock_run);
}
