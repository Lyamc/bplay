# Standalone SMB1 / CIFS client library (NT LM 0.12 dialect).
#
# This module is intentionally self-contained apart from byte/NTLM helpers, so
# it can be imported by any Bend application:
#
#   import ./smb1.bend as S1
#
# Public API:
#   S1.list(host, port, share, path, user, pass, domain)
#       -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>)
#   S1.read(host, port, share, path, offset, count, out_socket)
#       -> IO(Result<&1, &1, U32 & String, Unit>)
#   S1.size(host, port, share, path, user, pass, domain)
#       -> IO(Result<&1, &1, U32 & String, U32 & U32>)   -- low, high
#
# Transport: NetBIOS session service (port 139) or direct-hosted (445).
import Base
import ./util.bend as U
import ./net.bend as N
import ./crypto.bend as C
import ./smb.bend as S2

# ---------------------------------------------------------------- types

type C1 is Type:
  C1{sock: Socket, uid: U32, tid: U32, mid: U32}

def C1Res() -> Type:
  Result<&1, &1, U32 & String, C1>

def C1B() -> Type:
  C1 & Result<&1, &1, U32 & String, List<&2, U32>>

def C1U() -> Type:
  C1 & Result<&1, &1, U32 & String, Unit>

def BRes() -> Type:
  Socket & Result<&1, &1, U32 & String, List<&2, U32>>

def URes() -> Type:
  Socket & Result<&1, &1, U32 & String, Unit>

def fail(e: U32 & String) -> IO(C1Res()):
  IO.pure(C1Res(), Fail{e})

def err(s: Socket, e: U32 & String) -> IO(C1Res()):
  do IO<C1Res()>:
    Socket.close(s)
    IO.pure(C1Res(), Fail{e})

# ---------------------------------------------------------------- bytes

def u16(+v: U32) -> List<&2, U32>:
  [U32.and(v, 255), U32.and(U32.shrn(v, 8n), 255)]

def u32(+v: U32) -> List<&2, U32>:
  [U32.and(v, 255), U32.and(U32.shrn(v, 8n), 255), U32.and(U32.shrn(v, 16n), 255), U32.and(U32.shrn(v, 24n), 255)]

# DER length: short form for < 128, otherwise 0x80|count followed by the
# big-endian length bytes. The old version only handled n < 256, which broke
# NTLM AUTHENTICATE tokens (258+ bytes) on modern servers.
def ber_len_wide(+n: U32, b256: Bool, b65536: Bool) -> List<&2, U32>:
  match b256:
    case True{}:
      [129, n]
    case False{}:
      match b65536:
        case True{}:
          U.concat_bytes([[130], [U32.and(U32.shrn(n, 8n), 255), U32.and(n, 255)]])
        case False{}:
          U.concat_bytes([[131], [U32.and(U32.shrn(n, 16n), 255), U32.and(U32.shrn(n, 8n), 255), U32.and(n, 255)]])

def ber_len_go(+n: U32, b128: Bool, b256: Bool, b65536: Bool) -> List<&2, U32>:
  match b128:
    case True{}:
      [n]
    case False{}:
      ber_len_wide(n, b256, b65536)

def ber_len(+n: U32) -> List<&2, U32>:
  ber_len_go(n, U32.is_lt(n, 128), U32.is_lt(n, 256), U32.is_lt(n, 65536))

