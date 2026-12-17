# P521: the NIST P-521 curve (secp521r1, SEC 2 §2.4.2) with ECDSA
# (FIPS 186-5 §6.4) and ECDH (RFC 8446 §7.4.2, SEC 1 §3.3.1), in pure Bend.
#
#   import ../bcrypto_p521/P521.bend as P
#
#   P.public(d)                 Some{133 bytes 04 ++ X ++ Y}; None unless d in [1, n-1]
#   P.shared(d, peer)           Some{66-byte X of d*P}; None unless the point decodes
#   P.sign(d, msg, k)           Some{Sig{r, s}}, 66 bytes each; k is the caller's nonce
#   P.verify(q, msg, r, s)       Bool, q is 133 bytes 04 ++ X ++ Y
#   P.mul_g(bits, k)            kG as a Jacobian point, over the low bits bits of k
#   P.mul(bits, k, p)           kP
#   P.encode(p) / P.decode(bs)  133 bytes <-> Aff
#   P.on_curve(p)               y^2 = x^3 - 3x + b (mod p)
#
# Numbers: a field element is a list of 16-bit limbs, least significant
# first, each limb a U32 below 2^16 (the bend-tls p256 layout), so every
# limb product fits in a U32. Modular multiplication is Montgomery's
# (R = 2^(16n)): the schoolbook product into a 2n+2-limb accumulator,
# then n reduction steps, then conditional subtractions. The context
# Ctx carries the modulus, its -m^-1 mod 2^16, and R^2 mod m; it is
# built once per operation. The arithmetic is generic over the modulus,
# so the laws prove the same code on tiny fields and a tiny curve.
#
# Nothing here is constant time; Bend promises no timing. A full 521-bit
# scalar multiplication is far too large to normalise in the proof
# checker, so LAWS.bend proves the small pieces (limb arithmetic,
# Montgomery field laws on small moduli, point addition/doubling and the
# ECDSA sign/verify equation on a tiny curve) by evaluation, and
# Check.bend runs the published full-width vectors (the P-521 base
# point, ECDH shared secrets and ECDSA signatures made with PyCryptodome)
# at runtime.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha256/Sha256.bend as H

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

# Bytes <-> limbs: big-endian bytes, a limb two bytes
# -------------------------------------------------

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

# the number of bits of a limb
def limb_bits.go(fuel: Nat, +w: U32, +k: Nat) -> Nat:
  match fuel:
    case 0n:
      k
    case 1n+(+f):
      Bool.pick(Nat, U32.is_zero(w), k, limb_bits.go(f, U32.shrn(w, 1n), Nat.add(k, 1n)))

def limb_bits(+w: U32) -> Nat:
  limb_bits.go(16n, w, 0n)

# the number of bits of a limb list
def bitlen.go(msb_first: List<&2, U32>) -> Nat:
  match msb_first:
    case Nil{}:
      0n
    case +h <> +t:
      Bool.pick(Nat, U32.is_zero(h), bitlen.go(t),
        Nat.add(Nat.mul(List.length(&2, U32, t), 16n), limb_bits(h)))

def bitlen(+xs: List<&2, U32>) -> Nat:
  bitlen.go(List.reverse(&2, U32, xs))

# The P-521 curve (SEC 2 §2.4.2)
# -----------------------------

# p = 2^521 - 1
def P() -> List<&2, U32>:
  [65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 511]

# n, the order of G
def N() -> List<&2, U32>:
  [25609, 37176, 46878, 47983, 18350, 35228, 51640, 15285, 42448, 63241, 328, 32716, 38507, 48943, 34691, 20870, 65530, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 65535, 511]

# b of y^2 = x^3 - 3x + b
def BCO() -> List<&2, U32>:
  [16128, 27472, 8148, 61253, 13553, 15660, 57224, 13683, 48903, 15281, 49341, 5714, 37755, 60542, 14673, 22041, 2529, 36593, 35217, 47284, 5619, 39347, 29275, 41690, 16622, 46725, 8608, 37530, 39455, 36380, 47457, 38206, 81]

# G's x
def GX() -> List<&2, U32>:
  [48486, 49893, 32305, 63870, 17051, 34154, 46017, 13128, 43230, 41727, 49447, 65053, 22824, 61415, 24183, 41291, 15802, 27469, 44896, 63528, 46369, 1343, 33081, 40036, 46146, 9109, 52070, 40510, 59853, 1028, 1719, 34190, 198]

