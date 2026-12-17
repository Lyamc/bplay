# In-process network & browse commands for the Bend engine (Phase 3/4.2).
#
# Handles:
#   browse\t<uri>                                    SMB2 / FTP / WebDAV browse
#   subtitles\t<uri>                                 sibling subtitle listing
#   smbinfo\t<uri>                                   resolve share credentials
#   shares.test\t<scheme>\t<host>\t<share>\t<path>\t<user>\t<pass>\t<domain>
#   discover                                         LAN NetBIOS host discovery
#   probe\t<uri>                                     diagnose stream load errors
import Base
import ./store.bend as S
import ./ftp.bend as F
import ./dav.bend as D
import ./discovery.bend as Dsc
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ../vendor/networking/bnet/bnet_smb/smb.bend as B

def Entries() -> Type:
  Result<&1, &1, U32 & String, List<&2, N.Entry>>

def head(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}: ""
    case h <> _: h

def nth(xs: List<&2, String>, i: Nat, d: String) -> String:
  Maybe.default(&2, String, List.get(&2, String, xs, i), d)

def host_name(host: String) -> String:
  head(String.split(host, ':'))

def port_pick(parts: List<&2, String>, default: U32) -> U32:
  match parts:
    case Nil{}: default
    case _ <> Nil{}: default
    case _ <> p <> _: U.parse_u32(p)

def host_port(host: String, default: U32) -> U32:
  port_pick(String.split(host, ':'), default)

def dav_path(+path: String) -> String:
  Bool.pick(String, String.eq(path, ""), "/", String.append("/", path))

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

def err_json(msg: String) -> String:
  "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"

def ok_entries_json(uri: String, xs: List<&2, N.Entry>) -> String:
  "{\"ok\":true,\"uri\":" ++ U.json_str(uri) ++ ",\"entries\":[" ++ N.entries_json(xs) ++ "]}"

def ok_subs_json(uri: String, xs: List<&2, N.Entry>) -> String:
  "{\"ok\":true,\"uri\":" ++ U.json_str(uri) ++ ",\"subs\":[" ++ N.entries_json(xs) ++ "]}"

def fail_entries(msg: String) -> IO(Entries()):
  IO.pure(Entries(), Fail{(1, msg)})

# ---------------------------------------------------------------- SMB2 browse

@unsafe def smb_close_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>, ds: List<&2, B.Dent>, uri: String) -> IO(Entries()):
  (smb, r) = m
  do IO<Entries()>:
    B.smb_disconnect(smb)
    IO.pure(Entries(), Done{N.sort_entries(entries_of(ds, uri))})

@unsafe def smb_query_done(m: B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>>, fid: List<&2, U32>, uri: String) -> IO(Entries()):
  (smb, r) = m
  match r:
    case Done{ds}:
      do IO<Entries()>:
        cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
        smb_close_done(cl, ds, uri)
    case Fail{e}:
      do IO<Entries()>:
        B.smb_disconnect(smb)
        IO.pure(Entries(), Fail{e})

@unsafe def smb_create_done(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, uri: String) -> IO(Entries()):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, size_lo, size_hi, attrs}:
          do IO<Entries()>:
            q : B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>> <- B.smb_query_loop(smb, fid, Nil{})
            smb_query_done(q, fid, uri)
    case Fail{e}:
      do IO<Entries()>:
        B.smb_disconnect(smb)
        IO.pure(Entries(), Fail{e})

@unsafe def smb_tree_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>, path: String, uri: String) -> IO(Entries()):
  (smb, r) = m
  match r:
    case Done{u}:
      do IO<Entries()>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, True{})
        smb_create_done(cr, uri)
    case Fail{e}:
      do IO<Entries()>:
        B.smb_disconnect(smb)
        IO.pure(Entries(), Fail{e})

@unsafe def smb_conn_done(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, share: String, path: String, uri: String) -> IO(Entries()):
  match conn:
    case Done{smb}:
      do IO<Entries()>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        smb_tree_done(tr, path, uri)
    case Fail{e}:
      IO.pure(Entries(), Fail{e})

