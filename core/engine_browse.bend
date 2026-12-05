# Engine-safe SMB browse command (Phase 3/4.2).
#
# Deliberately imports only the SMB2 client and URI helpers, not serve.bend's
# HTTP/FTP/DAV/parallel stack, so it stays small enough to link into the engine
# loop. Non-SMB schemes return an error and the app falls back to CoreApi.
import Base
import ./store.bend as S
import ../../../networking/bnet/bnet_smb/util.bend as U
import ../../../networking/bnet/bnet_smb/net.bend as N
import ../../../networking/bnet/bnet_smb/smb.bend as B

def head(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}: ""
    case h <> _: h

def tail(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}: Nil{}
    case _ <> t: t

def host_name(host: String) -> String:
  head(String.split(host, ':'))

def port_pick(parts: List<&2, String>, default: U32) -> U32:
  match parts:
    case Nil{}: default
    case _ <> Nil{}: default
    case _ <> p <> _: U.parse_u32(p)

def host_port(host: String, default: U32) -> U32:
  port_pick(String.split(host, ':'), default)

def entry_of(d: B.Dent, +uri: String) -> N.Entry:
  match d:
    case B.D{name, dir, size_lo, size_hi, mtime}:
      N.mk_entry_at(name, dir, size_lo, size_hi, uri, mtime)

def entries_of(+ds: List<&2, B.Dent>, +uri: String) -> List<&2, N.Entry>:
  match ds:
    case Nil{}: Nil{}
    case +d <> t: entry_of(d, uri) <> entries_of(t, uri)

def err_of(e: U32 & String) -> String:
  (code, msg) = e
  msg

def ok_entries(xs: List<&2, N.Entry>) -> String:
  "{\"ok\":true,\"entries\":[" ++ N.entries_json(xs) ++ "]}"

def err_json(msg: String) -> String:
  "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"

def browse_close(m: B.Smb & Result<&1, &1, U32 & String, Unit>, ds: List<&2, B.Dent>, uri: String) -> IO(String):
  (smb, r) = m
  do IO<String>:
    B.smb_disconnect(smb)
    IO.pure(String, ok_entries(entries_of(ds, uri)))

def browse_query(m: B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>>, fid: List<&2, U32>, uri: String) -> IO(String):
  (smb, r) = m
  match r:
    case Done{ds}:
      do IO<String>:
        cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
        browse_close(cl, ds, uri)
    case Fail{e}:
      do IO<String>:
        B.smb_disconnect(smb)
        IO.pure(String, err_json(err_of(e)))

def browse_create(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, uri: String) -> IO(String):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, size_lo, size_hi, attrs}:
          do IO<String>:
            q : B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>> <- B.smb_query_loop(smb, fid, Nil{})
            browse_query(q, fid, uri)
    case Fail{e}:
      do IO<String>:
        B.smb_disconnect(smb)
        IO.pure(String, err_json(err_of(e)))

def browse_tree(m: B.Smb & Result<&1, &1, U32 & String, Unit>, path: String, uri: String) -> IO(String):
  (smb, r) = m
  match r:
    case Done{u}:
      do IO<String>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, True{})
        browse_create(cr, uri)
    case Fail{e}:
      do IO<String>:
        B.smb_disconnect(smb)
        IO.pure(String, err_json(err_of(e)))

def browse_conn(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, +port: U32, share: String, path: String, uri: String) -> IO(String):
  match conn:
    case Done{smb}:
      do IO<String>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        browse_tree(tr, path, uri)
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

def smb_open(+host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(String):
  do IO<String>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    browse_conn(conn, h, port, share, path, uri)

def share_safe(rejected: Bool, host: String, share: String, path: String, user: String, pass: String, domain: String, +uri: String) -> IO(String):
  match rejected:
    case True{}:
      IO.pure(String, err_json("path not allowed"))
    case False{}:
      do IO<String>:
        r : String <- smb_open(host, share, path, user, pass, domain, uri)
        IO.pure(String, r)

def share_found(sh: Maybe<&2, S.Share>, +uri: String, path: String) -> IO(String):
  match sh:
    case None{}:
      IO.pure(String, err_json("unknown share"))
    case Some{s}:
      match s:
        case S.S{_, _, _, host, share, root, user, pass, domain, _}:
          +safe : String = U.safe_join(root, path)
          share_safe(String.eq(safe, "__BPLAY_PATH_REJECTED__"), host, share, safe, user, pass, domain, uri)

def scheme_ok(ok: Bool, data: String, +uri: String, id: String, path: String) -> IO(String):
  match ok:
    case True{}:
      do IO<String>:
        xs : List<&2, S.Share> <- S.load_shares_stable(data)
        share_found(S.find_share(xs, id), uri, path)
    case False{}:
      IO.pure(String, err_json("unsupported scheme"))

def browse_share(data: String, +uri: String, p: N.Uri) -> IO(String):
  match p:
    case N.U{scheme, id, path}:
      scheme_ok(String.eq(scheme, "smb"), data, uri, id, path)
def handle(data: String, +cmd: String) -> IO(String):
  +uri : String = String.drop(cmd, 7n)
  browse_share(data, uri, N.parse_uri(uri))
