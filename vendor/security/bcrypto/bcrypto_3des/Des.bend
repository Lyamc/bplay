# Des: the DES block cipher (FIPS 46-3) and Triple DES (2-key and 3-key
# EDE), in pure Bend. The single DES of bcrypto.
#
#   Des.encrypt_block(key, blk)         one 8-byte block, 8-byte key
#   Des.decrypt_block(key, blk)         its inverse
#   Des.triple_encrypt_block(key, blk)   EDE: E_k3(D_k2(E_k1(blk)))
#   Des.triple_decrypt_block(key, blk)   DED: D_k1(E_k2(D_k3(blk)))
#   Des.subkeys(key)                    the sixteen 48-bit round keys, flat
#
# Triple DES takes a 16-byte key (k3 = k1) or a 24-byte key. A block, a key
# and every intermediate are byte strings (List<&2, U32>, big-endian); bit
# permutations work on bit lists, most significant bit first, with the
# FIPS 46-3 tables numbered from 1.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# Tables (FIPS 46-3)
# -----------------

def ip() -> List<&2, U32>:
  [58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4,
   62, 54, 46, 38, 30, 22, 14, 6, 64, 56, 48, 40, 32, 24, 16, 8,
   57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
   61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7]

def fp() -> List<&2, U32>:
  [40, 8, 48, 16, 56, 24, 64, 32, 39, 7, 47, 15, 55, 23, 63, 31,
   38, 6, 46, 14, 54, 22, 62, 30, 37, 5, 45, 13, 53, 21, 61, 29,
   36, 4, 44, 12, 52, 20, 60, 28, 35, 3, 43, 11, 51, 19, 59, 27,
   34, 2, 42, 10, 50, 18, 58, 26, 33, 1, 41, 9, 49, 17, 57, 25]

def e_table() -> List<&2, U32>:
  [32, 1, 2, 3, 4, 5, 4, 5, 6, 7, 8, 9, 8, 9, 10, 11, 12, 13,
   12, 13, 14, 15, 16, 17, 16, 17, 18, 19, 20, 21, 20, 21, 22, 23, 24, 25,
   24, 25, 26, 27, 28, 29, 28, 29, 30, 31, 32, 1]

def p_table() -> List<&2, U32>:
  [16, 7, 20, 21, 29, 12, 28, 17, 1, 15, 23, 26, 5, 18, 31, 10,
   2, 8, 24, 14, 32, 27, 3, 9, 19, 13, 30, 6, 22, 11, 4, 25]

def pc1() -> List<&2, U32>:
  [57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18,
   10, 2, 59, 51, 43, 35, 27, 19, 11, 3, 60, 52, 44, 36,
   63, 55, 47, 39, 31, 23, 15, 7, 62, 54, 46, 38, 30, 22,
   14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 28, 20, 12, 4]

def pc2() -> List<&2, U32>:
  [14, 17, 11, 24, 1, 5, 3, 28, 15, 6, 21, 10, 23, 19, 12, 4, 26, 8,
   16, 7, 27, 20, 13, 2, 41, 52, 31, 37, 47, 55, 30, 40, 51, 45, 33, 48,
   44, 49, 39, 56, 34, 53, 46, 42, 50, 36, 29, 32]

def shifts() -> List<&2, U32>:
  [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]

