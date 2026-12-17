# Runtime test for core/engine_browse.bend (assertions for dispatch, smbinfo,
# subtitles, shares.test, probe and traversal guards).
import Base
import ./engine_browse.bend as B
import ./engine_cmd.bend as C
import ./store.bend as S
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    z0 : Unit <- S.save_shares("_tmp", Nil{})
    a : String <- B.handle("_tmp", "browse\tfile:///media/movie.mkv")
    za : Unit <- T.eq("file scheme", a, "{\"ok\":false,\"error\":\"unsupported scheme\"}")
    b : String <- B.handle("_tmp", "browse\tsmb://nosuch/a.mkv")
    zb : Unit <- T.eq("unknown share", b, "{\"ok\":false,\"error\":\"unknown share\"}")
    s1 : String <- C.handle("_tmp", "shares.add\tsmb1\tNAS\tsmb\t192.0.2.10:445\tmedia\tmovies\talice\tsecret\tWORKGROUP\tnas")
    zs1 : Unit <- T.eq("add smb", s1, "{\"ok\":true,\"id\":\"smb1\"}")
    s2 : String <- C.handle("_tmp", "shares.add\tftp1\tFTP\tftp\t192.0.2.11:21\t\t/pub\tbob\tpw\t\tftpbox")
    zs2 : Unit <- T.eq("add ftp", s2, "{\"ok\":true,\"id\":\"ftp1\"}")
    s3 : String <- C.handle("_tmp", "shares.add\tdav1\tDAV\thttp\t192.0.2.12:8080\t\tdav\tcarol\tpw2\t\tdavbox")
    zs3 : Unit <- T.eq("add dav", s3, "{\"ok\":true,\"id\":\"dav1\"}")
    +i1 : String <- B.handle("_tmp", "smbinfo\tsmb://smb1/film.mkv")
    zi1 : Unit <- T.contains("smbinfo smb", i1, "\"path\":\"movies/film.mkv\"")
    zi1b : Unit <- T.contains("smbinfo password decrypted", i1, "\"pass\":\"secret\"")
    i2 : String <- B.handle("_tmp", "smbinfo\tftp://ftp1/clip.mp4")
    zi2 : Unit <- T.contains("smbinfo ftp", i2, "\"scheme\":\"ftp\"")
    i3 : String <- B.handle("_tmp", "smbinfo\thttp://dav1/show.mkv")
    zi3 : Unit <- T.contains("smbinfo dav", i3, "\"path\":\"dav/show.mkv\"")
    i4 : String <- B.handle("_tmp", "smbinfo\tsmb://smb1/../../etc/passwd")
    zi4 : Unit <- T.eq("smbinfo traversal", i4, "{\"ok\":false,\"error\":\"path not allowed\"}")
    u1 : String <- B.handle("_tmp", "shares.test\tgopher\t192.0.2.10\t\t\t\t\t")
    zu1 : Unit <- T.eq("test bad scheme", u1, "{\"ok\":false,\"error\":\"unsupported scheme: gopher\"}")
    r1 : String <- B.handle("_tmp", "read.text\tsmb://smb1/../../etc/passwd")
    zr1 : Unit <- T.eq("read traversal", r1, "{\"ok\":false,\"error\":\"path not allowed\"}")
    r2 : String <- B.handle("_tmp", "read.text\tfile:///tmp/a.lrc")
    zr2 : Unit <- T.eq("read scheme", r2, "{\"ok\":false,\"error\":\"unsupported scheme\"}")
    bt1 : String <- B.handle("_tmp", "browse.batch\tfile:///media/a")
    zbt1 : Unit <- T.eq("batch file", bt1, "{\"ok\":false,\"error\":\"unsupported scheme\"}")
    bt2 : String <- B.handle("_tmp", "browse.batch\tsmb://nosuch/a\tsmb://nosuch/b")
    zbt2 : Unit <- T.eq("batch unknown", bt2, "{\"ok\":false,\"error\":\"unknown share\"}")
    z1 : Unit <- S.save_shares("_tmp", Nil{})
    IO.pure(Unit, Unit{})
