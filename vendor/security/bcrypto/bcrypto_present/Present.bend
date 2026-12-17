# Present: the PRESENT ultra-lightweight block cipher (CHES 2007), 64-bit
# block with 80-bit or 128-bit keys, 31 rounds plus a final key addition.
# The single PRESENT of bcrypto.
#
# A block or key is a byte string (List<&2, U32>, big-endian). Bit i of the
# paper, b63..b0, is bit (63 - i) of the big-endian view: byte i/8, bit 7-i%8.
# The key register is kept as a bit list, most significant bit first.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def sbox() -> List<&2, U32>:
  [12, 5, 6, 11, 9, 0, 10, 13, 3, 14, 15, 8, 4, 7, 1, 2]

def sbox_inv() -> List<&2, U32>:
  [5, 14, 15, 8, 12, 1, 2, 13, 11, 4, 6, 3, 0, 7, 9, 10]

# The pLayer, generated from P(i) = 16*i mod 63 (P(63) = 63) of the paper:
# each entry describes one bit of an output byte, packed as
#   bits 8..11: source byte index
#   bits 4..7 : source bit, counted from the least significant bit
#   bits 0..3 : destination bit, counted from the least significant bit
# Eight entries per output byte, output byte 0 first.
def p_map() -> List<&2, U32>:
  [119, 54, 373, 308, 627, 562, 881, 816, 1143, 1078, 1397, 1332, 1651, 1586, 1905, 1840,
   103, 38, 357, 292, 611, 546, 865, 800, 1127, 1062, 1381, 1316, 1635, 1570, 1889, 1824,
   87, 22, 341, 276, 595, 530, 849, 784, 1111, 1046, 1365, 1300, 1619, 1554, 1873, 1808,
   71, 6, 325, 260, 579, 514, 833, 768, 1095, 1030, 1349, 1284, 1603, 1538, 1857, 1792]

# Bit <-> byte conversions
# -----------------------

# The eight bits of a byte, most significant first.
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

# Fold eight bits (most significant first) into a byte.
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

# Key schedule
# ------------

def rotate_left(+bits: List<&2, U32>, +n: Nat) -> List<&2, U32>:
  B.append(B.drop(bits, n), B.take(bits, n))

def nib_at(+xs: List<&2, U32>, +off: Nat) -> U32:
  U32.or(U32.shln(B.get(xs, off), 3n),
    U32.or(U32.shln(B.get(xs, Nat.add(off, 1n)), 2n),
      U32.or(U32.shln(B.get(xs, Nat.add(off, 2n)), 1n), B.get(xs, Nat.add(off, 3n)))))

def put_nib_go(fuel: Nat, +xs: List<&2, U32>, +off: Nat, +v: U32) -> List<&2, U32>:
  match fuel:
    case 0n:
      xs
    case 1n+f:
      +g = f
      put_nib_go(g, B.set(xs, Nat.add(off, Nat.sub(3n, g)), U32.and(U32.shrn(v, g), 1)), off, v)

def put_nib(+xs: List<&2, U32>, +off: Nat, +v: U32) -> List<&2, U32>:
  put_nib_go(4n, xs, off, v)

def sbox_at(+xs: List<&2, U32>, +off: Nat) -> List<&2, U32>:
  put_nib(xs, off, B.get(sbox(), U32.to_nat(nib_at(xs, off))))

# PRESENT-80 substitutes only the top nibble; PRESENT-128 the top eight bits.
def key_sbox(+bits: List<&2, U32>) -> List<&2, U32>:
  +a = sbox_at(bits, 0n)
  Bool.pick(List<&2, U32>, Nat.is_eq(B.length(bits), 80n), a, sbox_at(a, 4n))

# XOR the 5-bit round counter into the key register. The CHES 2007 paper puts
# it on k19..k15 for an 80-bit key and on k66..k62 for a 128-bit key (the
# least significant bit of the counter on the smaller index).
def xor_ctr_go(fuel: Nat, +j: Nat, +xs: List<&2, U32>, +base: Nat, +i: U32) -> List<&2, U32>:
  match fuel:
    case 0n:
      xs
    case 1n+f:
      +k = Nat.add(base, j)
      +bit = U32.and(U32.shrn(i, Nat.sub(4n, j)), 1)
      xor_ctr_go(f, Nat.add(j, 1n), B.set(xs, k, U32.xor(B.get(xs, k), bit)), base, i)

