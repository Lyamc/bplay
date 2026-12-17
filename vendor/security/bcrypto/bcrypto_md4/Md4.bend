# Md4: MD4 (RFC 1320) and HMAC-MD4 (RFC 2104), one-shot over byte strings.
# The single MD4 of bcrypto, consolidated from bnet_smb/crypto.bend.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def f(+b: U32, +c: U32, +d: U32) -> U32:
  U32.or(U32.and(b, c), U32.and(U32.not(b), d))

def g(+b: U32, +c: U32, +d: U32) -> U32:
  U32.or(U32.or(U32.and(b, c), U32.and(b, d)), U32.and(c, d))

def h(+b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(b, c), d)

def k_at(+i: Nat) -> U32:
  Bool.pick(U32, Nat.is_lt(i, 16n), 0,
    Bool.pick(U32, Nat.is_lt(i, 32n), 1518500249, 1859775393))

def s_at(+i: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_lt(i, 16n), U32.to_nat(B.get([3, 7, 11, 19], Nat.mod(i, 4n))),
    Bool.pick(Nat, Nat.is_lt(i, 32n), U32.to_nat(B.get([3, 5, 9, 13], Nat.mod(i, 4n))),
      U32.to_nat(B.get([3, 9, 11, 15], Nat.mod(i, 4n)))))

def gidx(+i: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_lt(i, 16n), i,
    Bool.pick(Nat, Nat.is_lt(i, 32n),
      Nat.add(Nat.mul(Nat.mod(i, 4n), 4n), Nat.sub(Nat.div(i, 4n), 4n)),
      U32.to_nat(B.get([0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15], Nat.sub(i, 32n)))))

def fv(+i: Nat, +b: U32, +c: U32, +d: U32) -> U32:
  Bool.pick(U32, Nat.is_lt(i, 16n), f(b, c, d),
    Bool.pick(U32, Nat.is_lt(i, 32n), g(b, c, d), h(b, c, d)))

def round.go(fuel: Nat, +i: Nat, a: U32, +b: U32, +c: U32, +d: U32, +ws: List<&2, U32>) -> U32 & U32 & U32 & U32:
  match fuel:
    case 0n:
      (a, b, c, d)
    case 1n+f2:
      +fv0 = fv(i, b, c, d)
      +sum = U32.add(U32.add(U32.add(a, fv0), k_at(i)), B.get(ws, gidx(i)))
      +a2 = B.rotl(sum, s_at(i))
      round.go(f2, Nat.add(i, 1n), d, a2, b, c, ws)

def block.go(m: U32 & U32 & U32 & U32, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  match m:
    case (a2, b2, c2, d2):
      (U32.add(a, a2), U32.add(b, b2), U32.add(c, c2), U32.add(d, d2))

def block(+blk: List<&2, U32>, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  ws : List<&2, U32> = [B.u32le_at(blk, 0n), B.u32le_at(blk, 4n), B.u32le_at(blk, 8n), B.u32le_at(blk, 12n),
    B.u32le_at(blk, 16n), B.u32le_at(blk, 20n), B.u32le_at(blk, 24n), B.u32le_at(blk, 28n),
    B.u32le_at(blk, 32n), B.u32le_at(blk, 36n), B.u32le_at(blk, 40n), B.u32le_at(blk, 44n),
    B.u32le_at(blk, 48n), B.u32le_at(blk, 52n), B.u32le_at(blk, 56n), B.u32le_at(blk, 60n)]
  block.go(round.go(48n, 0n, a, b, c, d, ws), a, b, c, d)

def init() -> U32 & U32 & U32 & U32:
  (1732584193, 4023233417, 2562383102, 271733878)

def block_of(blk: List<&2, U32>, m: U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32:
  match m:
    case (a, b, c, d):
      block(blk, a, b, c, d)

def blocks(xss: List<&2, List<&2, U32>>, m: U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32:
  match xss:
    case Nil{}:
      m
    case Con{blk, t}:
      blocks(t, block_of(blk, m))

def fin(m: U32 & U32 & U32 & U32) -> List<&2, U32>:
  match m:
    case (a, b, c, d):
      B.concat([B.u32_le(a), B.u32_le(b), B.u32_le(c), B.u32_le(d)])

def hash(bs: List<&2, U32>) -> List<&2, U32>:
  fin(blocks(B.blocks(B.pad_md(bs)), init()))

# HMAC-MD4
# --------

def key_block(+key: List<&2, U32>) -> List<&2, U32>:
  +kb = Bool.pick(List<&2, U32>, Nat.is_lt(B.length(key), 65n), key, hash(key))
  B.append(kb, B.zeros(Nat.sub(64n, B.length(kb))))

def hmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +kb = key_block(key)
  +inner = hash(B.append(B.xor(kb, B.repeat_byte(54, 64n)), msg))
  hash(B.append(B.xor(kb, B.repeat_byte(92, 64n)), inner))
