import Base
import ../vendor/networking/bnet/bnet_smb/smb1.bend as S1
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ../vendor/networking/bnet/bnet_smb/util.bend as U

# Standalone SMB1/CIFS smoke test. Point at an SMB1 share and run:
#   bend core/t_smb1.bend -o _tmp/t_smb1.exe && .\_tmp\t_smb1.exe

def showfirst(xs: List<&2, N.Entry>) -> IO(Unit):
  match xs:
    case Nil{}:
      IO.print("(end)")
    case x <> xs2:
      match x:
        case N.E{name, uri, dir, size_lo, size_hi, kind, mtime}:
          do IO<Unit>:
            IO.print("  [" ++ name ++ "] size=" ++ U32.show(size_lo))
            showfirst(xs2)

def show(r: Result<&1, &1, U32 & String, List<&2, N.Entry>>) -> IO(Unit):
  match r:
    case Done{+xs}:
      do IO<Unit>:
        IO.print("SMB1 list count=" ++ Nat.show(List.length(&2, N.Entry, xs)))
        showfirst(xs)
    case Fail{e}:
      (code, msg) = e
      IO.print("SMB1 list FAIL: " ++ U32.show(code) ++ " " ++ msg)

def main() -> IO(Unit):
  do IO<Unit>:
    # Never embed a real password in source. Set this before running the
    # smoke test against your own SMB1 server.
    pw : String = ""
    r : Result<&1, &1, U32 & String, List<&2, N.Entry>> <- S1.s1_list("127.0.0.1", 1446, "media", "", "alice", pw, "WORKGROUP", "smb://test/media")
    show(r)
