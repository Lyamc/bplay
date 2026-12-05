# Runtime proof-of-life for core/db.bend: WAL append, update, delete, reload.
import Base
import ./db.bend as D

def show(m: Maybe<&2, String>) -> String:
  match m:
    case Some{s}:
      s
    case None{}:
      "<none>"

def show_list(xs: List<&2, String>) -> String:
  String.join(xs, ",")

def path_of(t: Nat) -> String:
  "_tmp/t_db_" ++ Nat.show(t) ++ ".wal"

def main() -> IO(Unit):
  do IO<Unit>:
    +t : Nat <- IO.now()
    db0 : D.Db <- D.open(path_of(t))
    +db1 : D.Db = D.put(db0, "settings", "theme", "dark")
    +db2 : D.Db = D.put(db1, "settings", "volume", "80")
    +db3 : D.Db = D.put(db2, "settings", "theme", "light")
    +db4 : D.Db = D.put(db3, "profiles", "p1", "{\"name\":\"High\"}")
    +db5 : D.Db = D.delete(db4, "settings", "volume")
    +db6 : D.Db <- D.save_now(db5)
    IO.print("theme=" ++ show(D.get(db6, "settings", "theme")))
    IO.print("volume=" ++ show(D.get(db6, "settings", "volume")))
    IO.print("settings keys=" ++ show_list(D.keys(db6, "settings")))
    IO.print("all settings=" ++ show_list(D.all(db6, "settings")))
    +db7 : D.Db <- D.open(path_of(t))
    IO.print("reloaded theme=" ++ show(D.get(db7, "settings", "theme")))
    IO.print("reloaded profile=" ++ show(D.get(db7, "profiles", "p1")))
    IO.print("reloaded keys=" ++ Nat.show(List.length(&2, String, D.keys(db7, "settings"))))
