# A pure-Bend SMB2 client: negotiate (2.0.2 .. 3.0.2), NTLMv2 or guest
# session setup, tree connect, create, query directory, ranged reads, close.
# Signing (HMAC-SHA256 for 2.x, AES-CMAC for 3.x) when the server requires it.
# Every request is one send + one receive on a direct-hosted TCP session
# (port 445); the Smb value threads the socket and session state affinely.
# Bool.pick evaluates both arms, so it is only used for pure Data values;
# anything holding a Socket or Smb branches with match on a Bool parameter.
import Base
import ./util.bend as U
import ./net.bend as N
import ./crypto.bend as C
import ./dialect.bend as D
import ./smb_crypto.bend as SC

# ---------------------------------------------------------------- types

type Smb is Type:
  Smb{sock: Socket, mid: U32, sid_lo: U32, sid_hi: U32, tid: U32, dialect: U32, key: List<&2, U32>, signing: Bool, max_read: U32, max_trans: U32, preauth: List<&2, U32>, encrypt: Bool, c2s: List<&2, U32>, s2c: List<&2, U32>, enc_ctr: U32, cred: U32}

type Finfo is Data:
  F{fid: List<&2, U32>, size_lo: U32, size_hi: U32, attrs: U32}

type Dent is Data:
  D{name: String, dir: Bool, size_lo: U32, size_hi: U32, mtime: U32}

# Aliases keep do-block headers free of nested angle brackets.
def SockRes() -> Type:
  Socket & Result<&1, &1, U32 & String, List<&2, U32>>

def SmbRes() -> Type:
  Smb & Result<&1, &1, U32 & String, List<&2, U32>>

# A read result is the payload length beside the bytes. Callers must not
# walk that list to rediscover the length: a second walk frees the cells.
def RdRes() -> Type:
  Smb & Result<&1, &1, U32 & String, U32 & List<&2, U32>>

def ConnRes() -> Type:
  Result<&1, &1, U32 & String, Smb>

def UnitRes() -> Type:
  Socket & Result<&1, &1, U32 & String, Unit>

# ---------------------------------------------------------------- NetBIOS (139)

# NBT (port 139) needs a Session Request before SMB. Direct-hosted 445 does not.
def nb_encode_go(+raw: List<&2, U32>, +acc: List<&2, U32>) -> List<&2, U32>:
  match raw:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case b <> t:
      +hi : U32 = U32.add(U32.shrn(b, 4n), 65)
      +lo : U32 = U32.add(U32.and(b, 15), 65)
      nb_encode_go(t, lo <> hi <> acc)

# Level-1 encoded NetBIOS name: 16 raw bytes -> 32 uppercase hex nibbles.
def nb_encode_name(+name: String, suffix: U32) -> List<&2, U32>:
  +short : String = String.take(name, 15n)
  +raw : List<&2, U32> = U.concat_bytes([U.utf8(short), List.replicate(U32, Nat.sub(15n, String.length(short)), 32), [suffix]])
  nb_encode_go(raw, Nil{})

def nb_session_request() -> List<&2, U32>:
  +called : List<&2, U32> = nb_encode_name("*", 32)
  +calling : List<&2, U32> = nb_encode_name("BPLAY", 0)
  U.concat_bytes([[129, 32], called, [0, 32], calling, [0]])

@unsafe def nbss_start(s: Socket, port: U32) -> IO(UnitRes()):
  nbss_start_check(s, U32.is_eq(port, 139))

@unsafe def nbss_start_check(s: Socket, nbt: Bool) -> IO(UnitRes()):
  match nbt:
    case False{}:
      IO.pure(UnitRes(), (s, Done{Unit{}}))
    case True{}:
      do IO<UnitRes()>:
        m : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(s, nb_session_request())
        nbss_start_sent(m)

@unsafe def nbss_start_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(UnitRes()):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<UnitRes()>:
        got : SockRes() <- recv_exact(s, 4)
        nbss_start_got(got)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(UnitRes(), (s, Fail{e1}))

@unsafe def nbss_start_got(m: SockRes()) -> IO(UnitRes()):
  (s, r) = m
  match r:
    case Done{bs}:
      nbss_start_status(s, U32.is_eq(U.at(bs, 0n), 130))
    case Fail{e}:
      IO.pure(UnitRes(), (s, Fail{e}))

@unsafe def nbss_start_status(s: Socket, ok: Bool) -> IO(UnitRes()):
  match ok:
    case True{}:
      IO.pure(UnitRes(), (s, Done{Unit{}}))
    case False{}:
      IO.pure(UnitRes(), (s, Fail{(1, "NetBIOS session refused")}))

def SmbUnit() -> Type:
  Smb & Result<&1, &1, U32 & String, Unit>

def SmbDents() -> Type:
  Smb & Result<&1, &1, U32 & String, List<&2, Dent>>

def SmbFinfo() -> Type:
  Smb & Result<&1, &1, U32 & String, Finfo>

# ---------------------------------------------------------------- framing

def proto() -> List<&2, U32>:
  [254, 83, 77, 66]

def u16(v: U32) -> List<&2, U32>:
  U.done(U.w_u16le(Nil{}, v))

def u32(v: U32) -> List<&2, U32>:
  U.done(U.w_u32le(Nil{}, v))

def u64(lo: U32, hi: U32) -> List<&2, U32>:
  U.done(U.w_u32le(U.w_u32le(Nil{}, lo), hi))

# 64-byte SMB2 header. The w_* helpers prepend reversed field bytes and
# U.done reverses the whole accumulator, so the first wire field (the
# protocol id) is the innermost call and the signature comes last.
# CreditCharge is 1 for every command except READ, which spends one credit
# per 64 KiB. CreditRequest asks the server to refill the window.
def header_cr(cmd: U32, flags: U32, mid: U32, tid: U32, sid_lo: U32, sid_hi: U32, charge: U32, credits: U32) -> List<&2, U32>:
  +a1 = U.w_bytes(Nil{}, proto())
  +a2 = U.w_u16le(a1, 64)
  +a3 = U.w_u16le(a2, charge)
  +a4 = U.w_u32le(a3, 0)
  +a5 = U.w_u16le(a4, cmd)
  +a6 = U.w_u16le(a5, credits)
  +a7 = U.w_u32le(a6, flags)
  +a8 = U.w_u32le(a7, 0)
  +a9 = U.w_u32le(a8, mid)
  +a10 = U.w_u32le(a9, 0)
  +a11 = U.w_u32le(a10, 0)
  +a12 = U.w_u32le(a11, tid)
  +a13 = U.w_u32le(a12, sid_lo)
  +a14 = U.w_u32le(a13, sid_hi)
  U.done(U.w_zero(16n, a14))

def header(cmd: U32, flags: U32, mid: U32, tid: U32, sid_lo: U32, sid_hi: U32) -> List<&2, U32>:
  header_cr(cmd, flags, mid, tid, sid_lo, sid_hi, 1, 1)

# One credit covers 64 KiB. A zero length still charges one credit.
def credit_charge(+len: U32) -> U32:
  Bool.pick(U32, U32.is_eq(len, 0), 1, U32.add(U32.div(U32.sub(len, 1), 65536), 1))

def status_of(msg: List<&2, U32>) -> U32:
  U.u32le(msg, 8n)

def sid_lo_of(msg: List<&2, U32>) -> U32:
  U.u32le(msg, 40n)

def sid_hi_of(msg: List<&2, U32>) -> U32:
  U.u32le(msg, 44n)

def tid_of(msg: List<&2, U32>) -> U32:
  U.u32le(msg, 36n)

# NetBIOS session header: 0x00 then a 3-byte big-endian length.
# `len_bytes` consumes the list it walks. A shallow `+` keeps only the
# root cons, so the length walk frees the tail and the header then sends
# freed cells. Copy first; the counted half is thrown away.
@unsafe def frame(msg: List<&2, U32>) -> List<&2, U32>:
  frame_go(dup_bytes(msg))

