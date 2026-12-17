# ghash: GHASH, the universal hash of GCM — multiplication in GF(2^128)
# (NIST SP 800-38D §6.3, §6.4), on four big-endian U32 words.
#
#   Ghash.ghash(h, x)   GHASH_H of x zero-padded to whole blocks: 16 bytes
#   Ghash.mul(x, h)     one product in GF(2^128), as words
#   Ghash.absorb(xs, y, h)  every block of xs folded into y (y = (y ^ x) * h)
#
# The product is the specification's own loop (Algorithm 1): one bit of x
# at a time, its choice and the reduction made with masks, not branches.
import Base
import ../bytes/bytes.bend as Bytes

# four 32-bit words of a block, most significant first (bit 0 of the
# specification is the top bit of a)
type W4 is Data:
  W4{a: U32, b: U32, c: U32, d: U32}

# the product's state: Z and V of Algorithm 1
type ZV is Data:
  ZV{z0: U32, z1: U32, z2: U32, z3: U32, v0: U32, v1: U32, v2: U32, v3: U32}

# one bit of x (bit k of the word w): Z ^= V if it is set; V = V * x
def bit(+w: U32, k: Nat, s: ZV) -> ZV:
  match s:
    case ZV{z0, z1, z2, z3, +v0, +v1, +v2, +v3}:
      +m = U32.sub(0, U32.and(1, U32.shrn(w, k)))
      +r = U32.sub(0, U32.and(1, v3))
      ZV{U32.xor(z0, U32.and(m, v0)), U32.xor(z1, U32.and(m, v1)), U32.xor(z2, U32.and(m, v2)), U32.xor(z3, U32.and(m, v3)),
         U32.xor(U32.shrn(v0, 1n), U32.and(r, 3774873600)),
         U32.or(U32.shrn(v1, 1n), U32.shln(v0, 31n)),
         U32.or(U32.shrn(v2, 1n), U32.shln(v1, 31n)),
         U32.or(U32.shrn(v3, 1n), U32.shln(v2, 31n))}

# the bits of w, top first
def word(n: Nat, +w: U32, s: ZV) -> ZV:
  match n:
    case 0n:
      s
    case 1n++p:
      word(p, w, bit(w, p, s))

def zof(s: ZV) -> W4:
  match s:
    case ZV{z0, z1, z2, z3, _, _, _, _}:
      W4{z0, z1, z2, z3}

# x * h in GF(2^128) (Algorithm 1)
def mul(x: W4, h: W4) -> W4:
  match x h:
    case W4{a, b, c, d} W4{h0, h1, h2, h3}:
      zof(word(32n, d, word(32n, c, word(32n, b, word(32n, a, ZV{0, 0, 0, 0, h0, h1, h2, h3})))))

def xor4(x: W4, y: W4) -> W4:
  match x y:
    case W4{a, b, c, d} W4{e, f, g, h}:
      W4{U32.xor(a, e), U32.xor(b, f), U32.xor(c, g), U32.xor(d, h)}

def be4(a: U32, b: U32, c: U32, d: U32) -> U32:
  U32.or(U32.shln(a, 24n), U32.or(U32.shln(b, 16n), U32.or(U32.shln(c, 8n), d)))

# byte i of xs, 0 past the end
def at(xs: List<&2, U32>, i: Nat) -> U32:
  Maybe.default(&2, U32, List.get(&2, U32, xs, i), 0)

# 16 bytes as words; a short block reads zeros past its end
def load(+b: List<&2, U32>) -> W4:
  W4{be4(at(b, 0n), at(b, 1n), at(b, 2n), at(b, 3n)), be4(at(b, 4n), at(b, 5n), at(b, 6n), at(b, 7n)),
     be4(at(b, 8n), at(b, 9n), at(b, 10n), at(b, 11n)), be4(at(b, 12n), at(b, 13n), at(b, 14n), at(b, 15n))}

def store(x: W4) -> List<&2, U32>:
  match x:
    case W4{a, b, c, d}:
      Bytes.concat([Bytes.u32_be(a), Bytes.u32_be(b), Bytes.u32_be(c), Bytes.u32_be(d)])

# the last, short block, zero-padded (§7.1 step 5: A and C padded to whole
# blocks); none left: y
def tail(m: List<&2, U32>, y: W4, +h: W4) -> W4:
  match m:
    case Nil{}:
      y
    case x <> xs:
      mul(xor4(y, load(x <> xs)), h)

# every block of xs folded into y: y = (y ^ x) * h (§6.4)
def absorb(xs: List<&2, U32>, y: W4, +h: W4) -> W4:
  match xs:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> rest:
      absorb(rest, mul(xor4(y, W4{be4(b0, b1, b2, b3), be4(b4, b5, b6, b7), be4(b8, b9, b10, b11), be4(b12, b13, b14, b15)}), h), h)
    case rest:
      tail(rest, y, h)

# GHASH_H(x) of x zero-padded to whole blocks (§6.4): 16 bytes
def ghash(+h: List<&2, U32>, x: List<&2, U32>) -> List<&2, U32>:
  store(absorb(x, W4{0, 0, 0, 0}, load(h)))