@unsafe def smb_browse(+host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  do IO<Entries()>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    smb_conn_done(conn, h, share, path, uri)

# ---------------------------------------------------------------- FTP browse

@unsafe def ftp_list_done(m: F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>) -> IO(Entries()):
  (ftp, r) = m
  match r:
    case Done{xs}:
      do IO<Entries()>:
        F.ftp_quit(ftp)
        IO.pure(Entries(), Done{xs})
    case Fail{e}:
      do IO<Entries()>:
        F.ftp_quit(ftp)
        IO.pure(Entries(), Fail{e})

@unsafe def ftp_conn_done(conn: Result<&1, &1, U32 & String, F.Ftp>, path: String, uri: String) -> IO(Entries()):
  match conn:
    case Done{ftp}:
      do IO<Entries()>:
        ls : F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>> <- F.ftp_list(ftp, path, uri)
        ftp_list_done(ls)
    case Fail{e}:
      IO.pure(Entries(), Fail{e})

@unsafe def ftp_browse(+host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  do IO<Entries()>:
    conn : Result<&1, &1, U32 & String, F.Ftp> <- F.ftp_connect(host_name(host), host_port(host, 21), user, pass)
    ftp_conn_done(conn, path, uri)

# ---------------------------------------------------------------- WebDAV browse

@unsafe def dav_browse(+host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  D.dav_browse(host_name(host), host_port(host, 80), user, pass, dav_path(path), uri)

# ---------------------------------------------------------------- scheme dispatch

@unsafe def browse_dav(hit: Bool, scheme: String, host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  match hit:
    case True{}:
      dav_browse(host, path, user, pass, uri)
    case False{}:
      fail_entries("unsupported scheme: " ++ scheme)

@unsafe def browse_ftp(hit: Bool, +scheme: String, host: String, path: String, user: String, pass: String, uri: String) -> IO(Entries()):
  match hit:
    case True{}:
      ftp_browse(host, path, user, pass, uri)
    case False{}:
      browse_dav(String.eq(scheme, "http"), scheme, host, path, user, pass, uri)

@unsafe def browse_smb(hit: Bool, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  match hit:
    case True{}:
      smb_browse(host, share, path, user, pass, domain, uri)
    case False{}:
      browse_ftp(String.eq(scheme, "ftp"), scheme, host, path, user, pass, uri)

@unsafe def browse_by_scheme(+scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  browse_smb(String.eq(scheme, "smb"), scheme, host, share, path, user, pass, domain, uri)

@unsafe def share_safe(rejected: Bool, scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, uri: String) -> IO(Entries()):
  match rejected:
    case True{}:
      fail_entries("path not allowed")
    case False{}:
      browse_by_scheme(scheme, host, share, path, user, pass, domain, uri)

def is_rejected(+s: String) -> Bool:
  String.contains(s, "PATH_REJECTED__")

@unsafe def share_found(sh: Maybe<&2, S.Share>, uri: String, path: String) -> IO(Entries()):
  match sh:
    case None{}:
      fail_entries("unknown share")
    case Some{s}:
      match s:
        case S.S{_, _, scheme, host, share, root, user, pass, domain, _}:
          +safe : String = U.safe_join(root, path)
          share_safe(is_rejected(safe), scheme, host, share, safe, user, pass, domain, uri)

@unsafe def scheme_supported(ok: Bool, xs: List<&2, S.Share>, uri: String, id: String, path: String) -> IO(Entries()):
  match ok:
    case True{}:
      share_found(S.find_share(xs, id), uri, path)
    case False{}:
      fail_entries("unsupported scheme")

@unsafe def browse_entries(xs: List<&2, S.Share>, +uri: String) -> IO(Entries()):
  browse_entries_p(xs, uri, N.parse_uri(uri))

@unsafe def browse_entries_p(xs: List<&2, S.Share>, uri: String, p: N.Uri) -> IO(Entries()):
  match p:
    case N.U{+scheme, id, path}:
      +ok : Bool = Bool.or(String.eq(scheme, "smb"), Bool.or(String.eq(scheme, "ftp"), String.eq(scheme, "http")))
      scheme_supported(ok, xs, uri, id, path)

def entries_respond(uri: String, r: Entries()) -> IO(String):
  match r:
    case Done{xs}:
      IO.pure(String, ok_entries_json(uri, xs))
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def h_browse(xs: List<&2, S.Share>, +uri: String) -> IO(String):
  do IO<String>:
    r : Entries() <- browse_entries(xs, uri)
    entries_respond(uri, r)

# ---------------------------------------------------------------- subtitles

def subs_respond(uri: String, mbase: String, r: Entries()) -> IO(String):
  match r:
    case Done{xs}:
      IO.pure(String, ok_subs_json(uri, N.subs_filter(mbase, xs)))
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def h_subtitles(xs: List<&2, S.Share>, +uri: String) -> IO(String):
  do IO<String>:
    r : Entries() <- browse_entries(xs, N.parent_uri(uri))
    subs_respond(uri, N.media_base(uri), r)

# ---------------------------------------------------------------- smbinfo

def smbinfo_joined(rejected: Bool, scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(String):
  match rejected:
    case True{}:
      IO.pure(String, err_json("path not allowed"))
    case False{}:
      IO.pure(String,
        "{\"ok\":true,\"scheme\":" ++ U.json_str(scheme) ++
        ",\"host\":" ++ U.json_str(host) ++
        ",\"share\":" ++ U.json_str(share) ++
        ",\"path\":" ++ U.json_str(path) ++
        ",\"user\":" ++ U.json_str(user) ++
        ",\"pass\":" ++ U.json_str(pass) ++
        ",\"domain\":" ++ U.json_str(domain) ++ "}")

def smbinfo_found(sh: Maybe<&2, S.Share>, path: String) -> IO(String):
  match sh:
    case None{}:
      IO.pure(String, err_json("unknown share"))
    case Some{s}:
      match s:
        case S.S{_, _, scheme, host, share, root, user, pass, domain, _}:
          +safe : String = U.safe_join(root, path)
          smbinfo_joined(is_rejected(safe), scheme, host, share, safe, user, pass, domain)

@unsafe def h_smbinfo_p(xs: List<&2, S.Share>, p: N.Uri) -> IO(String):
  match p:
    case N.U{_, id, path}:
      smbinfo_found(S.find_share(xs, id), path)

@unsafe def h_smbinfo(xs: List<&2, S.Share>, +uri: String) -> IO(String):
  h_smbinfo_p(xs, N.parse_uri(uri))

# ---------------------------------------------------------------- shares.test

def test_count(label: String, r: Entries()) -> IO(String):
  match r:
    case Done{xs}:
      IO.pure(String, "{\"ok\":true,\"detail\":" ++ U.json_str(label ++ " reachable; " ++ Nat.show(List.length(&2, N.Entry, xs)) ++ " entries at the root") ++ "}")
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

def test_smb_ipc_respond(r: Result<&1, &1, U32 & String, Unit>) -> IO(String):
  match r:
    case Done{u}:
      IO.pure(String, "{\"ok\":true,\"detail\":\"SMB server reachable; credentials accepted\"}")
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def test_smb_ipc_tree(m: B.Smb & Result<&1, &1, U32 & String, Unit>) -> IO(String):
  (smb, r) = m
  do IO<String>:
    B.smb_disconnect(smb)
    test_smb_ipc_respond(r)

@unsafe def test_smb_ipc_conn(conn: Result<&1, &1, U32 & String, B.Smb>, host: String) -> IO(String):
  match conn:
    case Done{smb}:
      do IO<String>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, "IPC$")
        test_smb_ipc_tree(tr)
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def test_smb_ipc(+host: String, user: String, pass: String, domain: String) -> IO(String):
  do IO<String>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    test_smb_ipc_conn(conn, h)

@unsafe def test_smb_go(no_share: Bool, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(String):
  match no_share:
    case True{}:
      test_smb_ipc(host, user, pass, domain)
    case False{}:
      do IO<String>:
        r : Entries() <- smb_browse(host, share, path, user, pass, domain, "smb://test")
        test_count("SMB share", r)

@unsafe def test_dav_go(hit: Bool, scheme: String, host: String, path: String, user: String, pass: String) -> IO(String):
  match hit:
    case True{}:
      do IO<String>:
        r : Entries() <- dav_browse(host, path, user, pass, "http://test")
        test_count("WebDAV server", r)
    case False{}:
      IO.pure(String, err_json("unsupported scheme: " ++ scheme))

@unsafe def test_ftp_go(hit: Bool, +scheme: String, host: String, path: String, user: String, pass: String) -> IO(String):
  match hit:
    case True{}:
      do IO<String>:
        r : Entries() <- ftp_browse(host, path, user, pass, "ftp://test")
        test_count("FTP server", r)
    case False{}:
      test_dav_go(String.eq(scheme, "http"), scheme, host, path, user, pass)

@unsafe def test_smb_pick(hit: Bool, +scheme: String, host: String, +share: String, path: String, user: String, pass: String, domain: String) -> IO(String):
  match hit:
    case True{}:
      test_smb_go(String.is_empty(share), host, share, path, user, pass, domain)
    case False{}:
      test_ftp_go(String.eq(scheme, "ftp"), scheme, host, path, user, pass)

@unsafe def h_share_test(+rest: String) -> IO(String):
  +fs : List<&2, String> = String.split(rest, '\t')
  +scheme : String = nth(fs, 0n, "smb")
  +host : String = nth(fs, 1n, "")
  +share : String = nth(fs, 2n, "")
  +path : String = nth(fs, 3n, "")
  +user : String = nth(fs, 4n, "")
  +pass : String = nth(fs, 5n, "")
  +domain : String = nth(fs, 6n, "")
  test_smb_pick(String.eq(scheme, "smb"), scheme, host, share, path, user, pass, domain)

# ---------------------------------------------------------------- discover & probe

def to_disc(h: N.Host) -> Dsc.Host:
  match h:
    case N.H{name, ip, kind}:
      Dsc.H{name, ip, kind}

def to_disc_acc(+xs: List<&2, N.Host>, +acc: List<&2, Dsc.Host>) -> List<&2, Dsc.Host>:
  match xs:
    case Nil{}:
      List.reverse(&2, Dsc.Host, acc)
    case h <> t:
      to_disc_acc(t, to_disc(h) <> acc)

def from_disc(h: Dsc.Host) -> N.Host:
  match h:
    case Dsc.H{name, addr, kind}:
      N.H{name, addr, kind}

def from_disc_acc(+xs: List<&2, Dsc.Host>, +acc: List<&2, N.Host>) -> List<&2, N.Host>:
  match xs:
    case Nil{}:
      List.reverse(&2, N.Host, acc)
    case h <> t:
      from_disc_acc(t, from_disc(h) <> acc)

def h_discover() -> IO(String):
  do IO<String>:
    hosts : List<&2, N.Host> <- N.discover_hosts()
    +uniq : List<&2, Dsc.Host> = Dsc.sort(Dsc.merge(to_disc_acc(hosts, Nil{})))
    IO.pure(String, "{\"ok\":true,\"hosts\":[" ++ N.hosts_json(from_disc_acc(uniq, Nil{})) ++ "]}")

def probe_respond(r: Entries()) -> IO(String):
  match r:
    case Done{_}:
      IO.pure(String, "{\"ok\":true,\"detail\":\"reachable\"}")
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def h_probe(xs: List<&2, S.Share>, +uri: String) -> IO(String):
  do IO<String>:
    r : Entries() <- browse_entries(xs, N.parent_uri(uri))
    probe_respond(r)

# ---------------------------------------------------------------- read.text (sidecar .lrc)

def BytesRes() -> Type:
  Result<&1, &1, U32 & String, List<&2, U32>>

@unsafe def smb_read_close_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>, bs: List<&2, U32>) -> IO(BytesRes()):
  (smb, r) = m
  do IO<BytesRes()>:
    B.smb_disconnect(smb)
    IO.pure(BytesRes(), Done{bs})

@unsafe def smb_read_got(m: B.RdRes(), fid: List<&2, U32>) -> IO(BytesRes()):
  (smb, r) = m
  match r:
    case Done{p}:
      (st, bs) = p
      do IO<BytesRes()>:
        cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
        smb_read_close_done(cl, bs)
    case Fail{e}:
      do IO<BytesRes()>:
        B.smb_disconnect(smb)
        IO.pure(BytesRes(), Fail{e})

@unsafe def smb_read_open_done(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>) -> IO(BytesRes()):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, _, _, _}:
          do IO<BytesRes()>:
            rd : B.RdRes() <- B.smb_read(smb, fid, 0, 0, 65536)
            smb_read_got(rd, fid)
    case Fail{e}:
      do IO<BytesRes()>:
        B.smb_disconnect(smb)
        IO.pure(BytesRes(), Fail{e})

@unsafe def smb_read_tree_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>, path: String) -> IO(BytesRes()):
  (smb, r) = m
  match r:
    case Done{_}:
      do IO<BytesRes()>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, False{})
        smb_read_open_done(cr)
    case Fail{e}:
      do IO<BytesRes()>:
        B.smb_disconnect(smb)
        IO.pure(BytesRes(), Fail{e})

@unsafe def smb_read_conn_done(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, share: String, path: String) -> IO(BytesRes()):
  match conn:
    case Done{smb}:
      do IO<BytesRes()>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        smb_read_tree_done(tr, path)
    case Fail{e}:
      IO.pure(BytesRes(), Fail{e})

@unsafe def smb_read_text(+host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(BytesRes()):
  do IO<BytesRes()>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    smb_read_conn_done(conn, h, share, path)

@unsafe def ftp_read_done(m: F.Ftp & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(BytesRes()):
  (ftp, r) = m
  do IO<BytesRes()>:
    F.ftp_quit(ftp)
    IO.pure(BytesRes(), r)

@unsafe def ftp_read_conn_done(conn: Result<&1, &1, U32 & String, F.Ftp>, path: String) -> IO(BytesRes()):
  match conn:
    case Done{ftp}:
      do IO<BytesRes()>:
        rd : F.Ftp & Result<&1, &1, U32 & String, List<&2, U32>> <- F.ftp_read_bytes(ftp, path)
        ftp_read_done(rd)
    case Fail{e}:
      IO.pure(BytesRes(), Fail{e})

@unsafe def ftp_read_text(+host: String, path: String, user: String, pass: String) -> IO(BytesRes()):
  do IO<BytesRes()>:
    conn : Result<&1, &1, U32 & String, F.Ftp> <- F.ftp_connect(host_name(host), host_port(host, 21), user, pass)
    ftp_read_conn_done(conn, path)

@unsafe def read_dav(hit: Bool, scheme: String, +host: String, path: String, user: String, pass: String) -> IO(BytesRes()):
  match hit:
    case True{}:
      D.dav_read_bytes(host_name(host), host_port(host, 80), user, pass, dav_path(path))
    case False{}:
      IO.pure(BytesRes(), Fail{(1, "unsupported scheme: " ++ scheme)})

@unsafe def read_ftp(hit: Bool, +scheme: String, host: String, path: String, user: String, pass: String) -> IO(BytesRes()):
  match hit:
    case True{}:
      ftp_read_text(host, path, user, pass)
    case False{}:
      read_dav(String.eq(scheme, "http"), scheme, host, path, user, pass)

@unsafe def read_smb(hit: Bool, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(BytesRes()):
  match hit:
    case True{}:
      smb_read_text(host, share, path, user, pass, domain)
    case False{}:
      read_ftp(String.eq(scheme, "ftp"), scheme, host, path, user, pass)

@unsafe def read_safe(rejected: Bool, +scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String) -> IO(BytesRes()):
  match rejected:
    case True{}:
      IO.pure(BytesRes(), Fail{(1, "path not allowed")})
    case False{}:
      read_smb(String.eq(scheme, "smb"), scheme, host, share, path, user, pass, domain)

@unsafe def read_found(sh: Maybe<&2, S.Share>, path: String) -> IO(BytesRes()):
  match sh:
    case None{}:
      IO.pure(BytesRes(), Fail{(1, "unknown share")})
    case Some{s}:
      match s:
        case S.S{_, _, scheme, host, share, root, user, pass, domain, _}:
          +safe : String = U.safe_join(root, path)
          read_safe(is_rejected(safe), scheme, host, share, safe, user, pass, domain)

@unsafe def read_scheme_ok(ok: Bool, xs: List<&2, S.Share>, id: String, path: String) -> IO(BytesRes()):
  match ok:
    case True{}:
      read_found(S.find_share(xs, id), path)
    case False{}:
      IO.pure(BytesRes(), Fail{(1, "unsupported scheme")})

@unsafe def read_respond(r: BytesRes()) -> IO(String):
  match r:
    case Done{bs}:
      IO.pure(String, "{\"ok\":true,\"text\":" ++ U.json_str(U.str(bs)) ++ "}")
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def h_read_text_p(xs: List<&2, S.Share>, p: N.Uri) -> IO(String):
  match p:
    case N.U{+scheme, id, path}:
      +ok : Bool = Bool.or(String.eq(scheme, "smb"), Bool.or(String.eq(scheme, "ftp"), String.eq(scheme, "http")))
      do IO<String>:
        r : BytesRes() <- read_scheme_ok(ok, xs, id, path)
        read_respond(r)

@unsafe def h_read_text(xs: List<&2, S.Share>, +uri: String) -> IO(String):
  h_read_text_p(xs, N.parse_uri(uri))

# ---------------------------------------------------------------- browse.batch (single-connection multi-folder browse)

type BatchReq is Data:
  BR{uri: String, path: String, err: String}

def batch_item_ok(uri: String, xs: List<&2, N.Entry>) -> String:
  "{\"uri\":" ++ U.json_str(uri) ++ ",\"ok\":true,\"entries\":[" ++ N.entries_json(xs) ++ "]}"

def batch_item_err(uri: String, msg: String) -> String:
  "{\"uri\":" ++ U.json_str(uri) ++ ",\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"

def batch_join(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      h
    case h <> t:
      h ++ "," ++ batch_join(t)

def batch_resp(share_id: String, items: List<&2, String>) -> String:
  "{\"ok\":true,\"shareId\":" ++ U.json_str(share_id) ++ ",\"results\":[" ++ batch_join(items) ++ "]}"

def mk_batch_one(+uri: String, p: N.Uri, +share_id: String, +root: String) -> BatchReq:
  match p:
    case N.U{_, +id, +path}:
      +safe : String = U.safe_join(root, path)
      Bool.pick(BatchReq, String.eq(id, share_id),
        Bool.pick(BatchReq, is_rejected(safe),
          BR{uri, "", "path not allowed"},
          BR{uri, safe, ""}),
        BR{uri, "", "different share in batch"})

def mk_batch_reqs(uris: List<&2, String>, +share_id: String, +root: String) -> List<&2, BatchReq>:
  match uris:
    case Nil{}:
      Nil{}
    case +u <> t:
      +rest : List<&2, BatchReq> = mk_batch_reqs(t, share_id, root)
      Bool.pick(List<&2, BatchReq>, String.is_empty(u),
        rest,
        mk_batch_one(u, N.parse_uri(u), share_id, root) <> rest)

@unsafe def smb_batch_after_close(m: B.Smb & Result<&1, &1, U32 & String, Unit>, item: String, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(B.Smb & List<&2, String>):
  (smb, _) = m
  smb_batch_loop(smb, rest, item <> acc)

@unsafe def smb_batch_query_done(m: B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>>, fid: List<&2, U32>, +uri: String, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(B.Smb & List<&2, String>):
  (smb, r) = m
  match r:
    case Done{ds}:
      do IO<B.Smb & List<&2, String>>:
        cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
        smb_batch_after_close(cl, batch_item_ok(uri, N.sort_entries(entries_of(ds, uri))), rest, acc)
    case Fail{e}:
      do IO<B.Smb & List<&2, String>>:
        cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
        smb_batch_after_close(cl, batch_item_err(uri, err_of(e)), rest, acc)

@unsafe def smb_batch_create_done(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, +uri: String, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(B.Smb & List<&2, String>):
  (smb, r) = m
  match r:
    case Done{f}:
      match f:
        case B.F{+fid, _, _, _}:
          do IO<B.Smb & List<&2, String>>:
            q : B.Smb & Result<&1, &1, U32 & String, List<&2, B.Dent>> <- B.smb_query_loop(smb, fid, Nil{})
            smb_batch_query_done(q, fid, uri, rest, acc)
    case Fail{e}:
      smb_batch_loop(smb, rest, batch_item_err(uri, err_of(e)) <> acc)

@unsafe def smb_batch_step(smb: B.Smb, +uri: String, path: String, err: String, ok: Bool, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(B.Smb & List<&2, String>):
  match ok:
    case False{}:
      smb_batch_loop(smb, rest, batch_item_err(uri, err) <> acc)
    case True{}:
      do IO<B.Smb & List<&2, String>>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, True{})
        smb_batch_create_done(cr, uri, rest, acc)

@unsafe def smb_batch_loop(smb: B.Smb, reqs: List<&2, BatchReq>, acc: List<&2, String>) -> IO(B.Smb & List<&2, String>):
  match reqs:
    case Nil{}:
      IO.pure(B.Smb & List<&2, String>, (smb, List.reverse(&2, String, acc)))
    case BR{+uri, path, +err} <> rest:
      smb_batch_step(smb, uri, path, err, String.is_empty(err), rest, acc)

@unsafe def smb_batch_finish(m: B.Smb & List<&2, String>, share_id: String) -> IO(String):
  (smb, items) = m
  do IO<String>:
    B.smb_disconnect(smb)
    IO.pure(String, batch_resp(share_id, items))

@unsafe def smb_batch_tree_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  (smb, r) = m
  match r:
    case Done{_}:
      do IO<String>:
        res : B.Smb & List<&2, String> <- smb_batch_loop(smb, reqs, Nil{})
        smb_batch_finish(res, share_id)
    case Fail{e}:
      do IO<String>:
        B.smb_disconnect(smb)
        IO.pure(String, err_json(err_of(e)))

@unsafe def smb_batch_conn_done(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, share: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  match conn:
    case Done{smb}:
      do IO<String>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        smb_batch_tree_done(tr, reqs, share_id)
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def smb_browse_batch(+host: String, share: String, user: String, pass: String, domain: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  do IO<String>:
    +h : String = host_name(host)
    +port : U32 = host_port(host, 445)
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(h, port, user, pass, domain)
    smb_batch_conn_done(conn, h, share, reqs, share_id)

@unsafe def ftp_batch_list_done(m: F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>, +uri: String, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(F.Ftp & List<&2, String>):
  (ftp, r) = m
  match r:
    case Done{xs}:
      ftp_batch_loop(ftp, rest, batch_item_ok(uri, xs) <> acc)
    case Fail{e}:
      ftp_batch_loop(ftp, rest, batch_item_err(uri, err_of(e)) <> acc)

@unsafe def ftp_batch_step(ftp: F.Ftp, +uri: String, path: String, err: String, ok: Bool, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(F.Ftp & List<&2, String>):
  match ok:
    case False{}:
      ftp_batch_loop(ftp, rest, batch_item_err(uri, err) <> acc)
    case True{}:
      do IO<F.Ftp & List<&2, String>>:
        ls : F.Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>> <- F.ftp_list(ftp, path, uri)
        ftp_batch_list_done(ls, uri, rest, acc)

@unsafe def ftp_batch_loop(ftp: F.Ftp, reqs: List<&2, BatchReq>, acc: List<&2, String>) -> IO(F.Ftp & List<&2, String>):
  match reqs:
    case Nil{}:
      IO.pure(F.Ftp & List<&2, String>, (ftp, List.reverse(&2, String, acc)))
    case BR{+uri, path, +err} <> rest:
      ftp_batch_step(ftp, uri, path, err, String.is_empty(err), rest, acc)

@unsafe def ftp_batch_finish(m: F.Ftp & List<&2, String>, share_id: String) -> IO(String):
  (ftp, items) = m
  do IO<String>:
    F.ftp_quit(ftp)
    IO.pure(String, batch_resp(share_id, items))

@unsafe def ftp_batch_conn_done(conn: Result<&1, &1, U32 & String, F.Ftp>, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  match conn:
    case Done{ftp}:
      do IO<String>:
        res : F.Ftp & List<&2, String> <- ftp_batch_loop(ftp, reqs, Nil{})
        ftp_batch_finish(res, share_id)
    case Fail{e}:
      IO.pure(String, err_json(err_of(e)))

@unsafe def ftp_browse_batch(+host: String, user: String, pass: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  do IO<String>:
    conn : Result<&1, &1, U32 & String, F.Ftp> <- F.ftp_connect(host_name(host), host_port(host, 21), user, pass)
    ftp_batch_conn_done(conn, reqs, share_id)

@unsafe def dav_batch_got(r: Entries(), +uri: String, +host: String, +user: String, +pass: String, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(List<&2, String>):
  match r:
    case Done{xs}:
      dav_batch_loop(host, user, pass, rest, batch_item_ok(uri, xs) <> acc)
    case Fail{e}:
      dav_batch_loop(host, user, pass, rest, batch_item_err(uri, err_of(e)) <> acc)

@unsafe def dav_batch_step(+host: String, +user: String, +pass: String, +uri: String, path: String, err: String, ok: Bool, rest: List<&2, BatchReq>, acc: List<&2, String>) -> IO(List<&2, String>):
  match ok:
    case False{}:
      dav_batch_loop(host, user, pass, rest, batch_item_err(uri, err) <> acc)
    case True{}:
      do IO<List<&2, String>>:
        r : Entries() <- dav_browse(host, path, user, pass, uri)
        dav_batch_got(r, uri, host, user, pass, rest, acc)

@unsafe def dav_batch_loop(+host: String, +user: String, +pass: String, reqs: List<&2, BatchReq>, acc: List<&2, String>) -> IO(List<&2, String>):
  match reqs:
    case Nil{}:
      IO.pure(List<&2, String>, List.reverse(&2, String, acc))
    case BR{+uri, path, +err} <> rest:
      dav_batch_step(host, user, pass, uri, path, err, String.is_empty(err), rest, acc)

@unsafe def dav_browse_batch(+host: String, +user: String, +pass: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  do IO<String>:
    items : List<&2, String> <- dav_batch_loop(host, user, pass, reqs, Nil{})
    IO.pure(String, batch_resp(share_id, items))

@unsafe def batch_by_dav(hit: Bool, scheme: String, host: String, user: String, pass: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  match hit:
    case True{}:
      dav_browse_batch(host, user, pass, reqs, share_id)
    case False{}:
      IO.pure(String, err_json("unsupported scheme: " ++ scheme))

@unsafe def batch_by_ftp(hit: Bool, +scheme: String, host: String, user: String, pass: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  match hit:
    case True{}:
      ftp_browse_batch(host, user, pass, reqs, share_id)
    case False{}:
      batch_by_dav(String.eq(scheme, "http"), scheme, host, user, pass, reqs, share_id)

@unsafe def batch_by_smb(hit: Bool, +scheme: String, host: String, share: String, user: String, pass: String, domain: String, reqs: List<&2, BatchReq>, share_id: String) -> IO(String):
  match hit:
    case True{}:
      smb_browse_batch(host, share, user, pass, domain, reqs, share_id)
    case False{}:
      batch_by_ftp(String.eq(scheme, "ftp"), scheme, host, user, pass, reqs, share_id)

@unsafe def batch_share_found(sh: Maybe<&2, S.Share>, uris: List<&2, String>, +share_id: String) -> IO(String):
  match sh:
    case None{}:
      IO.pure(String, err_json("unknown share"))
    case Some{s}:
      match s:
        case S.S{_, _, +scheme, host, share, root, user, pass, domain, _}:
          +reqs : List<&2, BatchReq> = mk_batch_reqs(uris, share_id, root)
          batch_by_smb(String.eq(scheme, "smb"), scheme, host, share, user, pass, domain, reqs, share_id)

@unsafe def batch_scheme_ok(ok: Bool, xs: List<&2, S.Share>, uris: List<&2, String>, +share_id: String) -> IO(String):
  match ok:
    case True{}:
      batch_share_found(S.find_share(xs, share_id), uris, share_id)
    case False{}:
      IO.pure(String, err_json("unsupported scheme"))

@unsafe def h_browse_batch_first(xs: List<&2, S.Share>, uris: List<&2, String>, p: N.Uri) -> IO(String):
  match p:
    case N.U{+scheme, +id, _}:
      +ok : Bool = Bool.or(String.eq(scheme, "smb"), Bool.or(String.eq(scheme, "ftp"), String.eq(scheme, "http")))
      batch_scheme_ok(ok, xs, uris, id)

@unsafe def h_browse_batch_list(xs: List<&2, S.Share>, uris: List<&2, String>) -> IO(String):
  match uris:
    case Nil{}:
      IO.pure(String, err_json("empty browse batch"))
    case +first <> rest:
      h_browse_batch_first(xs, first <> rest, N.parse_uri(first))

@unsafe def h_browse_batch(xs: List<&2, S.Share>, +rest: String) -> IO(String):
  h_browse_batch_list(xs, String.split(rest, '\t'))

# ---------------------------------------------------------------- dispatch

@unsafe def route_net2(xs: List<&2, S.Share>, +cmd: String, is_batch: Bool) -> IO(String):
  match is_batch:
    case True{}:
      h_browse_batch(xs, String.drop(cmd, 13n))
    case False{}:
      IO.pure(String, err_json("unknown network command"))

@unsafe def route_net(xs: List<&2, S.Share>, +cmd: String, is_browse: Bool, is_subs: Bool, is_info: Bool, is_test: Bool, is_disc: Bool, is_probe: Bool, is_read: Bool) -> IO(String):
  match is_browse:
    case True{}:
      h_browse(xs, String.drop(cmd, 7n))
    case False{}:
      match is_subs:
        case True{}:
          h_subtitles(xs, String.drop(cmd, 10n))
        case False{}:
          match is_info:
            case True{}:
              h_smbinfo(xs, String.drop(cmd, 8n))
            case False{}:
              match is_test:
                case True{}:
                  h_share_test(String.drop(cmd, 12n))
                case False{}:
                  match is_disc:
                    case True{}:
                      h_discover()
                    case False{}:
                      match is_probe:
                        case True{}:
                          h_probe(xs, String.drop(cmd, 6n))
                        case False{}:
                          match is_read:
                            case True{}:
                              h_read_text(xs, String.drop(cmd, 10n))
                            case False{}:
                              route_net2(xs, cmd, String.starts_with(cmd, "browse.batch\t"))

@unsafe def handle_with_shares(xs: List<&2, S.Share>, +cmd: String) -> IO(String):
  route_net(xs, cmd,
    String.starts_with(cmd, "browse\t"),
    String.starts_with(cmd, "subtitles\t"),
    String.starts_with(cmd, "smbinfo\t"),
    String.starts_with(cmd, "shares.test\t"),
    String.eq(cmd, "discover"),
    String.starts_with(cmd, "probe\t"),
    String.starts_with(cmd, "read.text\t"))

@unsafe def handle(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Share> <- S.load_shares_stable(data)
    handle_with_shares(xs, cmd)
