# Secp256k1: the secp256k1 curve (SEC 2 §2.4.1) with ECDSA (FIPS 186-5
# §6.4, RFC 6979 deterministic nonces) and Schnorr signatures (BIP340),
# in pure Bend.
#
#   import ../bcrypto_secp256k1/Secp256k1.bend as K
#
#   K.ecdsa_sign(d, msg)      Some{(r, s)} 32-byte each; None for d out of range
#   K.ecdsa_verify(q, msg, r, s) Bool, q is a compressed SEC 1 public key
#   K.schnorr_sign(d, msg, aux)  Some{64 bytes} (R.x || s); None for d out of range
#   K.schnorr_verify(px, msg, sig) Bool, px is the 32-byte x of an even-y key
#   K.mul_g(k), K.mul(k, p)      scalar multiplication, affine out
#   K.encode(p), K.decode(bs)    compressed SEC 1 (33 bytes, 02/03 || X)
#   K.on_curve(p)               y^2 = x^3 + 7 (mod p)
#
# Numbers: a field element is sixteen 16-bit limbs, least significant first
# (the bend-tls p256 layout), so every limb product fits in a U32 and the
# arithmetic is straight U32 code. Bytes cross the boundary only in
# of_bytes/to_bytes. The field prime is p = 2^256 - 2^32 - 977, so a
# 512-bit product is folded with hi*(2^32 + 977) + lo: a few passes reach
# 256 bits. The group order is n; scalar arithmetic modulo n reduces a
# 512-bit product by binary long division (mod_n), and inverts by Fermat
# (n is prime).
#
# Nothing here is constant time; Bend promises no timing. A full 256-bit
# scalar multiplication is far too large to normalise in the proof
# checker, so LAWS.bend proves the small pieces (limb field operations,
# point addition/doubling on small coordinates, tagged hashes) by
# evaluation, and Check.bend runs the published full-width vectors
# (BIP340's CSV, ECDSA signatures made by python-ecdsa) at runtime.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha256/Sha256.bend as H

# Field elements: sixteen 16-bit limbs, least significant first
# -------------------------------------------------------------

def Fe() -> Data:
  List<&2, U32>

def mask16() -> U32:
  65535

# p = 2^256 - 2^32 - 977 = ffffffff ffffffff ffffffff ffffffff
#                          ffffffff ffffffff fffffffe fffffc2f
def P() -> Fe:
  [64559, 65535, 65534, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535]

# n, the order of G = ffffffff ffffffff ffffffff fffffffe
#                     baaedce6 af48a03b bfd25e8c d0364141
def N() -> Fe:
  [16705, 53302, 24204, 49106, 41019, 44872, 56550, 47790, 65534, 65535, 65535, 65535, 65535, 65535, 65535, 65535]

def ZERO() -> Fe:
  List.replicate(U32, 16n, 0)

def ONE() -> Fe:
  1 <> List.replicate(U32, 15n, 0)

# a small number (below 2^16)
def of_u32(n: U32) -> Fe:
  n <> List.replicate(U32, 15n, 0)

def GX() -> Fe:
  [6040, 5880, 33115, 23026, 10457, 11726, 64731, 667, 2823, 52871, 25237, 21920, 48044, 63964, 26238, 31166]

def GY() -> Fe:
  [54456, 64272, 53391, 40007, 21529, 42629, 46152, 64791, 2216, 3601, 64508, 23972, 50277, 9891, 55927, 18490]

# p - 2, the exponent that inverts: x^(p-2) = 1/x (Fermat)
def P_M2() -> Fe:
  [64557, 65535, 65534, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535]

# (p + 1)/4, the exponent of a square root (p = 3 mod 4)
def P_SQRT() -> Fe:
  [65292, 49151, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 16383]

# n - 2, the exponent that inverts modulo n
def N_M2() -> Fe:
  [16703, 53302, 24204, 49106, 41019, 44872, 56550, 47790, 65534, 65535, 65535, 65535, 65535, 65535, 65535, 65535]

# Raw limb arithmetic
# -------------------
# Every helper walks least significant first. A limb is below 2^16, so a
# sum, a product, or a product plus two limbs fits in a U32 exactly.

# xs + ys + c, answering the limbs and the final carry as a Bool
def gadd(xs: List<&2, U32>, ys: List<&2, U32>, +c: U32, +acc: List<&2, U32>) -> List<&2, U32>:
  match xs ys:
    case Nil{} Nil{}:
      Bool.pick(List<&2, U32>, U32.is_zero(c), List.reverse(&2, U32, acc), List.append(&2, U32, List.reverse(&2, U32, acc), [1]))
    case Nil{} +h <> t:
      +s = U32.add(h, c)
      gadd(Nil{}, t, U32.shrn(s, 16n), U32.and(s, mask16()) <> acc)
    case +h <> t Nil{}:
      +s = U32.add(h, c)
      gadd(t, Nil{}, U32.shrn(s, 16n), U32.and(s, mask16()) <> acc)
    case +h <> t +h2 <> t2:
      +s = U32.add(U32.add(h, h2), c)
      gadd(t, t2, U32.shrn(s, 16n), U32.and(s, mask16()) <> acc)

