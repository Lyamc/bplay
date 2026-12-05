# Runtime test for core/engine_cmd.bend.
import Base
import ./engine_cmd.bend as E
import ./store.bend as S

def main() -> IO(Unit):
  do IO<Unit>:
    z0 : Unit <- S.clear_hist("_tmp")
    a : String <- E.handle("_tmp", "ping")
    IO.print("ping=" ++ a)
    b : String <- E.handle("_tmp", "history.put\tsmb://s1/a.mkv\tA\t12\t100")
    IO.print("put=" ++ b)
    c : String <- E.handle("_tmp", "history.list")
    IO.print("list=" ++ c)
    d : String <- E.handle("_tmp", "history.delete\tsmb://s1/a.mkv\tA")
    IO.print("del=" ++ d)
    e : String <- E.handle("_tmp", "history.clear")
    IO.print("clear=" ++ e)
    f : String <- E.handle("_tmp", "nope")
    IO.print("unknown=" ++ f)
