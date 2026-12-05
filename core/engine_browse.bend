# Browse command for the in-process engine (Phase 3/4.2).
import Base
import ./serve.bend as V
import ../../../networking/bnet/bnet_smb/util.bend as U
import ../../../networking/bnet/bnet_smb/net.bend as N

def done(r: V.Entries()) -> String:
  match r:
    case Done{xs}:
      "{\"ok\":true,\"entries\":[" ++ N.entries_json(xs) ++ "]}"
    case Fail{e}:
      (code, msg) = e
      "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"

def handle(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    uri : String = String.drop(cmd, 7n)
    r : V.Entries() <- V.browse_uri(data, uri)
    IO.pure(String, done(r))
