# Runtime test for core/backup.bend: export -> import into a fresh store.
import Base
import ./db.bend as D
import ./backup.bend as B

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
    IO.print("export=" ++ json)
    dst : D.Db <- D.open(path_of(t, "dst"))
    +restored : D.Db = B.import_json(dst, json)
    IO.print("theme=" ++ show(D.get(restored, "settings", "theme")))
    IO.print("volume=" ++ show(D.get(restored, "settings", "volume")))
    IO.print("profile=" ++ show(D.get(restored, "profiles", "p1")))
