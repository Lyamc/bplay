import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ./ftp.bend as F

def show_entries(xs: List<&2, N.Entry>) -> IO(Unit):
  match xs:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case e <> t:
      match e:
        case N.E{name, uri, dir, size_lo, size_hi, kind}:
          do IO<Unit>:
            IO.print("entry: " ++ name ++ " dir=" ++ Bool.pick(String, dir, "1", "0") ++ " size=" ++ U.u64_show(size_lo, size_hi) ++ " kind=" ++ kind ++ " uri=" ++ uri)
            show_entries(t)

def f_size(m: F.Ftp & Result<&1, &1, U32 & String, U32>) -> IO(Unit):
  (ftp, r) = m
  match r:
    case Done{size}:
      do IO<Unit>:
        IO.print("size=" ++ U32.show(size))
        F.ftp_quit(ftp)
    case Fail{e}:
      (code, msg) = e
      do IO<Unit>:
        IO.print("SIZE ERR " ++ U32.show(code) ++ " " ++ msg)
        F.ftp_quit(ftp)

def f_list(m: F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>) -> IO(Unit):
  (ftp, r) = m
  match r:
    case Done{xs}:
      do IO<Unit>:
        show_entries(xs)
        sz : F.Ftp & Result<&1, &1, U32 & String, U32> <- F.ftp_size(ftp, "/readtest.bin")
        f_size(sz)
    case Fail{e}:
      (code, msg) = e
      do IO<Unit>:
        IO.print("LIST ERR " ++ U32.show(code) ++ " " ++ msg)
        F.ftp_quit(ftp)

def f_conn(conn: Result<&1, &1, U32 & String, F.Ftp>) -> IO(Unit):
  match conn:
    case Done{ftp}:
      do IO<Unit>:
        IO.print("ftp connected")
        ls : F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>> <- F.ftp_list(ftp, "/", "ftp://test")
        f_list(ls)
    case Fail{e}:
      (code, msg) = e
      IO.print("FTP CONNECT ERR " ++ U32.show(code) ++ " " ++ msg)

def main() -> IO(Unit):
  do IO<Unit>:
    conn : Result<&1, &1, U32 & String, F.Ftp> <- F.ftp_connect("127.0.0.1", 2121, "user", "pass")
    f_conn(conn)