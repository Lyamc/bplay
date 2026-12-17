# Simon: the NSA Simon family block cipher (Beaulieu et al., "The SIMON and
# SPECK Families of Lightweight Block Ciphers", eprint 2013/404).
#
# Two variants are provided, following the byte and word ordering of NSA's
# "SIMON and SPECK Implementation Guide" (2019):
#
#   - Simon64/128 : 64-bit block, 128-bit key, 32-bit words, 44 rounds
#   - Simon128/128: 128-bit block, 128-bit key, 64-bit words, 68 rounds
#
# Byte strings are bcrypto's big-endian lists of bytes, but Simon reads and
# writes words little-endian, exactly like the reference implementation.  The
# 64-bit word is a pair of 32-bit halves so every operation stays on U32.
#
# The key schedule's z sequence is not a table: it is generated at run time by
# shifting the 64-bit z constant of the specification, one bit per round.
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

def w64_and(a: W64, b: W64) -> W64:
  match a b:
    case W64{hi, lo} W64{hi2, lo2}:
      W64{U32.and(hi, hi2), U32.and(lo, lo2)}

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

# The z bit sequence, generated from its 64-bit constant by right shifts.
def zbits_go(fuel: Nat, +z: W64, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      match z:
        case W64{+hi, +lo}:
          zbits_go(f, W64{U32.shrn(hi, 1n), U32.or(U32.shrn(lo, 1n), U32.shln(hi, 31n))},
            U32.and(lo, 1) <> acc)

def zbits(+z: W64, n: Nat) -> List<&2, U32>:
  zbits_go(n, z, Nil{})

# Simon64/128: 32-bit words, four key words, 44 rounds
# ----------------------------------------------------
# This is the standard Simon round; after an even number of rounds it is
# exactly the reference's two-round macro.

def f32(+x: U32) -> U32:
  U32.xor(U32.and(B.rotl(x, 1n), B.rotl(x, 8n)), B.rotl(x, 2n))

def enc64_go(fuel: Nat, +x: U32, +y: U32, +rks: List<&2, U32>, +i: Nat) -> Pair32:
  match fuel:
    case 0n:
      Pair32{x, y}
    case 1n+f:
      enc64_go(f, U32.xor(U32.xor(y, f32(x)), B.get(rks, i)), x, rks, Nat.add(i, 1n))

def dec64_go(fuel: Nat, +x: U32, +y: U32, +rks: List<&2, U32>, +i: Nat) -> Pair32:
  match fuel:
    case 0n:
      Pair32{x, y}
    case 1n+f:
      dec64_go(f, y, U32.xor(U32.xor(x, f32(y)), B.get(rks, i)), rks, Nat.sub(i, 1n))

# Key schedule with a sliding window of the last m keys:
#   tmp = ROR(k[i+m-1], 3) ^ k[i+m-3]      (the second term only for m = 4)
#   k[i+m] = c ^ z[i] ^ k[i] ^ tmp ^ ROR(tmp, 1)
def expand64_go(fuel: Nat, +win: List<&2, U32>, +i: Nat, +zs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +tmp = U32.xor(B.rotr(B.get(win, 3n), 3n), B.get(win, 1n))
      +k = U32.xor(U32.xor(U32.xor(U32.xor(U32.sub(0, 4), B.get(zs, i)), B.get(win, 0n)),
        tmp), B.rotr(tmp, 1n))
      expand64_go(f, B.append(B.drop(win, 1n), [k]), Nat.add(i, 1n), zs, k <> acc)

def expand64_128(+key: List<&2, U32>) -> List<&2, U32>:
  +w0 = B.u32le_at(key, 0n)
  +w1 = B.u32le_at(key, 4n)
  +w2 = B.u32le_at(key, 8n)
  +w3 = B.u32le_at(key, 12n)
  expand64_go(40n, [w0, w1, w2, w3], 0n,
    zbits(W64{4230800658, 128333275}, 64n), [w3, w2, w1, w0])

def pair32_to_bytes(p: Pair32) -> List<&2, U32>:
  match p:
    case Pair32{x, y}:
      B.append(B.u32_le(y), B.u32_le(x))

def encrypt64_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand64_128(key)
  pair32_to_bytes(enc64_go(44n, B.u32le_at(blk, 4n), B.u32le_at(blk, 0n), rks, 0n))

def decrypt64_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand64_128(key)
  pair32_to_bytes(dec64_go(44n, B.u32le_at(blk, 4n), B.u32le_at(blk, 0n), rks, 43n))

# Simon128/128: 64-bit words, two key words, 68 rounds
# ----------------------------------------------------
# The reference key schedule consumes 64 z bits in its loop and then uses the
# next two z bits (1, 0) for keys 66 and 67; the generated sequence carries
# exactly those bits after its 64 shifted ones.

def f64(+x: W64) -> W64:
  w64_xor(w64_and(w64_rol(x, 1n), w64_rol(x, 8n)), w64_rol(x, 2n))

def enc128_go(fuel: Nat, +x: W64, +y: W64, +rks: List<&2, W64>, +i: Nat) -> Pair64:
  match fuel:
    case 0n:
      Pair64{x, y}
    case 1n+f:
      enc128_go(f, w64_xor(w64_xor(y, f64(x)), get_w64(rks, i)), x, rks, Nat.add(i, 1n))

def dec128_go(fuel: Nat, +x: W64, +y: W64, +rks: List<&2, W64>, +i: Nat) -> Pair64:
  match fuel:
    case 0n:
      Pair64{x, y}
    case 1n+f:
      dec128_go(f, y, w64_xor(w64_xor(x, f64(y)), get_w64(rks, i)), rks, Nat.sub(i, 1n))

def expand128_go(fuel: Nat, +win: List<&2, W64>, +i: Nat, +zs: List<&2, U32>, acc: List<&2, W64>) -> List<&2, W64>:
  match fuel:
    case 0n:
      List.reverse(&2, W64, acc)
    case 1n+f:
      +tmp = w64_ror(get_w64(win, 1n), 3n)
      +k = w64_xor(w64_xor(w64_xor(w64_xor(W64{4294967295, 4294967292},
        W64{0, B.get(zs, i)}), get_w64(win, 0n)), tmp), w64_ror(tmp, 1n))
      expand128_go(f, List.append(&2, W64, List.drop(&2, W64, win, 1n), [k]),
        Nat.add(i, 1n), zs, k <> acc)

def expand128_128(+key: List<&2, U32>) -> List<&2, W64>:
  +w0 = w64_of_le(key)
  +w1 = w64_of_le(B.drop(key, 8n))
  expand128_go(66n, [w0, w1], 0n,
    B.append(zbits(W64{1936324741, 422317813}, 64n), [1, 0]), [w1, w0])

def pair64_to_bytes(p: Pair64) -> List<&2, U32>:
  match p:
    case Pair64{x, y}:
      B.append(w64_to_le(y), w64_to_le(x))

def encrypt128_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand128_128(key)
  pair64_to_bytes(enc128_go(68n, w64_of_le(B.drop(blk, 8n)), w64_of_le(blk), rks, 0n))

def decrypt128_128(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand128_128(key)
  pair64_to_bytes(dec128_go(68n, w64_of_le(B.drop(blk, 8n)), w64_of_le(blk), rks, 67n))
