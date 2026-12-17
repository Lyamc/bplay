#define _GNU_SOURCE
#include <stdlib.h>

/* Acquire the cross-writer WAL file lock. Implemented in engine_ipc.c on
 * Android and stubbed out by the native smoke harness. */
extern void bplay_store_lock(void);

Term engine_lock_run(Env e, Term* f, IoWork* w) {
  (void)e; (void)f; (void)w;
  bplay_store_lock();
  return term_pak(CID(Unit), 0);
}

static void __attribute__((constructor)) engine_lock_use(void) {
  io_eff(CID(Engine.lock), engine_lock_run);
}
