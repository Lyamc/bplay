# SMB dialect model shared by the SMB1 and SMB2/3 clients.
#
# "SMB1 -> SMB4" in the wild means the full ladder of Samba dialects: NT LM
# 0.12 (SMB1) plus every SMB2/3 revision up to 3.1.1, which is the most recent
# dialect Microsoft/Samba define (there is no protocol officially named SMB4).
# This module keeps the revision numbers, wire encodings and negotiate-context
# builders in one place so both clients agree on what "full compatibility"
# means. Everything here is pure and testable without a server.

import Base
import ./util.bend as U
import ./sha512.bend as Sha

# ---------------------------------------------------------------- constants

def d_smb1() -> U32:
  0

def d_202() -> U32:
  514

def d_210() -> U32:
  528

def d_300() -> U32:
  768

def d_302() -> U32:
  770

def d_311() -> U32:
  785

# The highest dialect this library can speak. All dialect codes are 16-bit.
def latest() -> U32:
  d_311()

def smb1_name() -> String:
  "NT LM 0.12"

# SMB1's dialect is a string on the wire, not a 16-bit revision code.
def smb1_dialect_bytes() -> List<&2, U32>:
  U.concat_bytes([[2], U.utf8(smb1_name()), [0]])

# SMB2 NEGOTIATE dialects, offered highest first so a server picks the best.
def smb2_dialects() -> List<&2, U32>:
  [d_311(), d_302(), d_300(), d_210(), d_202()]

# Every dialect the library supports, highest SMB2/3 revision first, SMB1 last.
def all_dialects() -> List<&2, U32>:
  List.append(&2, U32, smb2_dialects(), [d_smb1()])

# ---------------------------------------------------------------- classification

def is_smb1(d: U32) -> Bool:
  U32.is_eq(d, d_smb1())

def is_smb2(+d: U32) -> Bool:
  Bool.and(U32.is_ge(d, d_202()), U32.is_lt(d, d_300()))

def is_smb3(+d: U32) -> Bool:
  U32.is_ge(d, d_300())

def is_smb311(d: U32) -> Bool:
  U32.is_eq(d, d_311())

def is_known(+d: U32) -> Bool:
  Bool.or(is_smb1(d), Bool.or(U32.is_eq(d, d_202()), Bool.or(U32.is_eq(d, d_210()), Bool.or(U32.is_eq(d, d_300()), Bool.or(U32.is_eq(d, d_302()), U32.is_eq(d, d_311()))))))

# 0x0202/0x0210 sign with HMAC-SHA256; 3.x signs with AES-CMAC (3.1.1 picks
# its signing algorithm through a negotiate context, but CMAC is a valid
# choice when the server accepts it).
def uses_cmac(d: U32) -> Bool:
  is_smb3(d)

def name(+d: U32) -> String:
  +smb3 : String = Bool.pick(String, U32.is_eq(d, d_311()), "SMB 3.1.1", Bool.pick(String, U32.is_eq(d, d_302()), "SMB 3.0.2", "SMB 3.0"))
  +smb2 : String = Bool.pick(String, U32.is_eq(d, d_202()), "SMB 2.0.2", "SMB 2.1")
  Bool.pick(String, is_smb1(d), smb1_name(), Bool.pick(String, is_smb2(d), smb2, smb3))

# ---------------------------------------------------------------- wire helpers

def u16be(+v: U32) -> List<&2, U32>:
  U.done(U.w_u16be(Nil{}, v))

def u32be(+v: U32) -> List<&2, U32>:
  U.done(U.w_u32be(Nil{}, v))

# SMB2 multi-byte integer fields are little-endian on the wire.
def u16le(+v: U32) -> List<&2, U32>:
  U.done(U.w_u16le(Nil{}, v))

def u32le(+v: U32) -> List<&2, U32>:
  U.done(U.w_u32le(Nil{}, v))

# Negotiate context header: type (2), data length (2), reserved (4).
def context_header(kind: U32, +len: Nat) -> List<&2, U32>:
  +n : U32 = U32.from_nat(len)
  U.concat_bytes([u16le(kind), u16le(n), [0, 0, 0, 0]])

# SMB2_PREAUTH_INTEGRITY_CAPABILITIES (type 0x0001):
#   HashAlgorithmCount = 1, SaltLength = 32, SHA-512, salt.
def preauth_context(+salt: List<&2, U32>) -> List<&2, U32>:
  +body : List<&2, U32> = U.concat_bytes([[1, 0, 32, 0], u16le(1), salt])
  U.concat_bytes([context_header(1, List.length(&2, U32, body)), body])

