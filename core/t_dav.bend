import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ./dav.bend as D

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

def d_browse(r: Result<&1, &1, U32 & String, List<&2, N.Entry>>) -> IO(Unit):
  match r:
    case Done{xs}:
      show_entries(xs)
    case Fail{e}:
      (code, msg) = e
      IO.print("DAV ERR " ++ U32.show(code) ++ " " ++ msg)

def main() -> IO(Unit):
  do IO<Unit>:
    r : Result<&1, &1, U32 & String, List<&2, N.Entry>> <- D.dav_browse("127.0.0.1", 8080, "", "", "/", "http://test")
    d_browse(r)