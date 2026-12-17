# Serpent: the Serpent block cipher (AES finalist), 128-bit block,
# 128/192/256-bit keys, encryption and decryption.
# The single Serpent of bcrypto.
#
# The 128-bit state is X4 (four little-endian U32 words, as in the official
# reference implementation).  A round applies one of the 8 4-bit S-boxes to
# all 32 bit slices in one pass, then the linear transformation.  The 33
# round keys (132 words) come from the recurrence w_i = ROL(w_{i-8} ^ w_{i-5}
# ^ w_{i-3} ^ w_{i-1} ^ phi ^ i, 11), with S-boxes applied in reverse order.
# The S-box tables were extracted programmatically from the aead/serpent
# reference implementation.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def sbox0() -> List<&2, U32>:
  [3, 8, 15, 1, 10, 6, 5, 11, 14, 13, 4, 2, 7, 0, 9, 12]

def sbox1() -> List<&2, U32>:
  [15, 12, 2, 7, 9, 0, 5, 10, 1, 11, 14, 8, 6, 13, 3, 4]

def sbox2() -> List<&2, U32>:
  [8, 6, 7, 9, 3, 12, 10, 15, 13, 1, 14, 4, 0, 11, 5, 2]

def sbox3() -> List<&2, U32>:
  [0, 15, 11, 8, 12, 9, 6, 3, 13, 1, 2, 4, 10, 7, 5, 14]

def sbox4() -> List<&2, U32>:
  [1, 15, 8, 3, 12, 0, 11, 6, 2, 5, 4, 10, 9, 14, 7, 13]

def sbox5() -> List<&2, U32>:
  [15, 5, 2, 11, 4, 10, 9, 12, 0, 3, 14, 8, 13, 6, 7, 1]

def sbox6() -> List<&2, U32>:
  [7, 2, 12, 5, 8, 4, 6, 11, 14, 9, 1, 15, 13, 3, 10, 0]

def sbox7() -> List<&2, U32>:
  [1, 13, 15, 0, 14, 8, 2, 11, 7, 4, 12, 10, 9, 3, 5, 6]

def sbox0_inv() -> List<&2, U32>:
  [13, 3, 11, 0, 10, 6, 5, 12, 1, 14, 4, 7, 15, 9, 8, 2]

def sbox1_inv() -> List<&2, U32>:
  [5, 8, 2, 14, 15, 6, 12, 3, 11, 4, 7, 9, 1, 13, 10, 0]

def sbox2_inv() -> List<&2, U32>:
  [12, 9, 15, 4, 11, 14, 1, 2, 0, 3, 6, 13, 5, 8, 10, 7]

def sbox3_inv() -> List<&2, U32>:
  [0, 9, 10, 7, 11, 14, 6, 13, 3, 5, 12, 2, 4, 8, 15, 1]

def sbox4_inv() -> List<&2, U32>:
  [5, 0, 8, 3, 10, 9, 7, 14, 2, 12, 11, 6, 4, 15, 13, 1]

def sbox5_inv() -> List<&2, U32>:
  [8, 15, 2, 9, 4, 1, 13, 14, 11, 6, 5, 3, 7, 12, 10, 0]

def sbox6_inv() -> List<&2, U32>:
  [15, 10, 1, 13, 5, 3, 6, 0, 4, 9, 14, 7, 2, 12, 8, 11]

def sbox7_inv() -> List<&2, U32>:
  [3, 0, 6, 13, 9, 14, 15, 8, 5, 12, 11, 7, 10, 1, 4, 2]

type X4 is Data:
  X4{a: U32, b: U32, c: U32, d: U32}

def phi() -> U32:
  2654435769

def sbox_of(n: Nat) -> List<&2, U32>:
  match n:
    case 1n:
      sbox1()
    case 2n:
      sbox2()
    case 3n:
      sbox3()
    case 4n:
      sbox4()
    case 5n:
      sbox5()
    case 6n:
      sbox6()
    case 7n:
      sbox7()
    case _:
      sbox0()

def sbox_inv_of(n: Nat) -> List<&2, U32>:
  match n:
    case 1n:
      sbox1_inv()
    case 2n:
      sbox2_inv()
    case 3n:
      sbox3_inv()
    case 4n:
      sbox4_inv()
    case 5n:
      sbox5_inv()
    case 6n:
      sbox6_inv()
    case 7n:
      sbox7_inv()
    case _:
      sbox0_inv()

