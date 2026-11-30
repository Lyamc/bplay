# Scheme dispatch: turns smb:// ftp:// http:// share URIs into browse
# listings, subtitle sibling lists, connection tests and ranged media
# streams, by driving the pure-Bend SMB2/FTP/WebDAV clients. The player's
# HTTP connection is the stream sink; backends are opened per request and
# torn down when the player stops reading.
import Base
import ../../../networking/bnet/bnet_smb/util.bend as U
import ./httpd.bend as H
import ./api.bend as A
import ./store.bend as S
import ../../../networking/bnet/bnet_smb/net.bend as N
import ../../../networking/bnet/bnet_smb/smb.bend as B
import ../../../networking/bnet/bnet_smb/smb1.bend as S1
import ./ftp.bend as F
import ./dav.bend as D
import ./parallel.bend as P

def Err() -> Type:
  U32 & String

def Entries() -> Type:
  Result<&1, &1, U32 & String, List<&2, N.Entry>>

# File reads inside spawned HTTP tasks are occasionally flaky (Bend refcount
# race). Read a few times and combine: one good read is enough to find the share.
def share_lookup(+data: String, +id: String) -> IO(Maybe<&2, S.Share>):
  do IO<Maybe<&2, S.Share>>:
    xs : List<&2, S.Share> <- S.load_shares_stable(data)
    IO.pure(Maybe<&2, S.Share>, S.find_share(xs, id))

def content_type(name: String) -> String:
  Bool.pick(String, String.eq(N.kind_for(name, False{}), "sub"), "text/plain; charset=utf-8", "application/octet-stream")

# A share host may carry an explicit port ("nas.local:4450").
@unsafe def host_name(+host: String) -> String:
  host_name_go(U.index_of(host, ":"), host)

def host_name_go(m: Maybe<&2, Nat>, host: String) -> String:
  match m:
    case Some{i}:
      String.take(host, i)
    case None{}:
      host

@unsafe def host_port(+host: String, default: U32) -> U32:
  host_port_go(U.index_of(host, ":"), host, default)

def host_port_go(m: Maybe<&2, Nat>, host: String, default: U32) -> U32:
  match m:
    case Some{i}:
      U.parse_u32(String.drop(host, Nat.add(i, 1n)))
    case None{}:
      default

def fail_entries(e: Err()) -> IO(Entries()):
  IO.pure(Entries(), Fail{e})

# ---------------------------------------------------------------- browse

@unsafe def browse_uri(data: String, +uri: String) -> IO(Entries()):
  browse_parsed(data, uri, N.parse_uri(uri))

@unsafe def browse_parsed(data: String, uri: String, p: N.Uri) -> IO(Entries()):
  match p:
    case N.U{scheme, id, path}:
      browse_scheme(data, uri, scheme, id, path)

@unsafe def browse_scheme(data: String, uri: String, +scheme: String, id: String, path: String) -> IO(Entries()):
  browse_scheme_go(String.eq(scheme, "file"), data, uri, scheme, id, path)

@unsafe def browse_scheme_go(hit: Bool, data: String, uri: String, +scheme: String, id: String, path: String) -> IO(Entries()):
  match hit:
    case True{}:
      IO.pure(Entries(), Done{Nil{}})
    case False{}:
      do IO<Entries()>:
        sh : Maybe<&2, S.Share> <- share_lookup(data, id)
        browse_share(sh, uri, path)

@unsafe def browse_share(sh: Maybe<&2, S.Share>, uri: String, path: String) -> IO(Entries()):
  match sh:
    case None{}:
      fail_entries((1, "unknown share"))
    case Some{s}:
      browse_dispatch(s, uri, path)

@unsafe def browse_dispatch(s: S.Share, uri: String, path: String) -> IO(Entries()):
  match s:
    case S.S{id, name, scheme, host, share, root, user, pass, domain, host_name}:
      +safe : String = U.safe_join(root, path)
      browse_joined(String.eq(safe, "__BPLAY_PATH_REJECTED__"), scheme, host, share, safe, user, pass, domain, uri)

@unsafe def browse_joined(rejected: Bool, scheme: String, host: String,
                          share: String, path: String, user: String, pass: String,
                          domain: String, uri: String) -> IO(Entries()):
  match rejected:
    case True{}:
      fail_entries((1, "path not allowed"))
    case False{}:
      browse_by_scheme(scheme, host, share, path, user, pass, domain, uri)

