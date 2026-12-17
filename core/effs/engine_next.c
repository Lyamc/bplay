#define _GNU_SOURCE
#include <stdlib.h>
#include <string.h>

/*
 * Engine.next is cooperative: it checks the host queue without blocking and,
 * when empty, parks the Bend fiber on the host wake pipe (or a short timer on
 * the desktop harness where no wake descriptor exists). Parking lets the IO
 * scheduler run spawned network fibers while the loop waits for the next host
 * command; blocking in C here would wedge the single-threaded scheduler and
 * starve every spawned browse/subtitle request.
 *
 * eb_try_pop returns "<16 hex digits>\n<command>" or NULL when no command is
 * queued. The tag is handed back to Engine.emit to match the reply to caller.
 */
extern char *eb_try_pop(void);
extern int eb_wake_fd(void);

static Term engine_next_step(Env e, IoWork* w);

static Term engine_next_more(Env e, IoWork* w) {
  return engine_next_step(e, w);
}

static Term engine_next_step(Env e, IoWork* w) {
  char *s = eb_try_pop();
  if (s) {
    Term t = io_str(e, s, strlen(s));
    free(s);
    return t;
  }
  int fd = eb_wake_fd();
  if (fd >= 0) return io_wait_on(w, fd, POLLIN, 0, engine_next_more);
  return io_wait_on(w, 0, 0, io_tick() + 1000000ull, engine_next_more);
}

Term engine_next_run(Env e, Term* f, IoWork* w) {
  (void)f;
  return engine_next_step(e, w);
}

static void __attribute__((constructor)) engine_next_use(void) {
  io_eff(CID(Engine.next), engine_next_run);
}