def xor4(x: X4, y: X4) -> X4:
  match x:
    case X4{a, b, c, d}:
      match y:
        case X4{e, g, i, j}:
          X4{U32.xor(a, e), U32.xor(b, g), U32.xor(c, i), U32.xor(d, j)}

def bit_of(+w: U32, i: Nat) -> U32:
  U32.and(U32.shrn(w, i), 1)

# Apply a 4-bit S-box table to every bit slice of the state.
def sbox_go(fuel: Nat, +i: Nat, o0: U32, o1: U32, o2: U32, o3: U32,
            x: X4, +tab: List<&2, U32>) -> X4:
  match fuel:
    case 0n:
      X4{o0, o1, o2, o3}
    case 1n+f:
      match x:
        case X4{+a, +b, +c, +d}:
          +n = U32.or(U32.or(bit_of(a, i), U32.shln(bit_of(b, i), 1n)),
                      U32.or(U32.shln(bit_of(c, i), 2n), U32.shln(bit_of(d, i), 3n)))
          +v = B.get(tab, U32.to_nat(n))
          sbox_go(f, Nat.add(i, 1n),
            U32.or(o0, U32.shln(U32.and(v, 1), i)),
            U32.or(o1, U32.shln(U32.and(U32.shrn(v, 1n), 1), i)),
            U32.or(o2, U32.shln(U32.and(U32.shrn(v, 2n), 1), i)),
            U32.or(o3, U32.shln(U32.and(U32.shrn(v, 3n), 1), i)),
            X4{a, b, c, d}, tab)

def sbox_apply(+tab: List<&2, U32>, x: X4) -> X4:
  sbox_go(32n, 0n, 0, 0, 0, 0, x, tab)

# The linear transformation and its inverse.
def linear(x: X4) -> X4:
  match x:
    case X4{+v0, +v1, +v2, +v3}:
      +t0 = B.rotl(v0, 13n)
      +t2 = B.rotl(v2, 3n)
      +t1 = U32.xor(U32.xor(v1, t0), t2)
      +t3 = U32.xor(U32.xor(v3, t2), U32.shln(t0, 3n))
      +w1 = B.rotl(t1, 1n)
      +w3 = B.rotl(t3, 7n)
      +u0 = U32.xor(U32.xor(t0, w1), w3)
      +u2 = U32.xor(U32.xor(t2, w3), U32.shln(w1, 7n))
      X4{B.rotl(u0, 5n), w1, B.rotl(u2, 22n), w3}

def linear_inv(x: X4) -> X4:
  match x:
    case X4{+v0, +v1, +v2, +v3}:
      +t2 = B.rotl(v2, 10n)
      +t0 = B.rotl(v0, 27n)
      +u2 = U32.xor(U32.xor(t2, v3), U32.shln(v1, 7n))
      +u0 = U32.xor(U32.xor(t0, v1), v3)
      +t3 = B.rotl(v3, 25n)
      +t1 = B.rotl(v1, 31n)
      X4{B.rotl(u0, 19n), U32.xor(U32.xor(t1, u0), u2),
         B.rotl(u2, 29n), U32.xor(U32.xor(t3, u2), U32.shln(u0, 3n))}

# The key material as eight little-endian words, padded like the reference:
# a single 1 word after the key, then zero words.
def kword(+key: List<&2, U32>, +j: Nat) -> U32:
  Bool.pick(U32, Nat.is_eq(Nat.mul(j, 4n), B.length(key)), 1,
    B.u32le_at(key, Nat.mul(j, 4n)))

def init_ws(+key: List<&2, U32>) -> List<&2, U32>:
  [kword(key, 7n), kword(key, 6n), kword(key, 5n), kword(key, 4n),
   kword(key, 3n), kword(key, 2n), kword(key, 1n), kword(key, 0n)]