@unsafe def browse_by_scheme(+scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  browse_by_scheme_go(String.eq(scheme, "smb"), scheme, host, share, path, user, pass, domain, uri)

@unsafe def browse_by_scheme_go(hit: Bool, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  match hit:
    case True{}:
      smb_browse(host, share, path, user, pass, domain, uri)
    case False{}:
      browse_not_smb(scheme, host, share, path, user, pass, uri)

@unsafe def browse_not_smb(+scheme: String, host: String, share: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  browse_not_smb_go(String.eq(scheme, "ftp"), scheme, host, share, path, user, pass, uri)

@unsafe def browse_not_smb_go(hit: Bool, +scheme: String, host: String, share: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  match hit:
    case True{}:
      ftp_browse(host, path, user, pass, uri)
    case False{}:
      browse_not_ftp(scheme, host, path, user, pass, uri)

@unsafe def browse_not_ftp(+scheme: String, host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  browse_not_ftp_go(String.eq(scheme, "http"), scheme, host, path, user, pass, uri)

@unsafe def browse_not_ftp_go(hit: Bool, +scheme: String, host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  match hit:
    case True{}:
      dav_browse_sh(host, path, user, pass, uri)
    case False{}:
      fail_entries((1, "unsupported scheme: " ++ scheme))

# --- SMB browse chain

# An SMB2-only server closes the connection the moment it sees the SMB1
# negotiate. In that case the SMB1 error says nothing, so keep the SMB2 one:
# it is the failure that actually matters.
def s1_masked_err(+m: String) -> Bool:
  Bool.or(String.contains(m, "server closed connection"), String.contains(m, "NetBIOS session refused"))

def s1_fallback_err_go(masked: Bool, e1: U32 & String, e2: U32 & String) -> U32 & String:
  match masked:
    case True{}:
      e1
    case False{}:
      e2

def s1_fallback_err(e1: U32 & String, e2: U32 & String) -> U32 & String:
  (c2, +m2) = e2
  s1_fallback_err_go(s1_masked_err(m2), e1, e2)

def s1_browse_or_err(e1: U32 & String, r: Entries()) -> IO(Entries()):
  match r:
    case Done{xs}:
      IO.pure(Entries(), Done{N.sort_entries(xs)})
    case Fail{e2}:
      IO.pure(Entries(), Fail{s1_fallback_err(e1, e2)})

@unsafe def smb_browse(+host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String) -> IO(Entries()):
  do IO<Entries()>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    +v1 : Bool <- N.allow_smb1()
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    smb_browse_conn(conn, h, port, share, path, user, pass, domain, uri, v1)

@unsafe def smb_browse_conn(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, +port: U32, +share: String, path: String, +user: String, +pass: String, +domain: String, uri: String, +v1: Bool) -> IO(Entries()):
  match conn:
    case Done{smb}:
      do IO<Entries()>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        smb_browse_tree(tr, path, uri, v1, host, port, share, user, pass, domain)
    case Fail{e}:
      smb_browse_fallback(v1, e, host, port, share, path, user, pass, domain, uri)

@unsafe def smb_browse_fallback(v1: Bool, e: U32 & String, host: String, port: U32, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  match v1:
    case True{}:
      do IO<Entries()>:
        r : Entries() <- S1.s1_list(host, port, share, path, user, pass, domain, uri)
        s1_browse_or_err(e, r)
    case False{}:
      IO.pure(Entries(), Fail{e})

# (SMB1 browse entries are sorted by s1_browse_or_err.)

@unsafe def smb_browse_tree(m: B.Smb & Result<&1, &1, U32 & String, Unit>, path: String, uri: String, v1: Bool, host: String, port: U32, share: String, user: String, pass: String, domain: String) -> IO(Entries()):
  (smb, r) = m
  match r:
    case Done{u}:
      do IO<Entries()>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, True{})
        smb_browse_create(cr, uri)
    case Fail{+e}:
      smb_browse_tree_fallback(smb, e, path, uri, v1, host, port, share, user, pass, domain)

@unsafe def smb_browse_tree_fallback(smb: B.Smb, e: U32 & String, path: String, uri: String,
                                     v1: Bool, host: String, port: U32, share: String,
                                     user: String, pass: String, domain: String) -> IO(Entries()):
  match v1:
    case True{}:
      do IO<Entries()>:
        r : Entries() <- S1.s1_list(host, port, share, path, user, pass, domain, uri)
        s1_browse_or_err(e, r)
    case False{}:
      smb_browse_err(smb, e)

@unsafe def smb_browse_create(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, uri: String) -> IO(Entries()):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, size_lo, size_hi, attrs}:
          do IO<Entries()>:
            q : B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>> <- B.smb_query_loop(smb, fid, Nil{})
            smb_browse_query(q, fid, uri)
    case Fail{e}:
      smb_browse_err(smb, e)

@unsafe def smb_browse_query(m: B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>>, fid: List<&2, U32>, uri: String) -> IO(Entries()):
  (smb, r) = m
  match r:
    case Done{ds}:
      do IO<Entries()>:
        cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
        smb_browse_done(cl, ds, uri)
    case Fail{e}:
      smb_browse_err(smb, e)

@unsafe def smb_browse_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>, ds: List<&2, B.Dent>, uri: String) -> IO(Entries()):
  (smb, r) = m
  do IO<Entries()>:
    B.smb_disconnect(smb)
    IO.pure(Entries(), Done{N.sort_entries(dents_to_entries(ds, uri))})

@unsafe def smb_browse_err(smb: B.Smb, e: Err()) -> IO(Entries()):
  do IO<Entries()>:
    B.smb_disconnect(smb)
    fail_entries(e)

def dent_to_entry(d: B.Dent, uri: String) -> N.Entry:
  match d:
    case B.D{name, dir, size_lo, size_hi, mtime}:
      N.mk_entry_at(name, dir, size_lo, size_hi, uri, mtime)

def dents_to_entries(ds: List<&2, B.Dent>, +uri: String) -> List<&2, N.Entry>:
  match ds:
    case Nil{}:
      Nil{}
    case +d <> t:
      dent_to_entry(d, uri) <> dents_to_entries(t, uri)

# --- FTP browse chain

@unsafe def ftp_browse(+host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  do IO<Entries()>:
    conn : Result<&1, &1, U32 & String, F.Ftp> <- F.ftp_connect(host_name(host), host_port(host, 21), user, pass)
    ftp_browse_conn(conn, path, uri)

@unsafe def ftp_browse_conn(conn: Result<&1, &1, U32 & String, F.Ftp>, path: String, uri: String) -> IO(Entries()):
  match conn:
    case Done{ftp}:
      do IO<Entries()>:
        ls : F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>> <- F.ftp_list(ftp, path, uri)
        ftp_browse_list(ls)
    case Fail{e}:
      fail_entries(e)

@unsafe def ftp_browse_list(m: F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>) -> IO(Entries()):
  (ftp, r) = m
  match r:
    case Done{xs}:
      do IO<Entries()>:
        F.ftp_quit(ftp)
        IO.pure(Entries(), Done{xs})
    case Fail{e}:
      do IO<Entries()>:
        F.ftp_quit(ftp)
        fail_entries(e)

# --- WebDAV browse chain

@unsafe def dav_browse_sh(+host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  do IO<Entries()>:
    r : Entries() <- D.dav_browse(host_name(host), host_port(host, 80), user, pass, dav_path(path), uri)
    IO.pure(Entries(), r)

def dav_path(+path: String) -> String:
  Bool.pick(String, String.eq(path, ""), "/", String.append("/", path))

# ---------------------------------------------------------------- subtitles

@unsafe def subtitles_uri(data: String, +uri: String) -> IO(Entries()):
  do IO<Entries()>:
    r : Entries() <- browse_uri(data, N.parent_uri(uri))
    subtitles_filter(r, N.media_base(uri))

def subtitles_filter(r: Entries(), mbase: String) -> IO(Entries()):
  match r:
    case Done{xs}:
      IO.pure(Entries(), Done{N.subs_filter(mbase, xs)})
    case Fail{e}:
      fail_entries(e)

# ---------------------------------------------------------------- test

@unsafe def test_draft(+query: String, +body: String) -> IO(Result<&1, &1, U32 & String, String>):
  +scheme : String = A.param(query, body, "scheme", "smb")
  +host : String = A.param(query, body, "host", "")
  +share : String = A.param(query, body, "share", "")
  +path : String = A.param(query, body, "path", "")
  +user : String = A.param(query, body, "user", "")
  +pass : String = A.param(query, body, "pass", "")
  +domain : String = A.param(query, body, "domain", "")
  test_by_scheme(scheme, host, share, path, user, pass, domain)

@unsafe def test_by_scheme(+scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  test_by_scheme_go(String.eq(scheme, "smb"), scheme, host, share, path, user, pass, domain)

@unsafe def test_by_scheme_go(hit: Bool, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  match hit:
    case True{}:
      test_smb(host, share, path, user, pass, domain)
    case False{}:
      test_not_smb(scheme, host, path, user, pass)

@unsafe def test_not_smb(+scheme: String, host: String, path: String, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, String>):
  test_not_smb_go(String.eq(scheme, "ftp"), scheme, host, path, user, pass)

@unsafe def test_not_smb_go(hit: Bool, +scheme: String, host: String, path: String, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, String>):
  match hit:
    case True{}:
      test_ftp(host, path, user, pass)
    case False{}:
      test_not_ftp(scheme, host, path, user, pass)

@unsafe def test_not_ftp(+scheme: String, host: String, path: String, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, String>):
  test_not_ftp_go(String.eq(scheme, "http"), scheme, host, path, user, pass)

@unsafe def test_not_ftp_go(hit: Bool, +scheme: String, host: String, path: String, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, String>):
  match hit:
    case True{}:
      test_dav(host, path, user, pass)
    case False{}:
      IO.pure(Result<&1, &1, U32 & String, String>, Fail{(1, "unsupported scheme: " ++ scheme)})

@unsafe def test_smb(host: String, +share: String, path: String, user: String, pass: String, domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  test_smb_go(String.is_empty(share), host, share, path, user, pass, domain)

@unsafe def test_smb_go(no_share: Bool, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  match no_share:
    case False{}:
      do IO<Result<&1, &1, U32 & String, String>>:
        r : Entries() <- smb_browse(host, share, path, user, pass, domain, "smb://test")
        test_count(r, "SMB share")
    case True{}:
      test_smb_auth(host, user, pass, domain)

# No share given: the user is testing the host and credentials, so authenticate
# and open IPC$ instead of failing on an empty share name.
@unsafe def test_smb_auth(+host: String, +user: String, +pass: String, +domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    test_smb_auth_conn(conn, h, port, user, pass, domain)

@unsafe def test_smb_auth_conn(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, +port: U32, +user: String, +pass: String, +domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  match conn:
    case Done{smb}:
      do IO<Result<&1, &1, U32 & String, String>>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, "IPC$")
        test_smb_auth_tree(tr, host, port, user, pass, domain)
    case Fail{e}:
      test_smb_auth_s1(host, port, user, pass, domain, e)

@unsafe def test_smb_auth_tree(m: B.Smb & Result<&1, &1, U32 & String, Unit>, +host: String, +port: U32, +user: String, +pass: String, +domain: String) -> IO(Result<&1, &1, U32 & String, String>):
  (smb, r) = m
  match r:
    case Done{u}:
      IO.pure(Result<&1, &1, U32 & String, String>, Done{"SMB server reachable; credentials accepted"})
    case Fail{e}:
      test_smb_auth_s1(host, port, user, pass, domain, e)

@unsafe def test_smb_auth_s1(+host: String, +port: U32, +user: String, +pass: String, +domain: String, +e2: U32 & String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    r : Result<&1, &1, U32 & String, Unit> <- S1.s1_auth_test(host, port, user, pass, domain)
    test_smb_auth_s1_done(r, e2)

@unsafe def test_smb_auth_s1_done(r: Result<&1, &1, U32 & String, Unit>, +e2: U32 & String) -> IO(Result<&1, &1, U32 & String, String>):
  match r:
    case Done{u}:
      IO.pure(Result<&1, &1, U32 & String, String>, Done{"SMB server reachable; credentials accepted"})
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, String>, Fail{s1_fallback_err(e2, e)})

@unsafe def test_ftp(host: String, path: String, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    r : Entries() <- ftp_browse(host, path, user, pass, "ftp://test")
    test_count(r, "FTP server")

@unsafe def test_dav(host: String, path: String, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, String>):
  do IO<Result<&1, &1, U32 & String, String>>:
    r : Entries() <- dav_browse_sh(host, path, user, pass, "http://test")
    test_count(r, "WebDAV server")

def test_count(r: Entries(), label: String) -> IO(Result<&1, &1, U32 & String, String>):
  match r:
    case Done{xs}:
      IO.pure(Result<&1, &1, U32 & String, String>, Done{label ++ " reachable; " ++ Nat.show(List.length(&2, N.Entry, xs)) ++ " entries at the root"})
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, String>, Fail{e})

# ---------------------------------------------------------------- stream

def cr_header_go(partial: Bool, slo: U32, shi: U32, elo: U32, ehi: U32, size_lo: U32, size_hi: U32) -> String:
  match partial:
    case True{}:
      "Content-Range: bytes " ++ U.u64_show(slo, shi) ++ "-" ++ U.u64_show(elo, ehi) ++ "/" ++ U.u64_show(size_lo, size_hi) ++ "\r\nAccept-Ranges: bytes\r\n"
    case False{}:
      "Accept-Ranges: bytes\r\n"

def cr_header(w: N.Win, size_lo: U32, size_hi: U32, partial: Bool) -> String:
  match w:
    case N.W{slo, shi, elo, ehi}:
      cr_header_go(partial, slo, shi, elo, ehi, size_lo, size_hi)

def stream_head_len(status: U32, ctype: String, w: N.Win, size_lo: U32, size_hi: U32, partial: Bool, keep: Bool, n: U32 & U32) -> String:
  (nlo, nhi) = n
  H.head_bytes(status, ctype, cr_header(w, size_lo, size_hi, partial), nlo, nhi, keep)

def stream_head(status: U32, ctype: String, +w: N.Win, size_lo: U32, size_hi: U32, partial: Bool, keep: Bool) -> String:
  stream_head_len(status, ctype, w, size_lo, size_hi, partial, keep, N.win_len(w))

def send_head(s: Socket, head: String) -> IO(Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>):
  TCP.send(s, head)

def resolve_status(rng: N.Rng) -> U32:
  Bool.pick(U32, N.rng_want(rng), 206, 200)

def win_start_lo(w: N.Win) -> U32:
  match w:
    case N.W{slo, shi, elo, ehi}:
      slo

def win_end_lo(w: N.Win) -> U32:
  match w:
    case N.W{slo, shi, elo, ehi}:
      elo

# Resolve a media URI to raw SMB connection parameters. The app uses this once
# at load time so the native libsmb2 stream can open smb:// files directly - no
# HTTP Range proxy, no per-seek request. Byte ranges and seeks never touch this
# endpoint; the demuxer holds a real file pointer in the player process.
@unsafe def smbinfo_uri(s: Socket, +data: String, +uri: String) -> IO(Unit):
  smbinfo_parsed(s, data, uri, N.parse_uri(uri))

@unsafe def smbinfo_parsed(s: Socket, data: String, uri: String, p: N.Uri) -> IO(Unit):
  match p:
    case N.U{scheme, id, path}:
      do IO<Unit>:
        sh : Maybe<&2, S.Share> <- share_lookup(data, id)
        smbinfo_share(s, sh, scheme, path)

@unsafe def smbinfo_share(s: Socket, sh: Maybe<&2, S.Share>, scheme: String, path: String) -> IO(Unit):
  match sh:
    case None{}:
      H.send_and_close(s, H.reply_text(H.R{404, "application/json", A.json_err("unknown share")}, ""))
    case Some{sh2}:
      smbinfo_resolved(s, sh2, path)

@unsafe def smbinfo_resolved(s: Socket, sh: S.Share, path: String) -> IO(Unit):
  match sh:
    case S.S{id, name, scheme2, host, share, root, user, pass, domain, host_name}:
      +safe : String = U.safe_join(root, path)
      smbinfo_joined(s, String.eq(safe, "__BPLAY_PATH_REJECTED__"), scheme2, host, share, safe, user, pass, domain)

@unsafe def smbinfo_joined(s: Socket, rejected: Bool, scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(Unit):
  match rejected:
    case True{}:
      H.send_and_close(s, H.reply_text(H.R{403, "application/json", A.json_err("path not allowed")}, ""))
    case False{}:
      do IO<Unit>:
        +body : String = "{\"ok\":true,\"scheme\":" ++ U.json_str(scheme) ++
          ",\"host\":" ++ U.json_str(host) ++
          ",\"share\":" ++ U.json_str(share) ++
          ",\"path\":" ++ U.json_str(path) ++
          ",\"user\":" ++ U.json_str(user) ++
          ",\"pass\":" ++ U.json_str(pass) ++
          ",\"domain\":" ++ U.json_str(domain) ++ "}"
        H.send_and_close(s, H.reply_text(H.R{200, "application/json", body}, ""))

@unsafe def stream_uri(s: Socket, data: String, +uri: String, head: String, jobs: Chan(Job)) -> IO(Unit):
  stream_parsed(s, data, uri, head, jobs, N.parse_uri(uri))

@unsafe def stream_parsed(s: Socket, data: String, uri: String, head: String, jobs: Chan(Job), p: N.Uri) -> IO(Unit):
  match p:
    case N.U{scheme, id, path}:
      stream_scheme(s, data, uri, head, jobs, scheme, id, path)

@unsafe def stream_scheme(s: Socket, data: String, uri: String, head: String, jobs: Chan(Job), +scheme: String, id: String, path: String) -> IO(Unit):
  stream_scheme_go(String.eq(scheme, "file"), s, data, uri, head, jobs, scheme, id, path)

@unsafe def stream_scheme_go(hit: Bool, s: Socket, data: String, uri: String, head: String, jobs: Chan(Job), +scheme: String, id: String, path: String) -> IO(Unit):
  match hit:
    case True{}:
      # Local file streaming is disabled: it allowed arbitrary file reads from
      # any caller. Local media is played directly by the app, not via the core.
      H.send_and_close(s, H.reply_text(H.R{403, "application/json", A.json_err("file scheme not allowed")}, ""))
    case False{}:
      do IO<Unit>:
        sh : Maybe<&2, S.Share> <- share_lookup(data, id)
        stream_share(s, sh, uri, head, jobs, path)

@unsafe def stream_share(s: Socket, sh: Maybe<&2, S.Share>, uri: String, head: String, jobs: Chan(Job), path: String) -> IO(Unit):
  match sh:
    case None{}:
      H.send_and_close(s, H.reply_text(H.R{404, "application/json", A.json_err("unknown share")}, ""))
    case Some{sh2}:
      stream_dispatch(s, sh2, uri, head, jobs, path)

@unsafe def stream_dispatch(s: Socket, sh: S.Share, uri: String, head: String, jobs: Chan(Job), path: String) -> IO(Unit):
  match sh:
    case S.S{id, name, scheme, host, share, root, user, pass, domain, host_name}:
      +safe : String = U.safe_join(root, path)
      stream_joined(String.eq(safe, "__BPLAY_PATH_REJECTED__"), s, scheme, host, share, safe, user, pass, domain, uri, head, jobs)

@unsafe def stream_joined(rejected: Bool, s: Socket, scheme: String, host: String,
                          share: String, path: String, user: String, pass: String,
                          domain: String, uri: String, head: String, jobs: Chan(Job)) -> IO(Unit):
  match rejected:
    case True{}:
      H.send_and_close(s, H.reply_text(H.R{403, "application/json", A.json_err("path not allowed")}, ""))
    case False{}:
      stream_by_scheme(s, scheme, host, share, path, user, pass, domain, uri, head, jobs)

@unsafe def stream_by_scheme(s: Socket, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String, head: String, jobs: Chan(Job)) -> IO(Unit):
  stream_by_scheme_go(String.eq(scheme, "smb"), s, scheme, host, share, path, user, pass, domain, uri, head, jobs)

@unsafe def stream_by_scheme_go(hit: Bool, s: Socket, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String, head: String, jobs: Chan(Job)) -> IO(Unit):
  match hit:
    case True{}:
      smb_enqueue(jobs, s, host, share, path, user, pass, domain, uri, head)
    case False{}:
      stream_not_smb(s, scheme, host, path, user, pass, uri, head)

@unsafe def stream_not_smb(s: Socket, +scheme: String, host: String, path: String, user: String, pass: String, uri: String, head: String) -> IO(Unit):
  stream_not_smb_go(String.eq(scheme, "ftp"), s, scheme, host, path, user, pass, uri, head)

@unsafe def stream_not_smb_go(hit: Bool, s: Socket, +scheme: String, host: String, path: String, user: String, pass: String, uri: String, head: String) -> IO(Unit):
  match hit:
    case True{}:
      ftp_stream_sh(s, host, path, user, pass, uri, head)
    case False{}:
      stream_not_ftp(s, scheme, host, path, user, pass, uri, head)

@unsafe def stream_not_ftp(s: Socket, +scheme: String, host: String, path: String, user: String, pass: String, uri: String, head: String) -> IO(Unit):
  stream_not_ftp_go(String.eq(scheme, "http"), s, scheme, host, path, user, pass, uri, head)

@unsafe def stream_not_ftp_go(hit: Bool, s: Socket, +scheme: String, host: String, path: String, user: String, pass: String, uri: String, head: String) -> IO(Unit):
  match hit:
    case True{}:
      dav_stream_sh(s, host, path, user, pass, uri, head)
    case False{}:
      H.send_and_close(s, H.reply_text(H.R{502, "application/json", A.json_err("unsupported scheme")}, ""))

# --- local file stream (kept from the original core)

@unsafe def stream_local(s: Socket, uri: String, head: String) -> IO(Unit):
  do IO<Unit>:
    opened : Result<&1, &1, U32 & String, File> <- File.open(local_path(uri), "r")
    local_opened(s, opened, head)

def local_path(+uri: String) -> String:
  Bool.pick(String, String.starts_with(uri, "file://"), String.drop(uri, 7n), uri)

@unsafe def local_opened(s: Socket, opened: Result<&1, &1, U32 & String, File>, head: String) -> IO(Unit):
  match opened:
    case Done{f}:
      do IO<Unit>:
        sz : File & Result<&1, &1, U32 & String, U32> <- File.size(f)
        local_size(s, sz, head)
    case Fail{e}:
      H.send_and_close(s, H.reply_text(H.R{404, "application/json", A.json_err("cannot open file")}, ""))

@unsafe def local_size(s: Socket, m: File & Result<&1, &1, U32 & String, U32>, head: String) -> IO(Unit):
  (f, r) = m
  match r:
    case Done{size}:
      local_plan(s, f, size, N.head_rng(head))
    case Fail{e}:
      do IO<Unit>:
        File.close(f)
        H.send_and_close(s, H.reply_text(H.R{500, "application/json", A.json_err("cannot stat file")}, ""))

@unsafe def local_plan(s: Socket, f: File, +size: U32, +rng: N.Rng) -> IO(Unit):
  do IO<Unit>:
    +w : N.Win = N.resolve_range(rng, size, 0)
    +start : U32 = win_start_lo(w)
    +end : U32 = win_end_lo(w)
    +n : U32 = U32.add(U32.sub(end, start), 1)
    got : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_at(f, start, n)
    local_send(s, got, size, w, n, resolve_status(rng), rng)

@unsafe def local_send(s: Socket, m: File & Result<&1, &1, U32 & String, List<&2, U32>>, size: U32, w: N.Win, n: U32, status: U32, rng: N.Rng) -> IO(Unit):
  (f, r) = m
  match r:
    case Done{bs}:
      do IO<Unit>:
        File.close(f)
        +hd : String = stream_head(status, "application/octet-stream", w, size, 0, N.rng_want(rng), False{})
        H.send_and_close_bytes(s, List.append(&2, U32, U.utf8(hd), bs))
    case Fail{e}:
      do IO<Unit>:
        File.close(f)
        H.send_and_close(s, H.reply_text(H.R{500, "application/json", A.json_err("read failed")}, ""))

def is_partial(rng: N.Rng) -> Bool:
  N.rng_want(rng)

# --- SMB1 stream fallback: size the file, send the HTTP head, stream bytes.

@unsafe def s1_stream(+host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String, +s: Socket) -> IO(Unit):
  do IO<Unit>:
    sz : Result<&1, &1, U32 & String, U32 & U32> <- S1.s1_size(host, port, share, path, user, pass, domain)
    s1_stream_size(s, sz, host, port, share, path, user, pass, domain, uri, head)

@unsafe def s1_stream_size(+s: Socket, sz: Result<&1, &1, U32 & String, U32 & U32>, +host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Unit):
  match sz:
    case Fail{e}:
      stream_err(s, e)
    case Done{p}:
      (lo, hi) = p
      s1_stream_head(s, lo, hi, host, port, share, path, user, pass, domain, uri, head)

@unsafe def s1_stream_head(+s: Socket, +lo: U32, +hi: U32, +host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Unit):
  do IO<Unit>:
    +rng : N.Rng = N.head_rng(head)
    +w : N.Win = N.resolve_range(rng, lo, hi)
    +start : U32 = win_start_lo(w)
    +end : U32 = win_end_lo(w)
    +hd : String = stream_head(resolve_status(rng), content_type(N.name_of(uri)), w, lo, hi, is_partial(rng), False{})
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- send_head(s, hd)
    s1_stream_sent(s, sent, host, port, share, path, user, pass, domain, start, end)

@unsafe def s1_stream_sent(+s: Socket, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, +host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +start: U32, +end: U32) -> IO(Unit):
  (c, r) = m
  match r:
    case Done{u}:
      do IO<Unit>:
        +rem : U32 = U32.add(U32.sub(end, start), 1)
        rr : Result<&1, &1, U32 & String, Unit> <- S1.s1_read(host, port, share, path, user, pass, domain, c, start, rem)
        s1_stream_done(rr)
    case Fail{e}:
      (e1, unsent) = e
      stream_err(c, e1)

def s1_stream_done(rr: Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  match rr:
    case Done{u}:
      IO.pure(Unit, Unit{})
    case Fail{e}:
      IO.pure(Unit, Unit{})

# --- SMB stream chain

# Per-stream controls that are Data so the keep-alive loop can reuse them
# beside the affine SMB session.
type Pump is Data:
  Pump{uri: String, kbps: U32, max_read: U32, size_lo: U32, size_hi: U32, key: String, boost: U32}

# Bytes streamed at full speed at the start of each range, before the
# smooth pace applies. A seek and the opening header/cues are in this window.
def boost_budget() -> U32:
  8388608

def boost_sub(+b: U32, +n: U32) -> U32:
  Bool.pick(U32, U32.is_le(n, b), U32.sub(b, n), 0)

def pump_spent(p: Pump, n: U32) -> Pump:
  match p:
    case Pump{uri, kbps, max_read, size_lo, size_hi, key, boost}:
      Pump{uri, kbps, max_read, size_lo, size_hi, key, boost_sub(boost, n)}

@unsafe def pace_skip(on: Bool, expected: Nat, spent: Nat) -> IO(Unit):
  match on:
    case True{}:
      pace_wait(expected, spent)
    case False{}:
      IO.pure(Unit, Unit{})

def pump_cap(p: Pump) -> Pump:
  match p:
    case Pump{uri, kbps, max_read, size_lo, size_hi, key, boost}:
      Pump{uri, kbps, 65536, size_lo, size_hi, key, boost}

# One playback owns the SMB session. HTTP tasks hand the player socket
# here; the hub keeps the NAS login across seeks.
type Job is Type:
  J{sock: Socket, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String, head: String}

@unsafe def sess_none() -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    z : Unit <- IO.print("none")
    IO.pure(Maybe<&1, B.Smb>, None{})

@unsafe def sess_some(smb: B.Smb) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    z : Unit <- IO.print("some")
    IO.pure(Maybe<&1, B.Smb>, Some{smb})

def sess_drop(prev: Maybe<&1, B.Smb>) -> IO(Unit):
  match prev:
    case None{}:
      IO.pure(Unit, Unit{})
    case Some{smb}:
      B.smb_disconnect(smb)

@unsafe def smb_enqueue(jobs: Chan(Job), s: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Unit):
  do IO<Unit>:
    sent : Result<&1, &1, Job, Unit> <- Chan.send(Job, jobs, J{s, host, share, path, user, pass, domain, uri, head})
    smb_enqueued(sent)

@unsafe def smb_enqueued(sent: Result<&1, &1, Job, Unit>) -> IO(Unit):
  match sent:
    case Done{u}:
      IO.pure(Unit, Unit{})
    case Fail{j}:
      job_close(j)

@unsafe def job_close(j: Job) -> IO(Unit):
  match j:
    case J{sock, host, share, path, user, pass, domain, uri, head}:
      do IO<Unit>:
        z : Unit <- Socket.close(sock)
        IO.pure(Unit, job_eat(host, share, path, user, pass, domain, uri, head))

def job_eat(a: String, b: String, c: String, d: String, e: String, f: String, g: String, h: String) -> Unit:
  Bool.pick(Unit, String.is_empty(a ++ b ++ c ++ d ++ e ++ f ++ g ++ h), Unit{}, Unit{})

@unsafe def smb_stream(s: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    +v1 : Bool <- N.allow_smb1()
    cfg : String <- S.read_file("config.tsv")
    cfg2 : String <- S.read_file("config.tsv")
    +limit : U32 = S.cfg_get("bandwidth_kbps", cfg)
    +mode : U32 = S.cfg_get("cache_refresh", cfg2)
    cfg3 : String <- S.read_file("config.tsv")
    +pace : U32 = Bool.pick(U32, U32.is_eq(mode, 1), S.cfg_get("cache_pace", cfg3), 32767)
    +kbps : U32 = stream_cfg_pack(limit, pace)
    +key : String = N.hold_key(h, share, user, domain)
    smb_stream_held(N.hold_take(N.hold_empty(), key), s, h, port, share, path, user, pass, domain, uri, head, v1, kbps, key)

# Same tree, new file. A failed create drops the dead session and logs in once.
@unsafe def smb_stream_live(smb: B.Smb, s: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    z : Unit <- IO.print("live")
    cfg : String <- S.read_file("config.tsv")
    cfg2 : String <- S.read_file("config.tsv")
    +limit : U32 = S.cfg_get("bandwidth_kbps", cfg)
    +mode : U32 = S.cfg_get("cache_refresh", cfg2)
    cfg3 : String <- S.read_file("config.tsv")
    +pace : U32 = Bool.pick(U32, U32.is_eq(mode, 1), S.cfg_get("cache_pace", cfg3), 32767)
    +kbps : U32 = stream_cfg_pack(limit, pace)
    +key : String = N.hold_key(host_name(host), share, user, domain)
    cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, False{})
    smb_stream_live_cr(cr, s, host, share, path, user, pass, domain, uri, head, kbps, key)

@unsafe def smb_stream_live_cr(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, s: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String, +kbps: U32, +key: String) -> IO(Maybe<&1, B.Smb>):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, size_lo, size_hi, attrs}:
          smb_stream_sized(s, smb, fid, uri, head, kbps, N.Hold{key, 1}, key, size_lo, size_hi)
    case Fail{e}:
      do IO<Maybe<&1, B.Smb>>:
        y : Unit <- B.smb_disconnect(smb)
        smb_stream(s, host, share, path, user, pass, domain, uri, head)

# The live session cannot sit in the task that is suspended on the next
# HTTP job. That return is what segfaults after the first range. The
# channel owns it until the job arrives.
@unsafe def smb_hub(jobs: Chan(Job), prev: Maybe<&1, B.Smb>, +pkey: String) -> IO(Unit):
  do IO<Unit>:
    +box : Chan(Maybe<&1, B.Smb>) <- Chan.new(Maybe<&1, B.Smb>, 1)
    sent : Result<&1, &1, Maybe<&1, B.Smb>, Unit> <- Chan.send(Maybe<&1, B.Smb>, box, prev)
    smb_hub_box(sent, box, jobs, pkey)

@unsafe def smb_hub_box(sent: Result<&1, &1, Maybe<&1, B.Smb>, Unit>, box: Chan(Maybe<&1, B.Smb>), jobs: Chan(Job), +pkey: String) -> IO(Unit):
  match sent:
    case Done{u}:
      smb_hub_wait(box, jobs, pkey)
    case Fail{prev}:
      smb_hub_got(None{}, jobs, prev, pkey)

@unsafe def smb_hub_wait(+box: Chan(Maybe<&1, B.Smb>), +jobs: Chan(Job), +pkey: String) -> IO(Unit):
  do IO<Unit>:
    z : Unit <- IO.print("hub")
    got : Maybe<&1, Job> <- Chan.recv(Job, jobs)
    held : Maybe<&1, Maybe<&1, B.Smb>> <- Chan.recv(Maybe<&1, B.Smb>, box)
    smb_hub_held(held, got, jobs, pkey)

@unsafe def smb_hub_held(held: Maybe<&1, Maybe<&1, B.Smb>>, got: Maybe<&1, Job>, jobs: Chan(Job), +pkey: String) -> IO(Unit):
  match held:
    case None{}:
      smb_hub_empty(got, jobs, pkey)
    case Some{prev}:
      smb_hub_got(got, jobs, prev, pkey)

@unsafe def smb_hub_empty(got: Maybe<&1, Job>, jobs: Chan(Job), +pkey: String) -> IO(Unit):
  smb_hub_got(got, jobs, None{}, pkey)

@unsafe def smb_hub_got(got: Maybe<&1, Job>, q: Chan(Job), prev: Maybe<&1, B.Smb>, +pkey: String) -> IO(Unit):
  match got:
    case None{}:
      sess_drop(prev)
    case Some{j}:
      smb_hub_job(j, q, prev, pkey)

@unsafe def smb_hub_job(j: Job, q: Chan(Job), prev: Maybe<&1, B.Smb>, +pkey: String) -> IO(Unit):
  match j:
    case J{sock, +host, +share, +path, +user, +pass, +domain, +uri, +head}:
      +key : String = N.hold_key(host_name(host), share, user, domain)
      smb_hub_pick(String.eq(key, pkey), prev, q, key, sock, host, share, path, user, pass, domain, uri, head)

@unsafe def smb_hub_pick(same: Bool, prev: Maybe<&1, B.Smb>, q: Chan(Job), +key: String, sock: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Unit):
  match same:
    case True{}:
      smb_hub_same(prev, q, key, sock, host, share, path, user, pass, domain, uri, head)
    case False{}:
      smb_hub_diff(prev, q, key, sock, host, share, path, user, pass, domain, uri, head)

@unsafe def smb_hub_same(prev: Maybe<&1, B.Smb>, q: Chan(Job), +key: String, sock: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Unit):
  match prev:
    case Some{smb}:
      do IO<Unit>:
        back : Maybe<&1, B.Smb> <- smb_stream_live(smb, sock, host, share, path, user, pass, domain, uri, head)
        smb_hub(q, back, key)
    case None{}:
      do IO<Unit>:
        back : Maybe<&1, B.Smb> <- smb_stream(sock, host, share, path, user, pass, domain, uri, head)
        smb_hub(q, back, key)

@unsafe def smb_hub_diff(prev: Maybe<&1, B.Smb>, q: Chan(Job), +key: String, sock: Socket, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String) -> IO(Unit):
  match prev:
    case Some{smb}:
      do IO<Unit>:
        y : Unit <- B.smb_disconnect(smb)
        back : Maybe<&1, B.Smb> <- smb_stream(sock, host, share, path, user, pass, domain, uri, head)
        smb_hub(q, back, key)
    case None{}:
      do IO<Unit>:
        back : Maybe<&1, B.Smb> <- smb_stream(sock, host, share, path, user, pass, domain, uri, head)
        smb_hub(q, back, key)

@unsafe def smb_stream_held(hp: N.Hold & Bool, s: Socket, host: String, port: U32, share: String, path: String, user: String, pass: String, domain: String, uri: String, head: String, v1: Bool, kbps: U32, key: String) -> IO(Maybe<&1, B.Smb>):
  (st, reused) = hp
  smb_stream_open(reused, s, host, port, share, path, user, pass, domain, uri, head, v1, kbps, st, key)

@unsafe def smb_stream_open(reused: Bool, s: Socket, +host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String, +head: String, v1: Bool, +kbps: U32, st: N.Hold, key: String) -> IO(Maybe<&1, B.Smb>):
  match reused:
    case True{}:
      # First request on a connection always starts from hold_empty, so this
      # arm is the keep-alive path's twin: a second lookup never connects.
      do IO<Maybe<&1, B.Smb>>:
        z : Unit <- IO.print("smb reuse")
        y : Unit <- H.send_and_close(s, H.reply_text(H.R{502, "application/json", A.json_err("SMB session missing")}, ""))
        sess_none()
    case False{}:
      do IO<Maybe<&1, B.Smb>>:
        IO.print("smb connect")
        conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(host, port, user, pass, domain)
        smb_stream_conn(s, conn, host, port, share, path, user, pass, domain, uri, head, v1, kbps, st, key)

@unsafe def smb_stream_conn(s: Socket, conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, +port: U32, +share: String, +path: String, user: String, pass: String, domain: String, uri: String, head: String, v1: Bool, +kbps: U32, st: N.Hold, key: String) -> IO(Maybe<&1, B.Smb>):
  match conn:
    case Done{smb}:
      do IO<Maybe<&1, B.Smb>>:
        # Parallel workers open their own sessions; hand them the connection
        # details here, where they are still in scope. The hub serializes
        # streams, so one file is safe.
        +ctx : String = host ++ "\t" ++ U.show_u32(port) ++ "\t" ++ share ++ "\t" ++ path ++ "\t" ++ user ++ "\t" ++ pass ++ "\t" ++ domain
        z : Unit <- S.write_file("parallel_ctx.tsv", ctx)
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        smb_stream_tree(s, tr, path, uri, head, kbps, st, key)
    case Fail{e}:
      smb_stream_fallback(v1, s, host, port, share, path, user, pass, domain, uri, head, kbps)

@unsafe def smb_stream_fallback(v1: Bool, s: Socket, host: String, port: U32, share: String, path: String, user: String, pass: String, domain: String, uri: String, head: String, +kbps: U32) -> IO(Maybe<&1, B.Smb>):
  match v1:
    case True{}:
      do IO<Maybe<&1, B.Smb>>:
        z : Unit <- s1_stream(host, port, share, path, user, pass, domain, uri, head, s)
        sess_none()
    case False{}:
      do IO<Maybe<&1, B.Smb>>:
        z : Unit <- H.send_and_close(s, H.reply_text(H.R{502, "application/json", A.json_err("SMB2 failed; SMB1 fallback disabled")}, ""))
        sess_none()

@unsafe def smb_stream_tree(s: Socket, m: B.Smb & Result<&1, &1, U32 & String, Unit>, path: String, uri: String, head: String, +kbps: U32, st: N.Hold, key: String) -> IO(Maybe<&1, B.Smb>):
  (smb, r) = m
  match r:
    case Done{u}:
      do IO<Maybe<&1, B.Smb>>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, False{})
        smb_stream_create(s, cr, uri, head, kbps, st, key)
    case Fail{e}:
      smb_stream_err(s, smb, e)

@unsafe def smb_stream_create(s: Socket, m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, uri: String, head: String, +kbps: U32, st: N.Hold, key: String) -> IO(Maybe<&1, B.Smb>):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, size_lo, size_hi, attrs}:
          smb_stream_sized(s, smb, fid, uri, head, kbps, st, key, size_lo, size_hi)
    case Fail{e}:
      smb_stream_err(s, smb, e)

@unsafe def smb_stream_sized(+s: Socket, smb: B.Smb, fid: List<&2, U32>, uri: String, head: String, +kbps: U32, st: N.Hold, key: String, +size_lo: U32, size_hi: U32) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    smb_stream_mr(B.smb_max_read(smb), s, fid, uri, head, kbps, st, key, size_lo, size_hi)

@unsafe def smb_stream_mr(m: B.Smb & U32, s: Socket, fid: List<&2, U32>, uri: String, head: String, kbps: U32, st: N.Hold, key: String, size_lo: U32, size_hi: U32) -> IO(Maybe<&1, B.Smb>):
  (smb2, mr) = m
  smb_stream_picked(smb2, s, fid, uri, head, kbps, st, key, size_lo, size_hi, mr)

# 0x80000000 on the packed pace word: the next READ is a 64 KiB credit
# warmup. Cleared after that read succeeds, so the following READ uses the
# negotiated window. Bit 31 sits outside stream_limit and stream_pace.
def grow_bit() -> U32:
  2147483648

def kbps_grow(+k: U32) -> Bool:
  U32.is_eq(U32.and(k, grow_bit()), grow_bit())

def kbps_settled(+k: U32) -> U32:
  U32.and(k, 2147483647)

def pump_grown(p: Pump) -> Pump:
  match p:
    case Pump{uri, +kbps, max_read, size_lo, size_hi, key, boost}:
      Pump{uri, kbps_settled(kbps), max_read, size_lo, size_hi, key, boost}

@unsafe def smb_stream_picked(smb2: B.Smb, s: Socket, fid: List<&2, U32>, uri: String, head: String, +kbps: U32, st: N.Hold, key: String, size_lo: U32, size_hi: U32, +mr: U32) -> IO(Maybe<&1, B.Smb>):
  # A stale smb_read_cap.txt of 65536 was written when a shared list walk
  # crashed a large READ. The negotiated window is still not usable here:
  # a 1 MiB READ (16 credits) makes this server FIN the session after
  # 64 KiB + 1 MiB, even when the credit balance says the charge fits.
  # read_cap stays at one credit so the connection survives the file.
  +capped : U32 = read_cap(mr)
  +use : U32 = Bool.pick(U32, U32.is_eq(capped, 0), 65536, capped)
  +grow : Bool = U32.is_ge(use, 65537)
  +k2 : U32 = Bool.pick(U32, grow, U32.or(kbps, grow_bit()), kbps)
  smb_stream_head(s, smb2, fid, head, Pump{uri, k2, use, size_lo, size_hi, key, boost_budget()}, st)

# Two real copies. A shallow `+` on the pump shares the uri cons cells
# with the match that frees them, and the next close segfaults.
def str_rev(s: String, acc: String) -> String:
  match s:
    case SNil{}:
      acc
    case SCon{h, t}:
      str_rev(t, SCon{h, acc})

@unsafe def str_pair_go(s: String, a: String, b: String) -> String & String:
  match s:
    case SNil{}:
      (str_rev(a, SNil{}), str_rev(b, SNil{}))
    case SCon{+h, t}:
      str_pair_go(t, SCon{h, a}, SCon{h, b})

@unsafe def str_pair(s: String) -> String & String:
  str_pair_go(s, SNil{}, SNil{})

@unsafe def smb_stream_head(s: Socket, smb: B.Smb, fid: List<&2, U32>, head: String, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  match p:
    case Pump{uri, kbps, max_read, size_lo, size_hi, key, boost}:
      smb_stream_head_uri(str_pair(uri), s, smb, fid, head, kbps, max_read, size_lo, size_hi, key, boost, st)

# An open-ended Range ("bytes=N-") resolves to the rest of the file. MKV
# cues live near EOF, so that asks for tens of MB the player stops reading
# as soon as it has the cues. The stalled TCP send blocks the single SMB hub
# and delays file-loaded by tens of seconds. Bound each response instead;
# the player re-requests the next window over the still-warm session.
def cap_win(w: N.Win, +cap: U32) -> N.Win:
  match w:
    case N.W{+slo, +shi, +elo, +ehi}:
      +len : U32 = U32.sub(elo, slo)
      +big : Bool = U32.is_le(cap, len)
      # Window is inclusive: end = start + cap - 1, so Content-Length is
      # exactly cap and the body ends on a whole 64 KiB READ. An off-by-one
      # here leaves a 1-byte final READ that the server refuses, so clients
      # hang waiting for the last byte of Content-Length.
      +end : U32 = U32.add(slo, U32.sub(cap, 1))
      Bool.pick(N.Win, big, N.W{slo, shi, end, 0}, N.W{slo, shi, elo, ehi})

# --- Optional parallel window fetch ----------------------------------------
# config.tsv "parallel_ranges\tN" enables N concurrent SMB sessions. 0 or 1
# keeps the original single-session path.

@unsafe def wparallel_drop(m: B.Smb & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (smb, r) = m
  match r:
    case Fail{e}:
      B.smb_disconnect(smb)
    case Done{u}:
      B.smb_disconnect(smb)

@unsafe def wparallel(c: Socket, smb: B.Smb, fid: List<&2, U32>, +slo: U32, +elo: U32, +nw: U32, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    ctx : String <- S.read_file("parallel_ctx.tsv")
    +fs : List<&2, String> = String.split(ctx, '\t')
    +host : String = S.nth_str(fs, 0n, "")
    +port : U32 = U.parse_u32(S.nth_str(fs, 1n, "445"))
    +share : String = S.nth_str(fs, 2n, "")
    +path : String = S.nth_str(fs, 3n, "")
    +user : String = S.nth_str(fs, 4n, "")
    +pass : String = S.nth_str(fs, 5n, "")
    +domain : String = S.nth_str(fs, 6n, "")
    +total : U32 = U32.add(U32.sub(elo, slo), 1)
    +stride : U32 = U32.div(total, nw)
    # Keep the hub's session and file handle alive: after the parallel body,
    # the next Range on this socket is a seek of the same file (keep-alive).
    chs : List<&2, Chan(P.Chunk)> <- P.pspawn(U32.to_nat(nw), slo, stride, total, Nil{}, host, share, path, user, pass, domain, port)
    r : Socket & Unit <- P.pwrite(chs, c)
    wparallel_keep(r, smb, fid, p, st)

@unsafe def wparallel_keep(m: Socket & Unit, smb: B.Smb, fid: List<&2, U32>, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  (c, u) = m
  smb_keep(smb, fid, c, p, st)

@unsafe def wmatch_yes(w: N.Win, smb: B.Smb, fid: List<&2, U32>, c: Socket, p: Pump, st: N.Hold, +nw: U32) -> IO(Maybe<&1, B.Smb>):
  match w:
    case N.W{+slo, +shi, +elo, +ehi}:
      wparallel(c, smb, fid, slo, elo, nw, p, st)

@unsafe def wmatch_on(on: Bool, w: N.Win, smb: B.Smb, fid: List<&2, U32>, c: Socket, p: Pump, st: N.Hold, +nw: U32) -> IO(Maybe<&1, B.Smb>):
  match on:
    case True{}:
      wmatch_yes(w, smb, fid, c, p, st, nw)
    case False{}:
      smb_stream_win(smb, fid, c, w, p, st)

@unsafe def wmatch(w: N.Win, smb: B.Smb, fid: List<&2, U32>, c: Socket, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    cfg : String <- S.read_file("config.tsv")
    +raw : U32 = S.cfg_get("parallel_ranges", cfg)
    # Unset (0) uses two parallel windows for the body, then keeps the same
    # session and file handle alive for subsequent seeks (VLC-style lseek).
    +nw : U32 = Bool.pick(U32, U32.is_eq(raw, 0), 2, raw)
    wmatch_on(U32.is_ge(nw, 2), w, smb, fid, c, p, st, nw)

@unsafe def smb_stream_head_uri(us: String & String, +s: Socket, smb: B.Smb, fid: List<&2, U32>, head: String, +kbps: U32, +max_read: U32, +size_lo: U32, +size_hi: U32, key: String, +boost: U32, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  (uri_name, uri_keep) = us
  do IO<Maybe<&1, B.Smb>>:
    +rng : N.Rng = N.head_rng(head)
    +w : N.Win = cap_win(N.resolve_range(rng, size_lo, size_hi), 4194304)
    # The body task closes this socket when the range ends. keep-alive would
    # make ffmpeg reuse it and the resume seek would get a connection reset.
    +hd : String = stream_head(resolve_status(rng), content_type(N.name_of(uri_name)), w, size_lo, size_hi, is_partial(rng), True{})
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- send_head(s, hd)
    smb_stream_head_sent(s, sent, smb, fid, w, Pump{uri_keep, kbps, max_read, size_lo, size_hi, key, boost}, st)

@unsafe def smb_stream_head_sent(s: Socket, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, smb: B.Smb, fid: List<&2, U32>, +w: N.Win, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  (c, r) = m
  match r:
    case Done{u}:
      wmatch(w, smb, fid, c, p, st)
    case Fail{e}:
      smb_stream_err(s, smb, (1, "client closed"))

@unsafe def smb_stream_win(smb: B.Smb, fid: List<&2, U32>, c: Socket, +w: N.Win, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  match w:
    case N.W{+slo, +shi, +elo, +ehi}:
      smb_stream_win_len(smb, fid, c, slo, shi, N.win_len(N.W{slo, shi, elo, ehi}), p, st)

@unsafe def smb_stream_win_len(smb: B.Smb, fid: List<&2, U32>, c: Socket, slo: U32, shi: U32, n: U32 & U32, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  (rlo, rhi) = n
  smb_fwd(smb, fid, c, slo, shi, rlo, rhi, p, st)

# One chunk of a range, or the finished session. The loop tail-calls
# itself with More, so a multi-gigabyte file does not pile a frame per
# READ. Close and keep-alive run only from Rest, after that frame is gone.
type Fwd is Type:
  More{smb: B.Smb, fid: List<&2, U32>, c: Socket, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, p: Pump, st: N.Hold}
  Rest{sess: Maybe<&1, B.Smb>}

def fwd_stop(sess: Maybe<&1, B.Smb>) -> IO(Fwd):
  IO.pure(Fwd, Rest{sess})

def fwd_more(smb: B.Smb, fid: List<&2, U32>, c: Socket, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  IO.pure(Fwd, More{smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p, st})

# Forward SMB reads to the player until the range is satisfied, EOF, or
# the player stops reading (seek/stop closes the connection).
@unsafe def smb_fwd(smb: B.Smb, +fid: List<&2, U32>, c: Socket, +off_lo: U32, +off_hi: U32, +rem_lo: U32, +rem_hi: U32, +p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  smb_loop(More{smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p, st})

@unsafe def smb_loop(f: Fwd) -> IO(Maybe<&1, B.Smb>):
  match f:
    case Rest{sess}:
      IO.pure(Maybe<&1, B.Smb>, sess)
    case More{smb, fid, c, off_lo, off_hi, +rem_lo, +rem_hi, p, st}:
      do IO<Maybe<&1, B.Smb>>:
        nxt : Fwd <- smb_fwd_go(U.u64_is_zero(rem_lo, rem_hi), smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p, st)
        smb_loop(nxt)

@unsafe def smb_fwd_go(done: Bool, smb: B.Smb, fid: List<&2, U32>, c: Socket, +off_lo: U32, +off_hi: U32, +rem_lo: U32, +rem_hi: U32, +p: Pump, st: N.Hold) -> IO(Fwd):
  match done:
    case True{}:
      do IO<Fwd>:
        sess : Maybe<&1, B.Smb> <- smb_fwd_done(smb, fid, c, p, st)
        fwd_stop(sess)
    case False{}:
      # Match the pump once. A second walk of the same strings frees their
      # cells out from under the copy (the runtime drops a list as it is
      # matched) and the next SMB close then segfaults.
      match p:
        case Pump{uri, +kbps, +max_read, size_lo, size_hi, key, +boost}:
          # The READ body consumes a file-id. Keep a separate copy for close.
          smb_fwd_ask(B.dup_bytes(fid), smb, c, off_lo, off_hi, rem_lo, rem_hi, uri, kbps, max_read, size_lo, size_hi, key, boost, st)

@unsafe def smb_fwd_ask(fids: List<&2, U32> & List<&2, U32>, smb: B.Smb, c: Socket, +off_lo: U32, +off_hi: U32, +rem_lo: U32, +rem_hi: U32, uri: String, +kbps: U32, +max_read: U32, size_lo: U32, size_hi: U32, key: String, +boost: U32, st: N.Hold) -> IO(Fwd):
  (fid, fid_use) = fids
  do IO<Fwd>:
    # First READ on a range stays at 64 KiB so the credit window opens.
    # Later READs use the negotiated size, clamped to 1 MiB.
    +grow : Bool = kbps_grow(kbps)
    +cap : U32 = Bool.pick(U32, grow, 65536, read_cap(max_read))
    +len : U32 = N.chunk_len(rem_lo, rem_hi, cap)
    +ask : U32 = 128
    # The player rewrites cache_pace while this body is open. Smooth mode
    # is a buffer cruise, so a pace snapped at the first byte stays wrong
    # for the rest of the file.
    cfg : String <- S.read_file("config.tsv")
    cfgb : String <- S.read_file("config.tsv")
    +mode : U32 = S.cfg_get("cache_refresh", cfg)
    +limit : U32 = S.cfg_get("bandwidth_kbps", cfgb)
    cfgc : String <- S.read_file("config.tsv")
    +pace0 : U32 = S.cfg_get("cache_pace", cfgc)
    +pace : U32 = Bool.pick(U32, U32.is_eq(mode, 1), pace0, 32767)
    +live : U32 = pace_live(kbps, limit, pace)
    +p2 : Pump = Pump{uri, live, max_read, size_lo, size_hi, key, boost_sub(boost, len)}
    t0 : Nat <- IO.now()
    rd : B.Smb & Result<&1, &1, U32 & String, U32 & List<&2, U32>> <- B.smb_read_ask(smb, fid_use, off_lo, off_hi, len, ask)
    t1 : Nat <- IO.now()
    +expected : Nat = pace_expected(stream_pace(live), len)
    z : Unit <- pace_skip(U32.is_eq(boost, 0), expected, Nat.sub(t1, t0))
    smb_fwd_read(rd, fid, c, off_lo, off_hi, rem_lo, rem_hi, len, p2, st)

@unsafe def smb_fwd_read(m: B.Smb & Result<&1, &1, U32 & String, U32 & List<&2, U32>>, fid: List<&2, U32>, c: Socket, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, len: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  (smb, r) = m
  match r:
    case Done{body}:
      smb_fwd_body(smb, fid, c, body, off_lo, off_hi, rem_lo, rem_hi, len, p, st)
    case Fail{e}:
      smb_fwd_failed(e, len, smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p, st)

@unsafe def smb_fwd_body(smb: B.Smb, fid: List<&2, U32>, c: Socket, body: U32 & List<&2, U32>, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, len: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  (n, bs) = body
  smb_fwd_send(smb, fid, c, bs, off_lo, off_hi, rem_lo, rem_hi, len, n, p, st)

@unsafe def smb_fwd_fail_cap(capped: Bool, smb: B.Smb, fid: List<&2, U32>, c: Socket, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, p2: Pump, st: N.Hold) -> IO(Fwd):
  match capped:
    case True{}:
      # A failed read must not sit in keep-alive. The player is still
      # waiting for the promised body and will not send another request
      # until its network timeout (about 60s). Close so it reconnects now.
      do IO<Fwd>:
        sess : Maybe<&1, B.Smb> <- smb_fwd_abort(smb, fid, c)
        fwd_stop(sess)
    case False{}:
      fwd_more(smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p2, st)

# Remember that this server rejected a READ above 64 KiB so the next
# connection does not open with the same request and die at byte 0.
@unsafe def note_shrink(big: Bool, +st: U32, +len: U32, +msg: String) -> IO(Unit):
  match big:
    case True{}:
      do IO<Unit>:
        w : Unit <- S.write_file("smb_read_cap.txt", "65536\n")
        S.append_file("stream_trace.log", "shrink " ++ U32.show(st) ++ " " ++ U32.show(len) ++ " " ++ msg ++ "\n")
    case False{}:
      do IO<Unit>:
        S.append_file("stream_trace.log", "fail " ++ U32.show(st) ++ " " ++ U32.show(len) ++ " " ++ msg ++ "\n")

@unsafe def smb_fwd_failed(e: U32 & String, +len: U32, smb: B.Smb, fid: List<&2, U32>, c: Socket, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  (stc, msg) = e
  match p:
    case Pump{uri, +kbps, +max_read, size_lo, size_hi, key, boost}:
      do IO<Fwd>:
        z : Unit <- note_shrink(U32.is_ge(len, 65537), stc, len, msg)
        +p2 : Pump = Pump{uri, kbps_settled(kbps), 65536, size_lo, size_hi, key, boost}
        smb_fwd_fail_cap(U32.is_eq(max_read, 65536), smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p2, st)

@unsafe def sink_bytes(xs: List<&2, U32>) -> Unit:
  match xs:
    case Nil{}:
      Unit{}
    case h <> t:
      sink_bytes_h(h, t)

def sink_bytes_z(z: Bool, t: List<&2, U32>) -> Unit:
  match z:
    case True{}:
      sink_bytes(t)
    case False{}:
      sink_bytes(t)

def sink_bytes_h(h: U32, t: List<&2, U32>) -> Unit:
  sink_bytes_z(U32.is_eq(h, 0), t)

@unsafe def smb_fwd_send(smb: B.Smb, fid: List<&2, U32>, c: Socket, bs: List<&2, U32>, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, len: U32, n: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  smb_fwd_send_go(n, smb, fid, c, bs, off_lo, off_hi, rem_lo, rem_hi, len, p, st)

# A single U32 carries both stream controls:
#   bits 0..15  hard bandwidth limit (kbps, 0 = unlimited)
#   bits 16..30 soft target rate (kB/s, 0 = bursty/no pacing)
def stream_cfg_pack(limit: U32, pace: U32) -> U32:
  U32.or(U32.and(limit, 65535), U32.shln(U32.and(pace, 32767), 16n))

# Keep the credit-warmup bit. Replace the limit and the soft pace.
def pace_live(+old: U32, +limit: U32, +pace: U32) -> U32:
  U32.or(stream_cfg_pack(limit, pace), U32.and(old, grow_bit()))

def stream_limit(p: U32) -> U32:
  U32.and(p, 65535)

# One credit is 64 KiB. Larger READs charge more, and this server closes
# the TCP session when that charge exceeds the window it actually kept.
def read_cap(+max_read: U32) -> U32:
  # The NAS FINs the TCP session after the first READ larger than one 64 KiB
  # credit, whatever the size (tested with 1 MiB, 256 KiB and 128 KiB). Stay
  # at one credit so the SMB session survives the whole file.
  65536

def smb_sink_n(n: Nat, a: U32) -> Nat:
  Nat.add(n, U32.to_nat(a))

def smb_sink_b(+u: Unit, b: Bool) -> Unit:
  Bool.pick(Unit, b, u, u)

# Consume every field of a session we are about to drop.
def smb_sink(n: Nat, key: List<&2, U32>, preauth: List<&2, U32>, c2s: List<&2, U32>, s2c: List<&2, U32>, mid: U32, sid_lo: U32, sid_hi: U32, tid: U32, dialect: U32, max_read: U32, max_trans: U32, enc_ctr: U32, cred: U32, signing: Bool, encrypt: Bool) -> Unit:
  +k0 : Nat = smb_sink_n(n, mid)
  +k1 : Nat = smb_sink_n(k0, sid_lo)
  +k2 : Nat = smb_sink_n(k1, sid_hi)
  +k3 : Nat = smb_sink_n(k2, tid)
  +k4 : Nat = smb_sink_n(k3, dialect)
  +k5 : Nat = smb_sink_n(k4, max_read)
  +k6 : Nat = smb_sink_n(k5, max_trans)
  +k7 : Nat = smb_sink_n(smb_sink_n(k6, enc_ctr), cred)
  +k8 : Nat = Nat.add(k7, Nat.add(U.len_bytes(key), Nat.add(U.len_bytes(preauth), Nat.add(U.len_bytes(c2s), U.len_bytes(s2c)))))
  smb_sink_b(smb_sink_b(Bool.pick(Unit, Nat.is_eq(k8, 0n), Unit{}, Unit{}), signing), encrypt)

# Drop an SMB session without a logoff round trip. Waiting for the server
# here is what turned a single failed READ into a minute of silence.
@unsafe def smb_fwd_abort(smb: B.Smb, fid: List<&2, U32>, c: Socket) -> IO(Maybe<&1, B.Smb>):
  smb_fwd_abort_go(smb, U.len_bytes(fid), c)

@unsafe def smb_fwd_abort_go(smb: B.Smb, n: Nat, c: Socket) -> IO(Maybe<&1, B.Smb>):
  match smb:
    case B.Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}:
      do IO<Maybe<&1, B.Smb>>:
        +gone : Unit = smb_sink(n, key, preauth, c2s, s2c, mid, sid_lo, sid_hi, tid, dialect, max_read, max_trans, enc_ctr, cred, signing, encrypt)
        z : Unit <- Socket.close(c)
        y : Unit <- Socket.close(sock)
        sess_none()

def stream_pace(p: U32) -> U32:
  U32.shrn(U32.and(p, 2147418112), 16n)

# Time a chunk should take at the soft target rate, in ms. 0 = no pacing.
def pace_expected(p: U32, len: U32) -> Nat:
  # Bursty mode stores 32767 here, making the expected time negligible.
  Nat.div(Nat.mul(U32.to_nat(len), 1000n),
    Nat.mul(U32.to_nat(U32.or(p, 1)), 1024n))

# Pace a chunk to a steady rate: after a slow read the remainder is zero, so
# subsequent chunks naturally catch up until the average is on target.
@unsafe def pace_wait(expected: Nat, spent: Nat) -> IO(Unit):
  do IO<Unit>:
    z : Unit <- IO.sleep(U32.from_nat(Nat.sub(expected, spent)))
    IO.pure(Unit, Unit{})

@unsafe def throttle_send(kbps: U32, +bytes: Nat) -> IO(Unit):
  throttle_nat(U32.to_nat(stream_limit(kbps)), bytes)

@unsafe def throttle_nat(rate: Nat, +bytes: Nat) -> IO(Unit):
  match rate:
    case 0n:
      IO.pure(Unit, Unit{})
    case _:
      do IO<Unit>:
        # kbps is kilobits/second, so ms = bytes * 8 / kbps.
        # bytes * 8000 / kbps treats the setting as bits/second and
        # sleeps about 1000x too long (a 15 Mbps cap becomes ~2 KB/s).
        +ms : U32 = U32.from_nat(Nat.div(Nat.mul(bytes, 8n), rate))
        z : Unit <- IO.sleep(ms)
        IO.pure(Unit, Unit{})

def eat_u32_z(z: Bool) -> Unit:
  match z:
    case True{}:
      Unit{}
    case False{}:
      Unit{}

def eat_u32(n: U32) -> Unit:
  eat_u32_z(U32.is_eq(n, 0))

def zip_unit(a: Unit, b: Unit) -> Unit:
  match a:
    case Unit{}:
      b

@unsafe def smb_fwd_send_go(+n: U32, smb: B.Smb, fid: List<&2, U32>, c: Socket, bs: List<&2, U32>, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, len: U32, +p: Pump, st: N.Hold) -> IO(Fwd):
  smb_fwd_send_z(U32.is_eq(n, 0), n, smb, fid, c, bs, off_lo, off_hi, rem_lo, rem_hi, len, p, st)

@unsafe def smb_fwd_send_z(empty: Bool, +n: U32, smb: B.Smb, fid: List<&2, U32>, c: Socket, bs: List<&2, U32>, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, len: U32, +p: Pump, st: N.Hold) -> IO(Fwd):
  match empty:
    case True{}:
      # A short body deadlocks the player, which is still waiting for
      # Content-Length. An empty large READ is the server refusing the
      # size: retry at 64 KiB. An empty 64 KiB READ closes both sockets
      # so the player reconnects instead of sitting in keep-alive.
      smb_fwd_empty(zip_unit(eat_u32(n), sink_bytes(bs)), len, smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p, st)
    case False{}:
      match p:
        case Pump{uri, +kbps, max_read, size_lo, size_hi, key, boost}:
          do IO<Fwd>:
            +p2 : Pump = Pump{uri, kbps, max_read, size_lo, size_hi, key, boost}
            t : Unit <- throttle_send(kbps, U32.to_nat(n))
            sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(c, bs)
            smb_fwd_sent(smb, fid, sent, off_lo, off_hi, rem_lo, rem_hi, n, p2, st)

@unsafe def smb_fwd_empty(u: Unit, +len: U32, smb: B.Smb, fid: List<&2, U32>, c: Socket, off_lo: U32, off_hi: U32, rem_lo: U32, rem_hi: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  match u:
    case Unit{}:
      smb_fwd_failed((0, "empty payload"), len, smb, fid, c, off_lo, off_hi, rem_lo, rem_hi, p, st)

@unsafe def smb_fwd_sent(smb: B.Smb, fid: List<&2, U32>, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, +off_lo: U32, +off_hi: U32, +rem_lo: U32, +rem_hi: U32, +len: U32, p: Pump, st: N.Hold) -> IO(Fwd):
  (c, r) = m
  match r:
    case Done{u}:
      smb_fwd_advance(smb, fid, c, U.u64_add(off_lo, off_hi, len, 0), U.u64_sub(rem_lo, rem_hi, len, 0), pump_grown(p), st)
    case Fail{e}:
      # The player closed the socket (seek or stop). Park the SMB
      # session; do not wait for another request on this socket.
      do IO<Fwd>:
        sess : Maybe<&1, B.Smb> <- smb_fwd_park(smb, fid, c)
        fwd_stop(sess)

@unsafe def smb_fwd_advance(smb: B.Smb, fid: List<&2, U32>, c: Socket, noff: U32 & U32, nrem: U32 & U32, p: Pump, st: N.Hold) -> IO(Fwd):
  (nlo, nhi) = noff
  (rlo, rhi) = nrem
  fwd_more(smb, fid, c, nlo, nhi, rlo, rhi, p, st)

# The player hung up mid-body. Close the file, keep the tree session.
@unsafe def smb_fwd_park(smb: B.Smb, fid: List<&2, U32>, c: Socket) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
    smb_fwd_parked(cl, c)

@unsafe def smb_fwd_parked(m: B.Smb & Result<&1, &1, U32 & String, Unit>, c: Socket) -> IO(Maybe<&1, B.Smb>):
  (smb, r) = m
  match r:
    case Done{u}:
      do IO<Maybe<&1, B.Smb>>:
        z : Unit <- Socket.close(c)
        sess_some(smb)
    case Fail{e}:
      do IO<Maybe<&1, B.Smb>>:
        z : Unit <- Socket.close(c)
        y : Unit <- B.smb_disconnect(smb)
        sess_none()

# Close the file and hand the live session back. The player opens a new
# HTTP connection for the next Range, so this socket will not see it.
@unsafe def smb_fwd_done(smb: B.Smb, fid: List<&2, U32>, c: Socket, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  # Keep the file handle open: on a keep-alive connection the next Range is
  # a seek of this same file, so only a new offset is needed (VLC's lseek).
  smb_fwd_handback(smb, fid, c, p, st)

def hand_eat(a: String, b: String, c: String) -> Unit:
  Bool.pick(Unit, String.is_empty(a ++ b ++ c), Unit{}, Unit{})

@unsafe def smb_fwd_handback(smb: B.Smb, fid: List<&2, U32>, c: Socket, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  smb_keep(smb, fid, c, p, st)

# Keep-alive stream loop: the next Range on this socket is a seek of the same
# file, so the SMB session and file handle stay open and only the byte window
# changes (VLC's smb2_lseek did the same locally).

def pump_uri(p: Pump) -> String:
  match p:
    case Pump{uri, kbps, max_read, size_lo, size_hi, key, boost}:
      uri

@unsafe def smb_keep(smb: B.Smb, fid: List<&2, U32>, +c: Socket, +p: Pump, +st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    nxt : Socket & List<&2, U32> <- H.read_head_go(c, Nil{}, 16n, False{}, 0n, 0n)
    smb_keep_got(smb, fid, nxt, p, st)

@unsafe def smb_keep_got(smb: B.Smb, fid: List<&2, U32>, m: Socket & List<&2, U32>, +p: Pump, +st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  (c, raw) = m
  smb_keep_req(smb, fid, c, A.parse_req(raw), p, st)

@unsafe def smb_keep_req(smb: B.Smb, fid: List<&2, U32>, c: Socket, req: A.Req, +p: Pump, +st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  match req:
    case A.Q{method, path, query, body, head}:
      +uri2 : String = A.param(query, body, "uri", "")
      +same : Bool = String.eq(pump_uri(p), uri2)
      smb_keep_stream(same, smb, fid, c, head, p, st)

@unsafe def smb_keep_closed(m: B.Smb & Result<&1, &1, U32 & String, Unit>, c: Socket) -> IO(Maybe<&1, B.Smb>):
  (smb, r) = m
  do IO<Maybe<&1, B.Smb>>:
    # The client walked away (seek on a new connection). Hand the live
    # session back to the hub; it must NOT be disconnected here or the new
    # connection reusing it gets WSAECONNRESET.
    z : Unit <- Socket.close(c)
    sess_some(smb)

@unsafe def smb_keep_close(smb: B.Smb, fid: List<&2, U32>, c: Socket) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
    smb_keep_closed(cl, c)

@unsafe def smb_keep_head(smb: B.Smb, fid: List<&2, U32>, c: Socket, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, +w: N.Win, p: Pump, st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  (c2, r) = m
  match r:
    case Done{u}:
      wmatch(w, smb, fid, c2, p, st)
    case Fail{e}:
      smb_keep_close(smb, fid, c2)

@unsafe def smb_keep_stream(same: Bool, smb: B.Smb, fid: List<&2, U32>, +c: Socket, head: String, +p: Pump, +st: N.Hold) -> IO(Maybe<&1, B.Smb>):
  match same:
    case False{}:
      smb_keep_close(smb, fid, c)
    case True{}:
      match p:
        case Pump{uri, kbps, max_read, size_lo, size_hi, key, boost}:
          do IO<Maybe<&1, B.Smb>>:
            +rng : N.Rng = N.head_rng(head)
            +w : N.Win = cap_win(N.resolve_range(rng, size_lo, size_hi), 4194304)
            +hd : String = stream_head(resolve_status(rng), content_type(N.name_of(uri)), w, size_lo, size_hi, is_partial(rng), True{})
            sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- send_head(c, hd)
            smb_keep_head(smb, fid, c, sent, w, p, st)
@unsafe def smb_stream_err(s: Socket, smb: B.Smb, e: Err()) -> IO(Maybe<&1, B.Smb>):
  do IO<Maybe<&1, B.Smb>>:
    y : Unit <- B.smb_disconnect(smb)
    z : Unit <- stream_err(s, e)
    sess_none()

def stream_err(s: Socket, e: Err()) -> IO(Unit):
  (code, msg) = e
  H.send_and_close(s, H.reply_text(H.R{502, "application/json", A.json_err(msg)}, ""))

# --- FTP stream chain

@unsafe def ftp_stream_sh(s: Socket, +host: String, path: String, user: String, pass: String, uri: String, head: String) -> IO(Unit):
  do IO<Unit>:
    conn : Result<&1, &1, U32 & String, F.Ftp> <- F.ftp_connect(host_name(host), host_port(host, 21), user, pass)
    ftp_stream_conn(s, conn, path, uri, head)

@unsafe def ftp_stream_conn(s: Socket, conn: Result<&1, &1, U32 & String, F.Ftp>, +path: String, uri: String, head: String) -> IO(Unit):
  match conn:
    case Done{ftp}:
      do IO<Unit>:
        sz : F.Ftp & Result<&1, &1, U32 & String, U32> <- F.ftp_size(ftp, path)
        ftp_stream_size(s, sz, path, uri, head)
    case Fail{e}:
      stream_err(s, e)

@unsafe def ftp_stream_size(+s: Socket, m: F.Ftp & Result<&1, &1, U32 & String, U32>, path: String, uri: String, head: String) -> IO(Unit):
  (ftp, r) = m
  match r:
    case Done{+size}:
      do IO<Unit>:
        +rng : N.Rng = N.head_rng(head)
        +w : N.Win = N.resolve_range(rng, size, 0)
        +start : U32 = win_start_lo(w)
        +hd : String = stream_head(resolve_status(rng), content_type(N.name_of(uri)), w, size, 0, is_partial(rng), False{})
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- send_head(s, hd)
        ftp_stream_head_sent(s, sent, ftp, path, start)
    case Fail{e}:
      do IO<Unit>:
        F.ftp_quit(ftp)
        stream_err(s, e)

@unsafe def ftp_stream_head_sent(s: Socket, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, ftp: F.Ftp, path: String, start: U32) -> IO(Unit):
  (c, r) = m
  match r:
    case Done{u}:
      do IO<Unit>:
        st : F.Ftp & Result<&1, &1, U32 & String, Unit> <- F.ftp_stream(ftp, path, start, c)
        ftp_stream_done(st)
    case Fail{e}:
      do IO<Unit>:
        F.ftp_quit(ftp)
        IO.pure(Unit, Unit{})

@unsafe def ftp_stream_done(m: F.Ftp & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (ftp, r) = m
  F.ftp_quit(ftp)

# --- WebDAV stream chain

@unsafe def dav_stream_sh(s: Socket, +host: String, +path: String, +user: String, +pass: String, uri: String, head: String) -> IO(Unit):
  do IO<Unit>:
    +h : String = host_name(host)
    +p : U32 = host_port(host, 80)
    sz : Result<&1, &1, U32 & String, U32> <- D.dav_size(h, p, user, pass, dav_path(path))
    dav_stream_size(s, sz, h, p, path, user, pass, uri, head)

@unsafe def dav_stream_size(+s: Socket, sz: Result<&1, &1, U32 & String, U32>, host: String, port: U32, path: String, user: String, pass: String, uri: String, head: String) -> IO(Unit):
  match sz:
    case Done{+size}:
      do IO<Unit>:
        +rng : N.Rng = N.head_rng(head)
        +w : N.Win = N.resolve_range(rng, size, 0)
        +start : U32 = win_start_lo(w)
        +hd : String = stream_head(resolve_status(rng), content_type(N.name_of(uri)), w, size, 0, is_partial(rng), False{})
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- send_head(s, hd)
        dav_stream_head_sent(s, sent, host, port, path, user, pass, start)
    case Fail{e}:
      stream_err(s, e)

@unsafe def dav_stream_head_sent(s: Socket, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, host: String, port: U32, path: String, user: String, pass: String, start: U32) -> IO(Unit):
  (c, r) = m
  match r:
    case Done{u}:
      do IO<Unit>:
        st : Result<&1, &1, U32 & String, Unit> <- D.dav_stream(host, port, user, pass, dav_path(path), start, c)
        IO.pure(Unit, Unit{})
    case Fail{e}:
      IO.pure(Unit, Unit{})

# ---------------------------------------------------------------- raw

@unsafe def raw_uri(s: Socket, data: String, uri: String, jobs: Chan(Job)) -> IO(Unit):
  stream_uri(s, data, uri, "", jobs)