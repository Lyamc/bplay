# Regression test for the WAL format written by core/effs/bend_store.c.
import Base
import ./db.bend as D
import ./store.bend as S
import ./testing.bend as T

def show(m: Maybe<&2, String>) -> String:
  match m:
    case Some{s}: s
    case None{}: "<none>"

def wal() -> String:
  "1|CREATE|settings|T1:kT4:TEXTT4:1110T1:vT4:TEXTT4:0000\n2|UPDATE|settings|123|T3:fooT3:bar"

def main() -> IO(Unit):
  do IO<Unit>:
    z : Unit <- S.write_file("_tmp/wal_fmt.wal", wal())
    +db : D.Db <- D.open("_tmp/wal_fmt.wal")
    z1 : Unit <- T.eq("foo", show(D.get(db, "settings", "foo")), "bar")
    z2 : Unit <- T.eq("all", String.join(D.all_sorted(db, "settings"), ","), "bar")
    IO.pure(Unit, Unit{})