# G's y
def GY() -> List<&2, U32>:
  [26192, 40913, 38006, 35006, 49728, 41586, 28806, 13628, 1889, 16301, 47361, 50512, 9792, 24308, 29337, 38894, 26156, 10046, 48407, 6063, 17512, 22427, 17481, 39157, 7129, 11389, 24500, 23690, 49156, 39483, 27256, 14633, 280]

# p, n, a, b, G
type Curve is Data:
  Curve{p: List<&2, U32>, n: List<&2, U32>, a: List<&2, U32>, b: List<&2, U32>, gx: List<&2, U32>, gy: List<&2, U32>}

def p521() -> Curve:
  +p = P()
  Curve{p, N(), lsub(p, [3]), BCO(), GX(), GY()}

# Affine and Jacobian points
# -------------------------

type Aff is Data:
  Inf{}
  Pt{x: List<&2, U32>, y: List<&2, U32>}

type Jac is Data:
  JInf{}
  J{x: List<&2, U32>, y: List<&2, U32>, z: List<&2, U32>}

# a curve with its field and scalar contexts and its constants in Montgomery form
type Ec is Data:
  Ec{cp: Ctx, cn: Ctx, am: List<&2, U32>, bm: List<&2, U32>, gx: List<&2, U32>, gy: List<&2, U32>}

def ec_of(c: Curve) -> Ec:
  match c:
    case Curve{p, n, a, b, gx, gy}:
      +cp = ctx_of(p)
      Ec{cp, ctx_of(n), to_m(cp, a), to_m(cp, b), to_m(cp, gx), to_m(cp, gy)}

def fdbl(c: Ctx, +a: List<&2, U32>) -> List<&2, U32>:
  madd(c, a, a)

# y^2 = x^3 + a x + b, in Montgomery form
def on_curve.rhs(+am: List<&2, U32>, +bm: List<&2, U32>, +xm: List<&2, U32>, +c: Ctx) -> List<&2, U32>:
  madd(c, madd(c, mmul(c, msqr(c, xm), xm), mmul(c, am, xm)), bm)

def on_curve(+ec: Ec, p: Aff) -> Bool:
  match ec:
    case Ec{+cp, _, +am, +bm, _, _}:
      match p:
        case Inf{}:
          True{}
        case Pt{x, y}:
          meq(msqr(cp, to_m(cp, y)), on_curve.rhs(am, bm, to_m(cp, x), cp))

def on_curve.zj(+cp: Ctx, +am: List<&2, U32>, +bm: List<&2, U32>, +x: List<&2, U32>, +y: List<&2, U32>, +z: List<&2, U32>) -> Bool:
  +zi = minv(cp, z)
  +zi2 = msqr(cp, zi)
  +xa = mmul(cp, x, zi2)
  +ya = mmul(cp, y, mmul(cp, zi2, zi))
  meq(msqr(cp, ya), on_curve.rhs(am, bm, xa, cp))

def on_curve_j(+ec: Ec, p: Jac) -> Bool:
  match ec:
    case Ec{+cp, _, +am, +bm, _, _}:
      match p:
        case JInf{}:
          True{}
        case J{x, y, z}:
          on_curve.zj(cp, am, bm, x, y, z)

# an affine point in plain coordinates to a Jacobian point in Montgomery form
def jac_of(+c: Ctx, p: Aff) -> Jac:
  match p:
    case Inf{}:
      JInf{}
    case Pt{x, y}:
      J{to_m(c, x), to_m(c, y), mone(c)}

def jac_of_g(+ec: Ec) -> Jac:
  match ec:
    case Ec{+cp, _, _, _, gx, gy}:
      J{gx, gy, mone(cp)}

# the affine point; None for infinity
def affine.j(+c: Ctx, +x: List<&2, U32>, +y: List<&2, U32>, +z: List<&2, U32>) -> Maybe<&2, Aff>:
  +zi = minv(c, z)
  +zi2 = msqr(c, zi)
  Some{Pt{from_m(c, mmul(c, x, zi2)), from_m(c, mmul(c, y, mmul(c, zi2, zi)))}}

def affine(+ec: Ec, j: Jac) -> Maybe<&2, Aff>:
  match ec:
    case Ec{+cp, _, _, _, _, _}:
      match j:
        case JInf{}:
          None{}
        case J{x, y, z}:
          affine.j(cp, x, y, z)