@unsafe def frame_go(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (counted, kept) = p
  frame_len(U.len_bytes(counted), kept)

def frame_len(n: Nat, msg: List<&2, U32>) -> List<&2, U32>:
  +u : U32 = U32.from_nat(n)
  U.concat_bytes([[0, U32.and(U32.shrn(u, 16n), 255), U32.and(U32.shrn(u, 8n), 255), U32.and(u, 255)], msg])

# Read exactly `need` bytes, with a per-read deadline and a chunk budget.
@unsafe def recv_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, acc: List<&2, U32>, need: U32, fuel: Nat) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, p) = m
  match p:
    case Ready{Done{Some{+chunk}}}:
      +got = U32.from_nat(U.len_bytes(chunk))
      recv_go(s, List.append(&2, U32, U.rev_bytes(chunk), acc), U32.sub(need, got), fuel)
    case Ready{Fail{e}}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{e}))
    case Ready{Done{None{}}}:
      recv_eof_go(U32.is_eq(need, 0), s, acc)
    case Wait{u}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{(1, "timeout reading from server")}))

def recv_eof_go(done: Bool, s: Socket, acc: List<&2, U32>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  match done:
    case True{}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{U.done(acc)}))
    case False{}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{(1, "server closed the connection")}))

@unsafe def recv_go(s: Socket, acc: List<&2, U32>, +need: U32, fuel: Nat) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  match fuel:
    case 0n:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{(1, "read budget exhausted")}))
    case 1n+f:
      recv_need_go(U32.is_eq(need, 0), s, acc, need, f)

@unsafe def recv_need_go(done: Bool, s: Socket, acc: List<&2, U32>, need: U32, fuel: Nat) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  match done:
    case True{}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{U.done(acc)}))
    case False{}:
      recv_more(s, acc, need, fuel)

@unsafe def recv_more(s: Socket, acc: List<&2, U32>, +need: U32, fuel: Nat) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  do IO<SockRes()>:
    m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(s, need, 20000)
    recv_take(m, acc, need, fuel)

def recv_exact(s: Socket, need: U32) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  recv_go(s, Nil{}, need, 8192n)

# One SMB2 message: 4-byte session header, then the payload. The payload
# is copied into fresh cons cells: the runtime frees nodes as a match
# walks them, so repeated field reads of a shared received list corrupt
# it; one streaming copy up front keeps every later parse safe.
@unsafe def recv_msg(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{hdr}:
      do IO<SockRes()>:
        p : SockRes() <- recv_exact(s, U.u24be(hdr, 1n))
        recv_msg_copy(p)
    case Fail{e}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{e}))

def recv_msg_copy(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{bs}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{U.done(U.rev_bytes(bs))}))
    case Fail{e}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{e}))

def recv_response(s: Socket) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  do IO<SockRes()>:
    m : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- recv_exact(s, 4)
    recv_msg(m)

# ---------------------------------------------------------------- signing

def is_smb3(dialect: U32) -> Bool:
  U32.is_ge(dialect, 768)

def signing_key_go(smb3: Bool, session_key: List<&2, U32>) -> List<&2, U32>:
  # match, not Bool.pick: pick evaluates both arms, so the KDF and the
  # returned key would be the same cells and the next request frees them.
  match smb3:
    case True{}:
      C.kdf_hmac_sha256(session_key, U.concat_bytes([U.utf8("SMB2AESCMAC"), [0]]), U.concat_bytes([U.utf8("SmbSign"), [0]]))
    case False{}:
      session_key

def signing_key(dialect: U32, session_key: List<&2, U32>) -> List<&2, U32>:
  signing_key_go(is_smb3(dialect), session_key)

# SMB 3.1.1 binds the session key to the preauthentication hash.
def ntlm_session_key_311(+preauth: List<&2, U32>, +session_key: List<&2, U32>) -> List<&2, U32>:
  C.hmac_sha256(preauth, session_key)