def add_limbs(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  gadd(xs, ys, 0, Nil{})

# m * xs + c, m below 2^16
def mul_small.go(+m: U32, xs: List<&2, U32>, +c: U32, +acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Bool.pick(List<&2, U32>, U32.is_zero(c), List.reverse(&2, U32, acc), List.append(&2, U32, List.reverse(&2, U32, acc), [c]))
    case h <> t:
      +s = U32.add(U32.mul(h, m), c)
      mul_small.go(m, t, U32.shrn(s, 16n), U32.and(s, mask16()) <> acc)

def mul_small(m: U32, xs: List<&2, U32>) -> List<&2, U32>:
  mul_small.go(m, xs, 0, Nil{})

def shift(xs: List<&2, U32>, k: Nat) -> List<&2, U32>:
  match k:
    case 0n:
      xs
    case 1n+p:
      0 <> shift(xs, p)

# add c into the front limb, propagating the carry
def carry_in(+xs: List<&2, U32>, +c: U32) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> +t:
      +s = U32.add(h, c)
      Bool.pick(List<&2, U32>, U32.is_zero(U32.shrn(s, 16n)),
        U32.and(s, mask16()) <> t,
        U32.and(s, mask16()) <> carry_in(t, 1))

# one schoolbook row: acc += ai * b, starting at acc's front
def row.go(fuel: Nat, +ai: U32, +b: List<&2, U32>, +acc: List<&2, U32>, c: U32) -> List<&2, U32>:
  match fuel:
    case 0n:
      carry_in(acc, c)
    case 1n+f:
      match b:
        case Nil{}:
          carry_in(acc, c)
        case hb <> tb:
          match acc:
            case Nil{}:
              Nil{}
            case ha <> ta:
              +s = U32.add(U32.add(U32.mul(ai, hb), ha), c)
              U32.and(s, mask16()) <> row.go(f, ai, tb, ta, U32.shrn(s, 16n))

def row(ai: U32, b: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  row.go(16n, ai, b, acc, 0)

# acc += ai * b at offset i
def row_at.go(acc: List<&2, U32>, i: Nat, ai: U32, b: List<&2, U32>, pre: List<&2, U32>) -> List<&2, U32>:
  match acc:
    case Nil{}:
      Nil{}
    case h <> t:
      match i:
        case 0n:
          List.append(&2, U32, List.reverse(&2, U32, pre), row(ai, b, h <> t))
        case 1n+p:
          row_at.go(t, p, ai, b, h <> pre)

def zeros32() -> List<&2, U32>:
  List.replicate(U32, 32n, 0)

def product.go(fuel: Nat, +i: Nat, +a: List<&2, U32>, +b: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      match a:
        case Nil{}:
          acc
        case h <> t:
          product.go(f, Nat.add(i, 1n), t, b, row_at.go(acc, i, h, b, Nil{}))

# the 32-limb product of two 16-limb numbers
def product(a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  product.go(16n, 0n, a, b, zeros32())

def take16.go(fuel: Nat, xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      match xs:
        case Nil{}:
          List.reverse(&2, U32, acc)
        case h <> t:
          take16.go(f, t, h <> acc)

# the first sixteen limbs (zero-padded when shorter)
def take16(xs: List<&2, U32>) -> List<&2, U32>:
  take16.go(16n, xs, Nil{})

def drop16.go(xs: List<&2, U32>, i: Nat) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      match i:
        case 0n:
          h <> t
        case 1n+p:
          drop16.go(t, p)

def ge.go(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  match a b:
    case Nil{} Nil{}:
      True{}
    case Nil{} _:
      False{}
    case _ Nil{}:
      True{}
    case +h <> t +h2 <> t2:
      +c = U32.cmp(h, h2)
      Bool.pick(Bool, Cmp.is_eq(c), ge.go(t, t2), Bool.pick(Bool, Cmp.is_gt(c), True{}, False{}))

def strip(xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case +h <> +t:
      Bool.pick(List<&2, U32>, U32.is_zero(h), strip(t), h <> t)

# compare as numbers: leading zero limbs do not count, and a longer
# number is larger
def ge_num(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  +ra = strip(List.reverse(&2, U32, a))
  +rb = strip(List.reverse(&2, U32, b))
  +la = B.length(ra)
  +lb = B.length(rb)
  Bool.pick(Bool, Nat.is_gt(la, lb), True{},
    Bool.pick(Bool, Nat.is_lt(la, lb), False{}, ge.go(ra, rb)))

def ge16(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  ge_num(a, b)

# a - b - br, br 0 or 1
def sub_limbs(a: List<&2, U32>, b: List<&2, U32>, +br: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} Nil{}:
      List.reverse(&2, U32, acc)
    case +h <> t +h2 <> t2:
      +b2 = U32.add(h2, br)
      +d = U32.sub(h, b2)
      sub_limbs(t, t2, Bool.pick(U32, U32.is_lt(h, b2), 1, 0), U32.and(d, mask16()) <> acc)
    case +h <> t Nil{}:
      +d = U32.sub(h, br)
      sub_limbs(t, Nil{}, Bool.pick(U32, U32.is_lt(h, br), 1, 0), U32.and(d, mask16()) <> acc)
    case Nil{} _:
      Nil{}

def pad16(xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.replicate(U32, 16n, 0)
    case h <> t:
      h <> pad16(t)

def final1(+xs: List<&2, U32>) -> List<&2, U32>:
  Bool.pick(List<&2, U32>, ge16(xs, P()), sub_limbs(xs, P(), 0, Nil{}), xs)

def final.go(fuel: Nat, ys: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ys
    case 1n+f:
      final.go(f, final1(ys))

def final(xs: List<&2, U32>) -> List<&2, U32>:
  take16(final.go(2n, pad16(xs)))

# one fold: x = hi*2^256 + lo becomes lo + hi*(2^32 + 977)
def fold1(+xs: List<&2, U32>) -> List<&2, U32>:
  +lo = take16(xs)
  +hi = drop16.go(xs, 16n)
  add_limbs(lo, add_limbs(shift(hi, 2n), mul_small(977, hi)))

def reduce(xs: List<&2, U32>) -> List<&2, U32>:
  final(fold1(fold1(fold1(fold1(xs)))))

# Field arithmetic modulo p
# -------------------------

def fmul(a: Fe, b: Fe) -> Fe:
  reduce(product(a, b))

def fsqr(+a: Fe) -> Fe:
  fmul(a, a)

# 2^32 + 977, the value 2^256 is congruent to modulo p
def C2577() -> Fe:
  [977, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

def fadd(a: Fe, b: Fe) -> Fe:
  final(add_limbs(a, b))

# a - b: when a borrows, a - b + 2^256 is corrected by subtracting
# 2^32 + 977, since 2^256 = (2^32 + 977) mod p
def fsub(+a: Fe, +b: Fe) -> Fe:
  +br = Bool.pick(U32, ge16(a, b), 0, 1)
  +d = sub_limbs(a, b, 0, Nil{})
  Bool.pick(Fe, U32.is_eq(br, 1), final(sub_limbs(d, C2577(), 0, Nil{})), final(d))

# 0 - a
def fneg(a: Fe) -> Fe:
  fsub(ZERO(), a)

def feq(a: Fe, b: Fe) -> Bool:
  match a b:
    case Nil{} Nil{}:
      True{}
    case h <> t h2 <> t2:
      Bool.and(U32.is_eq(h, h2), feq(t, t2))
    case _ _:
      False{}

def fis_zero(a: Fe) -> Bool:
  match a:
    case Nil{}:
      True{}
    case +h <> t:
      Bool.and(U32.is_zero(h), fis_zero(t))

def is_odd(a: Fe) -> Bool:
  match a:
    case Nil{}:
      False{}
    case h <> _:
      U32.is_eq(U32.and(h, 1), 1)

# one square-and-multiply bit: acc squared, times base when the bit is set
def pow_bit(b: Bool, +base: Fe, sq: Fe) -> Fe:
  match b:
    case True{}:
      fmul(sq, base)
    case False{}:
      sq

# the bits of w from the most significant, 16 down to 1 (fuel counts them)
def pow_limb(fuel: Nat, +w: U32, +base: Fe, acc: Fe) -> Fe:
  match fuel:
    case 0n:
      acc
    case 1n+(+f):
      +sq = fsqr(acc)
      +bit = U32.is_eq(U32.and(1, U32.shrn(w, f)), 1)
      pow_limb(f, w, base, pow_bit(bit, base, sq))

# ws most significant limb first
def pow_limbs(ws: List<&2, U32>, +base: Fe, acc: Fe) -> Fe:
  match ws:
    case Nil{}:
      acc
    case w <> t:
      pow_limbs(t, base, pow_limb(16n, w, base, acc))

# a^e mod p, e sixteen limbs
def fpow(a: Fe, e: Fe) -> Fe:
  pow_limbs(List.reverse(&2, U32, e), a, ONE())

# 1/a mod p: a^(p-2); 0 stays 0
def finv(a: Fe) -> Fe:
  fpow(a, P_M2())

# a square root when one exists: a^((p+1)/4); check its square against a
def fsqrt(a: Fe) -> Fe:
  fpow(a, P_SQRT())

# Bytes <-> limbs
# --------------
# 32 bytes, big-endian, are sixteen limbs, big-endian bytes grouped in
# pairs from the least significant end.

def of_bytes.go(bs: List<&2, U32>) -> Fe:
  match bs:
    case Nil{}:
      Nil{}
    case b0 <> t:
      match t:
        case Nil{}:
          [b0]
        case b1 <> t2:
          U32.add(b0, U32.shln(b1, 8n)) <> of_bytes.go(t2)

# 32 big-endian bytes as a field element (left-padded when shorter,
# the leftmost 32 kept when longer)
def of_bytes(bs: List<&2, U32>) -> Fe:
  +t = B.take(bs, 32n)
  +z = B.append(B.zeros(Nat.sub(32n, B.length(t))), t)
  of_bytes.go(List.reverse(&2, U32, z))

def to_bytes.go(xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case +h <> t:
      to_bytes.go(t, U32.shrn(h, 8n) <> U32.and(h, 255) <> acc)

# 32 big-endian bytes of a field element
def to_bytes(a: Fe) -> List<&2, U32>:
  List.reverse(&2, U32, to_bytes.go(a, Nil{}))

# Scalars modulo n
# ----------------
# A scalar is the same sixteen-limb shape, below n. n is odd and prime.

# 2^256 - n, the value 2^256 is congruent to modulo n
def CN() -> Fe:
  [48831, 12233, 41331, 16429, 24516, 20663, 8985, 17745, 1, 0, 0, 0, 0, 0, 0, 0]

# xs < 2n -> xs mod n (one subtraction)
def nfin(+xs: List<&2, U32>) -> Fe:
  Bool.pick(Fe, ge_num(xs, N()), take16(sub_limbs(xs, N(), 0, Nil{})), take16(xs))

def nadd(a: Fe, b: Fe) -> Fe:
  nfin(add_limbs(a, b))

# a - b mod n
def nsub(+a: Fe, +b: Fe) -> Fe:
  +br = Bool.pick(U32, ge16(a, b), 0, 1)
  +d = sub_limbs(a, b, 0, Nil{})
  Bool.pick(Fe, U32.is_eq(br, 1), add_limbs(d, N()), d)

# xs << 1, answering the limbs and the carry out
def shl1.go(xs: List<&2, U32>, +c: U32, acc: List<&2, U32>) -> List<&2, U32> & U32:
  match xs:
    case Nil{}:
      (List.reverse(&2, U32, acc), c)
    case h <> t:
      +s = U32.add(U32.shln(h, 1n), c)
      shl1.go(t, U32.shrn(s, 16n), U32.and(s, mask16()) <> acc)

# one long-division bit: r = (2r + bit) mod n, r below n
def nbit.step(pair: List<&2, U32> & U32, bit: Bool) -> Fe:
  match pair:
    case (d, c):
      +v = add_limbs(d, [Bool.pick(U32, bit, 1, 0)])
      Bool.pick(Fe,
        U32.is_eq(c, 1),
        take16(add_limbs(v, CN())),
        Bool.pick(Fe, ge_num(v, N()), take16(sub_limbs(v, N(), 0, Nil{})), take16(v)))

def nbit(bit: Bool, r: Fe) -> Fe:
  nbit.step(shl1.go(r, 0, Nil{}), bit)

def nmod_limb(fuel: Nat, +w: U32, r: Fe) -> Fe:
  match fuel:
    case 0n:
      r
    case 1n+(+f):
      nmod_limb(f, w, nbit(U32.is_eq(U32.and(1, U32.shrn(w, f)), 1), r))

def nmod.go(ws: List<&2, U32>, r: Fe) -> Fe:
  match ws:
    case Nil{}:
      r
    case w <> t:
      nmod.go(t, nmod_limb(16n, w, r))

# xs mod n, xs any length (the 512-bit products of nmul included)
def nmod(xs: List<&2, U32>) -> Fe:
  nmod.go(List.reverse(&2, U32, xs), ZERO())

def nmul(a: Fe, b: Fe) -> Fe:
  nmod(product(a, b))

def nsqr(+a: Fe) -> Fe:
  nmul(a, a)

def npow_bit(b: Bool, +base: Fe, sq: Fe) -> Fe:
  match b:
    case True{}:
      nmul(sq, base)
    case False{}:
      sq

def npow_limb(fuel: Nat, +w: U32, +base: Fe, acc: Fe) -> Fe:
  match fuel:
    case 0n:
      acc
    case 1n+(+f):
      npow_limb(f, w, base, npow_bit(U32.is_eq(U32.and(1, U32.shrn(w, f)), 1), base, nsqr(acc)))

def npow_limbs(ws: List<&2, U32>, +base: Fe, acc: Fe) -> Fe:
  match ws:
    case Nil{}:
      acc
    case w <> t:
      npow_limbs(t, base, npow_limb(16n, w, base, acc))

# 1/a mod n: a^(n-2); 0 stays 0
def ninv(a: Fe) -> Fe:
  npow_limbs(List.reverse(&2, U32, N_M2()), a, ONE())


# Points
# ------
# An affine point is infinity or (x, y); a Jacobian point is infinity or
# (X, Y, Z) = (X/Z^2, Y/Z^3), so a scalar multiplication needs one
# inversion, at the end.

type Aff is Data:
  Inf{}
  Pt{x: Fe, y: Fe}

type Jac is Data:
  JInf{}
  J{x: Fe, y: Fe, z: Fe}

# G, the base point
def G() -> Aff:
  Pt{GX(), GY()}

# y^2 = x^3 + 7 (mod p)
def on_curve(p: Aff) -> Bool:
  match p:
    case Inf{}:
      True{}
    case Pt{+x, y}:
      feq(fsqr(y), fadd(fmul(fsqr(x), x), of_u32(7)))

# compressed SEC 1 (§2.3.3): 02/03 || X, and 00 for infinity
def encode(p: Aff) -> List<&2, U32>:
  match p:
    case Inf{}:
      [0]
    case Pt{x, y}:
      B.append([Bool.pick(U32, is_odd(y), 3, 2)], to_bytes(x))

# keep y or its negation so the parity is the one the prefix asks for
def parity(want: Bool, yodd: Bool, x: Fe, +y: Fe) -> Aff:
  match want:
    case True{}:
      match yodd:
        case True{}:
          Pt{x, y}
        case False{}:
          Pt{x, fneg(y)}
    case False{}:
      match yodd:
        case True{}:
          Pt{x, fneg(y)}
        case False{}:
          Pt{x, y}

def decode_y(ok: Bool, want: Bool, x: Fe, +y: Fe) -> Maybe<&2, Aff>:
  match ok:
    case False{}:
      None{}
    case True{}:
      Some{parity(want, is_odd(y), x, y)}

# the square root of x^3 + 7, checked
def decode_x(want: Bool, +x: Fe) -> Maybe<&2, Aff>:
  +rhs = fadd(fmul(fsqr(x), x), of_u32(7))
  +y = fsqrt(rhs)
  decode_y(feq(fsqr(y), rhs), want, x, y)

def decode_lt(lt: Bool, want: Bool, t: List<&2, U32>) -> Maybe<&2, Aff>:
  match lt:
    case False{}:
      None{}
    case True{}:
      decode_x(want, of_bytes(t))

def decode_tag(ok: Bool, want: Bool, +t: List<&2, U32>) -> Maybe<&2, Aff>:
  match ok:
    case False{}:
      None{}
    case True{}:
      decode_lt(Bool.and(Nat.is_eq(B.length(t), 32n), Bool.not(ge16(of_bytes(t), P()))), want, t)

# compressed SEC 1 (§2.3.4): 33 bytes 02/03 || X with X below p and
# x^3 + 7 a square; None for anything else
def decode(bs: List<&2, U32>) -> Maybe<&2, Aff>:
  match bs:
    case Nil{}:
      None{}
    case +h <> t:
      decode_tag(Bool.or(U32.is_eq(h, 2), U32.is_eq(h, 3)), U32.is_eq(h, 3), t)

def jac_of(p: Aff) -> Jac:
  match p:
    case Inf{}:
      JInf{}
    case Pt{x, y}:
      J{x, y, ONE()}

def dbl2(+a: Fe) -> Fe:
  fadd(a, a)

def dbl4(+a: Fe) -> Fe:
  dbl2(dbl2(a))

def dbl8(+a: Fe) -> Fe:
  dbl2(dbl4(a))

# dbl-2009-l (a = 0): 2M + 5S
def double.go(+x1: Fe, +y1: Fe, +z1: Fe) -> Jac:
  +a = fsqr(x1)
  +b = fsqr(y1)
  +c = fsqr(b)
  +d = dbl2(fsub(fsub(fsqr(fadd(x1, b)), a), c))
  +e = fadd(dbl2(a), a)
  +f = fsqr(e)
  +x3 = fsub(f, dbl2(d))
  +y3 = fsub(fmul(e, fsub(d, x3)), dbl8(c))
  J{x3, y3, fmul(dbl2(y1), z1)}

def double.case(yz: Bool, +x1: Fe, +y1: Fe, +z1: Fe) -> Jac:
  match yz:
    case True{}:
      JInf{}
    case False{}:
      double.go(x1, y1, z1)

def double(p: Jac) -> Jac:
  match p:
    case JInf{}:
      JInf{}
    case J{x, +y, z}:
      double.case(fis_zero(y), x, y, z)

# add-2007-bl: 11M + 5S
def add.fin(+z1: Fe, +z2: Fe, +z1z1: Fe, +z2z2: Fe, +u1: Fe, +s1: Fe, +h: Fe, +rr: Fe) -> Jac:
  +i = fsqr(dbl2(h))
  +j = fmul(h, i)
  +v = fmul(u1, i)
  +x3 = fsub(fsub(fsqr(rr), j), dbl2(v))
  +y3 = fsub(fmul(rr, fsub(v, x3)), fmul(dbl2(s1), j))
  J{x3, y3, fmul(fsub(fsub(fsqr(fadd(z1, z2)), z1z1), z2z2), h)}

def add.case(hz: Bool, rz: Bool, +x1: Fe, +y1: Fe, +z1: Fe, +z2: Fe, +z1z1: Fe, +z2z2: Fe, +u1: Fe, +s1: Fe, +h: Fe, +rr: Fe) -> Jac:
  match hz:
    case True{}:
      match rz:
        case True{}:
          double.go(x1, y1, z1)
        case False{}:
          JInf{}
    case False{}:
      add.fin(z1, z2, z1z1, z2z2, u1, s1, h, rr)

def add.go(+x1: Fe, +y1: Fe, +z1: Fe, +x2: Fe, +y2: Fe, +z2: Fe) -> Jac:
  +z1z1 = fsqr(z1)
  +z2z2 = fsqr(z2)
  +u1 = fmul(x1, z2z2)
  +u2 = fmul(x2, z1z1)
  +s1 = fmul(fmul(y1, z2), z2z2)
  +s2 = fmul(fmul(y2, z1), z1z1)
  +h = fsub(u2, u1)
  +rr = dbl2(fsub(s2, s1))
  add.case(fis_zero(h), fis_zero(rr), x1, y1, z1, z2, z1z1, z2z2, u1, s1, h, rr)

def add.j(+x1: Fe, +y1: Fe, +z1: Fe, q: Jac) -> Jac:
  match q:
    case JInf{}:
      J{x1, y1, z1}
    case J{x2, y2, z2}:
      add.go(x1, y1, z1, x2, y2, z2)

# P + Q, the point at infinity the identity on either side
def add(p: Jac, q: Jac) -> Jac:
  match p:
    case JInf{}:
      q
    case J{x1, y1, z1}:
      add.j(x1, y1, z1, q)

# the affine point; None for infinity
def to_affine(j: Jac) -> Maybe<&2, Aff>:
  match j:
    case JInf{}:
      None{}
    case J{x, y, z}:
      +zi = finv(z)
      +zi2 = fsqr(zi)
      Some{Pt{fmul(x, zi2), fmul(y, fmul(zi2, zi))}}

# Scalar multiplication
# ---------------------
# Double and add over the scalar's 256 bits, most significant first.
# k's bit i (i below 256) is limb i/16, bit i mod 16.

def bit_at(+i: Nat, +k: Fe) -> Bool:
  U32.is_eq(U32.and(1, U32.shrn(B.get(k, Nat.div(i, 16n)), Nat.mod(i, 16n))), 1)

def mul_step(b: Bool, +p: Jac, acc: Jac) -> Jac:
  match b:
    case True{}:
      add(double(acc), p)
    case False{}:
      double(acc)

def mul.go(fuel: Nat, +k: Fe, +p: Jac, acc: Jac) -> Jac:
  match fuel:
    case 0n:
      acc
    case 1n+(+f):
      mul.go(f, k, p, mul_step(bit_at(f, k), p, acc))

def aff_or_inf(m: Maybe<&2, Aff>) -> Aff:
  match m:
    case None{}:
      Inf{}
    case Some{a}:
      a

# kP
def mul(k: Fe, p: Aff) -> Aff:
  aff_or_inf(to_affine(mul.go(256n, k, jac_of(p), JInf{})))

# kG
def mul_g(k: Fe) -> Aff:
  mul(k, G())

# ECDSA (FIPS 186-5 §6.4) with RFC 6979 deterministic nonces
# ----------------------------------------------------------

type Sig is Data:
  Sig{r: List<&2, U32>, s: List<&2, U32>}

def x_of(a: Aff) -> Fe:
  match a:
    case Inf{}:
      ZERO()
    case Pt{x, y}:
      x

def y_of(a: Aff) -> Fe:
  match a:
    case Inf{}:
      ZERO()
    case Pt{x, y}:
      y

# the digest as a scalar: its leftmost 256 bits, mod n
def e_of(h: List<&2, U32>) -> Fe:
  nmod(of_bytes(h))

# a scalar in [1, n-1]
def valid_scalar(+a: Fe) -> Bool:
  Bool.and(Bool.not(fis_zero(a)), Bool.not(ge16(a, N())))

def is32(xs: List<&2, U32>) -> Bool:
  Nat.is_eq(B.length(xs), 32n)

# HMAC-SHA256
def mac(k: List<&2, U32>, m: List<&2, U32>) -> List<&2, U32>:
  H.hmac(k, m)

# The RFC 6979 HMAC-DRBG state: K and V
type Drbg is Data:
  Drbg{k: List<&2, U32>, v: List<&2, U32>}

def drbg0() -> Drbg:
  Drbg{B.repeat_byte(0, 32n), B.repeat_byte(1, 32n)}

# K = HMAC(K, V || extra); V = HMAC(K, V)
def drbg_next.mk(+k2: List<&2, U32>, +v: List<&2, U32>) -> Drbg:
  Drbg{k2, mac(k2, v)}

def drbg_next(st: Drbg, extra: List<&2, U32>) -> Drbg:
  match st:
    case Drbg{+k, +v}:
      drbg_next.mk(mac(k, B.append(v, extra)), v)

def drbg_init.step(st: Drbg, d: List<&2, U32>, h: List<&2, U32>) -> Drbg:
  drbg_next(st, B.append([1], B.append(d, h)))

# RFC 6979 §3.2 steps a-g over (d, h), h = bits2octets(hash)
def drbg_init(+d: List<&2, U32>, +h: List<&2, U32>) -> Drbg:
  drbg_init.step(drbg_next(drbg0(), B.append([0], B.append(d, h))), d, h)

# a candidate signature and whether it is usable (k, r, s all nonzero);
# r and s are computed even when k is unusable: the loop needs one shape
type Cand is Data:
  Cand{go: Bool, r: Fe, s: Fe}

def sign_cand(+k: Fe, +d: Fe, +e: Fe) -> Cand:
  +r = nmod(x_of(mul_g(k)))
  +s = nmul(ninv(k), nadd(e, nmul(r, d)))
  Cand{Bool.and(valid_scalar(k), Bool.and(Bool.not(fis_zero(r)), Bool.not(fis_zero(s)))), r, s}

# The RFC 6979 loop: on a rejected candidate, K = HMAC(K, V || 0x00) and
# V = HMAC(K, V), then the next candidate V = HMAC(K, V).
def sign_dec(fuel: Nat, +d: Fe, +e: Fe, +K: List<&2, U32>, +v: List<&2, U32>, c: Cand) -> Maybe<&2, Sig>:
  match fuel:
    case 0n:
      None{}
    case 1n+(+f):
      match c:
        case Cand{go, r, s}:
          match go:
            case True{}:
              Some{Sig{to_bytes(r), to_bytes(s)}}
            case False{}:
              +k2 = mac(K, B.append(v, [0]))
              +v2 = mac(k2, v)
              +v3 = mac(k2, v2)
              sign_dec(f, d, e, k2, v3, sign_cand(nmod(of_bytes(v3)), d, e))

def ecdsa_sign.st(st: Drbg, +d: Fe, +e: Fe) -> Maybe<&2, Sig>:
  match st:
    case Drbg{+K, +V}:
      +v0 = mac(K, V)
      sign_dec(64n, d, e, K, v0, sign_cand(nmod(of_bytes(v0)), d, e))

def ecdsa_sign.go(ok: Bool, +d: List<&2, U32>, msg: List<&2, U32>) -> Maybe<&2, Sig>:
  match ok:
    case False{}:
      None{}
    case True{}:
      +e = e_of(H.hash(msg))
      ecdsa_sign.st(drbg_init(d, to_bytes(e)), of_bytes(d), e)

# FIPS 186-5 §6.4.1: d in [1, n-1]; the nonce from RFC 6979 over
# (d, SHA-256(msg)); r = x(kG) mod n, s = k^-1 (e + r d) mod n; None when
# the key is out of range or 64 nonces in a row gave r = 0 or s = 0
def ecdsa_sign(+d: List<&2, U32>, msg: List<&2, U32>) -> Maybe<&2, Sig>:
  ecdsa_sign.go(Bool.and(is32(d), valid_scalar(of_bytes(d))), d, msg)

def ecdsa_verify.pt(m: Maybe<&2, Aff>, r: Fe) -> Bool:
  match m:
    case None{}:
      False{}
    case Some{a}:
      feq(nmod(x_of(a)), r)

def ecdsa_verify.go(q: Aff, +r: Fe, s: Fe, e: Fe) -> Bool:
  +w = ninv(s)
  +u1 = nmul(e, w)
  +u2 = nmul(r, w)
  p1 p2 = mul_g(u1) mul(u2, q)
  ecdsa_verify.pt(to_affine(add(jac_of(p1), jac_of(p2))), r)

def ecdsa_verify.key(m: Maybe<&2, Aff>, r: Fe, s: Fe, e: Fe) -> Bool:
  match m:
    case None{}:
      False{}
    case Some{q}:
      ecdsa_verify.go(q, r, s, e)

def ecdsa_verify.rs(ok: Bool, q: List<&2, U32>, r: List<&2, U32>, s: List<&2, U32>, e: Fe) -> Bool:
  match ok:
    case False{}:
      False{}
    case True{}:
      ecdsa_verify.key(decode(q), of_bytes(r), of_bytes(s), e)

# FIPS 186-5 §6.4.2: r and s in [1, n-1], q a compressed public key,
# R = u1 G + u2 Q with u1 = e s^-1, u2 = r s^-1, and r = x(R) mod n
def ecdsa_verify(q: List<&2, U32>, msg: List<&2, U32>, +r: List<&2, U32>, +s: List<&2, U32>) -> Bool:
  ecdsa_verify.rs(
    Bool.and(is32(r), Bool.and(is32(s),
      Bool.and(valid_scalar(of_bytes(r)), valid_scalar(of_bytes(s))))),
    q, r, s, e_of(H.hash(msg)))

# Schnorr (BIP340)
# ----------------

def ascii(s: String) -> List<&2, U32>:
  B.ascii_bytes(s)

# tagged_hash(tag, msg) = SHA256(SHA256(tag) || SHA256(tag) || msg)
def tag_hash(tag: String, msg: List<&2, U32>) -> List<&2, U32>:
  +th = H.hash(ascii(tag))
  H.hash(B.append(B.append(th, th), msg))

# the x coordinate's point with even y, or None when x is not below p or
# x^3 + 7 is not a square (BIP340 lift_x)
def lift_x.even(odd: Bool, +x: Fe, +y: Fe) -> Aff:
  match odd:
    case True{}:
      Pt{x, fneg(y)}
    case False{}:
      Pt{x, y}

def lift_x.chk(ok: Bool, +x: Fe, +y: Fe) -> Maybe<&2, Aff>:
  match ok:
    case False{}:
      None{}
    case True{}:
      Some{lift_x.even(is_odd(y), x, y)}

def lift_x.lt(lt: Bool, +x: Fe) -> Maybe<&2, Aff>:
  match lt:
    case False{}:
      None{}
    case True{}:
      +rhs = fadd(fmul(fsqr(x), x), of_u32(7))
      +y = fsqrt(rhs)
      lift_x.chk(feq(fsqr(y), rhs), x, y)

# x (32 bytes) below p
def lift_x(+px: List<&2, U32>) -> Maybe<&2, Aff>:
  +x = of_bytes(px)
  lift_x.lt(Bool.and(is32(px), Bool.not(ge16(x, P()))), x)

# d or n - d, so the key has even y
def even_scalar(odd: Bool, +d: Fe) -> Fe:
  match odd:
    case True{}:
      nsub(N(), d)
    case False{}:
      d

def eq_zero(+a: Fe) -> Bool:
  fis_zero(a)

def schnorr_sign.k(bad: Bool, +dd: Fe, +px: Fe, msg: List<&2, U32>, +k0: Fe) -> Maybe<&2, List<&2, U32>>:
  match bad:
    case True{}:
      None{}
    case False{}:
      +R = mul_g(k0)
      +kk = even_scalar(is_odd(y_of(R)), k0)
      +e = nmod(of_bytes(tag_hash("BIP0340/challenge", B.append(B.append(to_bytes(x_of(R)), to_bytes(px)), msg))))
      +s = nadd(kk, nmul(e, dd))
      Some{B.append(to_bytes(x_of(R)), to_bytes(s))}

def schnorr_sign.go(ok: Bool, d: List<&2, U32>, +msg: List<&2, U32>, aux: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      +d0 = of_bytes(d)
      +P = mul_g(d0)
      +dd = even_scalar(is_odd(y_of(P)), d0)
      +t = B.xor(to_bytes(dd), tag_hash("BIP0340/aux", aux))
      +rand = tag_hash("BIP0340/nonce", B.append(B.append(t, to_bytes(x_of(P))), msg))
      +k0 = nmod(of_bytes(rand))
      schnorr_sign.k(eq_zero(k0), dd, x_of(P), msg, k0)

# BIP340 §2.2 sign(d, msg, aux): None when d is not in [1, n-1] or the
# nonce is zero; the signature is R.x || s
def schnorr_sign(+d: List<&2, U32>, msg: List<&2, U32>, +aux: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  schnorr_sign.go(Bool.and(is32(d), Bool.and(is32(aux), valid_scalar(of_bytes(d)))), d, msg, aux)

def schnorr_verify.r(m: Maybe<&2, Aff>, r: Fe) -> Bool:
  match m:
    case None{}:
      False{}
    case Some{+R}:
      Bool.and(Bool.not(is_odd(y_of(R))), feq(x_of(R), r))

def schnorr_verify.key(m: Maybe<&2, Aff>, +r: Fe, s: Fe, msg: List<&2, U32>) -> Bool:
  match m:
    case None{}:
      False{}
    case Some{+P}:
      +e = nmod(of_bytes(tag_hash("BIP0340/challenge",
        B.append(B.append(to_bytes(r), to_bytes(x_of(P))), msg))))
      p1 p2 = mul_g(s) mul(nsub(N(), e), P)
      schnorr_verify.r(to_affine(add(jac_of(p1), jac_of(p2))), r)

def schnorr_verify.req(ok: Bool, px: List<&2, U32>, msg: List<&2, U32>, +sig: List<&2, U32>) -> Bool:
  match ok:
    case False{}:
      False{}
    case True{}:
      +r = of_bytes(B.take(sig, 32n))
      +s = of_bytes(B.drop(sig, 32n))
      schnorr_verify.key(lift_x(px), r, s, msg)

# BIP340 §2.3 verify(px, msg, sig): px below p, r below p, s below n,
# sig 64 bytes, and R = s G - e P has even y and x = r
def schnorr_verify(+px: List<&2, U32>, msg: List<&2, U32>, +sig: List<&2, U32>) -> Bool:
  +r = of_bytes(B.take(sig, 32n))
  +s = of_bytes(B.drop(sig, 32n))
  schnorr_verify.req(
    Bool.and(is32(px), Bool.and(Nat.is_eq(B.length(sig), 64n),
      Bool.and(Bool.not(ge16(r, P())), Bool.not(ge16(s, N()))))),
    px, msg, sig)

# ECDH: the shared secret is the x-coordinate of d * peer, 32 bytes.
def ecdh.pt(p: Aff) -> Maybe<&2, List<&2, U32>>:
  match p:
    case Inf{}:
      None{}
    case Pt{x, _}:
      Some{to_bytes(x)}

def ecdh.shared(p: Aff, +d: Fe) -> Maybe<&2, List<&2, U32>>:
  ecdh.pt(mul(d, p))

def ecdh.dec(m: Maybe<&2, Aff>, +d: Fe) -> Maybe<&2, List<&2, U32>>:
  match m:
    case None{}:
      None{}
    case Some{p}:
      ecdh.shared(p, d)

def ecdh.if(ok: Bool, +peer: List<&2, U32>, +d: Fe) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      ecdh.dec(decode(peer), d)
    case False{}:
      None{}

def ecdh(+d: List<&2, U32>, +peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  +sd = of_bytes(d)
  ecdh.if(Bool.and(is32(d), valid_scalar(sd)), peer, sd)