# The eight S-boxes, flattened in the order of a 6-bit input x = b1..b6:
# entry x is S[2*b1+b6][8*b2+4*b3+2*b4+b5] (FIPS 46-3, row-major as printed).
def sboxes() -> List<&2, List<&2, U32>>:
  [[14, 0, 4, 15, 13, 7, 1, 4, 2, 14, 15, 2, 11, 13, 8, 1, 3, 10, 10, 6, 6, 12, 12, 11, 5, 9, 9, 5, 0, 3, 7, 8, 4, 15, 1, 12, 14, 8, 8, 2, 13, 4, 6, 9, 2, 1, 11, 7, 15, 5, 12, 11, 9, 3, 7, 14, 3, 10, 10, 0, 5, 6, 0, 13],
   [15, 3, 1, 13, 8, 4, 14, 7, 6, 15, 11, 2, 3, 8, 4, 14, 9, 12, 7, 0, 2, 1, 13, 10, 12, 6, 0, 9, 5, 11, 10, 5, 0, 13, 14, 8, 7, 10, 11, 1, 10, 3, 4, 15, 13, 4, 1, 2, 5, 11, 8, 6, 12, 7, 6, 12, 9, 0, 3, 5, 2, 14, 15, 9],
   [10, 13, 0, 7, 9, 0, 14, 9, 6, 3, 3, 4, 15, 6, 5, 10, 1, 2, 13, 8, 12, 5, 7, 14, 11, 12, 4, 11, 2, 15, 8, 1, 13, 1, 6, 10, 4, 13, 9, 0, 8, 6, 15, 9, 3, 8, 0, 7, 11, 4, 1, 15, 2, 14, 12, 3, 5, 11, 10, 5, 14, 2, 7, 12],
   [7, 13, 13, 8, 14, 11, 3, 5, 0, 6, 6, 15, 9, 0, 10, 3, 1, 4, 2, 7, 8, 2, 5, 12, 11, 1, 12, 10, 4, 14, 15, 9, 10, 3, 6, 15, 9, 0, 0, 6, 12, 10, 11, 1, 7, 13, 13, 8, 15, 9, 1, 4, 3, 5, 14, 11, 5, 12, 2, 7, 8, 2, 4, 14],
   [2, 14, 12, 11, 4, 2, 1, 12, 7, 4, 10, 7, 11, 13, 6, 1, 8, 5, 5, 0, 3, 15, 15, 10, 13, 3, 0, 9, 14, 8, 9, 6, 4, 11, 2, 8, 1, 12, 11, 7, 10, 1, 13, 14, 7, 2, 8, 13, 15, 6, 9, 15, 12, 0, 5, 9, 6, 10, 3, 4, 0, 5, 14, 3],
   [12, 10, 1, 15, 10, 4, 15, 2, 9, 7, 2, 12, 6, 9, 8, 5, 0, 6, 13, 1, 3, 13, 4, 14, 14, 0, 7, 11, 5, 3, 11, 8, 9, 4, 14, 3, 15, 2, 5, 12, 2, 9, 8, 5, 12, 15, 3, 10, 7, 11, 0, 14, 4, 1, 10, 7, 1, 6, 13, 0, 11, 8, 6, 13],
   [4, 13, 11, 0, 2, 11, 14, 7, 15, 4, 0, 9, 8, 1, 13, 10, 3, 14, 12, 3, 9, 5, 7, 12, 5, 2, 10, 15, 6, 8, 1, 6, 1, 6, 4, 11, 11, 13, 13, 8, 12, 1, 3, 4, 7, 10, 14, 7, 10, 9, 15, 5, 6, 0, 8, 15, 0, 14, 5, 2, 9, 3, 2, 12],
   [13, 1, 2, 15, 8, 13, 4, 8, 6, 10, 15, 3, 11, 7, 1, 4, 10, 12, 9, 5, 3, 6, 14, 11, 5, 0, 0, 14, 12, 9, 7, 2, 7, 2, 11, 1, 4, 14, 1, 7, 9, 4, 12, 10, 14, 8, 2, 13, 0, 15, 6, 12, 10, 9, 13, 0, 15, 3, 3, 5, 5, 6, 8, 11]]

# Bit helpers
# -----------

