# Runtime test for the db-backed store functions.
import Base
import ./store.bend as S

def dir_of(t: Nat) -> String:
  "_tmp/store_db_" ++ Nat.show(t)

def share(id: String, name: String) -> S.Share:
  S.S{id, name, "smb", "192.0.2.10", "share", "/a.mkv", "user", "secret", "", "nas"}

def hist(uri: String, title: String) -> S.Hist:
  S.H{uri, title, "12", "100", "1700000000"}

def track(uri: String, title: String) -> S.Track:
  S.T{uri, title, "100"}

def join_s(xs: List<&2, S.Share>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case S.S{id, _, _, _, _, _, _, _, _, _}:
          join_s(t, acc ++ id ++ " ")

def show_shares(xs: List<&2, S.Share>) -> String:
  join_s(xs, "")

def join_t(xs: List<&2, S.Track>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case S.T{uri, _, _}:
          join_t(t, acc ++ uri ++ " ")

def show_tracks(xs: List<&2, S.Track>) -> String:
  join_t(xs, "")

def main() -> IO(Unit):
  do IO<Unit>:
    +t : Nat <- IO.now()
    +d : String = "_tmp"
    z0 : Unit <- S.save_shares(d, Nil{})
    z1 : Unit <- S.clear_hist(d)
    z2 : Unit <- S.clear_playlist(d)
    u1 : Unit <- S.append_share(d, share("s1", "One"))
    u2 : Unit <- S.append_share(d, share("s2", "Two"))
    xs : List<&2, S.Share> <- S.load_shares_stable(d)
    IO.print("shares=" ++ show_shares(xs))
    +hs : List<&2, S.Hist> = [hist("smb://s1/a.mkv", "A"), hist("smb://s1/b.mkv", "B")]
    u3 : Unit <- S.save_hist(d, hs)
    ys : List<&2, S.Hist> <- S.load_hist(d)
    IO.print("hist_count=" ++ Nat.show(List.length(&2, S.Hist, ys)))
    +ts : List<&2, S.Track> = [track("smb://s1/a.mkv", "A"), track("smb://s1/b.mkv", "B")]
    u4 : Unit <- S.save_playlist(d, ts)
    zs : List<&2, S.Track> <- S.load_playlist(d)
    IO.print("playlist=" ++ show_tracks(zs))
    u5 : Unit <- S.cfg_set(d, "bandwidth_kbps", "8000")
    v : String <- S.cfg_get_db(d, "bandwidth_kbps")
    IO.print("cfg=" ++ v)
    u6 : Unit <- S.clear_hist(d)
    ys2 : List<&2, S.Hist> <- S.load_hist(d)
    IO.print("hist_after_clear=" ++ Nat.show(List.length(&2, S.Hist, ys2)))