# Jacobian doubling, general a: M = 3X^2 + aZ^4, S = 4XY^2,
# X3 = M^2 - 2S, Y3 = M(S - X3) - 8Y^4, Z3 = 2YZ
def jdouble.go(+c: Ctx, +am: List<&2, U32>, +x: List<&2, U32>, +y: List<&2, U32>, +z: List<&2, U32>) -> Jac:
  +yy = msqr(c, y)
  +s = fdbl(c, fdbl(c, mmul(c, x, yy)))
  +zz = msqr(c, z)
  +x2 = msqr(c, x)
  +m = madd(c, madd(c, x2, fdbl(c, x2)), mmul(c, am, msqr(c, zz)))
  +x3 = msub(c, msqr(c, m), fdbl(c, s))
  +y3 = msub(c, mmul(c, m, msub(c, s, x3)), fdbl(c, fdbl(c, fdbl(c, msqr(c, yy)))))
  J{x3, y3, fdbl(c, mmul(c, y, z))}

def jdouble(c: Ctx, am: List<&2, U32>, p: Jac) -> Jac:
  match p:
    case JInf{}:
      JInf{}
    case J{+x, +y, +z}:
      Bool.pick(Jac, lzero(y), JInf{}, jdouble.go(c, am, x, y, z))

# Jacobian addition, add-2007-bl: 11M + 5S
def jadd.fin(+c: Ctx, +z1: List<&2, U32>, +z2: List<&2, U32>, +z1z1: List<&2, U32>, +z2z2: List<&2, U32>, +u1: List<&2, U32>, +s1: List<&2, U32>, +h: List<&2, U32>, +rr: List<&2, U32>) -> Jac:
  +i = msqr(c, fdbl(c, h))
  +j = mmul(c, h, i)
  +v = mmul(c, u1, i)
  +x3 = msub(c, msub(c, msqr(c, rr), j), fdbl(c, v))
  +y3 = msub(c, mmul(c, rr, msub(c, v, x3)), mmul(c, fdbl(c, s1), j))
  J{x3, y3, mmul(c, msub(c, msub(c, msqr(c, madd(c, z1, z2)), z1z1), z2z2), h)}

def jadd.case(+c: Ctx, +am: List<&2, U32>, hz: Bool, rz: Bool, +x1: List<&2, U32>, +y1: List<&2, U32>, +z1: List<&2, U32>, +z2: List<&2, U32>, +z1z1: List<&2, U32>, +z2z2: List<&2, U32>, +u1: List<&2, U32>, +s1: List<&2, U32>, +h: List<&2, U32>, +rr: List<&2, U32>) -> Jac:
  match hz rz:
    case True{} True{}:
      jdouble.go(c, am, x1, y1, z1)
    case True{} False{}:
      JInf{}
    case False{} _:
      jadd.fin(c, z1, z2, z1z1, z2z2, u1, s1, h, rr)

def jadd.go(+c: Ctx, +am: List<&2, U32>, +x1: List<&2, U32>, +y1: List<&2, U32>, +z1: List<&2, U32>, +x2: List<&2, U32>, +y2: List<&2, U32>, +z2: List<&2, U32>) -> Jac:
  +z1z1 = msqr(c, z1)
  +z2z2 = msqr(c, z2)
  +u1 = mmul(c, x1, z2z2)
  +u2 = mmul(c, x2, z1z1)
  +s1 = mmul(c, mmul(c, y1, z2), z2z2)
  +s2 = mmul(c, mmul(c, y2, z1), z1z1)
  +h = msub(c, u2, u1)
  +rr = fdbl(c, msub(c, s2, s1))
  jadd.case(c, am, lzero(h), lzero(rr), x1, y1, z1, z2, z1z1, z2z2, u1, s1, h, rr)

def jadd.j(+c: Ctx, +am: List<&2, U32>, +x1: List<&2, U32>, +y1: List<&2, U32>, +z1: List<&2, U32>, q: Jac) -> Jac:
  match q:
    case JInf{}:
      J{x1, y1, z1}
    case J{x2, y2, z2}:
      jadd.go(c, am, x1, y1, z1, x2, y2, z2)

