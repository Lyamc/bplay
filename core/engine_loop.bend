# In-process engine loop (Phase 3.1).
#
# The native host pushes tab-separated commands into `eb_pop`; this loop handles
# one, emits the JSON response through `eb_emit`, and waits for the next. It runs
# on the bplay engine thread, not the Android UI thread, and never uses HTTP.
import Base
import ./engine_cmd.bend as C
import ./engine_browse.bend as B

def Engine.next() -> IO(String):
  import "./effs/engine_next.c"

def Engine.emit(msg: String) -> IO(Unit):
  import "./effs/engine_emit.c"

def data_arg(args: List<&1, String>, +data: String) -> String:
  match args:
    case Nil{}:
      data
    case +h <> t:
      next : String = Bool.pick(String, String.starts_with(h, "--data="), String.drop(h, 7n), data)
      data_arg(t, next)

def route(data: String, +cmd: String, is_browse: Bool) -> IO(String):
  match is_browse:
    case True{}:
      B.handle(data, cmd)
    case False{}:
      C.handle(data, cmd)

def loop(fuel: Nat, +data: String, +cmd: String) -> IO(Unit):
  match fuel:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+f:
      do IO<Unit>:
        resp : String <- route(data, cmd, String.starts_with(cmd, "browse\\t"))
        z : Unit <- Engine.emit(resp)
        next : String <- Engine.next()
        loop(f, data, next)

def env_pick(r: Result<&1, &1, U32 & String, String>) -> String:
  match r:
    case Done{s}:
      s
    case Fail{e}:
      "."

def main() -> IO(Unit):
  do IO<Unit>:
    env : Result<&1, &1, U32 & String, String> <- IO.get_env("BPLAY_DATA")
    +data : String = env_pick(env)
    cmd : String <- Engine.next()
    loop(4294967295n, data, cmd)
