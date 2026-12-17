import Base
import ./credentials.bend as K
import ./serve.bend as V
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ../vendor/networking/bnet/bnet_smb/util.bend as U

def show_browse(r: V.Entries()) -> IO(Unit):
  match r:
    case Done{xs}:
      IO.print("LOGIN OK: " ++ Nat.show(List.length(&2, N.Entry, xs)) ++ " entries at share root")
    case Fail{e}:
      (code, msg) = e
      IO.print("LOGIN FAIL " ++ U32.show(code) ++ " " ++ msg)

def show_creds(r: K.creds_res()) -> IO(Unit):
  match r:
    case Done{c}:
      match c:
        case K.C{host, user, pass}:
          do IO<Unit>:
            IO.print("credentials.toml: host=" ++ host)
            rt : V.Entries() <- V.smb_browse("nas.example.com:445", "media", "", "alice", pass, "WORKGROUP", "smb://x/media")
            show_browse(rt)
    case Fail{e}:
      (code, msg) = e
      IO.print("credentials FAIL " ++ U32.show(code) ++ " " ++ msg)

def main() -> IO(Unit):
  do IO<Unit>:
    r : K.creds_res() <- K.load("credentials.toml")
    show_creds(r)