def der(+tag: U32, +value: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([[tag], ber_len(U32.from_nat(U.len_bytes(value))), value])

def ntlm_oid() -> List<&2, U32>:
  [43, 6, 1, 4, 1, 130, 55, 2, 2, 10]

# SMB1 is not signed, so drop NEGOTIATE_SIGN (0x10) and NEGOTIATE_ALWAYS_SIGN
# (0x8000) from the SMB2 client's default flags. Matches impacket's SMB1 flags.
def s1_flags() -> U32:
  2693267973

def s1_ntlm_negotiate() -> List<&2, U32>:
  U.concat_bytes([U.utf8("NTLMSSP"), [0], u32(1), u32(s1_flags()), U.w_zero(16n, Nil{})])

# Overwrite the 4-byte flags field at offset 60 of an NTLM AUTHENTICATE message.
def s1_patch_flags(+msg: List<&2, U32>) -> List<&2, U32>:
  +n : Nat = U.len_bytes(msg)
  U.concat_bytes([U.slice(msg, 0n, 60n), u32(s1_flags()), U.slice(msg, 64n, Nat.sub(n, 64n))])

# GSSAPI-wrapped SPNEGO NegTokenInit carrying an NTLM NEGOTIATE message.
# Layout (matches impacket SPNEGO_NegTokenInit.getData()):
#   60 <len> 06 06 2b0601050502
#     a0 <len> 30 <len> a0 <len> 30 <len> 06 <len> <ntlm oid>
#                       a2 <len> 04 <len> <token>
def spnego_init(+token: List<&2, U32>) -> List<&2, U32>:
  +oid : List<&2, U32> = der(6, ntlm_oid())
  +mechs : List<&2, U32> = der(160, der(48, oid))
  +tok : List<&2, U32> = der(162, der(4, token))
  +seq : List<&2, U32> = der(48, U.concat_bytes([mechs, tok]))
  +neg : List<&2, U32> = der(160, seq)
  der(96, U.concat_bytes([der(6, [43, 6, 1, 5, 5, 2]), neg]))

# SPNEGO NegTokenTarg (client response) carrying the NTLM AUTHENTICATE token.
# Layout (matches impacket SPNEGO_NegTokenResp.getData() with ResponseToken only):
#   a1 <len> 30 <len> a2 <len> 04 <len> <token>
def spnego_resp(+token: List<&2, U32>) -> List<&2, U32>:
  +tok : List<&2, U32> = der(162, der(4, token))
  der(161, der(48, tok))

# ---------------------------------------------------------------- framing

def s1hdr(cmd: U32, flags: U32, flags2: U32, tid: U32, uid: U32, mid: U32) -> List<&2, U32>:
  U.concat_bytes([
    [255, 83, 77, 66],
    [cmd],
    [0, 0, 0, 0],
    [flags],
    u16(flags2),
    [0, 0],
    U.concat_bytes([C.zeros(8n), [0, 0]]),
    u16(tid), u16(4660), u16(uid), u16(mid),
  ])

def cmd(+params: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([[U32.from_nat(Nat.div(U.len_bytes(params), 2n))], params, u16(U32.from_nat(U.len_bytes(data))), data])

def frame(+msg: List<&2, U32>) -> List<&2, U32>:
  +n : U32 = U32.from_nat(U.len_bytes(msg))
  U.concat_bytes([[0, U32.and(U32.shrn(n, 16n), 255), U32.and(U32.shrn(n, 8n), 255), U32.and(n, 255)], msg])

def st_of(msg: List<&2, U32>) -> U32:
  U.u32le(msg, 5n)

def uid_of(+msg: List<&2, U32>) -> U32:
  U.u16le(msg, 28n)

def tid_of(+msg: List<&2, U32>) -> U32:
  U.u16le(msg, 24n)

# ---------------------------------------------------------------- handshake

# Authenticate and close straight away: lets callers check a host and its
# credentials without naming a share.
@unsafe def s1_auth_test(host: String, +port: U32, +user: String, +pass: String, +domain: String) -> IO(Result<&1, &1, U32 & String, Unit>):
  do IO<Result<&1, &1, U32 & String, Unit>>:
    r : C1Res() <- s1_connect(host, port, user, pass, domain)
    s1_auth_test_done(r)

@unsafe def s1_auth_test_done(r: C1Res()) -> IO(Result<&1, &1, U32 & String, Unit>):
  match r:
    case Done{c}:
      s1_auth_test_close(c)
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{e})

@unsafe def s1_auth_test_close(c: C1) -> IO(Result<&1, &1, U32 & String, Unit>):
  match c:
    case C1{sock, uid, tid, mid}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        Socket.close(sock)
        return Done{Unit{}}

@unsafe def s1_connect(host: String, +port: U32, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  do IO<C1Res()>:
    opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
    s1_connected(opened, port, user, pass, domain)

@unsafe def s1_connected(opened: Result<&1, &1, U32 & String, Socket>, +port: U32, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  match opened:
    case Done{s}:
      do IO<C1Res()>:
        nb : URes() <- S2.nbss_start(s, port)
        s1_after_nbss_b(nb, user, pass, domain)
    case Fail{e}:
      fail(e)

@unsafe def s1_after_nbss_b(nb: URes(), +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  (s, r) = nb
  match r:
    case Done{u}:
      do IO<C1Res()>:
        neg : BRes() <- s1_negotiate(s)
        s1_negotiated(neg, user, pass, domain)
    case Fail{e}:
      err(s, e)

@unsafe def s1_negotiated(m: BRes(), +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  (s, r) = m
  match r:
    case Done{+msg}:
      s1_neg_status(st_of(msg), s, user, pass, domain)
    case Fail{e}:
      err(s, e)

@unsafe def s1_neg_status(+st: U32, s: Socket, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  s1_neg_status_go(U32.is_eq(st, 0), st, s, user, pass, domain)

@unsafe def s1_neg_status_go(ok: Bool, st: U32, +s: Socket, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  match ok:
    case False{}:
      err(s, (st, "SMB1 negotiate failed"))
    case True{}:
      do IO<C1Res()>:
        +blob : List<&2, U32> = spnego_init(s1_ntlm_negotiate())
        +msg : List<&2, U32> = U.concat_bytes([s1hdr(115, 0, 51201, 65535, 0, 2), cmd(setup_params(blob), setup_data(blob))])
        got : BRes() <- send_recv(s, msg)
        s1_leg1(got, user, pass, domain)

@unsafe def s1_leg1(m: BRes(), +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  (s, r) = m
  match r:
    case Done{+msg}:
      s1_leg1_status(st_of(msg), s, msg, user, pass, domain)
    case Fail{e}:
      err(s, e)

@unsafe def s1_leg1_status(+st: U32, s: Socket, +msg: List<&2, U32>, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  +ok : Bool = Bool.or(U32.is_eq(st, 0), U32.is_eq(st, 3221225494))
  s1_leg1_status_go(ok, st, s, msg, user, pass, domain)

@unsafe def s1_leg1_status_go(ok: Bool, st: U32, +s: Socket, +msg: List<&2, U32>, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  match ok:
    case False{}:
      err(s, (st, "SMB1 session setup failed"))
    case True{}:
      do IO<C1Res()>:
        +blob : List<&2, U32> = find_challenge(setup_blob(msg), 0n, 2048n)
        +uid : U32 = uid_of(msg)
        s1_auth_from_challenge(s, blob, uid, user, pass, domain)

@unsafe def s1_auth_from_challenge(s: Socket, +blob: List<&2, U32>, +uid: U32, +user: String, +pass: String, +domain: String) -> IO(C1Res()):
  +auth : List<&2, U32> & List<&2, U32> = S2.ntlm_authenticate(user, pass, domain, blob, C.zeros(8n))
  s1_send_auth_patched(s, auth, uid)

@unsafe def s1_send_auth_patched(s: Socket, auth: List<&2, U32> & List<&2, U32>, +uid: U32) -> IO(C1Res()):
  (ntlm_msg, session_key) = auth
  s1_send_auth(s, (s1_patch_flags(ntlm_msg), session_key), uid)

@unsafe def s1_send_auth(s: Socket, auth: List<&2, U32> & List<&2, U32>, +uid: U32) -> IO(C1Res()):
  (ntlm_msg, session_key) = auth
  do IO<C1Res()>:
    +token : List<&2, U32> = spnego_resp(ntlm_msg)
    +req : List<&2, U32> = U.concat_bytes([s1hdr(115, 0, 51201, 65535, uid, 3), cmd(setup_params(token), setup_data(token))])
    got : BRes() <- send_recv(s, req)
    s1_leg2(got, session_key)

@unsafe def s1_leg2(m: BRes(), +session_key: List<&2, U32>) -> IO(C1Res()):
  (s, r) = m
  match r:
    case Done{+msg}:
      s1_leg2_status(st_of(msg), s, msg, session_key)
    case Fail{e}:
      err(s, e)

@unsafe def s1_leg2_status(+st: U32, s: Socket, +msg: List<&2, U32>, +session_key: List<&2, U32>) -> IO(C1Res()):
  s1_leg2_finish(U32.is_eq(st, 0), st, s, msg, session_key)

@unsafe def s1_leg2_finish(ok: Bool, st: U32, +s: Socket, msg: List<&2, U32>, +session_key: List<&2, U32>) -> IO(C1Res()):
  match ok:
    case False{}:
      err(s, (st, "SMB1 authentication failed"))
    case True{}:
      IO.pure(C1Res(), Done{C1{s, uid_of(msg), 0, 4}})

# ---------------------------------------------------------------- receive

@unsafe def recv_some(+s: Socket, +acc: List<&2, U32>, +need: U32, fuel: Nat) -> IO(BRes()):
  match fuel:
    case 0n:
      IO.pure(BRes(), (s, Fail{(1, "SMB1 read timeout")}))
    case 1n+f:
      do IO<BRes()>:
        m : Socket & Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>> <- TCP.recv_bytes(s, need)
        recv_take1b(m, acc, need, f)

@unsafe def recv_take1b(m: Socket & Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, +acc: List<&2, U32>, +need: U32, fuel: Nat) -> IO(BRes()):
  (s, r) = m
  recv_take1(s, r, acc, need, fuel)

@unsafe def recv_take1(+s: Socket, r: Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, +acc: List<&2, U32>, +need: U32, fuel: Nat) -> IO(BRes()):
  match r:
    case Done{Some{chunk}}:
      +acc2 : List<&2, U32> = U.concat_bytes([acc, chunk])
      +have : U32 = U32.from_nat(U.len_bytes(acc2))
      recv_done(U32.is_ge(have, need), s, acc2, need, fuel)
    case Done{None{}}:
      IO.pure(BRes(), (s, Fail{(1, "SMB1 server closed connection")}))
    case Fail{e}:
      IO.pure(BRes(), (s, Fail{e}))

@unsafe def recv_done(done: Bool, +s: Socket, +acc: List<&2, U32>, need: U32, fuel: Nat) -> IO(BRes()):
  match done:
    case True{}:
      IO.pure(BRes(), (s, Done{acc}))
    case False{}:
      recv_some(s, acc, need, fuel)

@unsafe def recv_smb1(s: Socket) -> IO(BRes()):
  do IO<BRes()>:
    h : BRes() <- recv_some(s, Nil{}, 4, 64n)
    recv_smb1_head(h)

@unsafe def recv_smb1_head(h: BRes()) -> IO(BRes()):
  (s, r) = h
  match r:
    case Done{+hdr}:
      +n : U32 = U32.add(U32.add(U32.shln(U.at(hdr, 1n), 16n), U32.shln(U.at(hdr, 2n), 8n)), U.at(hdr, 3n))
      recv_some(s, Nil{}, n, 64n)
    case Fail{e}:
      IO.pure(BRes(), (s, Fail{e}))

# ---------------------------------------------------------------- negotiate + auth

def negotiate_msg() -> List<&2, U32>:
  +dialects : List<&2, U32> = U.concat_bytes([[2], U.utf8("NT LM 0.12"), [0]])
  U.concat_bytes([s1hdr(114, 0, 51201, 65535, 0, 1), cmd(Nil{}, dialects)])

@unsafe def s1_negotiate(s: Socket) -> IO(BRes()):
  send_recv(s, negotiate_msg())

def ntlmssp_sig() -> List<&2, U32>:
  [78, 84, 76, 77, 83, 83, 80, 0]

# Find the NTLM CHALLENGE message inside a SPNEGO/GSSAPI blob.
@unsafe def find_challenge(+bs: List<&2, U32>, +i: Nat, fuel: Nat) -> List<&2, U32>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      +enough : Bool = Nat.is_ge(U.len_bytes(bs), Nat.add(i, 9n))
      find_challenge_check(bs, i, f, enough)

@unsafe def find_challenge_check(+bs: List<&2, U32>, +i: Nat, fuel: Nat, enough: Bool) -> List<&2, U32>:
  match enough:
    case False{}:
      Nil{}
    case True{}:
      find_challenge_hit(bs, i, fuel, match_sig(bs, i, ntlmssp_sig(), 8n))

@unsafe def match_sig(+bs: List<&2, U32>, +i: Nat, +sig: List<&2, U32>, +k: Nat) -> Bool:
  match k:
    case 0n:
      U32.is_eq(U.at(bs, Nat.add(i, 8n)), 2)
    case 1n+j:
      Bool.and(U32.is_eq(U.at(bs, Nat.add(i, j)), U.at(sig, j)), match_sig(bs, i, sig, j))

@unsafe def find_challenge_hit(+bs: List<&2, U32>, +i: Nat, fuel: Nat, hit: Bool) -> List<&2, U32>:
  match hit:
    case True{}:
      +n : Nat = U.len_bytes(bs)
      U.slice(bs, i, Nat.sub(n, i))
    case False{}:
      find_challenge(bs, Nat.add(i, 1n), fuel)

def setup_blob_len(+msg: List<&2, U32>) -> U32:
  U.u16le(msg, 39n)

def setup_blob(+msg: List<&2, U32>) -> List<&2, U32>:
  +n : U32 = setup_blob_len(msg)
  U.slice(msg, 43n, U32.to_nat(n))

def setup_params(+blob: List<&2, U32>) -> List<&2, U32>:
  +n : U32 = U32.from_nat(U.len_bytes(blob))
  U.concat_bytes([
    [255, 0], u16(0),
    u16(61440), u16(2), u16(1),
    u32(0), u16(n),
    u32(0), u32(2147532868),
  ])

def setup_data(+blob: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([blob, U.concat_bytes([U.utf16le("BPLAY"), [0, 0]]), U.concat_bytes([U.utf16le("bplay"), [0, 0]])])

# ---------------------------------------------------------------- exchange

@unsafe def send_recv(s: Socket, msg: List<&2, U32>) -> IO(BRes()):
  do IO<BRes()>:
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(s, frame(msg))
    send_recv_sent(sent)

@unsafe def send_recv_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(BRes()):
  (s, r) = m
  match r:
    case Done{u}:
      recv_smb1(s)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(BRes(), (s, Fail{e1}))


# ---------------------------------------------------------------- requests

# Send an SMB1 request using the connection state, receive the reply, and
# advance the multiplex ID.
@unsafe def s1_req(c: C1, command: U32, params: List<&2, U32>, data: List<&2, U32>) -> IO(C1B()):
  match c:
    case C1{+sock, +uid, +tid, +mid}:
      do IO<C1B()>:
        +msg : List<&2, U32> = U.concat_bytes([s1hdr(command, 0, 51201, tid, uid, mid), cmd(params, data)])
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(sock, frame(msg))
        s1_req_sent(sent, uid, tid, mid)

@unsafe def s1_req_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, uid: U32, tid: U32, mid: U32) -> IO(C1B()):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<C1B()>:
        got : BRes() <- recv_smb1(s)
        s1_req_got(got, uid, tid, mid)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(C1B(), (C1{s, uid, tid, mid}, Fail{e1}))

@unsafe def s1_req_got(m: BRes(), uid: U32, tid: U32, mid: U32) -> IO(C1B()):
  (s, r) = m
  match r:
    case Done{+msg}:
      IO.pure(C1B(), (C1{s, uid, tid, U32.add(mid, 1)}, Done{msg}))
    case Fail{e}:
      IO.pure(C1B(), (C1{s, uid, tid, mid}, Fail{e}))

# Run a request that expects a zero status, threading the connection state.
@unsafe def s1_ok(c: C1, command: U32, params: List<&2, U32>, data: List<&2, U32>, +label: String) -> IO(C1U()):
  do IO<C1U()>:
    m : C1B() <- s1_req(c, command, params, data)
    s1_ok_got(m, label)

@unsafe def s1_ok_got(m: C1B(), +label: String) -> IO(C1U()):
  (c, r) = m
  match r:
    case Done{+msg}:
      +st : U32 = st_of(msg)
      s1_ok_status(U32.is_eq(st, 0), c, st, label)
    case Fail{e}:
      IO.pure(C1U(), (c, Fail{e}))

@unsafe def s1_ok_status(ok: Bool, c: C1, +st: U32, +label: String) -> IO(C1U()):
  match ok:
    case True{}:
      IO.pure(C1U(), (c, Done{Unit{}}))
    case False{}:
      IO.pure(C1U(), (c, Fail{(st, label)}))

# ---------------------------------------------------------------- tree connect

def tcon_params() -> List<&2, U32>:
  U.concat_bytes([[255, 0], u16(0), u16(0), u16(1)])

def tcon_data(host: String, share: String) -> List<&2, U32>:
  +path : String = String.append(String.append("\\\\", host), String.append("\\", share))
  U.concat_bytes([[0], U.utf16le(path), [0, 0], U.utf8("?????"), [0]])

@unsafe def s1_tree(c: C1, host: String, share: String) -> IO(C1U()):
  do IO<C1U()>:
    m : C1B() <- s1_req(c, 117, tcon_params(), tcon_data(host, share))
    s1_tree_got(m)

@unsafe def s1_tree_got(m: C1B()) -> IO(C1U()):
  (c, r) = m
  match r:
    case Done{+msg}:
      +st : U32 = st_of(msg)
      s1_tree_status(U32.is_eq(st, 0), c, msg, st)
    case Fail{e}:
      IO.pure(C1U(), (c, Fail{e}))

@unsafe def s1_tree_status(ok: Bool, c: C1, msg: List<&2, U32>, +st: U32) -> IO(C1U()):
  match ok:
    case False{}:
      IO.pure(C1U(), (c, Fail{(st, "SMB1 tree connect failed")}))
    case True{}:
      match c:
        case C1{sock, uid, mid, +tid}:
          IO.pure(C1U(), (C1{sock, uid, tid_of(msg), mid}, Done{Unit{}}))

# ---------------------------------------------------------------- disconnect

def none_params() -> List<&2, U32>:
  Nil{}

@unsafe def s1_disconnect(c: C1) -> IO(Unit):
  match c:
    case C1{sock, uid, tid, mid}:
      do IO<Unit>:
        Socket.close(sock)

# ---------------------------------------------------------------- trans2 find

# FindFirst2 parameter block: search attributes, count, flags, info level,
# storage type, then the UTF-16 search pattern with two trailing NUL words.
def find_params(+pattern: String) -> List<&2, U32>:
  U.concat_bytes([u16(23), u16(512), u16(6), u16(260), u32(0), U.utf16le(pattern), [0, 0, 0, 0]])

def trans2_params(+n: U32) -> List<&2, U32>:
  +data_off : U32 = U32.add(65, n)
  U.concat_bytes([
    u16(n), u16(0),
    u16(1024), u16(65504),
    [0, 0], u16(0), u32(0), u16(0),
    u16(n), u16(65), u16(0), u16(data_off),
    [1, 0], u16(1),
  ])

def trans2_data(+fp: List<&2, U32>) -> List<&2, U32>:
  fp

@unsafe def s1_find(c: C1, +pattern: String) -> IO(C1B()):
  +fp : List<&2, U32> = find_params(pattern)
  +n : U32 = U32.from_nat(U.len_bytes(fp))
  s1_req(c, 50, trans2_params(n), trans2_data(fp))

# Locate the data area of a TRANSACTION2 response.
def t2_total_data(+msg: List<&2, U32>) -> U32:
  U.u16le(msg, 35n)

def t2_param_off(+msg: List<&2, U32>) -> U32:
  U.u16le(msg, 41n)

def t2_data_off(+msg: List<&2, U32>) -> U32:
  U.u16le(msg, 47n)

def t2_wordcount(+msg: List<&2, U32>) -> U32:
  U.at(msg, 32n)

# Search-result parameter block: SID, SearchCount, EndOfSearch, ErrorOffset,
# EAErrorOffset. Only SearchCount (offset 2) matters for iteration.
def t2_search_count(+msg: List<&2, U32>) -> U32:
  +base : U32 = U32.add(35, U32.mul(t2_wordcount(msg), 2))
  +poff : U32 = t2_param_off(msg)
  +rel : U32 = U32.sub(poff, base)
  +i : U32 = U32.add(U32.add(base, rel), 2)
  U.u16le(msg, U32.to_nat(i))

# Extract the raw find data area from a TRANSACTION2 response.
def t2_find_data(+msg: List<&2, U32>) -> List<&2, U32>:
  +base : U32 = U32.add(35, U32.mul(t2_wordcount(msg), 2))
  +doff : U32 = t2_data_off(msg)
  U.slice(msg, U32.to_nat(U32.add(base, U32.sub(doff, base))), U32.to_nat(t2_total_data(msg)))

# ---------------------------------------------------------------- directory entries

def ent_next(+buf: List<&2, U32>, +off: Nat) -> U32:
  U.u32le(buf, off)

def ent_size_lo(+buf: List<&2, U32>, +off: Nat) -> U32:
  U.u32le(buf, Nat.add(off, 40n))

def ent_size_hi(+buf: List<&2, U32>, +off: Nat) -> U32:
  U.u32le(buf, Nat.add(off, 44n))

def ent_attr(+buf: List<&2, U32>, +off: Nat) -> U32:
  U.u32le(buf, Nat.add(off, 56n))

def ent_name_len(+buf: List<&2, U32>, +off: Nat) -> U32:
  U.u32le(buf, Nat.add(off, 60n))

def ent_is_dir(+buf: List<&2, U32>, +off: Nat) -> Bool:
  U32.is_eq(U32.and(ent_attr(buf, off), 16), 16)

# Convert a find entry into an N.Entry. URI is the directory URI.
def ent_to_entry(+buf: List<&2, U32>, +off: Nat, +uri: String) -> N.Entry:
  +nlen : U32 = ent_name_len(buf, off)
  +name : String = U.decode_utf16le(U.slice(buf, Nat.add(off, 94n), U32.to_nat(nlen)))
  +isdir : Bool = ent_is_dir(buf, off)
  +lo : U32 = ent_size_lo(buf, off)
  +hi : U32 = ent_size_hi(buf, off)
  +full : String = U.join_path(uri, name)
  N.E{name, full, isdir, lo, hi, "", 0}



# ---- sequential find-data parser (avoids O(n) random indexing on Bend lists)

def take_u32(+xs: List<&2, U32>) -> U32 & List<&2, U32>:
  match xs:
    case a <> b <> c <> d <> rest:
      (U32.add(U32.add(a, U32.shln(b, 8n)), U32.add(U32.shln(c, 16n), U32.shln(d, 24n))), rest)
    case _:
      (0, Nil{})

def drop_n(+xs: List<&2, U32>, +n: U32) -> List<&2, U32>:
  List.drop(&2, U32, xs, U32.to_nat(n))

# buf points at the start of a find entry.
@unsafe def find_seq(+buf: List<&2, U32>, +uri: String, acc: List<&2, N.Entry>, fuel: Nat) -> List<&2, N.Entry>:
  match fuel:
    case 0n:
      List.reverse(&2, N.Entry, acc)
    case 1n+f:
      +nxtr : U32 & List<&2, U32> = take_u32(buf)
      find_seq_got(nxtr, uri, acc, f)

@unsafe def find_seq_got(nxtr: U32 & List<&2, U32>, +uri: String, acc: List<&2, N.Entry>, fuel: Nat) -> List<&2, N.Entry>:
  (+nxt, rest1) = nxtr
  +zero : Bool = U32.is_eq(nxt, 0)
  find_seq_len(zero, rest1, nxt, uri, acc, fuel)

@unsafe def find_seq_len(zero: Bool, +rest1: List<&2, U32>, nxt: U32, +uri: String, acc: List<&2, N.Entry>, fuel: Nat) -> List<&2, N.Entry>:
  # rest1 starts at entry offset 4; EndOfFile (file size) is an 8-byte LE
  # value at entry offsets 40/44, i.e. rest1 offsets 36/40.
  # FileNameLength is at entry offset 60 -> drop 56 from rest1.
  +sizelo : U32 = U.u32le(rest1, 36n)
  +sizehi : U32 = U.u32le(rest1, 40n)
  +r2 : List<&2, U32> = drop_n(rest1, 56)
  +nlr : U32 & List<&2, U32> = take_u32(r2)
  find_seq_name(zero, nlr, nxt, sizelo, sizehi, uri, acc, fuel)

@unsafe def find_seq_name(zero: Bool, nlr: U32 & List<&2, U32>, nxt: U32, sizelo: U32, sizehi: U32, +uri: String, acc: List<&2, N.Entry>, fuel: Nat) -> List<&2, N.Entry>:
  (+nlen, r3) = nlr
  # r3 starts at offset 64; FileName is at offset 94 -> drop 30
  +nb : List<&2, U32> = drop_n(r3, 30)
  +name : String = U.decode_utf16le(U.slice(nb, 0n, U32.to_nat(nlen)))
  +skip : Bool = Bool.or(String.eq(name, "."), Bool.or(String.eq(name, ".."), String.eq(name, "")))
  +acc2 : List<&2, N.Entry> = find_seq_prep(skip, name, sizelo, sizehi, uri, acc)
  find_seq_next(zero, nb, nxt, uri, acc2, fuel, nlen)

def find_seq_prep(skip: Bool, +name: String, sizelo: U32, sizehi: U32, +uri: String, acc: List<&2, N.Entry>) -> List<&2, N.Entry>:
  match skip:
    case True{}:
      acc
    case False{}:
      +full : String = U.join_path(uri, name)
      N.E{name, full, False{}, sizelo, sizehi, "", 0} <> acc

@unsafe def find_seq_next(zero: Bool, +nb: List<&2, U32>, nxt: U32, +uri: String, acc: List<&2, N.Entry>, fuel: Nat, +nlen: U32) -> List<&2, N.Entry>:
  match zero:
    case True{}:
      List.reverse(&2, N.Entry, acc)
    case False{}:
      +skipn : U32 = U32.sub(nxt, 94)
      +r4 : List<&2, U32> = drop_n(nb, skipn)
      find_seq(r4, uri, acc, fuel)

# ---------------------------------------------------------------- nt create andx

def create_params(+path: String, +dir: Bool) -> List<&2, U32>:
  +name : List<&2, U32> = U.utf16le(path)
  +n : U32 = U32.from_nat(U.len_bytes(name))
  +access : U32 = Bool.pick(U32, dir, 2147483648, 2147483648)
  +opts : U32 = Bool.pick(U32, dir, 1, 64)
  U.concat_bytes([
    [255, 0], u16(0), [0],
    u16(n), u32(22), u32(0), u32(access),
    u32(0), u32(0), u32(0), u32(1), u32(1), u32(opts), u32(2), [3],
  ])

def create_data(+path: String) -> List<&2, U32>:
  U.concat_bytes([[0], U.utf16le(path), [0, 0]])

@unsafe def s1_create(c: C1, +path: String, +dir: Bool) -> IO(C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>):
  do IO<C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>>:
    m : C1B() <- s1_req(c, 162, create_params(path, dir), create_data(path))
    s1_create_got(m, dir)

@unsafe def s1_create_got(m: C1B(), +dir: Bool) -> IO(C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>):
  (c, r) = m
  match r:
    case Done{+msg}:
      +st : U32 = st_of(msg)
      s1_create_status(U32.is_eq(st, 0), c, msg, st, dir)
    case Fail{e}:
      IO.pure(C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>, (c, Fail{e}))

@unsafe def s1_create_status(ok: Bool, c: C1, +msg: List<&2, U32>, +st: U32, +dir: Bool) -> IO(C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>):
  match ok:
    case False{}:
      IO.pure(C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>, (c, Fail{(st, "SMB1 create failed")}))
    case True{}:
      +fid : U32 = U.u16le(msg, 38n)
      +lo : U32 = U.u32le(msg, 88n)
      +hi : U32 = U.u32le(msg, 92n)
      IO.pure(C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>, (c, Done{(fid, lo, hi)}))

# ---------------------------------------------------------------- read andx

def read_params(+fid: U32, +off_lo: U32, +len: U32) -> List<&2, U32>:
  U.concat_bytes([
    [255, 0], u16(0),
    u16(fid), u32(off_lo), u16(len), u16(0),
    u32(0), u16(len), u32(0),
  ])

@unsafe def s1_read_at(c: C1, +fid: U32, +off: U32, +len: U32) -> IO(C1B()):
  do IO<C1B()>:
    m : C1B() <- s1_req(c, 46, read_params(fid, off, len), Nil{})
    s1_read_at_got(m, len)

@unsafe def s1_read_at_got(m: C1B(), +len: U32) -> IO(C1B()):
  (c, r) = m
  match r:
    case Done{+msg}:
      +st : U32 = st_of(msg)
      s1_read_at_status(U32.is_eq(st, 0), c, msg, st, len)
    case Fail{e}:
      IO.pure(C1B(), (c, Fail{e}))

@unsafe def s1_read_at_status(ok: Bool, c: C1, +msg: List<&2, U32>, +st: U32, +len: U32) -> IO(C1B()):
  match ok:
    case False{}:
      IO.pure(C1B(), (c, Fail{(st, "SMB1 read failed")}))
    case True{}:
      +base : U32 = 33
      +off : U32 = U.u16le(msg, U32.to_nat(U32.add(base, 12)))
      +count : U32 = U.u16le(msg, U32.to_nat(U32.add(base, 10)))
      IO.pure(C1B(), (c, Done{U.slice(msg, U32.to_nat(off), U32.to_nat(count))}))

# ---------------------------------------------------------------- close

def close_params(+fid: U32) -> List<&2, U32>:
  U.concat_bytes([[255, 0], u16(0), u16(fid), u32(0)])

@unsafe def s1_close(c: C1, +fid: U32) -> IO(C1U()):
  s1_ok(c, 4, close_params(fid), Nil{}, "SMB1 close failed")


# ---------------------------------------------------------------- public API

# List a directory on an SMB1 share.
@unsafe def s1_list(+host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  do IO<Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
    r : C1Res() <- s1_connect(host, port, user, pass, domain)
    s1_list_conn(r, host, share, path, uri)

@unsafe def s1_list_conn(r: C1Res(), host: String, share: String, path: String, +uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  match r:
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, List<&2, N.Entry>>, Fail{e})
    case Done{c}:
      do IO<Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        tr : C1U() <- s1_tree(c, host, share)
        s1_list_tree(tr, path, uri)

@unsafe def s1_list_tree(tr: C1U(), +path: String, +uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  (c, r) = tr
  match r:
    case Fail{e}:
      s1_list_err(c, e)
    case Done{u}:
      do IO<Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        +pattern : String = Bool.pick(String, String.eq(path, ""), "*", U.join_path(path, "*"))
        m : C1B() <- s1_find(c, pattern)
        s1_list_found(m, uri)

@unsafe def s1_list_found(m: C1B(), +uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  (c, r) = m
  match r:
    case Done{+msg}:
      do IO<Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        +buf : List<&2, U32> = t2_find_data(msg)
        +entries : List<&2, N.Entry> = find_seq(buf, uri, Nil{}, 256n)
        d : Unit <- s1_disconnect(c)
        IO.pure(Result<&1, &1, U32 & String, List<&2, N.Entry>>, Done{entries})
    case Fail{e}:
      s1_list_err(c, e)

@unsafe def s1_list_err(c: C1, e: U32 & String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  do IO<Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
    d : Unit <- s1_disconnect(c)
    IO.pure(Result<&1, &1, U32 & String, List<&2, N.Entry>>, Fail{e})

# Get the size of a file as a (low, high) pair.
@unsafe def s1_size(+host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String) -> IO(Result<&1, &1, U32 & String, U32 & U32>):
  do IO<Result<&1, &1, U32 & String, U32 & U32>>:
    r : C1Res() <- s1_connect(host, port, user, pass, domain)
    s1_size_conn(r, host, share, path)

@unsafe def s1_size_conn(r: C1Res(), host: String, share: String, path: String) -> IO(Result<&1, &1, U32 & String, U32 & U32>):
  match r:
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, U32 & U32>, Fail{e})
    case Done{c}:
      do IO<Result<&1, &1, U32 & String, U32 & U32>>:
        tr : C1U() <- s1_tree(c, host, share)
        s1_size_tree(tr, path)

@unsafe def s1_size_tree(tr: C1U(), path: String) -> IO(Result<&1, &1, U32 & String, U32 & U32>):
  (c, r) = tr
  match r:
    case Fail{e}:
      s1_size_err(c, e)
    case Done{u}:
      do IO<Result<&1, &1, U32 & String, U32 & U32>>:
        m : C1 & Result<&1, &1, U32 & String, U32 & U32 & U32> <- s1_create(c, path, False{})
        s1_size_created(m)

@unsafe def s1_size_created(m: C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>) -> IO(Result<&1, &1, U32 & String, U32 & U32>):
  (c, r) = m
  match r:
    case Done{finfo}:
      (fid, lo, hi) = finfo
      do IO<Result<&1, &1, U32 & String, U32 & U32>>:
        cl : C1U() <- s1_close(c, fid)
        s1_size_close(cl, lo, hi)
    case Fail{e}:
      s1_size_err(c, e)

@unsafe def s1_size_close(cl: C1U(), +lo: U32, +hi: U32) -> IO(Result<&1, &1, U32 & String, U32 & U32>):
  (c2, cr) = cl
  do IO<Result<&1, &1, U32 & String, U32 & U32>>:
    d : Unit <- s1_disconnect(c2)
    IO.pure(Result<&1, &1, U32 & String, U32 & U32>, Done{(lo, hi)})

@unsafe def s1_size_err(c: C1, e: U32 & String) -> IO(Result<&1, &1, U32 & String, U32 & U32>):
  do IO<Result<&1, &1, U32 & String, U32 & U32>>:
    d : Unit <- s1_disconnect(c)
    IO.pure(Result<&1, &1, U32 & String, U32 & U32>, Fail{e})

# Stream a file from an SMB1 share to an HTTP socket.
@unsafe def s1_read(+host: String, +port: U32, +share: String, +path: String, +user: String, +pass: String, +domain: String, +out: Socket, +start: U32, +count: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  do IO<Result<&1, &1, U32 & String, Unit>>:
    r : C1Res() <- s1_connect(host, port, user, pass, domain)
    s1_read_conn(r, host, share, path, out, start, count)

@unsafe def s1_read_conn(r: C1Res(), host: String, share: String, path: String, +out: Socket, +start: U32, +count: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  match r:
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{e})
    case Done{c}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        tr : C1U() <- s1_tree(c, host, share)
        s1_read_tree(tr, path, out, start, count)

@unsafe def s1_read_tree(tr: C1U(), path: String, +out: Socket, +start: U32, +count: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  (c, r) = tr
  match r:
    case Fail{e}:
      s1_read_err(c, e)
    case Done{u}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        m : C1 & Result<&1, &1, U32 & String, U32 & U32 & U32> <- s1_create(c, path, False{})
        s1_read_created(m, out, start, count)

@unsafe def s1_read_created(m: C1 & Result<&1, &1, U32 & String, U32 & U32 & U32>, +out: Socket, +start: U32, +count: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  (c, r) = m
  match r:
    case Fail{e}:
      s1_read_err(c, e)
    case Done{finfo}:
      (fid, lo, hi) = finfo
      s1_read_loop(c, fid, out, start, count, 0)

@unsafe def s1_read_loop(c: C1, +fid: U32, +out: Socket, +off: U32, +rem: U32, +sent: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  +chunk : U32 = Bool.pick(U32, U32.is_lt(rem, 61440), rem, 61440)
  s1_read_go(U32.is_eq(chunk, 0), c, fid, out, off, rem, sent, chunk)

@unsafe def s1_read_go(done: Bool, c: C1, +fid: U32, +out: Socket, +off: U32, +rem: U32, +sent: U32, +chunk: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  match done:
    case True{}:
      s1_read_finish(c, fid, sent)
    case False{}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        m : C1B() <- s1_read_at(c, fid, off, chunk)
        s1_read_got(m, fid, out, off, rem, sent, chunk)

@unsafe def s1_read_got(m: C1B(), +fid: U32, +out: Socket, +off: U32, +rem: U32, +sent: U32, +chunk: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  (c, r) = m
  match r:
    case Fail{e}:
      s1_read_err(c, e)
    case Done{+bs}:
      +n : U32 = U32.from_nat(U.len_bytes(bs))
      s1_read_send(c, fid, out, off, rem, sent, chunk, bs, U32.is_eq(n, 0))

@unsafe def s1_read_send(c: C1, +fid: U32, +out: Socket, +off: U32, +rem: U32, +sent: U32, +chunk: U32, +bs: List<&2, U32>, empty: Bool) -> IO(Result<&1, &1, U32 & String, Unit>):
  match empty:
    case True{}:
      s1_read_finish(c, fid, sent)
    case False{}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        m : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(out, bs)
        s1_read_sent(c, m, fid, off, rem, sent, chunk, bs)

@unsafe def s1_read_sent(c: C1, m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, +fid: U32, +off: U32, +rem: U32, +sent: U32, +chunk: U32, +bs: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, Unit>):
  (out, r) = m
  match r:
    case Fail{e}:
      (e1, unsent) = e
      s1_read_err(c, e1)
    case Done{u}:
      s1_read_loop(c, fid, out, U32.add(off, chunk), U32.sub(rem, chunk), U32.add(sent, chunk))

@unsafe def s1_read_finish(c: C1, +fid: U32, +sent: U32) -> IO(Result<&1, &1, U32 & String, Unit>):
  do IO<Result<&1, &1, U32 & String, Unit>>:
    cl : C1U() <- s1_close(c, fid)
    s1_read_closed(cl)

@unsafe def s1_read_closed(cl: C1U()) -> IO(Result<&1, &1, U32 & String, Unit>):
  (c2, cr) = cl
  do IO<Result<&1, &1, U32 & String, Unit>>:
    d : Unit <- s1_disconnect(c2)
    IO.pure(Result<&1, &1, U32 & String, Unit>, Done{Unit{}})

@unsafe def s1_read_err(c: C1, e: U32 & String) -> IO(Result<&1, &1, U32 & String, Unit>):
  do IO<Result<&1, &1, U32 & String, Unit>>:
    d : Unit <- s1_disconnect(c)
    IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{e})
