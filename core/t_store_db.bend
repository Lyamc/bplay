# Runtime test for the db-backed store functions, including encrypted share
# password roundtrip and on-disk non-disclosure.
import Base
import ./store.bend as S
import ./testing.bend as T

def share(id: String, name: String, pass: String) -> S.Share:
  S.S{id, name, "smb", "192.0.2.10", "share", "/a.mkv", "user", pass, "", "nas"}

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

def joins_t(xs: List<&2, S.Track>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case S.T{uri, _, _}:
          joins_t(t, acc ++ uri ++ " ")

def show_tracks(xs: List<&2, S.Track>) -> String:
  joins_t(xs, "")

def pass_of(xs: List<&2, S.Share>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case S.S{_, _, _, _, _, _, _, pass, _, _}:
          pass_of(t, acc ++ pass ++ ";")

def main() -> IO(Unit):
  do IO<Unit>:
    +d : String = "_tmp"
    z0 : Unit <- S.save_shares(d, Nil{})
    z1 : Unit <- S.clear_hist(d)
    z2 : Unit <- S.clear_playlist(d)
    u1 : Unit <- S.append_share(d, share("s1", "One", "secret"))
    u2 : Unit <- S.append_share(d, share("s2", "Two", "pw2"))
    xs : List<&2, S.Share> <- S.load_shares_stable(d)
    zs : Unit <- T.eq("shares", show_shares(xs), "s1 s2 ")
    xs2 : List<&2, S.Share> <- S.load_shares_stable(d)
    zp : Unit <- T.eq("passwords roundtrip", pass_of(xs2, ""), "secret;pw2;")
    wal : String <- S.read_file("_tmp/bplay.wal")
    zenc : Unit <- T.true("no plaintext password in wal", Bool.not(String.contains(wal, "secret")))
    +hs : List<&2, S.Hist> = [hist("smb://s1/a.mkv", "A"), hist("smb://s1/b.mkv", "B")]
    u3 : Unit <- S.save_hist(d, hs)
    ys : List<&2, S.Hist> <- S.load_hist(d)
    zh : Unit <- T.eq("history count", Nat.show(List.length(&2, S.Hist, ys)), "2")
    +ts : List<&2, S.Track> = [track("smb://s1/a.mkv", "A"), track("smb://s1/b.mkv", "B")]
    u4 : Unit <- S.save_playlist(d, ts)
    zs2 : List<&2, S.Track> <- S.load_playlist(d)
    zpl : Unit <- T.eq("playlist", show_tracks(zs2), "smb://s1/a.mkv smb://s1/b.mkv ")
    u5 : Unit <- S.cfg_set(d, "bandwidth_kbps", "8000")
    v : String <- S.cfg_get_db(d, "bandwidth_kbps")
    zc : Unit <- T.eq("config", v, "8000")
    u6 : Unit <- S.clear_hist(d)
    ys2 : List<&2, S.Hist> <- S.load_hist(d)
    zcl : Unit <- T.eq("history after clear", Nat.show(List.length(&2, S.Hist, ys2)), "0")
    IO.pure(Unit, Unit{})
