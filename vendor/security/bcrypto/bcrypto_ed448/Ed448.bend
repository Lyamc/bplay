# Ed448: Ed448 signatures (RFC 8032 section 5.2) in pure Bend, on the
# edwards448 ("Goldilocks") curve x^2 + y^2 = 1 + d x^2 y^2 with
# d = -39081 and p = 2^448 - 2^224 - 1, using SHAKE256.
#
#   import ../bcrypto_ed448/Ed448.bend as E
#
#   E.public(seed)                    Some{57-byte public key}; None unless seed is 57 bytes
#   E.sign(seed, msg, ctx)            Some{114-byte signature R || S}; None unless seed is 57 bytes
#   E.verify(pub, msg, sig, ctx)      Bool
#   E.encode(ec, pt), E.decode(ec, bs)  57 bytes <-> point
#   E.mul_bits(ec, bits, k, pt)       scalar multiplication
#
# Numbers: a field element is a list of 16-bit limbs, least significant
# first, each limb a U32 below 2^16 (the bend-tls p256 layout), so every
# limb product fits in a U32. 448 = 28 * 16, so the field is 28 limbs.
# Modular multiplication is Montgomery's (R = 2^448) and generic over the
# modulus: the same code is the scalar field mod n.  Contexts carry the
# modulus, -m^-1 mod 2^16 and R^2 mod m; a curve context Ec carries the
# field and scalar contexts, d and 2d, the base point, and the square-root
# exponent (p+1)/4.  Points are extended coordinates (X, Y, Z, T) with
# x = X/Z, y = Y/Z, x*y = T/Z, and the addition formulas are complete.
#
# Nothing here is constant time; Bend promises no timing. A full 448-bit
# scalar multiplication is far too large to normalise in the proof
# checker, so LAWS.bend proves the small pieces (limb arithmetic, the
# Montgomery field laws on F_17, point addition/doubling/negation and
# encode/decode on a tiny Edwards curve over F_19, the pruning of the
# secret scalar) by evaluation, and Check.bend runs RFC 8032's Ed448
# vectors at runtime.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha3/Sha3.bend as H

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

# Little-endian byte strings (RFC 8032's encoding)
# -----------------------------------------------

