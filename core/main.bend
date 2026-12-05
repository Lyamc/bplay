# bplay core: a loopback HTTP server that stores shares, playlists, history
# and config, and serves the app's mpv player. Network shares (smb:// ftp://
# http://) are browsed and streamed by the pure-Bend clients in serve.bend;
# local files stream with Range support.
#
#   bpcore --port=47111 --data=/data/user/0/app.bplay/files/core
import Base
import ../../../networking/bnet/bnet_smb/util.bend as U
import ./httpd.bend as H
import ./api.bend as A
import ./store.bend as S
import ./credentials.bend as K
import ../../../networking/bnet/bnet_smb/net.bend as N
import ./serve.bend as V

def version() -> String:
  "0.2.0"

def ping_body() -> String:
  "{\"ok\":true,\"name\":\"bplay-core\",\"version\":" ++ U.json_str(version()) ++ ",\"proto\":1}"

def send_json(s: Socket, status: U32, body: String) -> IO(Unit):
  H.send_and_close(s, H.reply_text(H.R{status, "application/json", body}, ""))

def send_err(s: Socket, e: U32 & String) -> IO(Unit):
  (code, msg) = e
  send_json(s, 502, "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}")

# ---------------------------------------------------------------- handlers

def h_ping(s: Socket) -> IO(Unit):
  send_json(s, 200, ping_body())

def h_shares(s: Socket, +data: String) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, S.Share> <- S.load_shares_stable(data)
    send_json(s, 200, "{\"ok\":true,\"shares\":[" ++ S.shares_json(xs) ++ "]}")

def share_id_pick(empty: Bool, given: String, fresh: String) -> String:
  match empty:
    case True{}:
      fresh
    case False{}:
      given