def xor_ctr(+xs: List<&2, U32>, +i: U32) -> List<&2, U32>:
  +base = Bool.pick(Nat, Nat.is_eq(B.length(xs), 80n), Nat.sub(B.length(xs), 20n), Nat.sub(B.length(xs), 67n))
  xor_ctr_go(5n, 0n, xs, base, i)

# All 32 round keys K1..K32, flattened to 8 bytes each.
def expand_go(fuel: Nat, +i: Nat, +key: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      B.append(acc, bytes_of_bits(B.take(key, 64n)))
    case 1n+f:
      +rk = bytes_of_bits(B.take(key, 64n))
      +next = xor_ctr(key_sbox(rotate_left(key, 61n)), U32.from_nat(Nat.add(i, 1n)))
      expand_go(f, Nat.add(i, 1n), next, B.append(acc, rk))

def expand(+key: List<&2, U32>) -> List<&2, U32>:
  expand_go(31n, 0n, bits_of_bytes(key), Nil{})

# Round function
# --------------

def sbox_byte(+b: U32) -> U32:
  +s = sbox()
  U32.or(U32.shln(B.get(s, U32.to_nat(U32.shrn(b, 4n))), 4n),
         B.get(s, U32.to_nat(U32.and(b, 15))))

def sbox_layer_go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      sbox_layer_go(t, sbox_byte(h) <> acc)

def sbox_layer(+bs: List<&2, U32>) -> List<&2, U32>:
  sbox_layer_go(bs, Nil{})

def inv_sbox_byte(+b: U32) -> U32:
  +s = sbox_inv()
  U32.or(U32.shln(B.get(s, U32.to_nat(U32.shrn(b, 4n))), 4n),
         B.get(s, U32.to_nat(U32.and(b, 15))))

def inv_sbox_layer_go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      inv_sbox_layer_go(t, inv_sbox_byte(h) <> acc)

def inv_sbox_layer(+bs: List<&2, U32>) -> List<&2, U32>:
  inv_sbox_layer_go(bs, Nil{})

def perm_byte_go(fuel: Nat, +base: Nat, +src: List<&2, U32>, acc: U32) -> U32:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +g = f
      +e = B.get(p_map(), Nat.add(base, g))
      +sb = U32.to_nat(U32.and(U32.shrn(e, 8n), 15))
      +sh = U32.to_nat(U32.and(U32.shrn(e, 4n), 15))
      +dh = U32.to_nat(U32.and(e, 15))
      +bit = U32.and(U32.shrn(B.get(src, sb), sh), 1)
      perm_byte_go(g, base, src, U32.or(acc, U32.shln(bit, dh)))

def p_layer_go(fuel: Nat, +k: Nat, +src: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      p_layer_go(f, Nat.add(k, 1n), src, perm_byte_go(8n, Nat.mul(k, 8n), src, 0) <> acc)

def p_layer(+src: List<&2, U32>) -> List<&2, U32>:
  p_layer_go(8n, 0n, src, Nil{})

def round(+st: List<&2, U32>, +rk: List<&2, U32>) -> List<&2, U32>:
  p_layer(sbox_layer(B.xor(st, rk)))

def crypt_go(fuel: Nat, +i: Nat, +st: List<&2, U32>, +rks: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      B.xor(st, B.slice(rks, 248n, 8n))
    case 1n+f:
      crypt_go(f, Nat.add(i, 1n), round(st, B.slice(rks, Nat.mul(i, 8n), 8n)), rks)

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  crypt_go(31n, 0n, blk, expand(key))

# Decryption: L has order 3 (16^3 = 1 mod 63), so p_layer twice is L^-1.
# Round key K_i sits at offset (i-1)*8; after the initial K32 addition the
# inverse rounds consume K31 down to K1.
def decrypt_go(fuel: Nat, +i: Nat, +st: List<&2, U32>, +rks: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      +t = inv_sbox_layer(p_layer(p_layer(st)))
      decrypt_go(f, Nat.sub(i, 1n), B.xor(t, B.slice(rks, Nat.mul(Nat.sub(i, 1n), 8n), 8n)), rks)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +rks = expand(key)
  decrypt_go(31n, 31n, B.xor(blk, B.slice(rks, 248n, 8n)), rks)
