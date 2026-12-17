# X448: X448 Diffie-Hellman on Curve448 (RFC 7748 section 5), in pure Bend.
#
#   import ../bcrypto_x448/X448.bend as X
#
#   X.public(k)             X448(k, 5): the public value, 56 little-endian bytes
#   X.shared(k, peer)       Some{56-byte secret}; None if either side is not 56
#                           bytes or the secret is all zero (RFC 8446 7.4.2)
#   X.scalarmult(k, u)      the raw X448 function on any byte strings
#   X.clamp(k)              decodeScalar448: k[0] &= 252, k[55] |= 128
#   X.bits(k)               the clamped scalar's bits 447 down to 0
#
# Numbers: a field element is a list of 16-bit limbs, least significant
# first, each limb a U32 below 2^16 (the bend-tls p256 layout), so every
# limb product fits in a U32. 448 = 28 * 16, so the field of
# p = 2^448 - 2^224 - 1 is 28 limbs. Modular multiplication is
# Montgomery's (R = 2^448): the schoolbook product into a 58-limb
# accumulator, then 28 reduction steps, then conditional subtractions.
# The context Ctx carries the modulus, its -m^-1 mod 2^16, and R^2 mod m;
# the arithmetic is generic over the modulus, so the laws prove the same
# code on a tiny field and a tiny curve.
#
# Nothing here is constant time; Bend promises no timing. A full 448-bit
# scalar multiplication is far too large to normalise in the proof
# checker, so LAWS.bend proves the small pieces (limb arithmetic, the
# Montgomery field laws on F_17, and the ladder against an independent
# affine scalar multiplication on a tiny Montgomery curve) by
# evaluation, and Check.bend runs the RFC 7748 vectors at runtime.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# Limbs: base 2^16, least significant first
# ----------------------------------------

def msk() -> U32:
  65535

# xs + ys + c, the limbs and the final carry
def ladd.go(xs: List<&2, U32>, ys: List<&2, U32>, +c: U32, +acc: List<&2, U32>) -> List<&2, U32>:
  match xs ys:
    case Nil{} Nil{}:
      Bool.pick(List<&2, U32>, U32.is_zero(c), List.reverse(&2, U32, acc), List.append(&2, U32, List.reverse(&2, U32, acc), [c]))
    case Nil{} +h <> t:
      +s = U32.add(h, c)
      ladd.go(Nil{}, t, U32.shrn(s, 16n), U32.and(s, msk()) <> acc)
    case +h <> t Nil{}:
      +s = U32.add(h, c)
      ladd.go(t, Nil{}, U32.shrn(s, 16n), U32.and(s, msk()) <> acc)
    case +h <> t +h2 <> t2:
      +s = U32.add(U32.add(h, h2), c)
      ladd.go(t, t2, U32.shrn(s, 16n), U32.and(s, msk()) <> acc)