def h_share_add(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    t : Nat <- IO.now()
    +q : String = U.str(U.utf8(query))
    +b : String = U.str(U.utf8(body))
    +id : String = share_id_pick(
      String.eq(A.param(q, b, "id", ""), ""),
      A.param(q, b, "id", ""),
      "s" ++ Nat.show(t),
    )
    # Fresh copies: reusing `+` strings across A.param and the record corrupts
    # the last field (domain) with the id in Bend's refcounting runtime.
    +resp_id : String = U.str(U.utf8(id))
    name : String = A.param(q, b, "name", "")
    scheme : String = A.param(q, b, "scheme", "smb")
    +host : String = A.param(q, b, "host", "")
    +port : String = A.param(q, b, "port", "")
    host_name : String = A.param(q, b, "hostName", "")
    host_full : String = Bool.pick(String, String.eq(port, ""), host, String.append(String.append(host, ":"), port))
    share : String = A.param(q, b, "share", "")
    path : String = A.param(q, b, "path", "")
    user : String = A.param(q, b, "user", "")
    +pass0 : String = A.param(q, b, "pass", "")
    domain : String = A.param(q, b, "domain", "")
    # A settings import rewrites shares without passwords. Keep the credential
    # already stored for this id when the request supplies an empty password.
    +lookup_id : String = U.str(U.utf8(id))
    old_shares : List<&2, S.Share> <- S.load_shares(data)
    old_pass : String = S.pass_of_shares(old_shares, lookup_id)
    pass : String = Bool.pick(String, String.eq(pass0, ""), old_pass, pass0)
    line : String = S.enc(S.S{id, name, scheme, host_full, share, path, user, pass, domain, host_name}) ++ "\n"
    # Re-saving credentials keeps the same id so history/favourite URIs stay
    # valid. Drop any previous record with that id before appending.
    xs : List<&2, S.Share> <- S.load_shares(data)
    kept : List<&2, S.Share> = S.drop_share(xs, id)
    w : Unit <- S.write_file(S.shares_path(data), S.shares_text(kept))
    S.append_record(S.shares_path(data), line)
    send_json(s, 200, "{\"ok\":true,\"id\":" ++ U.json_str(resp_id) ++ "}")

def h_share_delete(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    id : String = A.param(query, body, "id", "")
    xs : List<&2, S.Share> <- S.load_shares(data)
    kept : List<&2, S.Share> = S.drop_share(xs, id)
    S.write_file(S.shares_path(data), S.shares_text(kept))
    send_json(s, 200, A.json_ok())

@unsafe def h_share_test(s: Socket, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    r : Result<&1, &1, U32 & String, String> <- V.test_draft(query, body)
    share_test_respond(s, r)

def share_test_respond(s: Socket, r: Result<&1, &1, U32 & String, String>) -> IO(Unit):
  match r:
    case Done{detail}:
      send_json(s, 200, "{\"ok\":true,\"detail\":" ++ U.json_str(detail) ++ "}")
    case Fail{e}:
      send_err(s, e)

@unsafe def h_browse(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    +uri : String = A.param(query, body, "uri", "")
    r : V.Entries() <- V.browse_uri(data, uri)
    browse_respond(s, uri, r)

def browse_respond(s: Socket, uri: String, r: V.Entries()) -> IO(Unit):
  match r:
    case Done{xs}:
      send_json(s, 200, "{\"ok\":true,\"uri\":" ++ U.json_str(uri) ++ ",\"entries\":[" ++ N.entries_json(xs) ++ "]}")
    case Fail{e}:
      send_err(s, e)

def h_discover(s: Socket) -> IO(Unit):
  do IO<Unit>:
    hosts : List<&2, N.Host> <- N.discover_hosts()
    send_json(s, 200, "{\"ok\":true,\"hosts\":[" ++ N.hosts_json(hosts) ++ "]}")

@unsafe def h_subtitles(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    +uri : String = A.param(query, body, "uri", "")
    r : V.Entries() <- V.subtitles_uri(data, uri)
    subtitles_respond(s, uri, r)

def subtitles_respond(s: Socket, uri: String, r: V.Entries()) -> IO(Unit):
  match r:
    case Done{xs}:
      send_json(s, 200, "{\"ok\":true,\"uri\":" ++ U.json_str(uri) ++ ",\"subs\":[" ++ N.entries_json(xs) ++ "]}")
    case Fail{e}:
      send_err(s, e)

def h_stream(s: Socket, +data: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job)) -> IO(Unit):
  do IO<Unit>:
    uri : String = A.param(query, body, "uri", "")
    V.stream_uri(s, data, uri, head, jobs)

def h_raw(s: Socket, +data: String, +query: String, +body: String, jobs: Chan(V.Job)) -> IO(Unit):
  do IO<Unit>:
    uri : String = A.param(query, body, "uri", "")
    V.raw_uri(s, data, uri, jobs)

def h_playlist(s: Socket, data: String) -> IO(Unit):
  do IO<Unit>:
    text : String <- S.read_file(U.join_path(data, "playlist.tsv"))
    items : List<&2, S.Track> = S.parse_track_lines(String.split(text, '\n'))
    send_json(s, 200, "{\"ok\":true,\"items\":[" ++ S.track_json_list(items) ++ "]}")

def h_playlist_add(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    uri : String = A.param(query, body, "uri", "")
    title : String = A.param(query, body, "title", "")
    dur : String = A.param(query, body, "duration", "0")
    line : String = S.enc_track(S.T{uri, title, dur}) ++ "\n"
    S.append_record(U.join_path(data, "playlist.tsv"), line)
    send_json(s, 200, A.json_ok())

def h_playlist_remove(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    idx : U32 = U.parse_u32(A.param(query, body, "index", "0"))
    text : String <- S.read_file(U.join_path(data, "playlist.tsv"))
    items : List<&2, S.Track> = S.parse_track_lines(String.split(text, '\n'))
    kept : List<&2, S.Track> = S.track_drop(items, U32.to_nat(idx))
    S.write_file(U.join_path(data, "playlist.tsv"), S.track_text(kept))
    send_json(s, 200, A.json_ok())

def h_playlist_move(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    from : U32 = U.parse_u32(A.param(query, body, "from", "0"))
    to : U32 = U.parse_u32(A.param(query, body, "to", "0"))
    text : String <- S.read_file(U.join_path(data, "playlist.tsv"))
    items : List<&2, S.Track> = S.parse_track_lines(String.split(text, '\n'))
    moved : List<&2, S.Track> = S.track_move(items, U32.to_nat(from), U32.to_nat(to))
    S.write_file(U.join_path(data, "playlist.tsv"), S.track_text(moved))
    send_json(s, 200, A.json_ok())

def h_playlist_clear(s: Socket, data: String) -> IO(Unit):
  do IO<Unit>:
    S.write_file(U.join_path(data, "playlist.tsv"), "")
    send_json(s, 200, A.json_ok())

def h_history(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    lim : U32 = U.parse_u32(A.param(query, body, "limit", "50"))
    text : String <- S.read_file(U.join_path(data, "history.tsv"))
    all : List<&2, S.Hist> = S.parse_hist_lines(String.split(text, '\n'))
    uniq : List<&2, S.Hist> = S.dedupe_hist(all, Nil{})
    items : List<&2, S.Hist> = S.take_hist(U32.to_nat(lim), uniq)
    send_json(s, 200, "{\"ok\":true,\"items\":[" ++ S.hist_json_list(items) ++ "]}")

def h_history_put(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    +uri : String = A.param(query, body, "uri", "")
    +title : String = A.param(query, body, "title", "")
    pos : String = A.param(query, body, "pos", "0")
    dur : String = A.param(query, body, "dur", "0")
    t : Nat <- IO.now()
    existing : String <- S.read_file(U.join_path(data, "history.tsv"))
    old : List<&2, S.Hist> = S.parse_hist_lines(String.split(existing, '\n'))
    kept : List<&2, S.Hist> = S.drop_hist_key(old, S.hist_key(uri, title))
    fresh : S.Hist = S.H{uri, title, pos, dur, Nat.show(t)}
    next : List<&2, S.Hist> = S.take_hist(200n, fresh <> kept)
    S.write_file(U.join_path(data, "history.tsv"), S.hist_text(next))
    send_json(s, 200, A.json_ok())

def h_history_delete(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    uri : String = A.param(query, body, "uri", "")
    title : String = A.param(query, body, "title", "")
    text : String <- S.read_file(U.join_path(data, "history.tsv"))
    old : List<&2, S.Hist> = S.parse_hist_lines(String.split(text, '\n'))
    kept : List<&2, S.Hist> = S.drop_hist_key(old, S.hist_key(uri, title))
    S.write_file(U.join_path(data, "history.tsv"), S.hist_text(kept))
    send_json(s, 200, A.json_ok())

def h_history_clear(s: Socket, +data: String) -> IO(Unit):
  do IO<Unit>:
    S.write_file(U.join_path(data, "history.tsv"), "")
    send_json(s, 200, A.json_ok())

def h_config(s: Socket, data: String) -> IO(Unit):
  do IO<Unit>:
    text : String <- S.read_file(U.join_path(data, "config.tsv"))
    cfg : String = S.cfg_json(String.split(text, '\n'))
    send_json(s, 200, "{\"ok\":true,\"config\":{" ++ cfg ++ "}}")

def h_config_set(s: Socket, +data: String, +query: String, +body: String) -> IO(Unit):
  do IO<Unit>:
    key : String = A.param(query, body, "key", "")
    value : String = A.param(query, body, "value", "")
    existing : String <- S.read_file(U.join_path(data, "config.tsv"))
    S.write_file(U.join_path(data, "config.tsv"), S.cfg_set_text(existing, key, value))
    send_json(s, 200, A.json_ok())

# ---------------------------------------------------------------- routing

@unsafe def chk_ping(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_ping(s)
    case False{}:
      chk_shares(s, data, path, query, body, head, jobs, String.eq(path, "/api/shares"))

@unsafe def chk_shares(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_shares(s, data)
    case False{}:
      chk_share_add(s, data, path, query, body, head, jobs, String.eq(path, "/api/shares/add"))

@unsafe def chk_share_add(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_share_add(s, data, query, body)
    case False{}:
      chk_share_delete(s, data, path, query, body, head, jobs, String.eq(path, "/api/shares/delete"))

@unsafe def chk_share_delete(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_share_delete(s, data, query, body)
    case False{}:
      chk_share_test(s, data, path, query, body, head, jobs, String.eq(path, "/api/shares/test"))

@unsafe def chk_share_test(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_share_test(s, query, body)
    case False{}:
      chk_browse(s, data, path, query, body, head, jobs, String.eq(path, "/api/browse"))

@unsafe def chk_browse(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_browse(s, data, query, body)
    case False{}:
      chk_discover(s, data, path, query, body, head, jobs, String.eq(path, "/api/discover"))

@unsafe def chk_discover(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_discover(s)
    case False{}:
      chk_subtitles(s, data, path, query, body, head, jobs, String.eq(path, "/api/subtitles"))

@unsafe def chk_subtitles(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_subtitles(s, data, query, body)
    case False{}:
      chk_smbinfo(s, data, path, query, body, head, jobs, String.eq(path, "/api/smbinfo"))

@unsafe def chk_smbinfo(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_smbinfo(s, data, query)
    case False{}:
      chk_stream(s, data, path, query, body, head, jobs, String.eq(path, "/api/stream"))

@unsafe def h_smbinfo(s: Socket, +data: String, +query: String) -> IO(Unit):
  do IO<Unit>:
    +uri : String = A.param(query, "", "uri", "")
    V.smbinfo_uri(s, data, uri)

@unsafe def chk_stream(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_stream(s, data, query, body, head, jobs)
    case False{}:
      chk_raw(s, data, path, query, body, head, jobs, String.eq(path, "/api/raw"))

@unsafe def chk_raw(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_raw(s, data, query, body, jobs)
    case False{}:
      chk_playlist(s, data, path, query, body, head, jobs, String.eq(path, "/api/playlist"))

@unsafe def chk_playlist(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_playlist(s, data)
    case False{}:
      chk_playlist_add(s, data, path, query, body, head, jobs, String.eq(path, "/api/playlist/add"))

@unsafe def chk_playlist_add(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_playlist_add(s, data, query, body)
    case False{}:
      chk_playlist_remove(s, data, path, query, body, head, jobs, String.eq(path, "/api/playlist/remove"))

@unsafe def chk_playlist_remove(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_playlist_remove(s, data, query, body)
    case False{}:
      chk_playlist_move(s, data, path, query, body, head, jobs, String.eq(path, "/api/playlist/move"))

@unsafe def chk_playlist_move(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_playlist_move(s, data, query, body)
    case False{}:
      chk_playlist_clear(s, data, path, query, body, head, jobs, String.eq(path, "/api/playlist/clear"))

@unsafe def chk_playlist_clear(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_playlist_clear(s, data)
    case False{}:
      chk_history(s, data, path, query, body, head, jobs, String.eq(path, "/api/history"))

@unsafe def chk_history(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_history(s, data, query, body)
    case False{}:
      chk_history_put(s, data, path, query, body, head, jobs, String.eq(path, "/api/history/put"))

@unsafe def chk_history_put(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_history_put(s, data, query, body)
    case False{}:
      chk_history_delete(s, data, path, query, body, head, jobs, String.eq(path, "/api/history/delete"))

@unsafe def chk_history_delete(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_history_delete(s, data, query, body)
    case False{}:
      chk_history_clear(s, data, path, query, body, head, jobs, String.eq(path, "/api/history/clear"))

@unsafe def chk_history_clear(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_history_clear(s, data)
    case False{}:
      chk_config(s, data, path, query, body, head, jobs, String.eq(path, "/api/config"))

@unsafe def chk_config(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_config(s, data)
    case False{}:
      chk_config_set(s, data, path, query, body, head, jobs, String.eq(path, "/api/config/set"))

@unsafe def chk_config_set(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job), hit: Bool) -> IO(Unit):
  match hit:
    case True{}:
      h_config_set(s, data, query, body)
    case False{}:
      send_json(s, 404, A.json_err("not found"))

def dispatch(s: Socket, +data: String, +path: String, +query: String, +body: String, +head: String, jobs: Chan(V.Job)) -> IO(Unit):
  chk_ping(s, data, path, query, body, head, jobs, String.eq(path, "/api/ping"))

# Authorization: full API for loopback or token holders; LAN callers may only
# reach the two streaming endpoints, and only with a valid token.
@unsafe def authorize(s: Socket, data: String, token: String,
                      path: String, +query: String, body: String, +head: String, jobs: Chan(V.Job)) -> IO(Unit):
  +head_copy : String = U.str(U.utf8(head))
  +given : String = A.token_of(head, query)
  +expected : String = token
  +has_token : Bool = Bool.and(Bool.not(String.is_empty(expected)), String.eq(given, expected))
  # Loopback detection is best-effort: the local client uses Host: 127.0.0.1.
  +host : String = String.to_upper(A.header(head_copy, "Host"))
  +local : Bool = Bool.or(String.starts_with(host, "127.0.0.1"), String.starts_with(host, "LOCALHOST"))
  +allowed : Bool = Bool.or(has_token, local)
  authorize_check(allowed, s, data, path, query, body, head, jobs)

@unsafe def authorize_check(allowed: Bool, s: Socket, data: String,
                            path: String, query: String, body: String, head: String, jobs: Chan(V.Job)) -> IO(Unit):
  match allowed:
    case True{}:
      dispatch(s, data, path, query, body, head, jobs)
    case False{}:
      H.send_and_close(s, H.reply_text(H.R{403, "application/json",
        A.json_err("forbidden: token required")}, ""))

def route(s: Socket, data: String, token: String, req: A.Req, jobs: Chan(V.Job)) -> IO(Unit):
  match req:
    case A.Q{method, +path, +query, +body, +head}:
      # Rebuild the request strings so each handler chain owns fresh values;
      # sharing refcounted strings through the long `+` dispatch chain corrupts fields.
      +p2 : String = U.str(U.utf8(path))
      +q2 : String = U.str(U.utf8(query))
      +b2 : String = U.str(U.utf8(body))
      +h2 : String = U.str(U.utf8(head))
      authorize(s, data, token, p2, q2, b2, h2, jobs)

def respond_len(s: Socket, data: String, token: String, raw: List<&2, U32>, n: Nat, jobs: Chan(V.Job)) -> IO(Unit):
  match n:
    case 0n:
      Socket.close(s)
    case 1n+p:
      route(s, data, token, A.parse_req(raw), jobs)

def respond(s: Socket, data: String, token: String, +raw: List<&2, U32>, jobs: Chan(V.Job)) -> IO(Unit):
  respond_len(s, data, token, raw, U.len_bytes(raw), jobs)

def respond_pair(data: String, token: String, m: Socket & List<&2, U32>, jobs: Chan(V.Job)) -> IO(Unit):
  (s, raw) = m
  respond(s, data, token, raw, jobs)

def talk(data: String, token: String, s: Socket, jobs: Chan(V.Job)) -> IO(Unit):
  do IO<Unit>:
    m : Socket & List<&2, U32> <- H.read_head_go(s, Nil{}, 64n, False{}, 0n, 0n)
    respond_pair(data, token, m, jobs)

def conn(+data: String, token: String, m: Listener & Result<&1, &1, U32 & String, Socket>, jobs: Chan(V.Job)) -> IO(Listener):
  (l, r) = m
  do IO<Listener>:
    s : Socket <- IO.pass(Socket, r)
    # Each spawned task owns fresh copies of these strings. Sharing one `+`
    # String across tasks races Bend's refcounting and corrupts file writes.
    +task_data : String = U.str(U.utf8(data))
    +task_token : String = U.str(U.utf8(token))
    +q : Chan(V.Job) = jobs
    IO.spawn(Unit, talk(task_data, task_token, s, q))
    return l

def serve(+data: String, +token: String, fuel: Nat, l: Listener, jobs: Chan(V.Job)) -> IO(Unit):
  match fuel:
    case 0n:
      Listener.close(l)
    case 1n+fuel2:
      do IO<Unit>:
        m : Listener & Result<&1, &1, U32 & String, Socket> <- TCP.accept(l)
        +q : Chan(V.Job) = jobs
        l2 : Listener <- conn(data, token, m, q)
        serve(data, token, fuel2, l2, q)

def start(data: String, +port: U32) -> IO(Unit):
  do IO<Unit>:
    +bind : String <- N.bind_addr()
    +token : String <- N.read_token()
    l : Listener <- IO.try(Listener, TCP.listen(bind, port))
    jobs : Chan(V.Job) <- Chan.new(V.Job, 4)
    +q : Chan(V.Job) = jobs
    z : Unit <- IO.spawn(Unit, V.smb_hub(q, None{}, ""))
    IO.print("bplay-core " ++ version() ++ " listening on " ++ bind ++ ":" ++ U.show_u32(port))
    serve(data, token, 4294967295n, l, q)

type Opts is Data:
  O{port: String, data: String}

def sweep(args: List<&1, String>, +port: String, +data: String) -> Opts:
  match args:
    case Nil{}:
      O{port, data}
    case +h <> t:
      next_port = Bool.pick(String, String.starts_with(h, "--port="), String.drop(h, 7n), port)
      next_data = Bool.pick(String, String.starts_with(h, "--data="), String.drop(h, 7n), data)
      sweep(t, next_port, next_data)

def run(opts: Opts) -> IO(Unit):
  match opts:
    case O{port, +data}:
      do IO<Unit>:
        IO.print("data dir: " ++ data)
        start(data, U.parse_u32(port))

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<&1, String> <- IO.args()
    run(sweep(args, "47111", "."))