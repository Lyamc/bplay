# Sm3: SM3 (GB/T 32905-2016), one-shot over byte strings.
# The 256-bit state, the 64-round compression, the W[0..67] / W'[0..63]
# message expansion, and the P0/P1 permutations, over Bytes' Merkle-Damgard
# framing (big-endian padding and 64-byte blocks).
import Base
import ../bcrypto_bytes/Bytes.bend as B

# T_j: 0x79CC4519 for j < 16, 0x7A879D8A otherwise.
def t(+j: Nat) -> U32:
  Bool.pick(U32, Nat.is_lt(j, 16n), 2043430169, 2055708042)

# P0(x) = x xor (x <<< 9) xor (x <<< 17)
def p0(+x: U32) -> U32:
  U32.xor(U32.xor(x, B.rotl(x, 9n)), B.rotl(x, 17n))

# P1(x) = x xor (x <<< 15) xor (x <<< 23)
def p1(+x: U32) -> U32:
  U32.xor(U32.xor(x, B.rotl(x, 15n)), B.rotl(x, 23n))

# FF_j: xor for j < 16, the majority function afterwards.
def ff(+j: Nat, +x: U32, +y: U32, +z: U32) -> U32:
  Bool.pick(U32, Nat.is_lt(j, 16n), U32.xor(U32.xor(x, y), z),
    U32.or(U32.or(U32.and(x, y), U32.and(x, z)), U32.and(y, z)))

# GG_j: xor for j < 16, the choice function afterwards.
def gg(+j: Nat, +x: U32, +y: U32, +z: U32) -> U32:
  Bool.pick(U32, Nat.is_lt(j, 16n), U32.xor(U32.xor(x, y), z),
    U32.xor(U32.and(x, y), U32.and(U32.not(x), z)))

# Message expansion: 16 block words, then W[16..67].
# W[j] = P1(W[j-16] xor W[j-9] xor (W[j-3] <<< 15)) xor (W[j-13] <<< 7) xor W[j-6]
def sched(fuel: Nat, +i: Nat, +ws: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +w16 = B.get(ws, Nat.sub(i, 16n))
      +w9 = B.get(ws, Nat.sub(i, 9n))
      +w3 = B.get(ws, Nat.sub(i, 3n))
      +w13 = B.get(ws, Nat.sub(i, 13n))
      +w6 = B.get(ws, Nat.sub(i, 6n))
      +w = U32.xor(U32.xor(p1(U32.xor(U32.xor(w16, w9), B.rotl(w3, 15n))), B.rotl(w13, 7n)), w6)
      sched(f, 1n+i, B.append(ws, [w]))

def words(+blk: List<&2, U32>) -> List<&2, U32>:
  ws : List<&2, U32> = [B.u32be_at(blk, 0n), B.u32be_at(blk, 4n), B.u32be_at(blk, 8n), B.u32be_at(blk, 12n), B.u32be_at(blk, 16n), B.u32be_at(blk, 20n), B.u32be_at(blk, 24n), B.u32be_at(blk, 28n), B.u32be_at(blk, 32n), B.u32be_at(blk, 36n), B.u32be_at(blk, 40n), B.u32be_at(blk, 44n), B.u32be_at(blk, 48n), B.u32be_at(blk, 52n), B.u32be_at(blk, 56n), B.u32be_at(blk, 60n)]
  sched(52n, 16n, ws)

# One compression round j. W'[j] is W[j] xor W[j+4], built from ws.
def round.go(fuel: Nat, +i: Nat, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, h: U32, +ws: List<&2, U32>) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  match fuel:
    case 0n:
      (a, b, c, d, e, f, g, h)
    case 1n+f2:
      +a12 = B.rotl(a, 12n)
      +ss1 = B.rotl(U32.add(U32.add(a12, e), B.rotl(t(i), Nat.mod(i, 32n))), 7n)
      +ss2 = U32.xor(ss1, a12)
      +w = B.get(ws, i)
      +tt1 = U32.add(U32.add(U32.add(ff(i, a, b, c), d), ss2), U32.xor(w, B.get(ws, Nat.add(i, 4n))))
      +tt2 = U32.add(U32.add(U32.add(gg(i, e, f, g), h), ss1), w)
      round.go(f2, 1n+i, tt1, a, B.rotl(b, 9n), c, p0(tt2), e, B.rotl(f, 19n), g, ws)

def block.go(m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, +h: U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  (a2, b2, c2, d2, e2, f2, g2, h2) = m
  (U32.xor(a, a2), U32.xor(b, b2), U32.xor(c, c2), U32.xor(d, d2), U32.xor(e, e2), U32.xor(f, f2), U32.xor(g, g2), U32.xor(h, h2))

def block(+blk: List<&2, U32>, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, +h: U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  block.go(round.go(64n, 0n, a, b, c, d, e, f, g, h, words(blk)), a, b, c, d, e, f, g, h)

def block.m(blk: List<&2, U32>, m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  match m:
    case (a, b, c, d, e, f, g, h):
      block(blk, a, b, c, d, e, f, g, h)

def init() -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  (1937774191, 1226093241, 388252375, 3666478592, 2842636476, 372324522, 3817729613, 2969243214)

def blocks(xss: List<&2, List<&2, U32>>, m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  match xss:
    case Nil{}:
      m
    case Con{blk, t}:
      blocks(t, block.m(blk, m))

def fin(m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32) -> List<&2, U32>:
  (a, b, c, d, e, f, g, h) = m
  B.concat([B.u32_be(a), B.u32_be(b), B.u32_be(c), B.u32_be(d), B.u32_be(e), B.u32_be(f), B.u32_be(g), B.u32_be(h)])

def hash(bs: List<&2, U32>) -> List<&2, U32>:
  fin(blocks(B.blocks(B.pad_sha(bs)), init()))