# P + Q, infinity the identity on either side
def jadd(c: Ctx, am: List<&2, U32>, p: Jac, q: Jac) -> Jac:
  match p:
    case JInf{}:
      q
    case J{x1, y1, z1}:
      jadd.j(c, am, x1, y1, z1, q)

def jneg(c: Ctx, p: Jac) -> Jac:
  match p:
    case JInf{}:
      JInf{}
    case J{x, y, z}:
      J{x, mneg(c, y), z}

# X1 Z2^2 = X2 Z1^2 and Y1 Z2^3 = Y2 Z1^3
def jac_eq.go(+c: Ctx, +x1: List<&2, U32>, +y1: List<&2, U32>, +z1: List<&2, U32>, +x2: List<&2, U32>, +y2: List<&2, U32>, +z2: List<&2, U32>) -> Bool:
  +z1z1 = msqr(c, z1)
  +z2z2 = msqr(c, z2)
  Bool.and(meq(mmul(c, x1, z2z2), mmul(c, x2, z1z1)), meq(mmul(c, mmul(c, y1, z2), z2z2), mmul(c, mmul(c, y2, z1), z1z1)))

# the same point: infinity both, or equal coordinates
def jac_eq(c: Ctx, p: Jac, q: Jac) -> Bool:
  match p q:
    case JInf{} JInf{}:
      True{}
    case JInf{} _:
      False{}
    case _ JInf{}:
      False{}
    case J{x1, y1, z1} J{x2, y2, z2}:
      jac_eq.go(c, x1, y1, z1, x2, y2, z2)

# Scalar multiplication: double and add, the scalar's bits most
# significant first (bit i is limb i/16, bit i mod 16)
# --------------------------------------------------

def bit_at(+i: Nat, +k: List<&2, U32>) -> Bool:
  U32.is_eq(U32.and(1, U32.shrn(B.get(k, Nat.div(i, 16n)), Nat.mod(i, 16n))), 1)

def mul_step(b: Bool, +ec: Ec, +p: Jac, acc: Jac) -> Jac:
  match ec:
    case Ec{+cp, _, +am, _, _, _}:
      +d = jdouble(cp, am, acc)
      Bool.pick(Jac, b, jadd(cp, am, d, p), d)

def mul_go(fuel: Nat, +ec: Ec, +k: List<&2, U32>, +p: Jac, acc: Jac) -> Jac:
  match fuel:
    case 0n:
      acc
    case 1n+(+f):
      mul_go(f, ec, k, p, mul_step(bit_at(f, k), ec, p, acc))

# kP over the scalar's low `bits` bits
def mul_bits(+ec: Ec, bits: Nat, k: List<&2, U32>, p: Jac) -> Jac:
  mul_go(bits, ec, k, p, JInf{})

def mul_g(+ec: Ec, bits: Nat, k: List<&2, U32>) -> Jac:
  mul_bits(ec, bits, k, jac_of_g(ec))

def mul(+ec: Ec, bits: Nat, k: List<&2, U32>, p: Aff) -> Jac:
  match ec:
    case Ec{+cp, _, _, _, _, _}:
      mul_bits(ec, bits, k, jac_of(cp, p))

# ECDH
# ----

def in_range(c: Ctx, +k: List<&2, U32>) -> Bool:
  match c:
    case Ctx{+m, _, _}:
      Bool.and(Nat.is_eq(B.length(k), Nat.mul(2n, B.length(m))), Bool.and(Bool.not(lzero(k)), Bool.not(ge_raw(of_bytes(List.length(&2, U32, m), k), m))))

def bits_of_ec(+ec: Ec) -> Nat:
  match ec:
    case Ec{_, cn, _, _, _, _}:
      Nat.mul(16n, ctx_len(cn))

# a byte-string scalar as limbs
def scalar_limbs(ec: Ec, k: List<&2, U32>) -> List<&2, U32>:
  match ec:
    case Ec{_, +cn, _, _, _, _}:
      of_bytes(ctx_len(cn), k)

def coord_bytes(x: List<&2, U32>) -> List<&2, U32>:
  to_bytes(x)

def encode(+ec: Ec, p: Aff) -> List<&2, U32>:
  match p:
    case Inf{}:
      [0]
    case Pt{x, y}:
      4 <> B.append(coord_bytes(x), coord_bytes(y))

def x_bytes(+ec: Ec, p: Aff) -> Maybe<&2, List<&2, U32>>:
  match p:
    case Inf{}:
      None{}
    case Pt{x, y}:
      Some{coord_bytes(x)}

