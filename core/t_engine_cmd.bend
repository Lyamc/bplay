# Runtime test for core/engine_cmd.bend.
import Base
import ./engine_cmd.bend as E
import ./store.bend as S

def main() -> IO(Unit):
  do IO<Unit>:
    z0 : Unit <- S.clear_hist("_tmp")
    z1 : Unit <- S.save_shares("_tmp", Nil{})
    z2 : Unit <- S.clear_playlist("_tmp")
    a : String <- E.handle("_tmp", "ping")
    IO.print("ping=" ++ a)
    s1 : String <- E.handle("_tmp", "shares.add\ts1\tOne\tsmb\t192.0.2.10\tshare\t/a.mkv\tuser\tsecret\t\tnas")
    IO.print("share_add=" ++ s1)
    s2 : String <- E.handle("_tmp", "shares.list")
    IO.print("shares=" ++ s2)
    h1 : String <- E.handle("_tmp", "history.put\tsmb://s1/a.mkv\tA\t12\t100")
    IO.print("history_put=" ++ h1)
    h2 : String <- E.handle("_tmp", "history.list")
    IO.print("history=" ++ h2)
    p1 : String <- E.handle("_tmp", "playlist.add\tsmb://s1/a.mkv\tA\t100")
    IO.print("playlist_add=" ++ p1)
    p2 : String <- E.handle("_tmp", "playlist.list")
    IO.print("playlist=" ++ p2)
    p3 : String <- E.handle("_tmp", "playlist.clear")
    IO.print("playlist_clear=" ++ p3)
    s3 : String <- E.handle("_tmp", "shares.delete\ts1")
    IO.print("share_delete=" ++ s3)
    u : String <- E.handle("_tmp", "nope")
    IO.print("unknown=" ++ u)