# pair a byte string into limbs, low byte first; a lone last byte is a limb
def limbs_le.go(bs: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      Nil{}
    case b0 <> t:
      match t:
        case Nil{}:
          [b0]
        case b1 <> t2:
          U32.add(b0, U32.shln(b1, 8n)) <> limbs_le.go(t2)

def limbs_le(xs: List<&2, U32>) -> List<&2, U32>:
  limbs_le.go(xs)

# exactly n limbs from a little-endian byte string
def of_le(+n: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  fit(n, limbs_le(xs))

def to_le.go(xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      acc
    case +h <> t:
      to_le.go(t, B.append(acc, [U32.and(h, 255), U32.shrn(h, 8n)]))

# n limbs as 2n little-endian bytes, in string order
def to_le(xs: List<&2, U32>) -> List<&2, U32>:
  to_le.go(xs, Nil{})

# right shift one bit (divide by 2)
def shr1.go(xs_msb_first: List<&2, U32>, +c: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match xs_msb_first:
    case Nil{}:
      acc
    case +h <> t:
      +v = U32.or(U32.shrn(h, 1n), U32.shln(c, 15n))
      shr1.go(t, U32.and(h, 1), v <> acc)

def shr1(xs: List<&2, U32>) -> List<&2, U32>:
  shr1.go(List.reverse(&2, U32, xs), 0, Nil{})

# The field of edwards448: p = 2^448 - 2^224 - 1
# ---------------------------------------------

def P() -> List<&2, U32>:
  [65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65534, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535]

# n, the order of the base point (RFC 8032, 2^446 - 0x8335...bb0d)
def N() -> List<&2, U32>:
  [17651, 43864, 49810, 9080, 36693, 36293, 49778, 8556, 13968, 44758, 56137, 50254, 9193, 31946, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 16383]

# d = -39081 mod p
def D() -> List<&2, U32>:
  lsub(P(), [39081])

# the base point B (RFC 7748's X(P), Y(P) of edwards448)
def BX() -> List<&2, U32>:
  [49246, 50956, 43051, 9766, 37774, 35584, 32993, 17211, 25873, 10934, 6903, 4782, 42084, 41939, 58148, 60013, 5991, 18191, 25968, 40468, 14042, 8895, 5542, 8733, 3565, 27629, 28870, 20249]

def BY() -> List<&2, U32>:
  [64020, 62000, 31067, 38920, 51373, 20183, 4908, 64957, 14788, 59004, 65308, 15059, 49879, 1440, 39966, 34680, 38976, 27811, 29555, 19434, 51042, 22217, 8247, 34934, 48164, 28342, 18033, 26943]

# Curve and scalar contexts
# -------------------------

# a curve with its field and scalar contexts, the constants d and 2d in
# Montgomery form, the base point, and the square-root exponent (p+1)/4
type Ec is Data:
  Ec{cp: Ctx, cn: Ctx, d: List<&2, U32>, d2: List<&2, U32>, bx: List<&2, U32>, by: List<&2, U32>, sq: List<&2, U32>}

def ec_of(+p: List<&2, U32>, +n: List<&2, U32>, +d: List<&2, U32>, +bx: List<&2, U32>, +by: List<&2, U32>) -> Ec:
  +cp = ctx_of(p)
  Ec{cp, ctx_of(n), to_m(cp, d), to_m(cp, norm1(ladd(d, d), p)), to_m(cp, bx), to_m(cp, by), shr1(shr1(ladd(p, [1])))}

def ed448() -> Ec:
  ec_of(P(), N(), D(), BX(), BY())

# Points: extended coordinates (X, Y, Z, T), x = X/Z, y = Y/Z, T = XY/Z
# ---------------------------------------------------------------------

type Pt is Data:
  Pt{x: List<&2, U32>, y: List<&2, U32>, z: List<&2, U32>}

def base(+ec: Ec) -> Pt:
  match ec:
    case Ec{+cp, _, _, _, +bx, +by, _}:
      Pt{bx, by, mone(cp)}

def pid(+ec: Ec) -> Pt:
  match ec:
    case Ec{+cp, _, _, _, _, _, _}:
      Pt{List.replicate(U32, ctx_len(cp), 0), mone(cp), mone(cp)}

# the same point: X1 Z2 = X2 Z1 and Y1 Z2 = Y2 Z1
def peq(+ec: Ec, p: Pt, q: Pt) -> Bool:
  match ec:
    case Ec{+cp, _, _, _, _, _, _}:
      match p q:
        case Pt{+x1, +y1, +z1} Pt{+x2, +y2, +z2}:
          Bool.and(meq(mmul(cp, x1, z2), mmul(cp, x2, z1)), meq(mmul(cp, y1, z2), mmul(cp, y2, z1)))

# x^2 + y^2 = 1 + d x^2 y^2, projectively:
# (X^2 + Y^2) Z^2 = Z^4 + d (X Y)^2
def on_curve(+ec: Ec, p: Pt) -> Bool:
  match ec:
    case Ec{+cp, _, +d, _, _, _, _}:
      match p:
        case Pt{+x, +y, z}:
          +zz = msqr(cp, z)
          meq(mmul(cp, madd(cp, msqr(cp, x), msqr(cp, y)), zz), madd(cp, msqr(cp, zz), mmul(cp, d, msqr(cp, mmul(cp, x, y)))))

def pneg(+ec: Ec, p: Pt) -> Pt:
  match ec:
    case Ec{+cp, _, _, _, _, _, _}:
      match p:
        case Pt{x, y, z}:
          Pt{mneg(cp, x), y, z}

# a = 1 addition (RFC 8032 5.2.4), complete for d non-square:
# A = Z1 Z2, B = A^2, C = X1 X2, D = Y1 Y2, E = d C D,
# F = B - E, G = B + E, H = (X1+Y1)(X2+Y2),
# X3 = A F (H - C - D), Y3 = A G (D - C), Z3 = F G
def padd.go(+ec: Ec, +x1: List<&2, U32>, +y1: List<&2, U32>, +z1: List<&2, U32>, +x2: List<&2, U32>, +y2: List<&2, U32>, +z2: List<&2, U32>) -> Pt:
  match ec:
    case Ec{+cp, _, +d, _, _, _, _}:
      +a = mmul(cp, z1, z2)
      +b = msqr(cp, a)
      +cc = mmul(cp, x1, x2)
      +dd = mmul(cp, y1, y2)
      +e = mmul(cp, mmul(cp, d, cc), dd)
      +f = msub(cp, b, e)
      +g = madd(cp, b, e)
      +h = mmul(cp, madd(cp, x1, y1), madd(cp, x2, y2))
      +hd = msub(cp, msub(cp, h, cc), dd)
      +dc = msub(cp, dd, cc)
      Pt{mmul(cp, mmul(cp, a, f), hd), mmul(cp, mmul(cp, a, g), dc), mmul(cp, f, g)}

def padd(+ec: Ec, p: Pt, q: Pt) -> Pt:
  match p q:
    case Pt{x1, y1, z1} Pt{x2, y2, z2}:
      padd.go(ec, x1, y1, z1, x2, y2, z2)

# a = 1 doubling (RFC 8032 5.2.4):
# B = (X1+Y1)^2, C = X1^2, D = Y1^2, E = C + D, H = Z1^2,
# J = E - 2 H, X3 = (B - E) J, Y3 = E (C - D), Z3 = E J
def pdbl.go(+ec: Ec, +x: List<&2, U32>, +y: List<&2, U32>, +z: List<&2, U32>) -> Pt:
  match ec:
    case Ec{+cp, _, _, _, _, _, _}:
      +b = msqr(cp, madd(cp, x, y))
      +cc = msqr(cp, x)
      +dd = msqr(cp, y)
      +e = madd(cp, cc, dd)
      +h = msqr(cp, z)
      +j = msub(cp, e, madd(cp, h, h))
      Pt{mmul(cp, msub(cp, b, e), j), mmul(cp, e, msub(cp, cc, dd)), mmul(cp, e, j)}

def pdbl(+ec: Ec, p: Pt) -> Pt:
  match p:
    case Pt{x, y, z}:
      pdbl.go(ec, x, y, z)

# Scalar multiplication: double and add, the scalar's bits most
# significant first (bit i is limb i/16, bit i mod 16)
# ----------------------------------------------------

def bit_at(+i: Nat, +k: List<&2, U32>) -> Bool:
  U32.is_eq(U32.and(1, U32.shrn(B.get(k, Nat.div(i, 16n)), Nat.mod(i, 16n))), 1)

def mul_step(b: Bool, +ec: Ec, +p: Pt, acc: Pt) -> Pt:
  +dd = pdbl(ec, acc)
  Bool.pick(Pt, b, padd(ec, dd, p), dd)

def mul_go(fuel: Nat, +ec: Ec, +k: List<&2, U32>, +p: Pt, acc: Pt) -> Pt:
  match fuel:
    case 0n:
      acc
    case 1n+(+f):
      mul_go(f, ec, k, p, mul_step(bit_at(f, k), ec, p, acc))

# kP over the scalar's low `bits` bits
def mul_bits(+ec: Ec, bits: Nat, k: List<&2, U32>, p: Pt) -> Pt:
  mul_go(bits, ec, k, p, pid(ec))

# Encoding (RFC 8032 section 5.2.2) and decoding (5.2.3)
# -----------------------------------------------------

def affine_z(+c: Ctx, +z: List<&2, U32>) -> List<&2, U32>:
  minv(c, z)

def parity_of(+c: Ctx, x: List<&2, U32>) -> U32:
  U32.and(1, B.get(to_le(from_m(c, x)), 0n))

def encode_sign(+c: Ctx, x: List<&2, U32>) -> U32:
  Bool.pick(U32, U32.is_eq(parity_of(c, x), 1), 128, 0)

def encode.go(+c: Ctx, +zi: List<&2, U32>, +x: List<&2, U32>, +y: List<&2, U32>) -> List<&2, U32>:
  +xa = mmul(c, x, zi)
  +ya = mmul(c, y, zi)
  B.append(to_le(from_m(c, ya)), [encode_sign(c, xa)])

def encode(+ec: Ec, p: Pt) -> List<&2, U32>:
  match ec:
    case Ec{+cp, _, _, _, _, _, _}:
      match p:
        case Pt{x, y, z}:
          encode.go(cp, affine_z(cp, z), x, y)

def below_m(+c: Ctx, +x: List<&2, U32>) -> Bool:
  match c:
    case Ctx{+m, _, _}:
      Bool.not(ge_raw(x, m))

def decode.parity(+c: Ctx, ok: Bool, +x: List<&2, U32>, +y: List<&2, U32>, +sign: U32) -> Maybe<&2, Pt>:
  match ok:
    case False{}:
      None{}
    case True{}:
      +want = Bool.pick(U32, U32.is_eq(sign, 128), 1, 0)
      +x2 = Bool.pick(List<&2, U32>, U32.is_eq(parity_of(c, x), want), x, mneg(c, x))
      Some{Pt{x2, y, mone(c)}}

def decode.sqrt(+cp: Ctx, +d: List<&2, U32>, +sq: List<&2, U32>, +y: List<&2, U32>, +sign: U32) -> Maybe<&2, Pt>:
  +yy = msqr(cp, y)
  +u = msub(cp, yy, mone(cp))
  +v = msub(cp, mmul(cp, d, yy), mone(cp))
  +w = mmul(cp, u, minv(cp, v))
  +x = mpow(cp, w, sq)
  +ok = Bool.and(meq(mmul(cp, v, msqr(cp, x)), u),
    Bool.not(Bool.and(mzero(x), U32.is_eq(sign, 128))))
  decode.parity(cp, ok, x, y, sign)

def decode.chk(+cp: Ctx, +d: List<&2, U32>, +sq: List<&2, U32>, ok: Bool, +yp: List<&2, U32>, +sign: U32) -> Maybe<&2, Pt>:
  match ok:
    case False{}:
      None{}
    case True{}:
      decode.sqrt(cp, d, sq, to_m(cp, yp), sign)

def decode.go(+ec: Ec, ok: Bool, +yb: List<&2, U32>, +sign: U32) -> Maybe<&2, Pt>:
  match ec:
    case Ec{+cp, _, +d, _, _, _, +sq}:
      +yp = of_le(ctx_len(cp), yb)
      decode.chk(cp, d, sq, below_m(cp, yp), yp, sign)

# decode: 2n+1 little-endian bytes, the top bit of the last the sign of x
def decode(+ec: Ec, +bs: List<&2, U32>) -> Maybe<&2, Pt>:
  match ec:
    case Ec{+cp, _, _, _, _, _, _}:
      +n = ctx_len(cp)
      +w = Nat.mul(2n, n)
      decode.go(ec, Nat.is_eq(B.length(bs), Nat.add(w, 1n)), B.take(bs, w), U32.and(128, B.get(bs, w)))

# Scalars modulo n
# ----------------

# r = 2r + bit, below n (r below n)
def nbit(bit: Bool, +r: List<&2, U32>) -> List<&2, U32>:
  +d = ladd(ladd(r, r), [Bool.pick(U32, bit, 1, 0)])
  Bool.pick(List<&2, U32>, ge_raw(d, N()), lsub(d, N()), d)

def nmod_limb(fuel: Nat, +w: U32, r: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      r
    case 1n+(+f):
      nmod_limb(f, w, nbit(U32.is_eq(U32.and(1, U32.shrn(w, f)), 1), r))

def nmod_go(ws_msb_first: List<&2, U32>, r: List<&2, U32>) -> List<&2, U32>:
  match ws_msb_first:
    case Nil{}:
      r
    case w <> t:
      nmod_go(t, nmod_limb(16n, w, r))

# xs mod n, xs any length
def nmod(xs: List<&2, U32>) -> List<&2, U32>:
  nmod_go(List.reverse(&2, U32, xs), List.replicate(U32, 28n, 0))

def in_range_n(+x: List<&2, U32>) -> Bool:
  Bool.not(ge_raw(x, N()))

# a * b mod n, on plain residues
def nmul(+ec: Ec, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match ec:
    case Ec{_, +cn, _, _, _, _, _}:
      from_m(cn, mmul(cn, to_m(cn, a), to_m(cn, b)))

def nadd(+ec: Ec, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match ec:
    case Ec{_, +cn, _, _, _, _, _}:
      madd(cn, a, b)

def nsub(+ec: Ec, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match ec:
    case Ec{_, +cn, _, _, _, _, _}:
      msub(cn, a, b)

# the hash's 114 bytes as an integer mod n
def hash_mod(+ec: Ec, +msg: List<&2, U32>) -> List<&2, U32>:
  nmod(limbs_le(H.shake256(msg, 114n)))

# Ed448 (RFC 8032 section 5.2)
# ---------------------------

def is57(xs: List<&2, U32>) -> Bool:
  Nat.is_eq(B.length(xs), 57n)

def is114(xs: List<&2, U32>) -> Bool:
  Nat.is_eq(B.length(xs), 114n)

# dom4(0, ctx) = "SigEd448" || 0 || len(ctx) || ctx
def dom4(+ctx: List<&2, U32>) -> List<&2, U32>:
  B.append(B.append(B.ascii_bytes("SigEd448"), [0, U32.from_nat(B.length(ctx))]), ctx)

# the pruned secret scalar (RFC 8032 5.2.5): h[0] &= 252, h[55] |= 128,
# h[56] = 0
def prune(+h57: List<&2, U32>) -> List<&2, U32>:
  +b0 = List.set(&2, U32, h57, 0n, U32.and(252, B.get(h57, 0n)))
  +b1 = List.set(&2, U32, b0, 55n, U32.or(128, B.get(b0, 55n)))
  List.set(&2, U32, b1, 56n, 0)

def secret_scalar(+seed: List<&2, U32>) -> List<&2, U32>:
  prune(B.take(H.shake256(seed, 114n), 57n))

def prefix_of(+seed: List<&2, U32>) -> List<&2, U32>:
  B.drop(H.shake256(seed, 114n), 57n)

def scalar_bytes(s: List<&2, U32>) -> List<&2, U32>:
  B.append(to_le(s), [0])

def sign.go(ok: Bool, +seed: List<&2, U32>, +msg: List<&2, U32>, +ctx: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      +ec = ed448()
      +s : List<&2, U32> = of_le(28n, secret_scalar(seed))
      +a : List<&2, U32> = encode(ec, mul_bits(ec, 448n, s, base(ec)))
      +dm : List<&2, U32> = dom4(ctx)
      +r : List<&2, U32> = hash_mod(ec, B.append(B.append(dm, prefix_of(seed)), msg))
      +rpt : List<&2, U32> = encode(ec, mul_bits(ec, 448n, r, base(ec)))
      +kk : List<&2, U32> = hash_mod(ec, B.append(B.append(B.append(dm, rpt), a), msg))
      +sm : List<&2, U32> = nmod(s)
      +big_s : List<&2, U32> = nadd(ec, r, nmul(ec, kk, sm))
      Some{B.append(rpt, scalar_bytes(big_s))}

# sign(seed, msg, ctx): None unless seed is 57 bytes
def sign(+seed: List<&2, U32>, +msg: List<&2, U32>, +ctx: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  sign.go(is57(seed), seed, msg, ctx)

def verify.eq(+ec: Ec, a: Pt, rr: Pt, +sx: List<&2, U32>, +msg: List<&2, U32>, +rb: List<&2, U32>, +pub: List<&2, U32>, +ctx: List<&2, U32>) -> Bool:
  +kk : List<&2, U32> = hash_mod(ec, B.append(B.append(B.append(dom4(ctx), rb), pub), msg))
  +lhs : Pt = pdbl(ec, pdbl(ec, mul_bits(ec, 448n, sx, base(ec))))
  +rhs : Pt = pdbl(ec, pdbl(ec, padd(ec, rr, mul_bits(ec, 448n, kk, a))))
  peq(ec, lhs, rhs)

def verify.pts(+ec: Ec, ok: Bool, am: Maybe<&2, Pt>, rm: Maybe<&2, Pt>, +sx: List<&2, U32>, +msg: List<&2, U32>, +rb: List<&2, U32>, +pub: List<&2, U32>, +ctx: List<&2, U32>) -> Bool:
  match ok:
    case False{}:
      False{}
    case True{}:
      match am:
        case None{}:
          False{}
        case Some{+a}:
          match rm:
            case None{}:
              False{}
            case Some{+rr}:
              verify.eq(ec, a, rr, sx, msg, rb, pub, ctx)

def verify.go(+ec: Ec, ok: Bool, +pub: List<&2, U32>, +msg: List<&2, U32>, +sig: List<&2, U32>, +ctx: List<&2, U32>) -> Bool:
  match ok:
    case False{}:
      False{}
    case True{}:
      +rb : List<&2, U32> = B.take(sig, 57n)
      +sb : List<&2, U32> = B.drop(sig, 57n)
      +sx : List<&2, U32> = of_le(29n, sb)
      verify.pts(ec, in_range_n(sx), decode(ec, pub), decode(ec, rb), sx, msg, rb, pub, ctx)

# verify(pub, msg, sig, ctx): 57-byte pub, 114-byte sig, S below n, and
# [4][S]B = [4]R + [4][k]A (RFC 8032 section 5.2.7)
def verify(+pub: List<&2, U32>, +msg: List<&2, U32>, +sig: List<&2, U32>, +ctx: List<&2, U32>) -> Bool:
  verify.go(ed448(), Bool.and(is57(pub), is114(sig)), pub, msg, sig, ctx)

# the public key of a seed: None unless seed is 57 bytes
def public.go(ok: Bool, +seed: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      +ec = ed448()
      +s : List<&2, U32> = of_le(28n, secret_scalar(seed))
      Some{encode(ec, mul_bits(ec, 448n, s, base(ec)))}

def public(+seed: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  public.go(is57(seed), seed)