def affine_or_inf.m(m: Maybe<&2, Aff>) -> Aff:
  match m:
    case None{}:
      Inf{}
    case Some{p}:
      p

def affine_or_inf(+ec: Ec, j: Jac) -> Aff:
  affine_or_inf.m(affine(ec, j))

def public.aff(+ec: Ec, m: Maybe<&2, Aff>) -> Maybe<&2, List<&2, U32>>:
  match m:
    case None{}:
      None{}
    case Some{p}:
      Some{encode(ec, p)}

def public.go(+ec: Ec, ok: Bool, d: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      public.aff(ec, affine(ec, mul_bits(ec, bits_of_ec(ec), scalar_limbs(ec, d), jac_of_g(ec))))

def public(+ec: Ec, +d: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ec:
    case Ec{+cn, +cp, _, _, _, _}:
      public.go(ec, in_range(cn, d), d)

# decode: 133 bytes 04 ++ X ++ Y, X and Y below p, on the curve
def split.con(h: U32, m: Maybe<&1, (List<&2, U32> & List<&2, U32>)>) -> Maybe<&1, (List<&2, U32> & List<&2, U32>)>:
  match m:
    case None{}:
      None{}
    case Some{(a, b)}:
      Some{(h <> a, b)}

def split(+n: Nat, xs: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & List<&2, U32>)>:
  match n:
    case 0n:
      Some{(Nil{}, xs)}
    case 1n+(+p):
      match xs:
        case Nil{}:
          None{}
        case h <> t:
          split.con(h, split(p, t))

def split_coord(+ec: Ec, t: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & List<&2, U32>)>:
  match ec:
    case Ec{+cp, _, _, _, _, _}:
      split(Nat.mul(2n, ctx_len(cp)), t)

def below_p(c: Ctx, +x: List<&2, U32>) -> Bool:
  match c:
    case Ctx{+m, _, _}:
      Bool.and(Nat.is_eq(B.length(x), Nat.mul(2n, B.length(m))), Bool.not(ge_raw(of_bytes(List.length(&2, U32, m), x), m)))

def decode.c3(+ec: Ec, ok: Bool, x: List<&2, U32>, y: List<&2, U32>) -> Maybe<&2, Aff>:
  match ok:
    case False{}:
      None{}
    case True{}:
      Some{Pt{x, y}}

def decode.c2(+ec: Ec, +xb: List<&2, U32>, +yb: List<&2, U32>) -> Maybe<&2, Aff>:
  match ec:
    case Ec{+cp, _, _, _, _, _}:
      +x = of_bytes(ctx_len(cp), xb)
      +y = of_bytes(ctx_len(cp), yb)
      decode.c3(ec, on_curve(ec, Pt{x, y}), x, y)

def decode.c1(+ec: Ec, ok: Bool, x: List<&2, U32>, y: List<&2, U32>) -> Maybe<&2, Aff>:
  match ok:
    case False{}:
      None{}
    case True{}:
      decode.c2(ec, x, y)

def decode.chk(+ec: Ec, +x: List<&2, U32>, +y: List<&2, U32>) -> Maybe<&2, Aff>:
  match ec:
    case Ec{+cp, _, _, _, _, _}:
      decode.c1(ec, Bool.and(below_p(cp, x), below_p(cp, y)), x, y)

def decode.xy(+ec: Ec, m: Maybe<&1, (List<&2, U32> & List<&2, U32>)>) -> Maybe<&2, Aff>:
  match m:
    case None{}:
      None{}
    case Some{(x, y)}:
      decode.chk(ec, x, y)

def decode.tag(+ec: Ec, ok: Bool, t: List<&2, U32>) -> Maybe<&2, Aff>:
  match ok:
    case False{}:
      None{}
    case True{}:
      decode.xy(ec, split_coord(ec, t))

# decode: 133 bytes 04 ++ X ++ Y, X and Y below p, on the curve
def decode(+ec: Ec, bs: List<&2, U32>) -> Maybe<&2, Aff>:
  match bs:
    case Nil{}:
      None{}
    case +h <> t:
      decode.tag(ec, U32.is_eq(h, 4), t)

def shared.go(+ec: Ec, ok: Bool, +d: List<&2, U32>, p: Aff) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case False{}:
      None{}
    case True{}:
      x_bytes(ec, affine_or_inf(ec, mul(ec, bits_of_ec(ec), scalar_limbs(ec, d), p)))

def shared.dec(+ec: Ec, ok: Bool, +d: List<&2, U32>, m: Maybe<&2, Aff>) -> Maybe<&2, List<&2, U32>>:
  match m:
    case None{}:
      None{}
    case Some{+p}:
      shared.go(ec, Bool.and(ok, on_curve(ec, p)), d, p)

def shared(+ec: Ec, +d: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ec:
    case Ec{+cn, +cp, _, _, _, _}:
      shared.dec(ec, in_range(cn, d), d, decode(ec, peer))

# ECDSA (FIPS 186-5 §6.4)
# ----------------------

type Sig is Data:
  Sig{r: List<&2, U32>, s: List<&2, U32>}

# the top byte keeps its high (8 - ex) bits
def e_mask(ex: Nat, bs: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      Nil{}
    case h <> t:
      U32.and(h, U32.sub(256, U32.shln(1, ex))) <> t

def e_scalar.go(+c: Ctx, h: List<&2, U32>, +bits: Nat) -> List<&2, U32>:
  +k = Nat.div(Nat.add(bits, 7n), 8n)
  +t = B.take(h, k)
  +z = B.append(B.zeros(Nat.sub(k, B.length(t))), t)
  +ex = Nat.sub(Nat.mul(8n, k), bits)
  +masked = e_mask(ex, z)
  norm1(fit(ctx_len(c), of_bytes(ctx_len(c), masked)), ctx_m(c))

# the digest as a scalar below n: the leftmost min(bitlen(n), 8*len) bits
def e_scalar(+ec: Ec, h: List<&2, U32>) -> List<&2, U32>:
  match ec:
    case Ec{_, +cn, _, _, _, _}:
      e_scalar.go(cn, h, bitlen(ctx_m(cn)))

def digest_e(+ec: Ec, msg: List<&2, U32>) -> List<&2, U32>:
  e_scalar(ec, H.hash(msg))

def r_of_pt(+ec: Ec, p: Aff) -> Maybe<&2, List<&2, U32>>:
  match ec:
    case Ec{+cp, +cn, _, _, _, _}:
      match p:
        case Inf{}:
          None{}
        case Pt{x, y}:
          Some{norm1(fit(ctx_len(cn), x), ctx_m(cn))}

# the affine x of a point as a scalar below n
def r_of(+ec: Ec, m: Maybe<&2, Aff>) -> Maybe<&2, List<&2, U32>>:
  match m:
    case None{}:
      None{}
    case Some{p}:
      r_of_pt(ec, p)

# sign(d, msg, k): k in [1, n-1], r = x(kG) mod n, s = k^-1 (e + r d) mod n;
# None when r or s is zero or d or k is out of range
def ecdsa_sign.out(bad: Bool, r: List<&2, U32>, s: List<&2, U32>) -> Maybe<&2, Sig>:
  match bad:
    case True{}:
      None{}
    case False{}:
      Some{Sig{to_bytes(r), to_bytes(s)}}

def ecdsa_sign.s2(+cn: Ctx, zero: Bool, +r: List<&2, U32>, +d: List<&2, U32>, +k: List<&2, U32>, +e: List<&2, U32>) -> Maybe<&2, Sig>:
  +rm = to_m(cn, r)
  +sm = mmul(cn, minv(cn, to_m(cn, k)), madd(cn, to_m(cn, e), mmul(cn, rm, to_m(cn, d))))
  +s = from_m(cn, sm)
  ecdsa_sign.out(Bool.or(zero, lzero(s)), r, s)

def ecdsa_sign.s(+ec: Ec, zero: Bool, +r: List<&2, U32>, +d: List<&2, U32>, +k: List<&2, U32>, +e: List<&2, U32>) -> Maybe<&2, Sig>:
  match ec:
    case Ec{_, +cn, _, _, _, _}:
      ecdsa_sign.s2(cn, zero, r, d, k, e)

def ecdsa_sign.r(+ec: Ec, m: Maybe<&2, List<&2, U32>>, d: List<&2, U32>, k: List<&2, U32>, e: List<&2, U32>) -> Maybe<&2, Sig>:
  match m:
    case None{}:
      None{}
    case Some{+r}:
      ecdsa_sign.s(ec, lzero(r), r, d, k, e)

def ecdsa_sign.go(+ec: Ec, ok: Bool, d: List<&2, U32>, +k: List<&2, U32>, e: List<&2, U32>) -> Maybe<&2, Sig>:
  match ok:
    case False{}:
      None{}
    case True{}:
      ecdsa_sign.r(ec, r_of(ec, affine(ec, mul_bits(ec, bits_of_ec(ec), k, jac_of_g(ec)))), d, k, e)

def ecdsa_sign(+ec: Ec, +d: List<&2, U32>, msg: List<&2, U32>, +k: List<&2, U32>) -> Maybe<&2, Sig>:
  match ec:
    case Ec{+cp, +cn, +am, _, _, _}:
      ecdsa_sign.go(ec, Bool.and(in_range(cn, d), in_range(cn, k)), of_bytes(ctx_len(cn), d), of_bytes(ctx_len(cn), k), digest_e(ec, msg))

# verify(q, msg, r, s): r and s in [1, n-1], q on the curve,
# R = u1 G + u2 Q with u1 = e s^-1, u2 = r s^-1, and r = x(R) mod n
def ecdsa_verify.pt2(m: Maybe<&2, List<&2, U32>>, r: List<&2, U32>) -> Bool:
  match m:
    case None{}:
      False{}
    case Some{xn}:
      meq(xn, r)

def ecdsa_verify.pt(+ec: Ec, m: Maybe<&2, Aff>, r: List<&2, U32>) -> Bool:
  match ec:
    case Ec{+cp, +cn, _, _, _, _}:
      match m:
        case None{}:
          False{}
        case Some{p}:
          ecdsa_verify.pt2(r_of_pt(ec, p), r)

def ecdsa_sum(+ec: Ec, q: Aff, +r: List<&2, U32>, +s: List<&2, U32>, +e: List<&2, U32>) -> Jac:
  match ec:
    case Ec{+cp, +cn, +am, _, _, _}:
      +w = minv(cn, to_m(cn, s))
      +u1 = from_m(cn, mmul(cn, to_m(cn, e), w))
      +u2 = from_m(cn, mmul(cn, to_m(cn, r), w))
      jadd(cp, am, mul_bits(ec, bits_of_ec(ec), u1, jac_of_g(ec)), mul_bits(ec, bits_of_ec(ec), u2, jac_of(cp, q)))

def ecdsa_verify.q(+ec: Ec, m: Maybe<&2, Aff>, +r: List<&2, U32>, s: List<&2, U32>, e: List<&2, U32>) -> Bool:
  match m:
    case None{}:
      False{}
    case Some{q}:
      ecdsa_verify.pt(ec, affine(ec, ecdsa_sum(ec, q, r, s, e)), r)

def ecdsa_verify.go(+ec: Ec, ok: Bool, q: List<&2, U32>, r: List<&2, U32>, s: List<&2, U32>, e: List<&2, U32>) -> Bool:
  match ok:
    case False{}:
      False{}
    case True{}:
      ecdsa_verify.q(ec, decode(ec, q), r, s, e)

def ecdsa_verify(+ec: Ec, q: List<&2, U32>, msg: List<&2, U32>, +r: List<&2, U32>, +s: List<&2, U32>) -> Bool:
  match ec:
    case Ec{+cp, +cn, +am, _, _, _}:
      ecdsa_verify.go(ec, Bool.and(in_range(cn, r), in_range(cn, s)), q, of_bytes(ctx_len(cn), r), of_bytes(ctx_len(cn), s), digest_e(ec, msg))

# The published instance
# ----------------------

def public_key(d: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  public(ec_of(p521()), d)

def ecdh(d: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  shared(ec_of(p521()), d, peer)

def sign(d: List<&2, U32>, msg: List<&2, U32>, k: List<&2, U32>) -> Maybe<&2, Sig>:
  ecdsa_sign(ec_of(p521()), d, msg, k)

def verify(q: List<&2, U32>, msg: List<&2, U32>, r: List<&2, U32>, s: List<&2, U32>) -> Bool:
  ecdsa_verify(ec_of(p521()), q, msg, r, s)

def mul_gen(bits: Nat, k: List<&2, U32>) -> Jac:
  mul_g(ec_of(p521()), bits, k)

def scalar_mul(bits: Nat, k: List<&2, U32>, p: Aff) -> Jac:
  mul(ec_of(p521()), bits, k, p)
