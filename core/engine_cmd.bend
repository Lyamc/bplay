# In-process engine command handling (Phase 3.1).
#
# Commands are tab-separated, responses are JSON. The native loop feeds one
# command at a time through the `Engine.next` effect and writes the returned
# string to the UI callback. Keeping the handler pure-ish (only store IO) makes
# it testable without an Android runtime.
import Base
import ./store.bend as S
import ../../../networking/bnet/bnet_smb/util.bend as U

def ok_json() -> String:
  "{\"ok\":true}"

def err_json(msg: String) -> String:
  "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"

def history_list(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Hist> <- S.load_hist(data)
    IO.pure(String, "{\"ok\":true,\"items\":[" ++ S.hist_json_list(xs) ++ "]}")



def shares_list(data: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Share> <- S.load_shares_stable(data)
    IO.pure(String, "{\"ok\":true,\"shares\":[" ++ S.shares_json(xs) ++ "]}")

def playlist_list(data: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Track> <- S.load_playlist(data)
    IO.pure(String, "{\"ok\":true,\"items\":[" ++ S.track_json_list(xs) ++ "]}")

def put_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case uri <> title <> pos <> dur <> _:
      do IO<String>:
        S.append_hist(data, S.H{uri, title, pos, dur, "0"})
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("history.put fields"))

def history_put(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    rest : String = String.drop(cmd, 12n)
    fields : List<&2, String> = String.split(rest, '\t')
    r : String <- put_fields(data, fields)
    IO.pure(String, r)

def delete_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case uri <> title <> _:
      do IO<String>:
        S.delete_hist(data, S.hist_key(uri, title))
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("history.delete fields"))

def history_delete(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    rest : String = String.drop(cmd, 15n)
    fields : List<&2, String> = String.split(rest, '\t')
    r : String <- delete_fields(data, fields)
    IO.pure(String, r)

def route2(data: String, +cmd: String, hput: Bool, hdel: Bool, hclear: Bool) -> IO(String):
  match hput:
    case True{}:
      history_put(data, cmd)
    case False{}:
      match hdel:
        case True{}:
          history_delete(data, cmd)
        case False{}:
          match hclear:
            case True{}:
              do IO<String>:
                S.clear_hist(data)
                IO.pure(String, ok_json())
            case False{}:
              IO.pure(String, err_json("unknown command"))

def route1(data: String, +cmd: String, ping: Bool, hlist: Bool, slist: Bool, plist: Bool) -> IO(String):
  match ping:
    case True{}:
      IO.pure(String, ok_json())
    case False{}:
      match hlist:
        case True{}:
          history_list(data, cmd)
        case False{}:
          match slist:
            case True{}:
              shares_list(data)
            case False{}:
              match plist:
                case True{}:
                  playlist_list(data)
                case False{}:
                  route2(data, cmd,
                    String.starts_with(cmd, "history.put\t"),
                    String.starts_with(cmd, "history.delete\t"),
                    String.eq(cmd, "history.clear"))

def handle(data: String, +cmd: String) -> IO(String):
  route1(data, cmd,
    String.eq(cmd, "ping"),
    String.starts_with(cmd, "history.list"),
    String.starts_with(cmd, "shares.list"),
    String.starts_with(cmd, "playlist.list"))
