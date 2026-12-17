import Base
import ./store.bend as S
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    z : Unit <- T.eq("wal path", S.db_file("_tmp"), "_tmp/bplay.wal")
    IO.pure(Unit, Unit{})
