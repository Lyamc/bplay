# In-process engine loop (Phase 3.1).
#
# The native host pushes commands into `eb_pop`; every command carries a
# 16-hex request tag so replies can be emitted out of order. Storage/policy
# commands run one at a time under the cross-writer WAL lock. Network commands
# are spawned as fibers with a snapshot of the share list, so a slow SMB/FTP/
# WebDAV listing never blocks settings, history or policy calls.
import Base
import ./store.bend as S
import ./engine_cmd.bend as C
import ./engine_browse.bend as B
import ./migrate.bend as M

def Engine.next() -> IO(String):
  import "./effs/engine_next.c"

def Engine.emit(tag: String, msg: String) -> IO(Unit):
  import "./effs/engine_emit.c"

def Engine.lock() -> IO(Unit):
  import "./effs/engine_lock.c"

def Engine.unlock() -> IO(Unit):
  import "./effs/engine_unlock.c"

def is_net_cmd(+cmd: String) -> Bool:
  Bool.or(String.starts_with(cmd, "browse\t"),
    Bool.or(String.starts_with(cmd, "browse.batch\t"),
      Bool.or(String.starts_with(cmd, "subtitles\t"),
        Bool.or(String.starts_with(cmd, "smbinfo\t"),
          Bool.or(String.starts_with(cmd, "shares.test\t"),
            Bool.or(String.eq(cmd, "discover"),
              Bool.or(String.starts_with(cmd, "probe\t"),
                      String.starts_with(cmd, "read.text\t"))))))))


def net_task(xs: List<&2, S.Share>, +cmd: String, +tag: String) -> IO(Unit):
  do IO<Unit>:
    resp : String <- B.handle_with_shares(xs, cmd)
    z : Unit <- Engine.emit(tag, resp)
    IO.pure(Unit, Unit{})

def net_action(+data: String, +cmd: String, +tag: String) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, S.Share> <- S.load_shares_stable(data)
    IO.spawn(Unit, net_task(xs, cmd, tag))

def store_action(+data: String, +cmd: String, +tag: String) -> IO(Unit):
  do IO<Unit>:
    lk : Unit <- Engine.lock()
    resp : String <- C.handle(data, cmd)
    ul : Unit <- Engine.unlock()
    Engine.emit(tag, resp)

def loop(fuel: Nat, +data: String, +tagged: String) -> IO(Unit):
  match fuel:
    case 0n:
      IO.pure(Unit, Unit{})
    case 1n+f:
      do IO<Unit>:
        +tag : String = String.take(tagged, 16n)
        +cmd : String = String.drop(tagged, 17n)
        act : IO(Unit) = Bool.pick(IO(Unit), is_net_cmd(cmd),
          net_action(data, cmd, tag), store_action(data, cmd, tag))
        z : Unit <- act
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
    lk : Unit <- Engine.lock()
    z : Unit <- M.migrate(data)
    ul : Unit <- Engine.unlock()
    tagged : String <- Engine.next()
    loop(4294967295n, data, tagged)
