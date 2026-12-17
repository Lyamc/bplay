# Runtime test for core/migrate.bend: legacy TSV -> bplay.wal.
import Base
import ./db.bend as D
import ./store.bend as S
import ./migrate.bend as M
import ./testing.bend as T

def shares_line() -> String:
  "s1\tOne\tsmb\t192.0.2.10\tshare\t/a.mkv\tuser\tsecret\t\tnas\ns2\tTwo\tsmb\t192.0.2.10\tshare\t/b.mkv\tuser\tsecret\t\tnas\n"

def hist_line() -> String:
  "smb://s1/a.mkv\tA\t12\t100\t1700000000\n"

def track_line() -> String:
  "smb://s1/a.mkv\tA\t100\n"

def join(xs: List<&2, S.Share>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case S.S{id, _, _, _, _, _, _, _, _, _}:
          join(t, acc ++ id ++ " ")

def show(xs: List<&2, S.Share>) -> String:
  join(xs, "")

def main() -> IO(Unit):
  do IO<Unit>:
    +d : String = "_tmp"
    z0 : Unit <- S.write_file("_tmp/shares.tsv", shares_line())
    z1 : Unit <- S.write_file("_tmp/history.tsv", hist_line())
    z2 : Unit <- S.write_file("_tmp/playlist.tsv", track_line())
    +db0 : D.Db <- D.open("_tmp/bplay.wal")
    +db1 : D.Db = D.delete(db0, "settings", "db_migrated")
    z3 : Unit <- D.save(db1)
    z4 : Unit <- M.migrate(d)
    xs : List<&2, S.Share> <- S.load_shares(d)
    zs : Unit <- T.eq("migrated shares", show(xs), "s1 s2 ")
    hs : List<&2, S.Hist> <- S.load_hist(d)
    zh : Unit <- T.eq("migrated hist", Nat.show(List.length(&2, S.Hist, hs)), "1")
    ps : List<&2, S.Track> <- S.load_playlist(d)
    zp : Unit <- T.eq("migrated playlist", Nat.show(List.length(&2, S.Track, ps)), "1")
    IO.pure(Unit, Unit{})