def bits8_go(fuel: Nat, +b: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +g = f
      bits8_go(g, b, U32.and(U32.shrn(b, g), 1) <> acc)

def bits8(+b: U32) -> List<&2, U32>:
  List.reverse(&2, U32, bits8_go(8n, b, Nil{}))

def bits_of_bytes_go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      acc
    case Con{h, t}:
      bits_of_bytes_go(t, B.append(acc, bits8(h)))

def bits_of_bytes(+bs: List<&2, U32>) -> List<&2, U32>:
  bits_of_bytes_go(bs, Nil{})

def pack8_go(bits: List<&2, U32>, acc: U32) -> U32:
  match bits:
    case Nil{}:
      acc
    case Con{h, t}:
      pack8_go(t, U32.or(U32.shln(acc, 1n), h))

def pack8(xs: List<&2, U32>) -> U32:
  pack8_go(xs, 0)

def bytes_of_bits_go(fuel: Nat, +bits: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      bytes_of_bits_go(f, B.drop(bits, 8n), pack8(B.take(bits, 8n)) <> acc)

def bytes_of_bits(+bits: List<&2, U32>) -> List<&2, U32>:
  bytes_of_bits_go(Nat.div(B.length(bits), 8n), bits, Nil{})

def rotate_left(+bits: List<&2, U32>, +n: Nat) -> List<&2, U32>:
  B.append(B.drop(bits, n), B.take(bits, n))

# Permute src by a FIPS table (positions are 1-based).
def permute_go(table: List<&2, U32>, +src: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match table:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{p, t}:
      permute_go(t, src, B.get(src, Nat.sub(U32.to_nat(p), 1n)) <> acc)

def permute(+table: List<&2, U32>, +src: List<&2, U32>) -> List<&2, U32>:
  permute_go(table, src, Nil{})

# Key schedule
# ------------

def subkeys_go(fuel: Nat, +i: Nat, +cd: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +n = U32.to_nat(B.get(shifts(), i))
      +c = rotate_left(B.take(cd, 28n), n)
      +d = rotate_left(B.drop(cd, 28n), n)
      +cd2 = B.append(c, d)
      subkeys_go(f, Nat.add(i, 1n), cd2, B.append(acc, permute(pc2(), cd2)))

# Sixteen 48-bit round keys, flattened.
def subkeys(+key: List<&2, U32>) -> List<&2, U32>:
  subkeys_go(16n, 0n, permute(pc1(), bits_of_bytes(key)), Nil{})

def subkey_at(+ks: List<&2, U32>, +i: Nat) -> List<&2, U32>:
  B.slice(ks, Nat.mul(i, 48n), 48n)

# Round function
# --------------

def sbox6(+i: Nat, +x: U32) -> U32:
  +t = Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, sboxes(), i), Nil{})
  B.get(t, U32.to_nat(x))

def bits4_go(fuel: Nat, +v: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +g = f
      bits4_go(g, v, U32.and(U32.shrn(v, g), 1) <> acc)

def bits4(+v: U32) -> List<&2, U32>:
  bits4_go(4n, v, Nil{})

def sbox_layer_go(fuel: Nat, +i: Nat, +xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +chunk = B.take(xs, 6n)
      +nib = bits4(sbox6(i, pack8(chunk)))
      sbox_layer_go(f, Nat.add(i, 1n), B.drop(xs, 6n), B.append(acc, nib))

def feistel(+r: List<&2, U32>, +k: List<&2, U32>) -> List<&2, U32>:
  +e = B.xor(permute(e_table(), r), k)
  permute(p_table(), sbox_layer_go(8n, 0n, e, Nil{}))

def crypt_go(fuel: Nat, +i: Nat, +l: List<&2, U32>, +r: List<&2, U32>, +ks: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      B.append(r, l)
    case 1n+f:
      +k = subkey_at(ks, i)
      +nr = B.xor(l, feistel(r, k))
      crypt_go(f, Nat.add(i, 1n), r, nr, ks)

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +ks = subkeys(key)
  +perm = permute(ip(), bits_of_bytes(blk))
  bytes_of_bits(permute(fp(), crypt_go(16n, 0n, B.take(perm, 32n), B.drop(perm, 32n), ks)))

def decrypt_go(fuel: Nat, +i: Nat, +l: List<&2, U32>, +r: List<&2, U32>, +ks: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      B.append(r, l)
    case 1n+f:
      +k = subkey_at(ks, Nat.sub(15n, i))
      +nr = B.xor(l, feistel(r, k))
      decrypt_go(f, Nat.add(i, 1n), r, nr, ks)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +ks = subkeys(key)
  +perm = permute(ip(), bits_of_bytes(blk))
  bytes_of_bits(permute(fp(), decrypt_go(16n, 0n, B.take(perm, 32n), B.drop(perm, 32n), ks)))

# Triple DES (ANSI X9.52 EDE)
# --------------------------

def triple_encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +k1 = B.take(key, 8n)
  +k2 = B.slice(key, 8n, 8n)
  +k3 = Bool.pick(List<&2, U32>, Nat.is_eq(B.length(key), 16n), k1, B.slice(key, 16n, 8n))
  encrypt_block(k3, decrypt_block(k2, encrypt_block(k1, blk)))

def triple_decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +k1 = B.take(key, 8n)
  +k2 = B.slice(key, 8n, 8n)
  +k3 = Bool.pick(List<&2, U32>, Nat.is_eq(B.length(key), 16n), k1, B.slice(key, 16n, 8n))
  decrypt_block(k1, encrypt_block(k2, decrypt_block(k3, blk)))
