# Shamir: Shamir secret sharing over GF(256) (the AES field, x^8+x^4+x^3+x+1).
# A secret is the constant term of a polynomial; each share is (x, p(x)) and
# any k shares rebuild it by Lagrange interpolation at 0. The single secret
# sharing implementation of bcrypto.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# ------------------------------------------------------------------ GF(256)

def xtime(+a: U32) -> U32:
  U32.and(U32.xor(U32.shln(a, 1n), Bool.pick(U32, U32.is_eq(U32.and(a, 128), 128), 27, 0)), 255)

def mul_go(fuel: Nat, +a: U32, +b: U32, +acc: U32) -> U32:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +acc2 = Bool.pick(U32, U32.is_eq(U32.and(b, 1), 1), U32.xor(acc, a), acc)
      mul_go(f, xtime(a), U32.shrn(b, 1n), acc2)

def mul(+a: U32, +b: U32) -> U32:
  mul_go(8n, a, b, 0)

# a^e by square-and-multiply over the 8 bits of e.
def pow_go(fuel: Nat, +a: U32, +e: U32, +acc: U32) -> U32:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +acc2 = Bool.pick(U32, U32.is_eq(U32.and(e, 1), 1), mul(acc, a), acc)
      pow_go(f, mul(a, a), U32.shrn(e, 1n), acc2)

def inv(+a: U32) -> U32:
  pow_go(8n, a, 254, 1)

# ------------------------------------------------------------- polynomials

def horner(cs: List<&2, U32>, +x: U32, acc: U32) -> U32:
  match cs:
    case Nil{}:
      acc
    case Con{c, t}:
      horner(t, x, U32.xor(mul(acc, x), c))

# Evaluate the polynomial with coefficients [c0, c1, ...] at x.
def eval(coeffs: List<&2, U32>, +x: U32) -> U32:
  horner(List.reverse(&2, U32, coeffs), x, 0)

# ---------------------------------------------------------------- sharing

type Share is Data:
  Share{x: U32, y: U32}

def shares_go(fuel: Nat, +i: U32, +coeffs: List<&2, U32>, acc: List<&2, Share>) -> List<&2, Share>:
  match fuel:
    case 0n:
      List.reverse(&2, Share, acc)
    case 1n+f:
      shares_go(f, U32.add(i, 1), coeffs, Share{i, eval(coeffs, i)} <> acc)

# `coeffs` are the random coefficients after the secret (k-1 of them);
# n shares are produced at x = 1..n.
def split(+secret: U32, +coeffs: List<&2, U32>, n: Nat) -> List<&2, Share>:
  shares_go(n, 1, secret <> coeffs, Nil{})

def xs_of(shares: List<&2, Share>, acc: List<&2, U32>) -> List<&2, U32>:
  match shares:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{sh, t}:
      match sh:
        case Share{x, _}:
          xs_of(t, x <> acc)

# Product over every xj != xi of xj / (xi - xj), in GF(256).
def factor_go(xs: List<&2, U32>, +xi: U32, +acc: U32) -> U32:
  match xs:
    case Nil{}:
      acc
    case Con{+x, t}:
      +d = U32.xor(xi, x)
      +m = mul(x, inv(d))
      factor_go(t, xi, Bool.pick(U32, U32.is_eq(d, 0), acc, mul(acc, m)))

def factor(+xs: List<&2, U32>, +xi: U32) -> U32:
  factor_go(xs, xi, 1)

def combine_go(shares: List<&2, Share>, +xs: List<&2, U32>, acc: U32) -> U32:
  match shares:
    case Nil{}:
      acc
    case Con{sh, t}:
      match sh:
        case Share{xi, yi}:
          combine_go(t, xs, U32.xor(acc, mul(yi, factor(xs, xi))))

# Lagrange interpolation at 0 over any k shares.
def combine(+shares: List<&2, Share>) -> U32:
  combine_go(shares, xs_of(shares, Nil{}), 0)