def ladd(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  ladd.go(xs, ys, 0, Nil{})

# xs - ys (xs being the longer), the dropped borrow discarded
def lsub.go(xs: List<&2, U32>, ys: List<&2, U32>, +br: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match xs ys:
    case Nil{} Nil{}:
      List.reverse(&2, U32, acc)
    case +h <> t +h2 <> t2:
      +b2 = U32.add(h2, br)
      +d = U32.sub(h, b2)
      lsub.go(t, t2, Bool.pick(U32, U32.is_lt(h, b2), 1, 0), U32.and(d, msk()) <> acc)
    case +h <> t Nil{}:
      +d = U32.sub(h, br)
      lsub.go(t, Nil{}, Bool.pick(U32, U32.is_lt(h, br), 1, 0), U32.and(d, msk()) <> acc)
    case Nil{} _:
      Nil{}

def lsub(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  lsub.go(xs, ys, 0, Nil{})

# the list from the most significant end, its leading zeros removed
def rev_strip(xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case +h <> +t:
      Bool.pick(List<&2, U32>, U32.is_zero(h), rev_strip(t), h <> t)

def cmp_rev(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  match a b:
    case Nil{} Nil{}:
      True{}
    case Nil{} _:
      False{}
    case _ Nil{}:
      True{}
    case +h <> t +h2 <> t2:
      +c = U32.cmp(h, h2)
      Bool.pick(Bool, Cmp.is_eq(c), cmp_rev(t, t2), Bool.pick(Bool, Cmp.is_gt(c), True{}, False{}))

# a >= b as numbers
def ge_raw(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  +ra = rev_strip(List.reverse(&2, U32, a))
  +rb = rev_strip(List.reverse(&2, U32, b))
  +la = List.length(&2, U32, ra)
  +lb = List.length(&2, U32, rb)
  Bool.pick(Bool, Nat.is_gt(la, lb), True{}, Bool.pick(Bool, Nat.is_lt(la, lb), False{}, cmp_rev(ra, rb)))

def leq(xs: List<&2, U32>, ys: List<&2, U32>) -> Bool:
  match xs ys:
    case Nil{} Nil{}:
      True{}
    case +h <> t +h2 <> t2:
      Bool.and(U32.is_eq(h, h2), leq(t, t2))
    case _ _:
      False{}

def lzero(xs: List<&2, U32>) -> Bool:
  match xs:
    case Nil{}:
      True{}
    case +h <> t:
      Bool.and(U32.is_zero(h), lzero(t))

def fit(+n: Nat, +xs: List<&2, U32>) -> List<&2, U32>:
  List.take(&2, U32, List.append(&2, U32, xs, List.replicate(U32, Nat.sub(n, List.length(&2, U32, xs)), 0)), n)

# xs below 2m reduced below m
def norm1(+x: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  Bool.pick(List<&2, U32>, ge_raw(x, m), lsub(x, m), x)

# w * xs + c, w below 2^16
def mul_small.go(+w: U32, xs: List<&2, U32>, +c: U32, +acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Bool.pick(List<&2, U32>, U32.is_zero(c), List.reverse(&2, U32, acc), List.append(&2, U32, List.reverse(&2, U32, acc), [c]))
    case h <> t:
      +s = U32.add(U32.mul(h, w), c)
      mul_small.go(w, t, U32.shrn(s, 16n), U32.and(s, msk()) <> acc)

def mul_small(w: U32, xs: List<&2, U32>) -> List<&2, U32>:
  mul_small.go(w, xs, 0, Nil{})

# r added into t starting at limb i, the carry running through the rest of t
def add_shift.go(t: List<&2, U32>, i: Nat, r: List<&2, U32>, +c: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match t:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case ht <> tt:
      match i:
        case 0n:
          match r:
            case Nil{}:
              +s = U32.add(ht, c)
              add_shift.go(tt, 0n, Nil{}, U32.shrn(s, 16n), U32.and(s, msk()) <> acc)
            case hr <> tr:
              +s = U32.add(U32.add(ht, hr), c)
              add_shift.go(tt, 0n, tr, U32.shrn(s, 16n), U32.and(s, msk()) <> acc)
        case 1n+(+k):
          add_shift.go(tt, k, r, c, ht <> acc)

def add_shift(t: List<&2, U32>, r: List<&2, U32>, i: Nat) -> List<&2, U32>:
  add_shift.go(t, i, r, 0, Nil{})

# the schoolbook product into a 2n+2-limb accumulator
def product.go(fuel: Nat, +i: Nat, +a: List<&2, U32>, +b: List<&2, U32>, +t: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      t
    case 1n+(+f):
      match a:
        case Nil{}:
          t
        case h <> rest:
          product.go(f, Nat.add(i, 1n), rest, b, add_shift(t, mul_small(h, b), i))

def product(a: List<&2, U32>, b: List<&2, U32>, +n: Nat) -> List<&2, U32>:
  product.go(n, 0n, a, b, List.replicate(U32, Nat.add(Nat.add(n, n), 2n), 0))

def shift_down(xs: List<&2, U32>) -> List<&2, U32>:
  List.append(&2, U32, List.drop(&2, U32, xs, 1n), [0])

# n times: mu = t0 * n0 mod 2^16, t += mu*m, shift down
def redc_loop(fuel: Nat, +t: List<&2, U32>, +m: List<&2, U32>, +n0: U32) -> List<&2, U32>:
  match fuel:
    case 0n:
      t
    case 1n+(+f):
      +mu = U32.and(U32.mul(B.get(t, 0n), n0), msk())
      +t2 = add_shift(t, mul_small(mu, m), 0n)
      redc_loop(f, shift_down(t2), m, n0)

# conditional subtraction, a few times
def fin(fuel: Nat, +t: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      t
    case 1n+(+f):
      Bool.pick(List<&2, U32>, ge_raw(t, m), fin(f, lsub(t, m), m), t)

# a*b*R^-1 mod m, for a and b below m
def mont_mul(a: List<&2, U32>, b: List<&2, U32>, +m: List<&2, U32>, n0: U32) -> List<&2, U32>:
  +n = List.length(&2, U32, m)
  +t = product(a, fit(n, b), n)
  +u = redc_loop(n, t, m, n0)
  +r = fin(4n, u, m)
  fit(n, r)

# -m^-1 mod 2^16 by Newton's iteration (m odd)
def newton(fuel: Nat, +m0: U32, +x: U32) -> U32:
  match fuel:
    case 0n:
      U32.and(x, msk())
    case 1n+(+f):
      +t = U32.and(U32.mul(m0, x), msk())
      +d = U32.sub(2, t)
      newton(f, m0, U32.and(U32.mul(x, d), msk()))

def n0_of(m: List<&2, U32>) -> U32:
  match m:
    case Nil{}:
      0
    case +m0 <> _:
      U32.and(U32.sub(0, newton(5n, m0, m0)), msk())

# 2^k mod m by k doublings
def dbl_fuel(fuel: Nat, +x: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      x
    case 1n+(+f):
      dbl_fuel(f, norm1(ladd(x, x), m), m)

# R^2 mod m = 2^(32n) mod m
def r2_of(+m: List<&2, U32>) -> List<&2, U32>:
  dbl_fuel(Nat.mul(32n, List.length(&2, U32, m)), [1], m)

type Ctx is Data:
  Ctx{m: List<&2, U32>, n0: U32, r2: List<&2, U32>}

def ctx_of(+m: List<&2, U32>) -> Ctx:
  Ctx{m, n0_of(m), r2_of(m)}

def ctx_len(c: Ctx) -> Nat:
  match c:
    case Ctx{m, _, _}:
      List.length(&2, U32, m)

def ctx_m(c: Ctx) -> List<&2, U32>:
  match c:
    case Ctx{m, _, _}:
      m

def mmul(c: Ctx, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match c:
    case Ctx{+m, n0, _}:
      mont_mul(a, b, m, n0)

def msqr(c: Ctx, +a: List<&2, U32>) -> List<&2, U32>:
  mmul(c, a, a)

def madd(c: Ctx, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match c:
    case Ctx{+m, _, _}:
      fit(List.length(&2, U32, m), norm1(ladd(a, b), m))

def msub(c: Ctx, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match c:
    case Ctx{+m, _, _}:
      fit(List.length(&2, U32, m), norm1(ladd(a, lsub(m, b)), m))

def mneg(+c: Ctx, a: List<&2, U32>) -> List<&2, U32>:
  msub(c, List.replicate(U32, ctx_len(c), 0), a)

# x as Montgomery form (x below m)
def to_m(c: Ctx, x: List<&2, U32>) -> List<&2, U32>:
  match c:
    case Ctx{+m, n0, r2}:
      +n = List.length(&2, U32, m)
      mont_mul(fit(n, x), r2, m, n0)

def from_m(c: Ctx, x: List<&2, U32>) -> List<&2, U32>:
  match c:
    case Ctx{m, n0, _}:
      mont_mul(x, [1], m, n0)

def mone(c: Ctx) -> List<&2, U32>:
  to_m(c, [1])

def meq(xs: List<&2, U32>, ys: List<&2, U32>) -> Bool:
  leq(xs, ys)

def mzero(xs: List<&2, U32>) -> Bool:
  lzero(xs)

# m - small
def m_minus(m: List<&2, U32>, small: List<&2, U32>) -> List<&2, U32>:
  lsub(m, small)

# a^e in Montgomery form, e plain limbs, most significant first
def pow_bit(b: Bool, +base: List<&2, U32>, sq: List<&2, U32>, +c: Ctx) -> List<&2, U32>:
  match b:
    case True{}:
      mmul(c, sq, base)
    case False{}:
      sq

def pow_limb(fuel: Nat, +w: U32, +base: List<&2, U32>, acc: List<&2, U32>, +c: Ctx) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+(+f):
      +sq = msqr(c, acc)
      +bit = U32.is_eq(U32.and(1, U32.shrn(w, f)), 1)
      pow_limb(f, w, base, pow_bit(bit, base, sq, c), c)

def pow_limbs(ws: List<&2, U32>, +base: List<&2, U32>, acc: List<&2, U32>, +c: Ctx) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case w <> t:
      pow_limbs(t, base, pow_limb(16n, w, base, acc, c), c)

def mpow(+c: Ctx, base: List<&2, U32>, exp: List<&2, U32>) -> List<&2, U32>:
  pow_limbs(List.reverse(&2, U32, exp), base, mone(c), c)

# 1/x mod m, m prime: x^(m-2) (0 stays 0)
def minv(+c: Ctx, x: List<&2, U32>) -> List<&2, U32>:
  mpow(c, x, m_minus(ctx_m(c), [2]))

# Bytes <-> limbs: big-endian, two bytes a limb (the generic helpers)
# ------------------------------------------------------------------

def of_bytes.go(bs: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      Nil{}
    case b0 <> t:
      match t:
        case Nil{}:
          [b0]
        case b1 <> t2:
          U32.add(b0, U32.shln(b1, 8n)) <> of_bytes.go(t2)

def of_bytes(+n: Nat, bs: List<&2, U32>) -> List<&2, U32>:
  +w = Nat.add(n, n)
  +t = B.take(bs, w)
  +z = B.append(B.zeros(Nat.sub(w, B.length(t))), t)
  of_bytes.go(List.reverse(&2, U32, z))

def to_bytes.go(xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case +h <> t:
      to_bytes.go(t, U32.shrn(h, 8n) <> U32.and(h, 255) <> acc)

def to_bytes(xs: List<&2, U32>) -> List<&2, U32>:
  List.reverse(&2, U32, to_bytes.go(xs, Nil{}))

# The field of Curve448: p = 2^448 - 2^224 - 1
# -------------------------------------------

# p, 28 limbs: 2^448 - 2^224 - 1
def P() -> List<&2, U32>:
  [65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65534, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535]

def p448() -> Ctx:
  ctx_of(P())

# a24 = (A - 2)/4 = 39081 for curve448
def A24() -> U32:
  39081

# Little-endian byte strings (RFC 7748's encoding)
# -----------------------------------------------

# exactly 2n bytes: xs's first 2n (the significant end of a
# little-endian number), right-padded with zeros
def le_pad(+n: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  +w = Nat.mul(2n, n)
  List.take(&2, U32, B.append(B.take(xs, w), B.zeros(w)), w)

# little-endian bytes (in string order) to n limbs
def of_le.go(bs: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      Nil{}
    case b0 <> t:
      match t:
        case Nil{}:
          [b0]
        case b1 <> t2:
          U32.add(b0, U32.shln(b1, 8n)) <> of_le.go(t2)

def of_le(+n: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  of_le.go(le_pad(n, xs))

def to_le.go(xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      acc
    case +h <> t:
      to_le.go(t, B.append(acc, [U32.and(h, 255), U32.shrn(h, 8n)]))

# n limbs as 2n little-endian bytes, in string order
def to_le(xs: List<&2, U32>) -> List<&2, U32>:
  to_le.go(xs, Nil{})

# decodeScalar448 (RFC 7748 section 5): k[0] &= 252; k[55] |= 128
# ------------------------------------------------------------

def pad56(xs: List<&2, U32>) -> List<&2, U32>:
  List.take(&2, U32, List.append(&2, U32, xs, List.replicate(U32, 56n, 0)), 56n)

def clamp(+k: List<&2, U32>) -> List<&2, U32>:
  +p = pad56(k)
  +k0 = List.set(&2, U32, p, 0n, U32.and(252, B.get(p, 0n)))
  List.set(&2, U32, k0, 55n, U32.or(128, B.get(k0, 55n)))

# the clamped scalar's bits 447 down to 0 (RFC 7748: t = bits-1 down to 0)
def bit_at(+t: Nat, +k: List<&2, U32>) -> U32:
  U32.and(1, U32.shrn(B.get(k, Nat.div(t, 8n)), Nat.mod(t, 8n)))

def bits.go(n: Nat, +k: List<&2, U32>) -> List<&2, U32>:
  match n:
    case 0n:
      Nil{}
    case 1n+(+p):
      bit_at(p, k) <> bits.go(p, k)

def bits(+k: List<&2, U32>) -> List<&2, U32>:
  bits.go(448n, clamp(k))

# The ladder (RFC 7748 section 5)
# -------------------------------

# a when c is 1, b when c is 0 (c a bit), by a mask: no branch on c
def mselect.go(+m: U32, a: List<&2, U32>, b: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} _:
      List.reverse(&2, U32, acc)
    case _ Nil{}:
      List.reverse(&2, U32, acc)
    case +ha <> ta +hb <> tb:
      mselect.go(m, ta, tb, U32.xor(hb, U32.and(m, U32.xor(ha, hb))) <> acc)

def mselect(+c: U32, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  mselect.go(U32.sub(0, c), a, b, Nil{})

# the ladder's end: the last cswap, then x_2 * z_2^(p - 2)
def ladder.fin(+c: Ctx, +swap: U32, +x2: List<&2, U32>, +z2: List<&2, U32>, +x3: List<&2, U32>, +z3: List<&2, U32>) -> List<&2, U32>:
  mmul(c, mselect(swap, x3, x2), minv(c, mselect(swap, z3, z2)))

# one step per bit k_t, in the RFC's names; the conditional swaps are
# masks (mselect), never a branch on k_t
def ladder(ks: List<&2, U32>, +c: Ctx, +a24: List<&2, U32>, +x1: List<&2, U32>, +x2: List<&2, U32>, +z2: List<&2, U32>, +x3: List<&2, U32>, +z3: List<&2, U32>, +swap: U32) -> List<&2, U32>:
  match ks:
    case Nil{}:
      ladder.fin(c, swap, x2, z2, x3, z3)
    case +kt <> t:
      +s = U32.xor(swap, kt)
      +sx2 = mselect(s, x3, x2)
      +sx3 = mselect(s, x2, x3)
      +sz2 = mselect(s, z3, z2)
      +sz3 = mselect(s, z2, z3)
      +a = madd(c, sx2, sz2)
      +aa = msqr(c, a)
      +b = msub(c, sx2, sz2)
      +bb = msqr(c, b)
      +e = msub(c, aa, bb)
      +cc = madd(c, sx3, sz3)
      +dd = msub(c, sx3, sz3)
      +da = mmul(c, dd, a)
      +cb = mmul(c, cc, b)
      +t1 = madd(c, aa, mmul(c, a24, e))
      +x2n = mmul(c, aa, bb)
      +z2n = mmul(c, e, t1)
      +x3n = msqr(c, madd(c, da, cb))
      +z3n = mmul(c, x1, msqr(c, msub(c, da, cb)))
      ladder(t, c, a24, x1, x2n, z2n, x3n, z3n, kt)

# the ladder from x_1 = u: x_2 = 1, z_2 = 0, x_3 = u, z_3 = 1, swap = 0
def run(k: List<&2, U32>, +c: Ctx, +a24: List<&2, U32>, +u: List<&2, U32>) -> List<&2, U32>:
  ladder(bits(k), c, a24, u, mone(c), List.replicate(U32, ctx_len(c), 0), u, mone(c), 0)

# X448(k, u): k clamped, u read mod p, the ladder, the answer little-endian
def scalarmult(k: List<&2, U32>, u: List<&2, U32>) -> List<&2, U32>:
  +c = p448()
  to_le(from_m(c, run(k, c, to_m(c, [A24()]), to_m(c, of_le(28n, u)))))

# the base point, u = 5
def base() -> List<&2, U32>:
  [5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]

# the public value of a secret: X448(k, 5)
def public(k: List<&2, U32>) -> List<&2, U32>:
  scalarmult(k, base())

# Key agreement (RFC 7748 section 6.2, RFC 8446 section 7.4.2)
# -----------------------------------------------------------

def is56(xs: List<&2, U32>) -> Bool:
  Nat.is_eq(B.length(xs), 56n)

def shared.out(+s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  Bool.pick(Maybe<&2, List<&2, U32>>, B.eq(s, B.zeros(56n)), None{}, Some{s})

def shared.if(ok: Bool, k: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      shared.out(scalarmult(k, peer))

# the shared secret of my k and the peer's public value: Some{56 bytes}, or
# None when either is not 56 bytes or the secret is all zero
def shared(+k: List<&2, U32>, +peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  shared.if(Bool.and(is56(k), is56(peer)), k, peer)
