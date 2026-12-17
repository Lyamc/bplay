# x25519: Diffie-Hellman on Curve25519 (RFC 7748 section 5), and the check
# RFC 8446 section 7.4.2 makes a MUST: an all-zero shared secret is refused.
#
#   import ../x25519/x25519.bend as X25519
#   pub    = X25519.public(my_secret)                 # 32 bytes, for the key_share
#   shared = X25519.shared(my_secret, their_public)   # Some{32 bytes}; None{} if
#                                                     # all zero or not 32 bytes
#
# Bytes are the bytes contract's List<&2, U32> (src/bytes/bytes.bend). The
# field is ./field.bend (exported for Ed25519). The structure is the laws':
# scalarmult is "clamp, mask, ladder, encode", each its own def, and shared is
# "compute, then answer None if the result is 32 zero bytes".
#
# Nothing here promises constant time (TLS-1 "edges"): the ladder walks all
# 255 bits and swaps by mask, with no branch on a secret bit, but Bend makes
# no promise about what its backends do with that.
import Base
import ../bytes/bytes.bend as Bytes
import ./field.bend as Fe

# Clamping: decodeScalar25519 (RFC 7748 section 5)
# ------------------------------------------------

# byte 31: bit 7 cleared, bit 6 set
def clamp.top(x: U32) -> U32:
  U32.or(64, U32.and(127, x))

def clamp.last(xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      [clamp.top(0)]
    case h <> t:
      [clamp.top(h)]

# bytes 1..30 as given (0 past the end), then byte 31 clamped
def clamp.mid(n: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  match n:
    case 0n:
      clamp.last(xs)
    case 1n+m:
      match xs:
        case Nil{}:
          0 <> clamp.mid(m, Nil{})
        case h <> t:
          h <> clamp.mid(m, t)

# the clamped scalar, 32 bytes: k[0] &= 248, k[31] &= 127, k[31] |= 64. A k
# that is not 32 bytes is read as its first 32, zeros past its end (shared
# refuses such a k before it gets here).
def clamp(k: List<&2, U32>) -> List<&2, U32>:
  match k:
    case Nil{}:
      U32.and(248, 0) <> clamp.mid(30n, Nil{})
    case h <> t:
      U32.and(248, h) <> clamp.mid(30n, t)

# The ladder (RFC 7748 section 5)
# -------------------------------

# n bits of b, from bit n-1 down to bit 0, in front of rest
def bits.byte(n: Nat, +b: U32, rest: List<&2, U32>) -> List<&2, U32>:
  match n:
    case 0n:
      rest
    case 1n+(+m):
      U32.and(1, U32.shrn(b, m)) <> bits.byte(m, b, rest)

def bits.rest(xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      bits.byte(8n, h, bits.rest(t))

def bits.rev(xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      bits.byte(7n, h, bits.rest(t))

# the scalar's bits 254 down to 0 (the RFC's loop: t = bits-1 down to 0, bits
# = 255), one U32 per bit, from its 32 little-endian bytes
def bits(k: List<&2, U32>) -> List<&2, U32>:
  bits.rev(List.reverse(&2, U32, k))

# the ladder's end: (x_2, z_2) swapped back, then x_2 * z_2^(p - 2)
def ladder.fin(+swap: U32, +x2: Fe.Fe, +z2: Fe.Fe, +x3: Fe.Fe, +z3: Fe.Fe) -> Fe.Fe:
  Fe.mul(Fe.select(swap, x3, x2), Fe.invert(Fe.select(swap, z3, z2)))

# one step per bit k_t, in the RFC's names; the conditional swaps are masks
# (Fe.select), never a branch on k_t
def ladder(ks: List<&2, U32>, +x1: Fe.Fe, +x2: Fe.Fe, +z2: Fe.Fe, +x3: Fe.Fe, +z3: Fe.Fe, +swap: U32) -> Fe.Fe:
  match ks:
    case Nil{}:
      ladder.fin(swap, x2, z2, x3, z3)
    case +kt <> t:
      +s = U32.xor(swap, kt)
      +sx2 = Fe.select(s, x3, x2)
      +sx3 = Fe.select(s, x2, x3)
      +sz2 = Fe.select(s, z3, z2)
      +sz3 = Fe.select(s, z2, z3)
      +a = Fe.add(sx2, sz2)
      +aa = Fe.square(a)
      +b = Fe.sub(sx2, sz2)
      +bb = Fe.square(b)
      +e = Fe.sub(aa, bb)
      +c = Fe.add(sx3, sz3)
      +d = Fe.sub(sx3, sz3)
      +da = Fe.mul(d, a)
      +cb = Fe.mul(c, b)
      ladder(t, x1, Fe.mul(aa, bb), Fe.mul(e, Fe.add(aa, Fe.mul_small(e, 121665))), Fe.square(Fe.add(da, cb)), Fe.mul(x1, Fe.square(Fe.sub(da, cb))), kt)

# the ladder from x_1 = u: x_2 = 1, z_2 = 0, x_3 = u, z_3 = 1, swap = 0
def run(k: List<&2, U32>, +u: Fe.Fe) -> Fe.Fe:
  ladder(bits(clamp(k)), u, Fe.one(), Fe.zero(), u, Fe.one(), 0)

# X25519(k, u): k clamped, u's top bit ignored (Fe.from_bytes masks it), the
# ladder, the result encoded as 32 bytes, little-endian, fully reduced
def scalarmult(k: List<&2, U32>, u: List<&2, U32>) -> List<&2, U32>:
  Fe.to_bytes(run(k, Fe.from_bytes(u)))

# the base point, u = 9
def base() -> List<&2, U32>:
  [9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

# the public key of a secret: X25519(k, 9)
def public(k: List<&2, U32>) -> List<&2, U32>:
  scalarmult(k, base())

# Key agreement (RFC 7748 section 6.1, RFC 8446 section 7.4.2)
# ------------------------------------------------------------

def is32(xs: List<&2, U32>) -> Bool:
  Nat.is_eq(Bytes.length(xs), 32n)

def shared.fin(z: Bool, s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match z:
    case True{}:
      None{}
    case False{}:
      Some{s}

# a computed secret: None if it is all zero (compared in constant shape)
def shared.out(+s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  shared.fin(Bytes.eq(s, Bytes.zeros(32n)), s)

def shared.if(ok: Bool, k: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      shared.out(scalarmult(k, peer))

# the shared secret of my k and the peer's public value: Some{32 bytes}, or
# None{} when either is not 32 bytes or the secret is all zero
def shared(+k: List<&2, U32>, +peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  shared.if(Bool.and(is32(k), is32(peer)), k, peer)
