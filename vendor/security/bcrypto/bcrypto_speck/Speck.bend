# Speck: the NSA Speck family block cipher (Beaulieu et al., "The SIMON and
# SPECK Families of Lightweight Block Ciphers", eprint 2013/404).
#
# Two variants are provided, following the byte and word ordering of NSA's
# "SIMON and SPECK Implementation Guide" (2019):
#
#   - Speck64/128 : 64-bit block, 128-bit key, 32-bit words, 27 rounds
#   - Speck128/128: 128-bit block, 128-bit key, 64-bit words, 32 rounds
#
# Byte strings are bcrypto's big-endian lists of bytes, but Speck itself reads
# and writes words little-endian, exactly like the reference implementation.
# The 64-bit word is a pair of 32-bit halves so every operation stays on U32.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type W64 is Data:
  W64{hi: U32, lo: U32}

type Pair32 is Data:
  Pair32{x: U32, y: U32}

type Pair64 is Data:
  Pair64{x: W64, y: W64}

# 64-bit words as two 32-bit halves
# --------------------------------

def w64_xor(a: W64, b: W64) -> W64:
  match a b:
    case W64{hi, lo} W64{hi2, lo2}:
      W64{U32.xor(hi, hi2), U32.xor(lo, lo2)}

# Addition modulo 2^64: the low half carries into the high half.
def w64_add(a: W64, b: W64) -> W64:
  match a b:
    case W64{hi, +lo} W64{hi2, lo2}:
      +s = U32.add(lo, lo2)
      W64{U32.add(U32.add(hi, hi2), Bool.pick(U32, U32.is_lt(s, lo), 1, 0)), s}

# Subtraction modulo 2^64: the low half borrows from the high half.
def w64_sub(a: W64, b: W64) -> W64:
  match a b:
    case W64{hi, +lo} W64{hi2, +lo2}:
      +d = U32.sub(lo, lo2)
      W64{U32.sub(U32.sub(hi, hi2), Bool.pick(U32, U32.is_lt(lo, lo2), 1, 0)), d}

def w64_rol(+w: W64, +n: Nat) -> W64:
  match w:
    case W64{+hi, +lo}:
      W64{U32.or(U32.shln(hi, n), U32.shrn(lo, Nat.sub(32n, n))),
           U32.or(U32.shln(lo, n), U32.shrn(hi, Nat.sub(32n, n)))}

def w64_ror(+w: W64, +n: Nat) -> W64:
  match w:
    case W64{+hi, +lo}:
      W64{U32.or(U32.shrn(hi, n), U32.shln(lo, Nat.sub(32n, n))),
           U32.or(U32.shrn(lo, n), U32.shln(hi, Nat.sub(32n, n)))}

def get_w64(xs: List<&2, W64>, i: Nat) -> W64:
  Maybe.default(&2, W64, List.get(&2, W64, xs, i), W64{0, 0})

def w64_of_le(+xs: List<&2, U32>) -> W64:
  W64{B.le32(B.drop(xs, 4n)), B.le32(xs)}

def w64_to_le(+w: W64) -> List<&2, U32>:
  match w:
    case W64{hi, lo}:
      B.append(B.u32_le(lo), B.u32_le(hi))

# Speck64/128: 32-bit words, four key words, 27 rounds
# ---------------------------------------------------
# Key schedule, in the recursive form of the specification:
#   l[i+3] = (k[i] + ROR(l[i], 8)) ^ i
#   k[i+1] = ROL(k[i], 3) ^ l[i+3]
# with l[0..2] = K[1..3] and k[0] = K[0].

