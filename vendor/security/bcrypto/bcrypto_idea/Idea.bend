# Idea: the IDEA block cipher, 64-bit block, 128-bit key, 8 rounds plus an
# output transform, encryption and decryption.
# The single IDEA of bcrypto.
#
# The 64-bit block is X4 (four 16-bit words, held in U32) and a round updates
# all four words in one pass.  Multiplication is modulo the prime 65537, with
# 0 standing for 65536 as in the IDEA specification.  The 52 subkeys come
# from rotating the 128-bit key left by 25 bits.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type X4 is Data:
  X4{a: U32, b: U32, c: U32, d: U32}

# 0 encodes 65536; every other residue is itself.
def code(+r: U32) -> U32:
  Bool.pick(U32, U32.is_eq(r, 65536), 0, r)

# Multiplication modulo 65537 (prime), with 0 encoding 65536.
def mul17_go(za: Bool, zb: Bool, +a: U32, +b: U32) -> U32:
  match za zb:
    case True{} True{}:
      1
    case True{} False{}:
      code(U32.sub(65537, b))
    case False{} True{}:
      code(U32.sub(65537, a))
    case False{} False{}:
      +p = U32.mul(a, b)
      +lo = U32.and(p, 65535)
      +hi = U32.shrn(p, 16n)
      Bool.pick(U32, U32.is_ge(lo, hi),
        U32.sub(lo, hi),
        code(U32.add(U32.sub(lo, hi), 65537)))

def mul17(+a: U32, +b: U32) -> U32:
  mul17_go(U32.is_eq(a, 0), U32.is_eq(b, 0), a, b)

def add16(a: U32, b: U32) -> U32:
  U32.and(U32.add(a, b), 65535)

def sub16(a: U32, b: U32) -> U32:
  U32.and(U32.sub(a, b), 65535)

# The multiplicative inverse modulo 65537, by Fermat: a^(2^16 - 1).
def inv_go(fuel: Nat, +cur: U32, acc: U32) -> U32:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      inv_go(f, mul17(cur, cur), mul17(acc, cur))

def inv17(+a: U32) -> U32:
  inv_go(16n, a, 1)

# The 128-bit key as eight 16-bit words.
def kw(+key: List<&2, U32>, i: Nat) -> U32:
  B.be16(B.drop(key, Nat.mul(2n, i)))

# Rotate the eight key words left by 25 bits.
def rot_go(fuel: Nat, +i: Nat, +ws: List<&2, U32>,
           acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +w0 = B.get(ws, Nat.mod(Nat.add(i, 1n), 8n))
      +w1 = B.get(ws, Nat.mod(Nat.add(i, 2n), 8n))
      rot_go(f, Nat.add(i, 1n), ws,
        U32.and(U32.or(U32.shln(w0, 9n), U32.shrn(w1, 7n)), 65535) <> acc)

def rot25(ws: List<&2, U32>) -> List<&2, U32>:
  rot_go(8n, 0n, ws, Nil{})

def key_words(+key: List<&2, U32>) -> List<&2, U32>:
  [kw(key, 0n), kw(key, 1n), kw(key, 2n), kw(key, 3n),
   kw(key, 4n), kw(key, 5n), kw(key, 6n), kw(key, 7n)]

# The 52 subkeys.
def sk_go(fuel: Nat, +i: Nat, +cur: List<&2, U32>,
          acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +rot = Bool.pick(List<&2, U32>,
        Bool.and(Nat.is_eq(Nat.mod(i, 8n), 0n), Nat.is_gt(i, 0n)),
        rot25(cur), cur)
      sk_go(f, Nat.add(i, 1n), rot, B.get(rot, Nat.mod(i, 8n)) <> acc)

def subkeys(+key: List<&2, U32>) -> List<&2, U32>:
  sk_go(52n, 0n, key_words(key), Nil{})

# One encryption round.
def round_f(x: X4, +ks: List<&2, U32>, +o: Nat) -> X4:
  match x:
    case X4{+a, +b, +c, +d}:
      +y1 = mul17(a, B.get(ks, o))
      +y2 = add16(b, B.get(ks, Nat.add(o, 1n)))
      +y3 = add16(c, B.get(ks, Nat.add(o, 2n)))
      +y4 = mul17(d, B.get(ks, Nat.add(o, 3n)))
      +t0 = mul17(U32.xor(y1, y3), B.get(ks, Nat.add(o, 4n)))
      +t1 = mul17(add16(U32.xor(y2, y4), t0), B.get(ks, Nat.add(o, 5n)))
      +t2 = add16(t0, t1)
      X4{U32.xor(y1, t1), U32.xor(y3, t1), U32.xor(y2, t2), U32.xor(y4, t2)}

# One decryption round: the inverse of round_f.
def round_inv(x: X4, +ks: List<&2, U32>, +o: Nat) -> X4:
  match x:
    case X4{+a, +b, +c, +d}:
      +t0 = mul17(U32.xor(a, b), B.get(ks, Nat.add(o, 4n)))
      +t1 = mul17(add16(U32.xor(c, d), t0), B.get(ks, Nat.add(o, 5n)))
      +t2 = add16(t0, t1)
      +y1 = U32.xor(a, t1)
      +y3 = U32.xor(b, t1)
      +y2 = U32.xor(c, t2)
      +y4 = U32.xor(d, t2)
      X4{mul17(y1, inv17(B.get(ks, o))), sub16(y2, B.get(ks, Nat.add(o, 1n))),
         sub16(y3, B.get(ks, Nat.add(o, 2n))), mul17(y4, inv17(B.get(ks, Nat.add(o, 3n))))}

def enc_go(fuel: Nat, +r: Nat, x: X4, +ks: List<&2, U32>) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      enc_go(f, Nat.add(r, 1n), round_f(x, ks, Nat.mul(r, 6n)), ks)

def dec_go(fuel: Nat, +r: Nat, x: X4, +ks: List<&2, U32>) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      dec_go(f, Nat.sub(r, 1n), round_inv(x, ks, Nat.mul(r, 6n)), ks)

def x_of(+blk: List<&2, U32>) -> X4:
  X4{B.be16(blk), B.be16(B.drop(blk, 2n)),
     B.be16(B.drop(blk, 4n)), B.be16(B.drop(blk, 6n))}

def out_of(x: X4) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u16_be(a), B.u16_be(b), B.u16_be(c), B.u16_be(d)])

# The output transform swaps the middle words around the two additions.
def enc_final(x: X4, +ks: List<&2, U32>) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u16_be(mul17(a, B.get(ks, 48n))),
                B.u16_be(add16(c, B.get(ks, 49n))),
                B.u16_be(add16(b, B.get(ks, 50n))),
                B.u16_be(mul17(d, B.get(ks, 51n)))])

def dec_first(x: X4, +ks: List<&2, U32>) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{mul17(a, inv17(B.get(ks, 48n))), sub16(c, B.get(ks, 50n)),
         sub16(b, B.get(ks, 49n)), mul17(d, inv17(B.get(ks, 51n)))}

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +ks = subkeys(key)
  enc_final(enc_go(8n, 0n, x_of(blk), ks), ks)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +ks = subkeys(key)
  out_of(dec_go(8n, 7n, dec_first(x_of(blk), ks), ks))
