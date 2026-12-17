# Runtime test for core/backup.bend: export -> import into a fresh store.
import Base
import ./db.bend as D
import ./backup.bend as B
import ./testing.bend as T

def show(m: Maybe<&2, String>) -> String:
  match m:
    case Some{s}:
      s
    case None{}:
      "<none>"

def path_of(t: Nat, suffix: String) -> String:
  "_tmp/t_backup_" ++ Nat.show(t) ++ "_" ++ suffix ++ ".wal"

def main() -> IO(Unit):
  do IO<Unit>:
    +t : Nat <- IO.now()
    +src : D.Db = D.put(
      D.put(D.put(D.empty(), "settings", "theme", "dark"),
            "settings", "volume", "80"),
      "profiles", "p1", "{\"name\":\"High\"}")
    +json : String = B.export(src)
    z1 : Unit <- T.contains("export theme", json, "\"theme\"")
    dst : D.Db <- D.open(path_of(t, "dst"))
    +restored : D.Db = B.import_json(dst, json)
    z2 : Unit <- T.eq("theme", show(D.get(restored, "settings", "theme")), "dark")
    z3 : Unit <- T.eq("volume", show(D.get(restored, "settings", "volume")), "80")
    z4 : Unit <- T.eq("profile", show(D.get(restored, "profiles", "p1")), "{\"name\":\"High\"}")
    IO.pure(Unit, Unit{})