def expand64_go(fuel: Nat, +k: U32, +ls: List<&2, U32>, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +l = B.get(ls, 0n)
      +l1 = U32.xor(U32.add(B.rotr(l, 8n), k), U32.from_nat(i))
      +k1 = U32.xor(B.rotl(k, 3n), l1)
      expand64_go(f, k1, B.append(B.drop(ls, 1n), [l1]), Nat.add(i, 1n), k1 <> acc)

def expand64_128(+key: List<&2, U32>) -> List<&2, U32>:
  +k0 = B.u32le_at(key, 0n)
  expand64_go(26n, k0,
    [B.u32le_at(key, 4n), B.u32le_at(key, 8n), B.u32le_at(key, 12n)],
    0n, [k0])

def enc64_go(fuel: Nat, x: U32, +y: U32, +rks: List<&2, U32>, +i: Nat) -> Pair32:
  match fuel:
    case 0n:
      Pair32{x, y}
    case 1n+f:
      +x1 = U32.xor(U32.add(B.rotr(x, 8n), y), B.get(rks, i))
      +y1 = U32.xor(B.rotl(y, 3n), x1)
      enc64_go(f, x1, y1, rks, Nat.add(i, 1n))

def dec64_go(fuel: Nat, +x: U32, y: U32, +rks: List<&2, U32>, +i: Nat) -> Pair32:
  match fuel:
    case 0n:
      Pair32{x, y}
    case 1n+f:
      +y0 = B.rotr(U32.xor(y, x), 3n)
      +x0 = B.rotl(U32.sub(U32.xor(x, B.get(rks, i)), y0), 8n)
      dec64_go(f, x0, y0, rks, Nat.sub(i, 1n))

def pair32_to_bytes(p: Pair32) -> List<&2, U32>:
  match p:
    case Pair32{x, y}:
      B.append(B.u32_le(y), B.u32_le(x))

def encrypt64_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand64_128(key)
  pair32_to_bytes(enc64_go(27n, B.u32le_at(blk, 4n), B.u32le_at(blk, 0n), rks, 0n))

def decrypt64_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand64_128(key)
  pair32_to_bytes(dec64_go(27n, B.u32le_at(blk, 4n), B.u32le_at(blk, 0n), rks, 26n))

# Speck128/128: 64-bit words, two key words, 32 rounds
# ---------------------------------------------------
# Key schedule:
#   l[i+1] = (k[i] + ROR(l[i], 8)) ^ i
#   k[i+1] = ROL(k[i], 3) ^ l[i+1]
# with l[0] = K[1] and k[0] = K[0].

def expand128_go(fuel: Nat, +k: W64, +ls: List<&2, W64>, +i: Nat, acc: List<&2, W64>) -> List<&2, W64>:
  match fuel:
    case 0n:
      List.reverse(&2, W64, acc)
    case 1n+f:
      +l = get_w64(ls, 0n)
      +l1 = w64_xor(w64_add(w64_ror(l, 8n), k), W64{0, U32.from_nat(i)})
      +k1 = w64_xor(w64_rol(k, 3n), l1)
      expand128_go(f, k1, List.append(&2, W64, List.drop(&2, W64, ls, 1n), [l1]),
        Nat.add(i, 1n), k1 <> acc)

def expand128_128(+key: List<&2, U32>) -> List<&2, W64>:
  +k0 = w64_of_le(key)
  expand128_go(31n, k0, [w64_of_le(B.drop(key, 8n))], 0n, [k0])

def enc128_go(fuel: Nat, x: W64, +y: W64, +rks: List<&2, W64>, +i: Nat) -> Pair64:
  match fuel:
    case 0n:
      Pair64{x, y}
    case 1n+f:
      +x1 = w64_xor(w64_add(w64_ror(x, 8n), y), get_w64(rks, i))
      +y1 = w64_xor(w64_rol(y, 3n), x1)
      enc128_go(f, x1, y1, rks, Nat.add(i, 1n))

def dec128_go(fuel: Nat, +x: W64, y: W64, +rks: List<&2, W64>, +i: Nat) -> Pair64:
  match fuel:
    case 0n:
      Pair64{x, y}
    case 1n+f:
      +y0 = w64_ror(w64_xor(y, x), 3n)
      +x0 = w64_rol(w64_sub(w64_xor(x, get_w64(rks, i)), y0), 8n)
      dec128_go(f, x0, y0, rks, Nat.sub(i, 1n))

def pair64_to_bytes(p: Pair64) -> List<&2, U32>:
  match p:
    case Pair64{x, y}:
      B.append(w64_to_le(y), w64_to_le(x))

def encrypt128_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand128_128(key)
  pair64_to_bytes(enc128_go(32n, w64_of_le(B.drop(blk, 8n)), w64_of_le(blk), rks, 0n))

def decrypt128_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand128_128(key)
  pair64_to_bytes(dec128_go(32n, w64_of_le(B.drop(blk, 8n)), w64_of_le(blk), rks, 31n))