# SMB2_ENCRYPTION_CAPABILITIES (type 0x0002), AES-128-GCM first.
def encryption_context() -> List<&2, U32>:
  +body : List<&2, U32> = U.concat_bytes([[1, 0], u16le(1)])
  U.concat_bytes([context_header(2, List.length(&2, U32, body)), body])

# SMB2_SIGNING_CAPABILITIES (type 0x0003), AES-CMAC then HMAC-SHA256.
def signing_context() -> List<&2, U32>:
  +body : List<&2, U32> = U.concat_bytes([[2, 0], u16le(1), u16le(2)])
  U.concat_bytes([context_header(3, List.length(&2, U32, body)), body])

# The fixed salt used for the preauth context. A real client should use 32
# fresh random bytes; a caller-supplied salt can be substituted by building
# the context with preauth_context directly.
def default_salt() -> List<&2, U32>:
  U.concat_bytes([[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16], [17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32]])

def negotiate_contexts(+salt: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([preauth_context(salt), encryption_context(), signing_context()])

def le16(+v: U32) -> List<&2, U32>:
  U.done(U.w_u16le(Nil{}, v))

def le_dialects(ds: List<&2, U32>) -> List<&2, U32>:
  match ds:
    case Nil{}:
      Nil{}
    case d <> t:
      U.concat_bytes([le16(d), le_dialects(t)])

# NEGOTIATE request body. The 36-byte structure size, 5 dialects and the
# 8-byte (NegotiateContextOffset, Count, Reserved2) tail are shared with the
# older dialects; only 3.1.1 adds a non-zero context offset/count and padding.
#
#   header 64 bytes, then:
#    0  StructureSize (36)       2  DialectCount (5)
#    4  SecurityMode (1)         6  Reserved (0)
#    8  Capabilities (0x7f)     12  ClientGuid (16 bytes)
#   28  NegotiateContextOffset  32  NegotiateContextCount
#   34  Reserved2                36  Dialects (10 bytes)
#   46  Padding (2 bytes, to 8-byte alignment)
#   48  NegotiateContextList
def negotiate_body_311(+salt: List<&2, U32>) -> List<&2, U32>:
  +guid : List<&2, U32> = U.concat_bytes([u32be(305419896), u32be(1), u32be(2), u32be(3)])
  +ctxs : List<&2, U32> = negotiate_contexts(salt)
  +fixed : List<&2, U32> = U.concat_bytes([
    # SMB 3.1.1 is not offered: this pure-Bend client's 3.1.1 preauth/signing
    # path is not interop-safe (signed TREE CONNECT gets ACCESS_DENIED).
    # 3.0.2 retains signing + NTLMv2. The random 3.1.1 salt helpers remain in
    # smb.bend for when 3.1.1 is re-enabled after that path is fixed.
    [36, 0], [4, 0], [1, 0], [0, 0],
    u32le(127), guid, u32le((64 + 48 : U32)), [3, 0], [0, 0]
  ])
  +dialects : List<&2, U32> = U.concat_bytes([le16(d_302()), le16(d_300()), le16(d_210()), le16(d_202())])
  U.concat_bytes([fixed, dialects, [0, 0], ctxs])

# The pre-3.1.1 request mirrors smb.bend's negotiate_body(), but takes its
# dialect list from this module so there is one source of truth.
def negotiate_body_legacy() -> List<&2, U32>:
  +guid : List<&2, U32> = U.concat_bytes([u32be(305419896), u32be(1), u32be(2), u32be(3)])
  +ds : List<&2, U32> = smb2_dialects()
  +count : U32 = U32.from_nat(List.length(&2, U32, ds))
  +fixed : List<&2, U32> = U.concat_bytes([
    [36, 0], [U32.and(count, 255), U32.shrn(count, 8n)], [1, 0], [0, 0],
    u32le(127), guid, [0, 0, 0, 0, 0, 0, 0, 0]
  ])
  U.concat_bytes([fixed, le_dialects(ds)])

# ---------------------------------------------------------------- preauth hash

# The SMB 3.1.1 preauthentication integrity value is a running SHA-512 chain
# over the NEGOTIATE request, NEGOTIATE response, and each SESSION_SETUP
# request/response. `preauth_update` folds one message into the running hash.
def preauth_update(+hash: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  Sha.sha512(U.concat_bytes([hash, msg]))

# Per MS-SMB2, the preauth hash is initialized to 64 zero bytes; each update
# is SHA-512(hash || message).
def preauth_init() -> List<&2, U32>:
  List.replicate(U32, 64n, 0)

def preauth_fold(msgs: List<&2, List<&2, U32>>, +hash: List<&2, U32>) -> List<&2, U32>:
  match msgs:
    case Nil{}:
      hash
    case m <> t:
      preauth_fold(t, preauth_update(hash, m))