# The 132 prekeys, newest first while building.
def prekeys_go(fuel: Nat, +i: Nat, +ws: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +x = U32.xor(U32.xor(U32.xor(U32.xor(B.get(ws, 7n), B.get(ws, 4n)),
                                      B.get(ws, 2n)), B.get(ws, 0n)),
                   U32.xor(phi(), U32.from_nat(i)))
      prekeys_go(f, Nat.add(i, 1n), B.rotl(x, 11n) <> ws)

def prekeys(+key: List<&2, U32>) -> List<&2, U32>:
  List.drop(&2, U32,
    List.reverse(&2, U32, prekeys_go(132n, 0n, init_ws(key))), 8n)

# The 132 round-key words: group g gets S-box (3 - g) mod 8.
def rkeys_add(o: X4, acc: List<&2, U32>) -> List<&2, U32>:
  match o:
    case X4{a, b, c, d}:
      d <> c <> b <> a <> acc

def rkeys_go(fuel: Nat, +g: Nat, +ws: List<&2, U32>,
             acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +grp : X4 = X4{B.get(ws, Nat.mul(g, 4n)), B.get(ws, Nat.add(Nat.mul(g, 4n), 1n)),
                B.get(ws, Nat.add(Nat.mul(g, 4n), 2n)),
                B.get(ws, Nat.add(Nat.mul(g, 4n), 3n))}
      +sb = sbox_of(Nat.mod(Nat.add(3n, Nat.sub(8n, Nat.mod(g, 8n))), 8n))
      rkeys_go(f, Nat.add(g, 1n), ws, rkeys_add(sbox_apply(sb, grp), acc))

def expand(+key: List<&2, U32>) -> List<&2, U32>:
  rkeys_go(33n, 0n, prekeys(key), Nil{})

def x_of(+blk: List<&2, U32>) -> X4:
  X4{B.u32le_at(blk, 0n), B.u32le_at(blk, 4n),
     B.u32le_at(blk, 8n), B.u32le_at(blk, 12n)}

def words_of(x: X4) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_le(a), B.u32_le(b), B.u32_le(c), B.u32_le(d)])

def kget(+rks: List<&2, U32>, i: Nat) -> U32:
  B.get(rks, i)

# Rounds 0..30: xor key, S-box, linear transformation.
def enc_go(fuel: Nat, +i: Nat, x: X4, +rks: List<&2, U32>) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      +kx = xor4(x, X4{kget(rks, Nat.mul(i, 4n)),
                       kget(rks, Nat.add(Nat.mul(i, 4n), 1n)),
                       kget(rks, Nat.add(Nat.mul(i, 4n), 2n)),
                       kget(rks, Nat.add(Nat.mul(i, 4n), 3n))})
      enc_go(f, Nat.add(i, 1n),
        linear(sbox_apply(sbox_of(Nat.mod(i, 8n)), kx)), rks)

# The last round has no linear transformation.
def enc_last(x: X4, +rks: List<&2, U32>) -> X4:
  +kx = xor4(x, X4{kget(rks, 124n), kget(rks, 125n),
                   kget(rks, 126n), kget(rks, 127n)})
  xor4(sbox_apply(sbox7(), kx),
       X4{kget(rks, 128n), kget(rks, 129n), kget(rks, 130n), kget(rks, 131n)})

# Reverse rounds 30..0, each undo linear, S-box, key xor.
def dec_go(fuel: Nat, +i: Nat, x: X4, +rks: List<&2, U32>) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      +u = sbox_apply(sbox_inv_of(Nat.mod(i, 8n)), linear_inv(x))
      +v = xor4(u, X4{kget(rks, Nat.mul(i, 4n)),
                      kget(rks, Nat.add(Nat.mul(i, 4n), 1n)),
                      kget(rks, Nat.add(Nat.mul(i, 4n), 2n)),
                      kget(rks, Nat.add(Nat.mul(i, 4n), 3n))})
      dec_go(f, Nat.sub(i, 1n), v, rks)

def crypt_enc(+rks: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  words_of(enc_last(enc_go(31n, 0n, x_of(blk), rks), rks))

def crypt_dec(+rks: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +x = xor4(x_of(blk), X4{kget(rks, 128n), kget(rks, 129n),
                          kget(rks, 130n), kget(rks, 131n)})
  +y = xor4(sbox_apply(sbox7_inv(), x),
            X4{kget(rks, 124n), kget(rks, 125n),
               kget(rks, 126n), kget(rks, 127n)})
  words_of(dec_go(31n, 30n, y, rks))

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  crypt_enc(expand(key), blk)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  crypt_dec(expand(key), blk)