def mac_go(smb3: Bool, key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  match smb3:
    case True{}:
      C.cmac(key, msg)
    case False{}:
      U.slice(C.hmac_sha256(key, msg), 0n, 16n)

def mac(dialect: U32, key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  mac_go(is_smb3(dialect), key, msg)

# Splice a 16-byte signature into bytes 48..63. One walk: two slices of
# one shallow `+` free the cells the second slice still reads.
@unsafe def signed(msg: List<&2, U32>, sig: List<&2, U32>) -> List<&2, U32>:
  U.done(signed_go(msg, sig, 0n, Nil{}))

@unsafe def signed_go(msg: List<&2, U32>, sig: List<&2, U32>, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match msg:
    case Nil{}:
      signed_rest(sig, acc)
    case h <> t:
      signed_on(Nat.is_lt(i, 48n), Nat.is_eq(i, 48n), Nat.is_lt(i, 64n), h, t, sig, i, acc)

@unsafe def signed_on(pre: Bool, at: Bool, mid: Bool, h: U32, t: List<&2, U32>, sig: List<&2, U32>, i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match pre:
    case True{}:
      signed_go(t, sig, Nat.add(i, 1n), h <> acc)
    case False{}:
      signed_at(at, mid, h, t, sig, i, acc)

@unsafe def signed_at(at: Bool, mid: Bool, h: U32, t: List<&2, U32>, sig: List<&2, U32>, i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match at:
    case True{}:
      signed_go(t, Nil{}, Nat.add(i, 1n), List.append(&2, U32, U.rev_bytes(sig), signed_skip(U32.is_eq(h, 0), acc)))
    case False{}:
      signed_mid(mid, h, t, sig, i, acc)

@unsafe def signed_mid(mid: Bool, h: U32, t: List<&2, U32>, sig: List<&2, U32>, i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match mid:
    case True{}:
      signed_go(t, sig, Nat.add(i, 1n), signed_skip(U32.is_eq(h, 0), acc))
    case False{}:
      signed_go(t, sig, Nat.add(i, 1n), h <> acc)

def signed_skip(z: Bool, acc: List<&2, U32>) -> List<&2, U32>:
  match z:
    case True{}:
      acc
    case False{}:
      acc

def signed_rest(sig: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  List.append(&2, U32, U.rev_bytes(sig), acc)

# Two independent copies. The bytes are words, so `+h` does not alias the
# cons cells. Crypto walks one copy; the session stores the other.
def dup_go(xs: List<&2, U32>, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match xs:
    case Nil{}:
      (U.done(a), U.done(b))
    case +h <> t:
      dup_go(t, h <> a, h <> b)

def dup_bytes(xs: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  dup_go(xs, Nil{}, Nil{})

def dup3_c(a1: List<&2, U32>, a2: List<&2, U32>, b1: List<&2, U32>, b2: List<&2, U32>, p: List<&2, U32> & List<&2, U32>) -> List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32>:
  (c1, c2) = p
  (a1, a2, b1, b2, c1, c2)

def dup3_b(a1: List<&2, U32>, a2: List<&2, U32>, p: List<&2, U32> & List<&2, U32>, c: List<&2, U32>) -> List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32>:
  (b1, b2) = p
  dup3_c(a1, a2, b1, b2, dup_bytes(c))

def dup3_a(p: List<&2, U32> & List<&2, U32>, b: List<&2, U32>, c: List<&2, U32>) -> List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32>:
  (a1, a2) = p
  dup3_b(a1, a2, dup_bytes(b), c)

def dup3(a: List<&2, U32>, b: List<&2, U32>, c: List<&2, U32>) -> List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32>:
  dup3_a(dup_bytes(a), b, c)

@unsafe def drop_bytes(xs: List<&2, U32>) -> Unit:
  match xs:
    case Nil{}:
      Unit{}
    case h <> t:
      drop_bytes_h(h, t)

def drop_bytes_z(z: Bool, t: List<&2, U32>) -> Unit:
  match z:
    case True{}:
      drop_bytes(t)
    case False{}:
      drop_bytes(t)

def drop_bytes_h(h: U32, t: List<&2, U32>) -> Unit:
  drop_bytes_z(U32.is_eq(h, 0), t)

def drop_bytes_ret_go(u: Unit, msg: List<&2, U32>) -> List<&2, U32>:
  match u:
    case Unit{}:
      msg

def drop_bytes_ret(xs: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  drop_bytes_ret_go(drop_bytes(xs), msg)

def sign_drop_z(z: Bool, msg: List<&2, U32>) -> List<&2, U32>:
  match z:
    case True{}:
      msg
    case False{}:
      msg

def sign_drop_d(d: U32, msg: List<&2, U32>) -> List<&2, U32>:
  sign_drop_z(U32.is_eq(d, 0), msg)

def sign_with(parts: List<&2, U32> & List<&2, U32>, dialect: U32, key: List<&2, U32>) -> List<&2, U32>:
  (msg, msg2) = parts
  signed(msg, mac(dialect, key, msg2))

def sign_if(dialect: U32, key: List<&2, U32>, signing: Bool, msg: List<&2, U32>) -> List<&2, U32>:
  match signing:
    case True{}:
      sign_with(dup_bytes(msg), dialect, key)
    case False{}:
      sign_drop_d(dialect, drop_bytes_ret(key, msg))

# ---------------------------------------------------------------- state

# Send a request body under the current session, signing when required.
# `key`, `preauth` and `c2s` are disposable copies. The caller keeps others.
@unsafe def prepare_message(encrypt: Bool, +dialect: U32, key: List<&2, U32>, signing: Bool, preauth: List<&2, U32>, c2s: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, ctr: U32, plain: List<&2, U32>) -> List<&2, U32>:
  match encrypt:
    case True{}:
      prepare_enc(dialect, key, signing, preauth, c2s, sid_lo, sid_hi, ctr, plain)
    case False{}:
      prepare_clear(dialect, key, signing, preauth, c2s, plain)

def prepare_clear(dialect: U32, key: List<&2, U32>, signing: Bool, preauth: List<&2, U32>, c2s: List<&2, U32>, plain: List<&2, U32>) -> List<&2, U32>:
  sign_if(dialect, key, signing, drop_bytes_ret(preauth, drop_bytes_ret(c2s, plain)))

def enc_drop(key: List<&2, U32>, signing: Bool, msg: List<&2, U32>) -> List<&2, U32>:
  match signing:
    case True{}:
      drop_bytes_ret(key, msg)
    case False{}:
      drop_bytes_ret(key, msg)

def prepare_enc(+dialect: U32, key: List<&2, U32>, signing: Bool, preauth: List<&2, U32>, c2s: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, ctr: U32, plain: List<&2, U32>) -> List<&2, U32>:
  enc_drop(key, signing, SC.fst2(SC.transform_encrypt_auto(D.is_smb311(dialect), dialect, c2s, preauth, sid_lo, sid_hi, ctr, plain)))

# Balance after spending `charge`. A short estimate stays at 0 so the next
# READ is one credit (64 KiB) instead of a charge the server will reject.
def credit_sub(+have: U32, +charge: U32) -> U32:
  Bool.pick(U32, U32.is_ge(have, charge), U32.sub(have, charge), 0)

# CreditResponse is the uint16 at header offset 14. It is added, not a new total.
def credit_grant(+have: U32, +msg: List<&2, U32>) -> U32:
  U32.add(have, U.u16le(msg, 14n))

@unsafe def request(s: Smb, cmd: U32, flags: U32, body: List<&2, U32>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  request_cr(s, cmd, flags, body, 1, 1)

@unsafe def request_cr(s: Smb, cmd: U32, flags: U32, body: List<&2, U32>, +charge: U32, credits: U32) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  match s:
    case Smb{sock, +mid, +sid_lo, +sid_hi, +tid, +dialect, key, +signing, max_read, max_trans, preauth, +encrypt, c2s, s2c, +enc_ctr, cred}:
      request_cr_send(dup3(key, preauth, c2s), sock, mid, sid_lo, sid_hi, tid, dialect, signing, max_read, max_trans, encrypt, s2c, enc_ctr, cmd, flags, body, charge, credits, credit_sub(cred, charge))

@unsafe def request_cr_send(parts: List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32> & List<&2, U32>, sock: Socket, +mid: U32, +sid_lo: U32, +sid_hi: U32, +tid: U32, +dialect: U32, +signing: Bool, max_read: U32, max_trans: U32, +encrypt: Bool, s2c: List<&2, U32>, +enc_ctr: U32, cmd: U32, flags: U32, body: List<&2, U32>, charge: U32, credits: U32, cred: U32) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  (k_keep, k_use, p_keep, p_use, c_keep, c_use) = parts
  do IO<SmbRes()>:
    +plain : List<&2, U32> = U.concat_bytes([header_cr(cmd, flags, mid, tid, sid_lo, sid_hi, charge, credits), body])
    +msg : List<&2, U32> = prepare_message(encrypt, dialect, k_use, signing, p_use, c_use, sid_lo, sid_hi, enc_ctr, plain)
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(sock, frame(msg))
    request_sent(sent, mid, sid_lo, sid_hi, tid, dialect, k_keep, signing, max_read, max_trans, p_keep, encrypt, c_keep, s2c, enc_ctr, cred)

@unsafe def request_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, mid: U32, sid_lo: U32, sid_hi: U32, tid: U32, dialect: U32, key: List<&2, U32>, signing: Bool, max_read: U32, max_trans: U32, preauth: List<&2, U32>, encrypt: Bool, c2s: List<&2, U32>, s2c: List<&2, U32>, enc_ctr: U32, cred: U32) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  (sock, r) = m
  match r:
    case Done{u}:
      do IO<SmbRes()>:
        got : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- recv_response(sock)
        request_got(got, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, U32.add(enc_ctr, 1), cred)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, U32>>, (Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, Fail{e1}))

def fst_db(p: List<&2, U32> & Bool) -> List<&2, U32>:
  (a, b) = p
  a

@unsafe def request_got(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>, mid: U32, sid_lo: U32, sid_hi: U32, tid: U32, dialect: U32, key: List<&2, U32>, signing: Bool, max_read: U32, max_trans: U32, preauth: List<&2, U32>, encrypt: Bool, c2s: List<&2, U32>, s2c: List<&2, U32>, enc_ctr: U32, cred: U32) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  (sock, r) = m
  match r:
    case Done{+msg}:
      request_decoded(encrypt, sock, msg, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, c2s, s2c, enc_ctr, cred)
    case Fail{e}:
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, U32>>, (Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, Fail{e}))

# Encryption off: move the key material into the session once. Passing it
# through a `+` decrypt that does not read it frees those cells.
@unsafe def request_decoded(encrypt: Bool, sock: Socket, +msg: List<&2, U32>, mid: U32, sid_lo: U32, sid_hi: U32, tid: U32, dialect: U32, key: List<&2, U32>, signing: Bool, max_read: U32, max_trans: U32, preauth: List<&2, U32>, c2s: List<&2, U32>, s2c: List<&2, U32>, enc_ctr: U32, cred: U32) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  match encrypt:
    case False{}:
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, U32>>, (Smb{sock, U32.add(mid, 1), sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, False{}, c2s, s2c, enc_ctr, credit_grant(cred, msg)}, Done{msg}))
    case True{}:
      request_dec_on(dup_bytes(key), dup_bytes(preauth), sock, msg, mid, sid_lo, sid_hi, tid, dialect, signing, max_read, max_trans, c2s, s2c, enc_ctr, cred)

def request_dec_on(keys: List<&2, U32> & List<&2, U32>, pres: List<&2, U32> & List<&2, U32>, sock: Socket, msg: List<&2, U32>, mid: U32, sid_lo: U32, sid_hi: U32, tid: U32, +dialect: U32, signing: Bool, max_read: U32, max_trans: U32, c2s: List<&2, U32>, s2c: List<&2, U32>, enc_ctr: U32, cred: U32) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, U32>>):
  (k_keep, k_use) = keys
  (p_keep, p_use) = pres
  +out : List<&2, U32> = fst_db(SC.transform_decrypt_auto(D.is_smb311(dialect), dialect, k_use, p_use, 0, 0, msg))
  IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, U32>>, (Smb{sock, U32.add(mid, 1), sid_lo, sid_hi, tid, dialect, k_keep, signing, max_read, max_trans, p_keep, True{}, c2s, s2c, enc_ctr, credit_grant(cred, out)}, Done{out}))

# ---------------------------------------------------------------- negotiate

def ntlm_flags() -> U32:
  U32.or(U32.or(U32.or(U32.or(U32.or(U32.or(U32.or(U32.or(1, 4), 512), 16), 32768), 524288), 8388608), 536870912), 2147483648)

def negotiate_body() -> List<&2, U32>:
  +guid = U.concat_bytes([u32(305419896), u32(1), u32(2), u32(3)])
  U.concat_bytes([u16(36), u16(4), u16(1), u16(0), u32(5), guid, u32(0), u16(0), u16(0), u16(514), u16(528), u16(768), u16(770)])

# Full NEGOTIATE request bytes: the frame used for the SHA-512 preauth hash
# is the SMB2 message including the NetBIOS session header.
def negotiate_request_full(+salt: List<&2, U32>) -> List<&2, U32>:
  frame(U.concat_bytes([header(0, 0, 0, 0, 0, 0), D.negotiate_body_311(salt)]))

# Generate a fresh 32-byte preauth salt from the OS RNG. A fixed salt would
# defeat the SMB 3.1.1 preauth hash chain's per-session randomness.
@unsafe def random_salt_go(i: Nat, +acc: List<&2, U32>) -> IO(List<&2, U32>):
  match i:
    case 0n:
      IO.pure(List<&2, U32>, acc)
    case 1n+p:
      do IO<List<&2, U32>>:
        r : Result<&1, &1, U32 & String, U32> <- IO.random_u32()
        +v : U32 = random_salt_value(r)
        random_salt_go(p, U.w_u32le(acc, v))

def random_salt_value(r: Result<&1, &1, U32 & String, U32>) -> U32:
  match r:
    case Done{v}: v
    case Fail{e}: 0

def random_salt() -> IO(List<&2, U32>):
  random_salt_go(8n, Nil{})

@unsafe def negotiate(s: Socket, +salt: List<&2, U32>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  do IO<SockRes()>:
    +req : List<&2, U32> = negotiate_request_full(salt)
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(s, req)
    negotiate_sent(sent)

def negotiate_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<SockRes()>:
        got : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- recv_response(s)
        IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, got)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{e1}))

# ---------------------------------------------------------------- NTLMSSP

def ntlm_negotiate() -> List<&2, U32>:
  U.concat_bytes([U.utf8("NTLMSSP"), [0], u32(1), u32(ntlm_flags()), U.w_zero(16n, Nil{})])

def ntlm_challenge(msg: List<&2, U32>) -> List<&2, U32>:
  U.slice(msg, 24n, 8n)

def ntlm_target_info(+msg: List<&2, U32>) -> List<&2, U32>:
  +len = U.u16le(msg, 40n)
  +off = U.u32le(msg, 44n)
  U.slice(msg, U32.to_nat(off), U32.to_nat(len))

def ntlm_target_name(+msg: List<&2, U32>) -> String:
  +len = U.u16le(msg, 8n)
  +off = U.u32le(msg, 12n)
  U.decode_utf16le(U.slice(msg, U32.to_nat(off), U32.to_nat(len)))

def domain_eff(+domain: String, target: String) -> String:
  Bool.pick(String, String.eq(domain, ""), target, domain)

# The NTLMv2 client blob: header, server timestamp, then the target info.
def ntlm_blob(systime: List<&2, U32>, ti: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([[1, 1], C.zeros(6n), systime, C.zeros(8n), C.zeros(4n), ti])

def ntlm_keys(pass: String, user: String, domain: String, challenge: List<&2, U32>, blob: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +ntowfv2 = C.hmac_md5(C.md4(U.utf16le(pass)), U.utf16le(String.append(String.to_upper(user), domain)))
  +proof = C.hmac_md5(ntowfv2, U.concat_bytes([challenge, blob]))
  (proof, C.hmac_md5(ntowfv2, proof))

def ntlm_fields(+len: U32, off: U32) -> List<&2, U32>:
  U.concat_bytes([u16(len), u16(len), u32(off)])

def ntlm_auth_pair(keys: List<&2, U32> & List<&2, U32>, blob: List<&2, U32>, +dom_b: List<&2, U32>, +user_b: List<&2, U32>, +ws_b: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  (proof, session_key) = keys
  +nt_resp : List<&2, U32> = U.concat_bytes([proof, blob])
  +dom_len : U32 = U32.from_nat(U.len_bytes(dom_b))
  +user_len : U32 = U32.from_nat(U.len_bytes(user_b))
  +ws_len : U32 = U32.from_nat(U.len_bytes(ws_b))
  +nt_len : U32 = U32.from_nat(U.len_bytes(nt_resp))
  +dom_off : U32 = 64
  +user_off : U32 = U32.add(dom_off, dom_len)
  +ws_off : U32 = U32.add(user_off, user_len)
  +lm_off : U32 = U32.add(ws_off, ws_len)
  +nt_off : U32 = U32.add(lm_off, 24)
  +msg : List<&2, U32> = U.concat_bytes([U.utf8("NTLMSSP"), [0], u32(3), ntlm_fields(24, lm_off), ntlm_fields(nt_len, nt_off), ntlm_fields(dom_len, dom_off), ntlm_fields(user_len, user_off), ntlm_fields(ws_len, ws_off), ntlm_fields(0, nt_off), u32(ntlm_flags()), dom_b, user_b, ws_b, C.zeros(24n), nt_resp])
  (msg, session_key)

@unsafe def ntlm_authenticate(+user: String, pass: String, domain: String, +challenge_msg: List<&2, U32>, systime: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +dom : String = domain_eff(domain, ntlm_target_name(challenge_msg))
  +ti : List<&2, U32> = ntlm_target_info(challenge_msg)
  +blob : List<&2, U32> = ntlm_blob(systime, ti)
  +dom_b : List<&2, U32> = U.utf16le(dom)
  +user_b : List<&2, U32> = U.utf16le(user)
  +ws_b : List<&2, U32> = U.utf16le("BPLAY")
  ntlm_auth_pair(ntlm_keys(pass, user, dom, ntlm_challenge(challenge_msg), blob), blob, dom_b, user_b, ws_b)

# ---------------------------------------------------------------- session

def setup_body(+blob: List<&2, U32>) -> List<&2, U32>:
  +n = U32.from_nat(U.len_bytes(blob))
  U.concat_bytes([u16(25), [0, 1], u32(0), u32(0), u16(88), u16(n), u64(0, 0), blob])

def sec_blob(+msg: List<&2, U32>) -> List<&2, U32>:
  +off = U.u16le(msg, 68n)
  +len = U.u16le(msg, 70n)
  U.slice(msg, U32.to_nat(off), U32.to_nat(len))

# First leg: NTLM negotiate. The answer carries the challenge (or success
# for a guest session).
def session_leg1_request(mid: U32) -> List<&2, U32>:
  frame(U.concat_bytes([header(1, 0, mid, 0, 0, 0), setup_body(ntlm_negotiate())]))

@unsafe def session_leg1(s: Socket, mid: U32) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  do IO<SockRes()>:
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(s, session_leg1_request(mid))
    leg1_sent(sent)

def leg1_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<SockRes()>:
        got : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- recv_response(s)
        IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, got)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{e1}))

def session_leg2_request(mid: U32, sid_lo: U32, sid_hi: U32, blob: List<&2, U32>) -> List<&2, U32>:
  frame(U.concat_bytes([header(1, 0, mid, 0, sid_lo, sid_hi), setup_body(blob)]))

@unsafe def session_leg2(s: Socket, mid: U32, sid_lo: U32, sid_hi: U32, blob: List<&2, U32>, dialect: U32, key: List<&2, U32>, +signing: Bool) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  do IO<SockRes()>:
    +flags : U32 = Bool.pick(U32, signing, 8, 0)
    +msg : List<&2, U32> = sign_if(dialect, key, signing, U.concat_bytes([header(1, flags, mid, 0, sid_lo, sid_hi), setup_body(blob)]))
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(s, frame(msg))
    leg2_sent(sent)

def leg2_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<SockRes()>:
        got : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- recv_response(s)
        IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, got)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Fail{e1}))

# ---------------------------------------------------------------- connect

def connect_err(s: Socket, e: U32 & String) -> IO(Result<&1, &1, U32 & String, Smb>):
  do IO<ConnRes()>:
    Socket.close(s)
    IO.pure(Result<&1, &1, U32 & String, Smb>, Fail{e})

def connect_fail(e: U32 & String) -> IO(Result<&1, &1, U32 & String, Smb>):
  IO.pure(Result<&1, &1, U32 & String, Smb>, Fail{e})

# Full handshake: TCP, negotiate, NTLM (or guest), returning a live session.
@unsafe def smb_connect(host: String, +port: U32, user: String, pass: String, domain: String) -> IO(Result<&1, &1, U32 & String, Smb>):
  do IO<ConnRes()>:
    opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
    smb_connected(opened, user, pass, domain, port)

@unsafe def smb_connected(opened: Result<&1, &1, U32 & String, Socket>, user: String, pass: String, domain: String, port: U32) -> IO(Result<&1, &1, U32 & String, Smb>):
  match opened:
    case Done{s}:
      do IO<ConnRes()>:
        nb : UnitRes() <- nbss_start(s, port)
        smb_after_nbss(nb, user, pass, domain)
    case Fail{e}:
      connect_fail(e)

@unsafe def smb_after_nbss(nb: UnitRes(), user: String, pass: String, domain: String) -> IO(Result<&1, &1, U32 & String, Smb>):
  (s, r) = nb
  match r:
    case Done{u}:
      do IO<ConnRes()>:
        +salt : List<&2, U32> <- random_salt()
        +req : List<&2, U32> = negotiate_request_full(salt)
        neg : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- negotiate(s, salt)
        smb_negotiated(neg, user, pass, domain, req)
    case Fail{e}:
      connect_fail(e)

@unsafe def smb_negotiated(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>, user: String, pass: String, domain: String, +req: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, Smb>):
  (s, r) = m
  match r:
    case Done{+msg}:
      smb_neg_ok(U32.is_eq(status_of(msg), 0), s, msg, user, pass, domain, D.preauth_update(D.preauth_update(D.preauth_init(), req), msg))
    case Fail{e}:
      connect_err(s, e)

@unsafe def smb_neg_ok(ok: Bool, s: Socket, msg: List<&2, U32>, user: String, pass: String, domain: String, +preauth: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, Smb>):
  match ok:
    case True{}:
      smb_neg_go(s, msg, user, pass, domain, preauth)
    case False{}:
      connect_err(s, (status_of(msg), "SMB negotiate failed"))

@unsafe def smb_neg_go(s: Socket, +msg: List<&2, U32>, user: String, pass: String, domain: String, +preauth: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, Smb>):
  do IO<ConnRes()>:
    +dialect : U32 = U.u16le(msg, 68n)
    +secmode : U32 = U.u16le(msg, 66n)
    +signing : Bool = U32.is_ne(U32.and(secmode, 2), 0)
    +max_read : U32 = U.u32le(msg, 96n)
    +max_trans : U32 = U.u32le(msg, 92n)
    +systime : List<&2, U32> = U.slice(msg, 104n, 8n)
    +caps : U32 = U.u32le(msg, 84n)
    +enc_capable : Bool = Bool.and(D.is_smb3(dialect), U32.is_ne(U32.and(caps, 64), 0))
    leg1 : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- session_leg1(s, 1)
    smb_leg1(leg1, dialect, signing, max_read, max_trans, systime, user, pass, domain, preauth, enc_capable)

@unsafe def smb_leg1(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, systime: List<&2, U32>, user: String, pass: String, domain: String, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  (s, r) = m
  match r:
    case Done{+msg}:
      smb_leg1_ok(status_of(msg), s, msg, dialect, signing, max_read, max_trans, systime, user, pass, domain, D.preauth_update(D.preauth_update(preauth, session_leg1_request(1)), msg), enc_capable)
    case Fail{e}:
      connect_err(s, e)

@unsafe def smb_leg1_ok(+st: U32, s: Socket, +msg: List<&2, U32>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, systime: List<&2, U32>, user: String, pass: String, domain: String, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  smb_leg1_go(U32.is_eq(st, 0), st, s, msg, dialect, signing, max_read, max_trans, systime, user, pass, domain, preauth, enc_capable)

@unsafe def smb_leg1_go(ok: Bool, +st: U32, s: Socket, msg: List<&2, U32>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, systime: List<&2, U32>, user: String, pass: String, domain: String, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  match ok:
    case True{}:
      smb_guest(s, msg, dialect, max_read, max_trans)
    case False{}:
      smb_leg1_challenge(U32.is_eq(st, 3221225494), s, st, msg, dialect, signing, max_read, max_trans, systime, user, pass, domain, preauth, enc_capable)

def smb_guest(s: Socket, +msg: List<&2, U32>, dialect: U32, max_read: U32, max_trans: U32) -> IO(Result<&1, &1, U32 & String, Smb>):
  IO.pure(Result<&1, &1, U32 & String, Smb>, Done{Smb{s, 2, sid_lo_of(msg), sid_hi_of(msg), 0, dialect, C.zeros(16n), False{}, max_read, max_trans, D.preauth_init(), False{}, Nil{}, Nil{}, 0, 1}})

@unsafe def smb_leg1_challenge(ok: Bool, s: Socket, st: U32, msg: List<&2, U32>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, systime: List<&2, U32>, user: String, pass: String, domain: String, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  match ok:
    case True{}:
      smb_auth(s, msg, dialect, signing, max_read, max_trans, systime, user, pass, domain, preauth, enc_capable)
    case False{}:
      connect_err(s, (st, "SMB session setup failed"))

@unsafe def smb_auth(s: Socket, +msg: List<&2, U32>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, systime: List<&2, U32>, +user: String, +pass: String, +domain: String, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  do IO<ConnRes()>:
    +blob : List<&2, U32> = sec_blob(msg)
    +auth_v2 : List<&2, U32> & List<&2, U32> = ntlm_authenticate(user, pass, domain, blob, systime)
    +dom : String = domain_eff(domain, ntlm_target_name(blob))
    v1m : List<&2, U32> & List<&2, U32> <- C.ntlm_v1_keys(pass, ntlm_challenge(blob))
    +auth_v1 : List<&2, U32> & List<&2, U32> = ntlm_auth_pair(v1m, Nil{}, U.utf16le(dom), U.utf16le(user), U.utf16le("BPLAY"))
    +allow_v1 : Bool <- N.allow_ntlmv1()
    smb_auth_send(s, auth_v2, auth_v1, dialect, signing, max_read, max_trans, sid_lo_of(msg), sid_hi_of(msg), 2, allow_v1, preauth, enc_capable)

# Try NTLMv2 first; if the server rejects it, retry the same session with NTLMv1.
@unsafe def smb_auth_send(s: Socket, auth: List<&2, U32> & List<&2, U32>, fallback: List<&2, U32> & List<&2, U32>, +dialect: U32, +signing: Bool, max_read: U32, max_trans: U32, +sid_lo: U32, +sid_hi: U32, +mid: U32, try_v2: Bool, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  (+auth_msg, +auth_key) = auth
  do IO<ConnRes()>:
    +sk : List<&2, U32> = Bool.pick(List<&2, U32>, D.is_smb311(dialect), ntlm_session_key_311(preauth, auth_key), auth_key)
    +key : List<&2, U32> = SC.signing_key_for(dialect, sk, preauth)
    leg2 : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- session_leg2(s, mid, sid_lo, sid_hi, auth_msg, dialect, key, signing)
    +preauth2 : List<&2, U32> = D.preauth_update(preauth, session_leg2_request(mid, sid_lo, sid_hi, auth_msg))
    smb_leg2(leg2, dialect, signing, max_read, max_trans, key, sid_lo, sid_hi, fallback, try_v2, preauth2, enc_capable)

@unsafe def smb_leg2(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, key: List<&2, U32>, sid_lo: U32, sid_hi: U32, +fallback: List<&2, U32> & List<&2, U32>, try_v2: Bool, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  (s, r) = m
  match r:
    case Done{+msg}:
      smb_leg2_check(U32.is_eq(status_of(msg), 0), s, msg, dialect, signing, max_read, max_trans, key, sid_lo, sid_hi, fallback, try_v2, D.preauth_update(preauth, msg), enc_capable)
    case Fail{e}:
      connect_err(s, e)

@unsafe def smb_leg2_check(ok: Bool, s: Socket, msg: List<&2, U32>, dialect: U32, signing: Bool, max_read: U32, max_trans: U32, key: List<&2, U32>, sid_lo: U32, sid_hi: U32, +fallback: List<&2, U32> & List<&2, U32>, try_v2: Bool, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  match ok:
    case True{}:
      smb_leg2_finish(ok, s, msg, dialect, signing, max_read, max_trans, key, sid_lo, sid_hi, preauth, enc_capable)
    case False{}:
      match try_v2:
        case False{}:
          smb_leg2_finish(ok, s, msg, dialect, signing, max_read, max_trans, key, sid_lo, sid_hi, preauth, enc_capable)
        case True{}:
          smb_auth_send(s, fallback, fallback, dialect, signing, max_read, max_trans, sid_lo, sid_hi, 3, False{}, preauth, enc_capable)

def smb_leg2_finish(ok: Bool, s: Socket, msg: List<&2, U32>, +dialect: U32, signing: Bool, max_read: U32, max_trans: U32, +key: List<&2, U32>, sid_lo: U32, sid_hi: U32, +preauth: List<&2, U32>, +enc_capable: Bool) -> IO(Result<&1, &1, U32 & String, Smb>):
  match ok:
    case True{}:
      +ekey : List<&2, U32> = SC.encryption_key_for(D.is_smb311(dialect), key, preauth)
      +dkey : List<&2, U32> = SC.decryption_key_for(D.is_smb311(dialect), key, preauth)
      IO.pure(Result<&1, &1, U32 & String, Smb>, Done{Smb{s, 3, sid_lo, sid_hi, 0, dialect, key, signing, max_read, max_trans, preauth, Bool.and(enc_capable, D.is_smb3(dialect)), ekey, dkey, 0, 1}})
    case False{}:
      connect_err(s, (status_of(msg), "SMB authentication failed"))

# ---------------------------------------------------------------- tree

def tree_body(host: String, share: String) -> List<&2, U32>:
  +path : List<&2, U32> = U.utf16le(String.append(String.append("\\\\", host), String.append("\\", share)))
  +n : U32 = U32.from_nat(U.len_bytes(path))
  U.concat_bytes([u16(9), u16(0), u16(72), u16(n), path])

@unsafe def smb_tree(s: Smb, host: String, share: String) -> IO(Smb & Result<&1, &1, U32 & String, Unit>):
  do IO<SmbUnit()>:
    m : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request(s, 3, 0, tree_body(host, share))
    smb_tree_got(m)

@unsafe def smb_tree_got(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Smb & Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  match r:
    case Done{+msg}:
      smb_tree_ok(U32.is_eq(status_of(msg), 0), s, tid_of(msg), status_of(msg))
    case Fail{e}:
      IO.pure(Smb & Result<&1, &1, U32 & String, Unit>, (s, Fail{e}))

def smb_tree_ok(ok: Bool, s: Smb, tid: U32, st: U32) -> IO(Smb & Result<&1, &1, U32 & String, Unit>):
  match ok:
    case True{}:
      match s:
        case Smb{sock, mid, sid_lo, sid_hi, old_tid, dialect, key, signing, max_read, max_trans, +preauth, +encrypt, +c2s, +s2c, +enc_ctr, cred}:
          IO.pure(Smb & Result<&1, &1, U32 & String, Unit>, (Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, Done{Unit{}}))
    case False{}:
      match s:
        case Smb{sock, mid, sid_lo, sid_hi, old_tid, dialect, key, signing, max_read, max_trans, +preauth, +encrypt, +c2s, +s2c, +enc_ctr, cred}:
          IO.pure(Smb & Result<&1, &1, U32 & String, Unit>, (Smb{sock, mid, sid_lo, sid_hi, old_tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, Fail{(st, "SMB tree connect failed")}))

# ---------------------------------------------------------------- create

def create_buf(+name: List<&2, U32>, +n: U32) -> List<&2, U32>:
  # Samba expects one trailing pad byte for an empty (root) name.
  Bool.pick(List<&2, U32>, U32.is_eq(n, 0), U.concat_bytes([name, [0]]), name)

def create_body(path: String, +dir: Bool) -> List<&2, U32>:
  +name : List<&2, U32> = U.utf16le(path)
  +n : U32 = U32.from_nat(U.len_bytes(name))
  +access : U32 = Bool.pick(U32, dir, 129, 1179777)
  +options : U32 = Bool.pick(U32, dir, 33, 64)
  U.concat_bytes([u16(57), [0, 0], u32(2), u64(0, 0), u64(0, 0), u32(access), u32(0), u32(7), u32(1), u32(options), u16(120), u16(n), u32(0), u32(0), create_buf(name, n)])

@unsafe def smb_create(s: Smb, path: String, dir: Bool) -> IO(Smb & Result<&1, &1, U32 & String, Finfo>):
  do IO<SmbFinfo()>:
    m : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request(s, 5, 0, create_body(path, dir))
    smb_create_got(m)

@unsafe def smb_create_got(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Smb & Result<&1, &1, U32 & String, Finfo>):
  (s, r) = m
  match r:
    case Done{+msg}:
      smb_create_ok(U32.is_eq(status_of(msg), 0), s, msg, status_of(msg))
    case Fail{e}:
      IO.pure(Smb & Result<&1, &1, U32 & String, Finfo>, (s, Fail{e}))

def smb_create_ok(ok: Bool, s: Smb, +msg: List<&2, U32>, st: U32) -> IO(Smb & Result<&1, &1, U32 & String, Finfo>):
  match ok:
    case True{}:
      IO.pure(Smb & Result<&1, &1, U32 & String, Finfo>, (s, Done{F{U.slice(msg, 128n, 16n), U.u32le(msg, 112n), U.u32le(msg, 116n), U.u32le(msg, 120n)}}))
    case False{}:
      IO.pure(Smb & Result<&1, &1, U32 & String, Finfo>, (s, Fail{(st, "SMB open failed")}))

# ---------------------------------------------------------------- query dir

def query_body(fid: List<&2, U32>, pattern: String) -> List<&2, U32>:
  +pat : List<&2, U32> = U.utf16le(pattern)
  +n : U32 = U32.from_nat(U.len_bytes(pat))
  U.concat_bytes([u16(33), [1, 0], u32(0), fid, u16(96), u16(n), u32(65536), pat])

# One FileDirectoryInformation record; returns it and the next record's offset.
def dent_at(+buf: List<&2, U32>, +off: Nat) -> Dent & Nat:
  +attrs = U.u32le(buf, Nat.add(off, 56n))
  +nlen = U32.to_nat(U.u32le(buf, Nat.add(off, 60n)))
  +next = U32.to_nat(U.u32le(buf, off))
  (D{U.decode_utf16le(U.slice(buf, Nat.add(off, 64n), nlen)), U32.is_ne(U32.and(attrs, 16), 0), U.u32le(buf, Nat.add(off, 40n)), U.u32le(buf, Nat.add(off, 44n)), U.filetime_unix(U.u32le(buf, Nat.add(off, 24n)), U.u32le(buf, Nat.add(off, 28n)))}, next)

def dent_skip(+name: String) -> Bool:
  Bool.or(String.eq(name, "."), String.eq(name, ".."))

def dents_final(skip: Bool, d: Dent, acc: List<&2, Dent>) -> List<&2, Dent>:
  match skip:
    case True{}:
      List.reverse(&2, Dent, acc)
    case False{}:
      List.reverse(&2, Dent, d <> acc)

@unsafe def dents_more(skip: Bool, d: Dent, rest: List<&2, U32>, acc: List<&2, Dent>, fuel: Nat) -> List<&2, Dent>:
  match skip:
    case True{}:
      dents_go(rest, acc, fuel)
    case False{}:
      dents_go(rest, d <> acc, fuel)

def dents_step(zero: Bool, skip: Bool, d: Dent, rest: List<&2, U32>, acc: List<&2, Dent>, fuel: Nat) -> List<&2, Dent>:
  match zero:
    case True{}:
      dents_final(skip, d, acc)
    case False{}:
      dents_more(skip, d, rest, acc, fuel)

# Parse the record at the head of `rec`. Fields before the name are read with
# offsets relative to this record (<= 64 bytes), and the buffer is advanced by
# NextEntryOffset once. The old version indexed the original 64 KiB buffer for
# every field, so each record re-walked the whole list (quadratic on big folders).
@unsafe def dents_entry(+rec: List<&2, U32>, acc: List<&2, Dent>, fuel: Nat) -> List<&2, Dent>:
  +next = U32.to_nat(U.u32le(rec, 0n))
  +attrs = U.u32le(rec, 56n)
  +nlen = U32.to_nat(U.u32le(rec, 60n))
  +name = U.decode_utf16le(U.slice(rec, 64n, nlen))
  +size_lo = U.u32le(rec, 40n)
  +size_hi = U.u32le(rec, 44n)
  +mtime = U.filetime_unix(U.u32le(rec, 24n), U.u32le(rec, 28n))
  dents_step(Nat.is_eq(next, 0n), dent_skip(name),
    D{name, U32.is_ne(U32.and(attrs, 16), 0), size_lo, size_hi, mtime},
    List.drop(&2, U32, rec, next), acc, fuel)

@unsafe def dents_go(+rec: List<&2, U32>, acc: List<&2, Dent>, fuel: Nat) -> List<&2, Dent>:
  match fuel:
    case 0n:
      List.reverse(&2, Dent, acc)
    case 1n+f:
      dents_entry(rec, acc, f)

def dents(buf: List<&2, U32>) -> List<&2, Dent>:
  dents_go(buf, Nil{}, 100000n)

# Double reverse rebuilds the slice with a fully evaluated spine. The parser
# walks it sequentially, so per-field offsets stay inside the current record.
def query_buf(+msg: List<&2, U32>) -> List<&2, U32>:
  +off = U.u16le(msg, 66n)
  +len = U.u32le(msg, 68n)
  U.done(U.rev_bytes(U.slice(msg, U32.to_nat(off), U32.to_nat(len))))

# Loop QUERY_DIRECTORY until STATUS_NO_MORE_FILES, collecting entries.
@unsafe def smb_query_loop(s: Smb, +fid: List<&2, U32>, acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  do IO<SmbDents()>:
    m : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request(s, 14, 0, query_body(fid, "*"))
    smb_query_got(m, fid, acc)

@unsafe def smb_query_got(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>, fid: List<&2, U32>, acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  (s, r) = m
  match r:
    case Done{+msg}:
      smb_query_status(s, status_of(msg), msg, fid, acc)
    case Fail{e}:
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>, (s, Fail{e}))

@unsafe def smb_query_status(s: Smb, +st: U32, msg: List<&2, U32>, fid: List<&2, U32>, acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  smb_query_status_go(U32.is_eq(st, 0), s, st, msg, fid, acc)

@unsafe def smb_query_status_go(ok: Bool, s: Smb, st: U32, msg: List<&2, U32>, fid: List<&2, U32>, acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  match ok:
    case True{}:
      smb_query_more(s, msg, fid, acc)
    case False{}:
      smb_query_end(s, st, acc)

def dent_name_eq(d: Dent, name: String) -> Bool:
  match d:
    case D{n, dir, size_lo, size_hi, mtime}:
      String.eq(n, name)

def dent_has(xs: List<&2, Dent>, +name: String) -> Bool:
  match xs:
    case Nil{}:
      False{}
    case d <> t:
      Bool.pick(Bool, dent_name_eq(d, name), True{}, dent_has(t, name))

@unsafe def keep_new(has: Bool, d: Dent, t: List<&2, Dent>, acc: List<&2, Dent>, out: List<&2, Dent>) -> List<&2, Dent>:
  match has:
    case True{}:
      filter_new(t, acc, out)
    case False{}:
      filter_new(t, acc, d <> out)

@unsafe def filter_new(xs: List<&2, Dent>, +acc: List<&2, Dent>, out: List<&2, Dent>) -> List<&2, Dent>:
  match xs:
    case Nil{}:
      List.reverse(&2, Dent, out)
    case d <> t:
      match d:
        case D{+name, dir, size_lo, size_hi, mtime}:
          keep_new(dent_has(acc, name), D{name, dir, size_lo, size_hi, mtime}, t, acc, out)

# Some servers (e.g. impacket's test server) restart the scan on every
# QUERY_DIRECTORY instead of keeping a cursor; stop when a page brings
# no names we have not already collected.
@unsafe def smb_query_more(s: Smb, msg: List<&2, U32>, fid: List<&2, U32>, +acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  do IO<SmbDents()>:
    +fresh : List<&2, Dent> = dents(query_buf(msg))
    +new : List<&2, Dent> = filter_new(fresh, acc, Nil{})
    smb_query_new(s, List.is_empty(&2, Dent, new), fid, acc, new)

@unsafe def smb_query_new(s: Smb, empty: Bool, fid: List<&2, U32>, acc: List<&2, Dent>, new: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  match empty:
    case True{}:
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>, (s, Done{List.reverse(&2, Dent, acc)}))
    case False{}:
      smb_query_loop(s, fid, List.append(&2, Dent, acc, new))

@unsafe def smb_query_end(s: Smb, +st: U32, acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  smb_query_end_go(U32.is_eq(st, 2147483654), s, st, acc)

@unsafe def smb_query_end_go(ok: Bool, s: Smb, st: U32, acc: List<&2, Dent>) -> IO(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>):
  match ok:
    case True{}:
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>, (s, Done{List.reverse(&2, Dent, acc)}))
    case False{}:
      IO.pure(Smb & Result<&1, &1, U32 & String, List<&2, Dent>>, (s, Fail{(st, "SMB directory query failed")}))

# ---------------------------------------------------------------- read/close

def read_body(fid: List<&2, U32>, off_lo: U32, off_hi: U32, len: U32) -> List<&2, U32>:
  U.concat_bytes([u16(49), [0, 0], u32(len), u64(off_lo, off_hi), fid, u32(0), u32(0), u32(0), u16(0), u16(0), [0]])

# One tail walk owns the receive buffer. Status is bytes 8..11, DataOffset
# is byte 66, DataLength is bytes 68..71. A second walk of the same cells
# frees them out from under the payload.
def set_byte_keep_z(z: Bool, cur: U32) -> U32:
  match z:
    case True{}:
      cur
    case False{}:
      cur

def set_byte_keep(h: U32, cur: U32) -> U32:
  set_byte_keep_z(U32.is_eq(h, 0), cur)

@unsafe def set_byte_go(hit: Bool, +n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  match hit:
    case True{}:
      U32.or(U32.and(cur, 4294967040), U32.and(h, 255))
    case False{}:
      set_byte_1(n, at, h, cur)

def set_byte(+n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  set_byte_go(U32.is_eq(n, at), n, at, h, cur)

@unsafe def set_byte_1_go(hit: Bool, +n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  match hit:
    case True{}:
      U32.or(U32.and(cur, 4294902015), U32.shln(U32.and(h, 255), 8n))
    case False{}:
      set_byte_2(n, at, h, cur)

def set_byte_1(+n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  set_byte_1_go(U32.is_eq(n, U32.add(at, 1)), n, at, h, cur)

@unsafe def set_byte_2_go(hit: Bool, +n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  match hit:
    case True{}:
      U32.or(U32.and(cur, 4278255615), U32.shln(U32.and(h, 255), 16n))
    case False{}:
      set_byte_3(n, at, h, cur)

def set_byte_2(+n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  set_byte_2_go(U32.is_eq(n, U32.add(at, 2)), n, at, h, cur)

def set_byte_3_go(hit: Bool, +n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  match hit:
    case True{}:
      U32.or(U32.and(cur, 16777215), U32.shln(U32.and(h, 255), 24n))
    case False{}:
      set_byte_keep(h, cur)

def set_byte_3(+n: U32, +at: U32, +h: U32, cur: U32) -> U32:
  set_byte_3_go(U32.is_eq(n, U32.add(at, 3)), n, at, h, cur)

def set_off_go(hit: Bool, +h: U32, cur: U32) -> U32:
  match hit:
    case True{}:
      U32.and(h, 255)
    case False{}:
      set_byte_keep(h, cur)

def set_off(+n: U32, +h: U32, cur: U32) -> U32:
  set_off_go(U32.is_eq(n, 66), h, cur)

@unsafe def read_ingest(msg: List<&2, U32>, +n: U32, st: U32, off: U32, ln: U32, acc: List<&2, U32>) -> U32 & U32 & List<&2, U32>:
  match msg:
    case Nil{}:
      read_extract(acc, U32.sub(n, 1), st, off, ln, 0, Nil{})
    case +h <> t:
      read_ingest(t, U32.add(n, 1), set_byte(n, 8, h, st), set_off(n, h, off), set_byte(n, 68, h, ln), h <> acc)

def read_take(+idx: U32, +off: U32, +ln: U32) -> Bool:
  Bool.and(U32.is_ge(idx, off), U32.is_lt(idx, U32.add(off, ln)))

@unsafe def read_pay(take: Bool, h: U32, pay: List<&2, U32>) -> List<&2, U32>:
  match take:
    case True{}:
      h <> pay
    case False{}:
      set_pay_skip(h, pay)

def set_pay_skip_z(z: Bool, pay: List<&2, U32>) -> List<&2, U32>:
  match z:
    case True{}:
      pay
    case False{}:
      pay

def set_pay_skip(h: U32, pay: List<&2, U32>) -> List<&2, U32>:
  set_pay_skip_z(U32.is_eq(h, 0), pay)

def read_got(take: Bool, got: U32) -> U32:
  match take:
    case True{}:
      U32.add(got, 1)
    case False{}:
      got

@unsafe def read_extract(acc: List<&2, U32>, idx: U32, st: U32, off: U32, ln: U32, got: U32, pay: List<&2, U32>) -> U32 & U32 & List<&2, U32>:
  match acc:
    case Nil{}:
      # `pay` was consed from the last byte backward, so it is already
      # in file order. `U.done` would reverse it a second time.
      (st, got, pay)
    case h <> t:
      read_extract_step(h, t, idx, st, off, ln, got, pay)

def read_extract_step(h: U32, t: List<&2, U32>, +idx: U32, st: U32, +off: U32, +ln: U32, got: U32, pay: List<&2, U32>) -> U32 & U32 & List<&2, U32>:
  +take : Bool = read_take(idx, off, ln)
  read_extract(t, U32.sub(idx, 1), st, off, ln, read_got(take, got), read_pay(take, h, pay))

def read_fields(msg: List<&2, U32>) -> U32 & U32 & List<&2, U32>:
  read_ingest(msg, 0, 0, 0, 0, Nil{})

# Hands the session back beside its negotiated MaxReadSize (0 means "unknown").
def smb_max_read(s: Smb) -> Smb & U32:
  match s:
    case Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, +max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}:
      (Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, max_read)

# STATUS_PENDING (0x00000103). The real READ follows as another message
# with the same message id; treating the interim packet as a failure leaves
# those bytes unread and the HTTP body silent until the player times out.
def smb_pending(st: U32) -> Bool:
  U32.is_eq(st, 259)

# Bytes a balance can pay for. Zero still allows one 64 KiB read: charge 1
# is the request this server already accepts before any grant is observed.
def credit_room(+c: U32) -> U32:
  Bool.pick(U32, U32.is_eq(c, 0), 65536, U32.mul(U32.and(c, 1023), 65536))

def credit_ok(+c: U32, +len: U32) -> Bool:
  U32.is_le(credit_charge(len), Bool.pick(U32, U32.is_eq(c, 0), 1, c))

def fit_read(+c: U32, +len: U32) -> U32:
  Bool.pick(U32, credit_ok(c, len), len, credit_room(c))

# `ask` is the CreditRequest. One credit is spent per 64 KiB (see
# credit_charge). Asking for only 1 lets a NAS finish its grant and FIN
# the TCP session after a few dozen reads, which kills playback. Every
# READ therefore asks for at least 128 credits, the window Windows uses.
# The length is cut to the credits granted so far. A 1 MiB READ charges 16;
# sending that against a balance of 1 is what closed the connection after
# 64 KiB + 1 MiB.
@unsafe def smb_read_ask(s: Smb, fid: List<&2, U32>, off_lo: U32, off_hi: U32, +len: U32, +ask: U32) -> IO(RdRes()):
  smb_read_fit(s, fid, off_lo, off_hi, len, ask)

@unsafe def smb_read_fit(s: Smb, fid: List<&2, U32>, off_lo: U32, off_hi: U32, +len: U32, +ask: U32) -> IO(RdRes()):
  match s:
    case Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, +cred}:
      smb_read_sized(Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, fid, off_lo, off_hi, fit_read(cred, len), ask)

@unsafe def smb_read_sized(s: Smb, fid: List<&2, U32>, off_lo: U32, off_hi: U32, +len: U32, +ask: U32) -> IO(RdRes()):
  do IO<RdRes()>:
    +charge : U32 = credit_charge(len)
    +want : U32 = Bool.pick(U32, U32.is_ge(ask, 128), ask, 128)
    m : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request_cr(s, 8, 0, read_body(fid, off_lo, off_hi, len), charge, want)
    smb_read_got(m, 8n)

@unsafe def smb_read(s: Smb, fid: List<&2, U32>, off_lo: U32, off_hi: U32, +len: U32) -> IO(RdRes()):
  smb_read_ask(s, fid, off_lo, off_hi, len, 1)

@unsafe def smb_read_got(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>, fuel: Nat) -> IO(RdRes()):
  (s, r) = m
  match r:
    case Done{msg}:
      smb_read_use(s, read_fields(msg), fuel)
    case Fail{e}:
      IO.pure(RdRes(), (s, Fail{e}))

@unsafe def smb_read_use2(+st: U32, s: Smb, n: U32, bs: List<&2, U32>, fuel: Nat) -> IO(RdRes()):
  smb_read_ok(U32.is_eq(st, 0), s, n, bs, st, fuel)

@unsafe def smb_read_use(s: Smb, f: U32 & U32 & List<&2, U32>, fuel: Nat) -> IO(RdRes()):
  (st, n, bs) = f
  smb_read_use2(st, s, n, bs, fuel)

@unsafe def smb_read_ok(ok: Bool, s: Smb, n: U32, bs: List<&2, U32>, +st: U32, fuel: Nat) -> IO(RdRes()):
  match ok:
    case True{}:
      IO.pure(RdRes(), (s, Done{(n, bs)}))
    case False{}:
      smb_read_pend(smb_pending(st), s, st, fuel, bs)

@unsafe def smb_read_pend(pend: Bool, s: Smb, +st: U32, fuel: Nat, bs: List<&2, U32>) -> IO(RdRes()):
  match pend:
    case True{}:
      smb_read_drop(drop_bytes(bs), fuel, s)
    case False{}:
      smb_read_eof(U32.is_eq(st, 3221225489), s, st, bs)

@unsafe def smb_read_drop(u: Unit, fuel: Nat, s: Smb) -> IO(RdRes()):
  match u:
    case Unit{}:
      smb_read_wait(fuel, s)

# Read the final response that follows STATUS_PENDING. Message ids may gap
# by one; that is legal, and the encryption counter must advance per record.
@unsafe def smb_read_wait(fuel: Nat, s: Smb) -> IO(RdRes()):
  match fuel:
    case 0n:
      IO.pure(RdRes(), (s, Fail{(259, "SMB read still pending")}))
    case 1n+f:
      match s:
        case Smb{sock, +mid, +sid_lo, +sid_hi, +tid, +dialect, key, +signing, max_read, max_trans, preauth, +encrypt, c2s, s2c, +enc_ctr, cred}:
          do IO<RdRes()>:
            got : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- recv_response(sock)
            nxt : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request_got(got, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred)
            smb_read_got(nxt, f)

@unsafe def smb_read_eof(eof: Bool, s: Smb, st: U32, bs: List<&2, U32>) -> IO(RdRes()):
  match eof:
    case True{}:
      smb_read_eof_go(drop_bytes(bs), s)
    case False{}:
      smb_read_fail(drop_bytes(bs), s, st)

def smb_read_eof_go(u: Unit, s: Smb) -> IO(RdRes()):
  match u:
    case Unit{}:
      IO.pure(RdRes(), (s, Done{(0, Nil{})}))

def smb_read_fail(u: Unit, s: Smb, st: U32) -> IO(RdRes()):
  match u:
    case Unit{}:
      IO.pure(RdRes(), (s, Fail{(st, "SMB read failed")}))

def close_body(fid: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([u16(17), u16(0), u32(0), fid])

@unsafe def smb_close(s: Smb, fid: List<&2, U32>) -> IO(Smb & Result<&1, &1, U32 & String, Unit>):
  do IO<SmbUnit()>:
    m : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request(s, 6, 0, close_body(fid))
    smb_close_got(m)

def smb_close_got(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Smb & Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  match r:
    case Done{msg}:
      IO.pure(Smb & Result<&1, &1, U32 & String, Unit>, (s, Done{Unit{}}))
    case Fail{e}:
      IO.pure(Smb & Result<&1, &1, U32 & String, Unit>, (s, Fail{e}))

@unsafe def smb_disconnect(s: Smb) -> IO(Unit):
  match s:
    case Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, +preauth, +encrypt, +c2s, +s2c, +enc_ctr, cred}:
      do IO<Unit>:
        m : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request(Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, 4, 0, u16(4))
        smb_logged_off(m)

@unsafe def smb_logged_off(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Unit):
  (s, r) = m
  match s:
    case Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, +preauth, +encrypt, +c2s, +s2c, +enc_ctr, cred}:
      do IO<Unit>:
        m2 : Smb & Result<&1, &1, U32 & String, List<&2, U32>> <- request(Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, preauth, encrypt, c2s, s2c, enc_ctr, cred}, 2, 0, u16(4))
        smb_sock_close(m2)

def smb_sock_close(m: Smb & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(Unit):
  (s, r) = m
  match s:
    case Smb{sock, mid, sid_lo, sid_hi, tid, dialect, key, signing, max_read, max_trans, +preauth, +encrypt, +c2s, +s2c, +enc_ctr, cred}:
      Socket.close(sock)