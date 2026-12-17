# Ripemd160: RIPEMD-160 (Dobbertin, Bosselaers, Preneel 1996), one-shot over
# byte strings. The single RIPEMD-160 of bcrypto; Bitcoin and OpenPGP code
# imports it from here. Merkle-Damgard framing (little-endian length) and the
# byte helpers come from bcrypto_bytes.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type St is Data:
  St{h0: U32, h1: U32, h2: U32, h3: U32, h4: U32}

def init() -> St:
  St{1732584193, 4023233417, 2562383102, 271733878, 3285377520}

# The five round functions.
def f(+j: Nat, +x: U32, +y: U32, +z: U32) -> U32:
  match j:
    case 0n:
      U32.xor(x, U32.xor(y, z))
    case 1n:
      U32.or(U32.and(x, y), U32.and(U32.not(x), z))
    case 2n:
      U32.xor(U32.or(x, U32.not(y)), z)
    case 3n:
      U32.or(U32.and(x, z), U32.and(y, U32.not(z)))
    case _:
      U32.xor(x, U32.or(y, U32.not(z)))

# Round constants for the left and right lines.
def k() -> List<&2, U32>:
  [0, 1518500249, 1859775393, 2400959708, 2840853838]

def kp() -> List<&2, U32>:
  [1352829926, 1548603684, 1836072691, 2053994217, 0]

# Message-word order, left and right lines.
def r() -> List<&2, U32>:
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
   7, 4, 13, 1, 10, 6, 15, 3, 12, 0, 9, 5, 2, 14, 11, 8,
   3, 10, 14, 4, 9, 15, 8, 1, 2, 7, 0, 6, 13, 11, 5, 12,
   1, 9, 11, 10, 0, 8, 12, 4, 13, 3, 7, 15, 14, 5, 6, 2,
   4, 0, 5, 9, 7, 12, 2, 10, 14, 1, 3, 8, 11, 6, 15, 13]

def rp() -> List<&2, U32>:
  [5, 14, 7, 0, 9, 2, 11, 4, 13, 6, 15, 8, 1, 10, 3, 12,
   6, 11, 3, 7, 0, 13, 5, 10, 14, 15, 8, 12, 4, 9, 1, 2,
   15, 5, 1, 3, 7, 14, 6, 9, 11, 8, 12, 2, 10, 0, 4, 13,
   8, 6, 4, 1, 3, 11, 15, 0, 5, 12, 2, 13, 9, 7, 10, 14,
   12, 15, 10, 4, 1, 5, 8, 7, 6, 2, 13, 14, 0, 3, 9, 11]

# Rotation amounts, left and right lines.
def s() -> List<&2, U32>:
  [11, 14, 15, 12, 5, 8, 7, 9, 11, 13, 14, 15, 6, 7, 9, 8,
   7, 6, 8, 13, 11, 9, 7, 15, 7, 12, 15, 9, 11, 7, 13, 12,
   11, 13, 6, 7, 14, 9, 13, 15, 14, 8, 13, 6, 5, 12, 7, 5,
   11, 12, 14, 15, 14, 15, 9, 8, 9, 14, 5, 6, 8, 6, 5, 12,
   9, 15, 5, 11, 6, 8, 13, 12, 5, 12, 13, 14, 11, 8, 5, 6]

def sp() -> List<&2, U32>:
  [8, 9, 9, 11, 13, 15, 15, 5, 7, 7, 8, 11, 14, 14, 12, 6,
   9, 13, 15, 7, 12, 8, 9, 11, 7, 7, 12, 7, 6, 15, 13, 11,
   9, 7, 15, 11, 8, 6, 6, 14, 12, 13, 5, 14, 13, 13, 7, 5,
   15, 5, 8, 11, 14, 14, 6, 14, 6, 9, 12, 9, 12, 5, 15, 8,
   8, 5, 12, 9, 12, 5, 14, 6, 8, 13, 6, 5, 15, 13, 11, 11]

# Line-specific lookups. `right` selects the second line.
def f_at(+right: Bool, +i: Nat, +x: U32, +y: U32, +z: U32) -> U32:
  +j = Nat.div(i, 16n)
  f(Bool.pick(Nat, right, Nat.sub(4n, j), j), x, y, z)

def k_at(+right: Bool, +i: Nat) -> U32:
  +j = Nat.div(i, 16n)
  Bool.pick(U32, right, B.get(kp(), j), B.get(k(), j))

def w_at(+right: Bool, +i: Nat) -> Nat:
  U32.to_nat(Bool.pick(U32, right, B.get(rp(), i), B.get(r(), i)))

def s_at(+right: Bool, +i: Nat) -> Nat:
  U32.to_nat(Bool.pick(U32, right, B.get(sp(), i), B.get(s(), i)))

# 80 steps of one line.
def line.go(fuel: Nat, +right: Bool, +i: Nat, a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +ws: List<&2, U32>) -> U32 & U32 & U32 & U32 & U32:
  match fuel:
    case 0n:
      (a, b, c, d, e)
    case 1n+f2:
      +sum = U32.add(U32.add(U32.add(a, f_at(right, i, b, c, d)), B.get(ws, w_at(right, i))), k_at(right, i))
      +t = U32.add(B.rotl(sum, s_at(right, i)), e)
      line.go(f2, right, Nat.add(i, 1n), e, t, b, B.rotl(c, 10n), d, ws)

# Feed the two lines' results back into the chaining state.
def combine(h0: U32, h1: U32, h2: U32, h3: U32, h4: U32,
            l: U32 & U32 & U32 & U32 & U32,
            r: U32 & U32 & U32 & U32 & U32) -> St:
  match l:
    case (al, bl, cl, dl, el):
      match r:
        case (ar, br, cr, dr, er):
          +t = U32.add(U32.add(h1, cl), dr)
          St{t,
             U32.add(U32.add(h2, dl), er),
             U32.add(U32.add(h3, el), ar),
             U32.add(U32.add(h4, al), br),
             U32.add(U32.add(h0, bl), cr)}

def words(+blk: List<&2, U32>) -> List<&2, U32>:
  [B.u32le_at(blk, 0n), B.u32le_at(blk, 4n), B.u32le_at(blk, 8n), B.u32le_at(blk, 12n),
   B.u32le_at(blk, 16n), B.u32le_at(blk, 20n), B.u32le_at(blk, 24n), B.u32le_at(blk, 28n),
   B.u32le_at(blk, 32n), B.u32le_at(blk, 36n), B.u32le_at(blk, 40n), B.u32le_at(blk, 44n),
   B.u32le_at(blk, 48n), B.u32le_at(blk, 52n), B.u32le_at(blk, 56n), B.u32le_at(blk, 60n)]

def block(st: St, blk: List<&2, U32>) -> St:
  match st:
    case St{+h0, +h1, +h2, +h3, +h4}:
      +ws = words(blk)
      combine(h0, h1, h2, h3, h4,
              line.go(80n, False{}, 0n, h0, h1, h2, h3, h4, ws),
              line.go(80n, True{}, 0n, h0, h1, h2, h3, h4, ws))

def blocks(xss: List<&2, List<&2, U32>>, st: St) -> St:
  match xss:
    case Nil{}:
      st
    case Con{blk, t}:
      blocks(t, block(st, blk))

def fin(st: St) -> List<&2, U32>:
  match st:
    case St{a, b, c, d, e}:
      B.concat([B.u32_le(a), B.u32_le(b), B.u32_le(c), B.u32_le(d), B.u32_le(e)])

def hash(msg: List<&2, U32>) -> List<&2, U32>:
  fin(blocks(B.blocks(B.pad_md(msg)), init()))
