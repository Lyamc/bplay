# Twofish: the Twofish block cipher (AES finalist), 128-bit block,
# 128/192/256-bit keys, encryption and decryption.
# The single Twofish of bcrypto.
#
# The 128-bit state is X4 (four little-endian U32 words, the reference byte
# order), updated in one pass per round.  The q0/q1 permutations, the MDS matrix and the RS key encoding
# follow the original reference implementation (TWOFISH.C / TABLE.H by
# Doug Whiting, Counterpane Systems).
import Base
import ../bcrypto_bytes/Bytes.bend as B

def q0() -> List<&2, U32>:
  [169, 103, 179, 232, 4, 253, 163, 118, 154, 146, 128, 120, 228, 221, 209, 56, 13, 198, 53, 152, 24, 247, 236, 108, 67, 117, 55, 38, 250, 19, 148, 72, 242, 208, 139, 48, 132, 84, 223, 35, 25, 91, 61, 89, 243, 174, 162, 130, 99, 1, 131, 46, 217, 81, 155, 124, 166, 235, 165, 190, 22, 12, 227, 97, 192, 140, 58, 245, 115, 44, 37, 11, 187, 78, 137, 107, 83, 106, 180, 241, 225, 230, 189, 69, 226, 244, 182, 102, 204, 149, 3, 86, 212, 28, 30, 215, 251, 195, 142, 181, 233, 207, 191, 186, 234, 119, 57, 175, 51, 201, 98, 113, 129, 121, 9, 173, 36, 205, 249, 216, 229, 197, 185, 77, 68, 8, 134, 231, 161, 29, 170, 237, 6, 112, 178, 210, 65, 123, 160, 17, 49, 194, 39, 144, 32, 246, 96, 255, 150, 92, 177, 171, 158, 156, 82, 27, 95, 147, 10, 239, 145, 133, 73, 238, 45, 79, 143, 59, 71, 135, 109, 70, 214, 62, 105, 100, 42, 206, 203, 47, 252, 151, 5, 122, 172, 127, 213, 26, 75, 14, 167, 90, 40, 20, 63, 41, 136, 60, 76, 2, 184, 218, 176, 23, 85, 31, 138, 125, 87, 199, 141, 116, 183, 196, 159, 114, 126, 21, 34, 18, 88, 7, 153, 52, 110, 80, 222, 104, 101, 188, 219, 248, 200, 168, 43, 64, 220, 254, 50, 164, 202, 16, 33, 240, 211, 93, 15, 0, 111, 157, 54, 66, 74, 94, 193, 224]

def q1() -> List<&2, U32>:
  [117, 243, 198, 244, 219, 123, 251, 200, 74, 211, 230, 107, 69, 125, 232, 75, 214, 50, 216, 253, 55, 113, 241, 225, 48, 15, 248, 27, 135, 250, 6, 63, 94, 186, 174, 91, 138, 0, 188, 157, 109, 193, 177, 14, 128, 93, 210, 213, 160, 132, 7, 20, 181, 144, 44, 163, 178, 115, 76, 84, 146, 116, 54, 81, 56, 176, 189, 90, 252, 96, 98, 150, 108, 66, 247, 16, 124, 40, 39, 140, 19, 149, 156, 199, 36, 70, 59, 112, 202, 227, 133, 203, 17, 208, 147, 184, 166, 131, 32, 255, 159, 119, 195, 204, 3, 111, 8, 191, 64, 231, 43, 226, 121, 12, 170, 130, 65, 58, 234, 185, 228, 154, 164, 151, 126, 218, 122, 23, 102, 148, 161, 29, 61, 240, 222, 179, 11, 114, 167, 28, 239, 209, 83, 62, 143, 51, 38, 95, 236, 118, 42, 73, 129, 136, 238, 33, 196, 26, 235, 217, 197, 57, 153, 205, 173, 49, 139, 1, 24, 35, 221, 31, 78, 45, 249, 72, 79, 242, 101, 142, 120, 92, 88, 25, 141, 229, 152, 87, 103, 127, 5, 100, 175, 99, 182, 254, 245, 183, 60, 165, 206, 233, 104, 68, 224, 77, 67, 105, 41, 46, 172, 21, 89, 168, 10, 158, 110, 71, 223, 52, 53, 106, 207, 220, 34, 201, 192, 155, 137, 212, 237, 171, 18, 162, 13, 82, 187, 2, 47, 169, 215, 97, 30, 180, 80, 4, 246, 194, 22, 37, 134, 86, 85, 9, 190, 145]

type Tables is Data:
  Tables{q0: List<&2, U32>, q1: List<&2, U32>}

type X4 is Data:
  X4{a: U32, b: U32, c: U32, d: U32}

# subs: the 40 round subkeys; sbx: the key-dependent S-box words; k: key words / 2.
type Sched is Data:
  Sched{subs: List<&2, U32>, sbx: List<&2, U32>, k: Nat}

def tables() -> Tables:
  Tables{q0(), q1()}

def qget(+t: Tables, q: Nat, x: U32) -> U32:
  match t:
    case Tables{a, b}:
      match q:
        case 0n:
          B.get(a, U32.to_nat(x))
        case _:
          B.get(b, U32.to_nat(x))

# The n-th byte of a word, least significant first (the data order of f32).
def dbyte(+x: U32, n: Nat) -> U32:
  U32.and(U32.shrn(x, Nat.mul(8n, n)), 255)

# The n-th byte of a word, least significant first (the key order of f32).
def kbyte(+x: U32, n: Nat) -> U32:
  U32.and(U32.shrn(x, Nat.mul(8n, n)), 255)

# GF(2^8) arithmetic with the MDS polynomial 0x169.
def lfsr1(+x: U32) -> U32:
  U32.xor(U32.shrn(x, 1n), Bool.pick(U32, U32.is_eq(U32.and(x, 1), 1), 180, 0))

def lfsr2(+x: U32) -> U32:
  U32.xor(U32.xor(U32.shrn(x, 2n),
                 Bool.pick(U32, U32.is_eq(U32.and(x, 2), 2), 180, 0)),
          Bool.pick(U32, U32.is_eq(U32.and(x, 1), 1), 90, 0))

def mulx(+x: U32) -> U32:
  U32.xor(x, lfsr2(x))

def muly(+x: U32) -> U32:
  U32.xor(U32.xor(x, lfsr1(x)), lfsr2(x))

# One keyed S-box stage: each byte goes through q0 or q1, then xors a key byte.
def st4(x: X4, +k: U32, +t: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{U32.xor(qget(t, 1n, a), kbyte(k, 0n)),
         U32.xor(qget(t, 0n, b), kbyte(k, 1n)),
         U32.xor(qget(t, 0n, c), kbyte(k, 2n)),
         U32.xor(qget(t, 1n, d), kbyte(k, 3n))}

def st3(x: X4, +k: U32, +t: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{U32.xor(qget(t, 1n, a), kbyte(k, 0n)),
         U32.xor(qget(t, 1n, b), kbyte(k, 1n)),
         U32.xor(qget(t, 0n, c), kbyte(k, 2n)),
         U32.xor(qget(t, 0n, d), kbyte(k, 3n))}

def st2a(x: X4, +k: U32, +t: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{U32.xor(qget(t, 0n, a), kbyte(k, 0n)),
         U32.xor(qget(t, 1n, b), kbyte(k, 1n)),
         U32.xor(qget(t, 0n, c), kbyte(k, 2n)),
         U32.xor(qget(t, 1n, d), kbyte(k, 3n))}

def st2b(x: X4, +k: U32, +t: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{U32.xor(qget(t, 0n, a), kbyte(k, 0n)),
         U32.xor(qget(t, 0n, b), kbyte(k, 1n)),
         U32.xor(qget(t, 1n, c), kbyte(k, 2n)),
         U32.xor(qget(t, 1n, d), kbyte(k, 3n))}

def st2c(x: X4, +t: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{qget(t, 1n, a), qget(t, 0n, b), qget(t, 1n, c), qget(t, 0n, d)}

# The three nested stages shared by every key length.
def st2(x: X4, +k1: U32, +k0: U32, +t: Tables) -> X4:
  st2c(st2b(st2a(x, k1, t), k0, t), t)

# The MDS matrix multiply, packed into four bytes.
def mds(x: X4) -> U32:
  match x:
    case X4{+a, +b, +c, +d}:
      U32.or(U32.or(U32.or(
        U32.xor(U32.xor(U32.xor(a, muly(b)), mulx(c)), mulx(d)),
        U32.shln(U32.xor(U32.xor(U32.xor(mulx(a), muly(b)), muly(c)), d), 8n)),
        U32.shln(U32.xor(U32.xor(U32.xor(muly(a), mulx(b)), c), muly(d)), 16n)),
        U32.shln(U32.xor(U32.xor(U32.xor(muly(a), b), muly(c)), mulx(d)), 24n))

# The keyed 32-bit permutation h(x) followed by the MDS multiply.
def f32_go(b: X4, +k32: List<&2, U32>, k: Nat, +t: Tables) -> U32:
  match k:
    case 4n:
      mds(st2(st3(st4(b, B.get(k32, 3n), t), B.get(k32, 2n), t),
               B.get(k32, 1n), B.get(k32, 0n), t))
    case 3n:
      mds(st2(st3(b, B.get(k32, 2n), t), B.get(k32, 1n), B.get(k32, 0n), t))
    case _:
      mds(st2(b, B.get(k32, 1n), B.get(k32, 0n), t))

def f32(+x: U32, +k32: List<&2, U32>, k: Nat) -> U32:
  f32_go(X4{dbyte(x, 0n), dbyte(x, 1n), dbyte(x, 2n), dbyte(x, 3n)}, k32, k, tables())

# One step of the Reed-Solomon remainder (RS_rem of the reference).
def rs_rem(+x: U32) -> U32:
  +b = U32.shrn(x, 24n)
  +g2 = U32.and(U32.xor(U32.shln(b, 1n),
                       Bool.pick(U32, U32.is_eq(U32.and(b, 128), 128), 333, 0)), 255)
  +g3 = U32.xor(U32.xor(U32.and(U32.shrn(b, 1n), 127),
                       Bool.pick(U32, U32.is_eq(U32.and(b, 1), 1), 166, 0)), g2)
  U32.xor(U32.xor(U32.xor(U32.xor(U32.shln(x, 8n), U32.shln(g3, 24n)),
                          U32.shln(g2, 16n)), U32.shln(g3, 8n)), b)

def rs4(fuel: Nat, x: U32) -> U32:
  match fuel:
    case 0n:
      x
    case 1n+f:
      rs4(f, rs_rem(x))

# RS_MDS_Encode: the S-box key dword from two key material dwords.
def rs_mds(k0: U32, k1: U32) -> U32:
  rs4(4n, U32.xor(rs4(4n, k1), k0))

def kof(+key: List<&2, U32>) -> Nat:
  Nat.div(B.length(key), 8n)

def kw_at(+key: List<&2, U32>, i: Nat) -> U32:
  B.u32le_at(key, Nat.mul(i, 4n))

# Split the key into 32-bit words, keeping every other one (off = 0 or 1).
def words_go(fuel: Nat, +i: Nat, +off: Nat, +key: List<&2, U32>,
             acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      words_go(f, Nat.add(i, 1n), off, key,
        kw_at(key, Nat.add(Nat.mul(i, 2n), off)) <> acc)

def evens(+key: List<&2, U32>, k: Nat) -> List<&2, U32>:
  words_go(k, 0n, 0n, key, Nil{})

def odds(+key: List<&2, U32>, k: Nat) -> List<&2, U32>:
  words_go(k, 0n, 1n, key, Nil{})

# The S vector: S[k-1-i] = RS_MDS_Encode(Me[i], Mo[i]), built in order.
def svec_go(fuel: Nat, +i: Nat, +key: List<&2, U32>,
            acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      svec_go(f, Nat.add(i, 1n), key,
        rs_mds(kw_at(key, Nat.mul(i, 2n)),
               kw_at(key, Nat.add(Nat.mul(i, 2n), 1n))) <> acc)

def svec(+key: List<&2, U32>, k: Nat) -> List<&2, U32>:
  svec_go(k, 0n, key, Nil{})

# The 40 round subkeys, 20 PHT pairs.
def rk_go(fuel: Nat, +i: Nat, +ke: List<&2, U32>, +ko: List<&2, U32>,
          +k: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +x = U32.mul(U32.from_nat(i), 33686018)
      +a = f32(x, ke, k)
      +b0 = f32(U32.add(x, 16843009), ko, k)
      +b1 = B.rotl(b0, 8n)
      rk_go(f, Nat.add(i, 1n), ke, ko, k,
        B.rotl(U32.add(a, U32.mul(b1, 2)), 9n) <> U32.add(a, b1) <> acc)

def expand(+key: List<&2, U32>) -> Sched:
  +k = kof(key)
  Sched{rk_go(20n, 0n, evens(key, k), odds(key, k), k, Nil{}), svec(key, k), k}

def xin(+blk: List<&2, U32>, +subs: List<&2, U32>) -> X4:
  X4{U32.xor(B.u32le_at(blk, 0n), B.get(subs, 0n)),
     U32.xor(B.u32le_at(blk, 4n), B.get(subs, 1n)),
     U32.xor(B.u32le_at(blk, 8n), B.get(subs, 2n)),
     U32.xor(B.u32le_at(blk, 12n), B.get(subs, 3n))}

def enc_go(fuel: Nat, +j: Nat, x: X4, +subs: List<&2, U32>, +sbx: List<&2, U32>,
           +k: Nat) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      match x:
        case X4{+a, +b, c, d}:
          +t0 = f32(a, sbx, k)
          +t1 = f32(B.rotl(b, 8n), sbx, k)
          +s0 = U32.add(U32.add(t0, t1), B.get(subs, Nat.add(8n, Nat.mul(2n, j))))
          +s1 = U32.add(U32.add(t0, U32.mul(t1, 2)),
                        B.get(subs, Nat.add(9n, Nat.mul(2n, j))))
          enc_go(f, Nat.add(j, 1n), X4{B.rotr(U32.xor(c, s0), 1n),
                       U32.xor(B.rotl(d, 1n), s1), a, b}, subs, sbx, k)

def dec_go(fuel: Nat, +r: Nat, x: X4, +subs: List<&2, U32>, +sbx: List<&2, U32>,
           +k: Nat) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      match x:
        case X4{+a, +b, c, d}:
          +t0 = f32(a, sbx, k)
          +t1 = f32(B.rotl(b, 8n), sbx, k)
          +s0 = U32.add(U32.add(t0, t1), B.get(subs, Nat.add(8n, Nat.mul(2n, r))))
          +s1 = U32.add(U32.add(t0, U32.mul(t1, 2)),
                        B.get(subs, Nat.add(9n, Nat.mul(2n, r))))
          dec_go(f, Nat.sub(r, 1n), X4{U32.xor(B.rotl(c, 1n), s0),
                       B.rotr(U32.xor(d, s1), 1n), a, b}, subs, sbx, k)

def enc_out(x: X4, +subs: List<&2, U32>) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_le(U32.xor(c, B.get(subs, 4n))),
                B.u32_le(U32.xor(d, B.get(subs, 5n))),
                B.u32_le(U32.xor(a, B.get(subs, 6n))),
                B.u32_le(U32.xor(b, B.get(subs, 7n)))])

def dec_in(+blk: List<&2, U32>, +subs: List<&2, U32>) -> X4:
  X4{U32.xor(B.u32le_at(blk, 0n), B.get(subs, 4n)),
     U32.xor(B.u32le_at(blk, 4n), B.get(subs, 5n)),
     U32.xor(B.u32le_at(blk, 8n), B.get(subs, 6n)),
     U32.xor(B.u32le_at(blk, 12n), B.get(subs, 7n))}

def dec_out(x: X4, +subs: List<&2, U32>) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_le(U32.xor(c, B.get(subs, 0n))),
                B.u32_le(U32.xor(d, B.get(subs, 1n))),
                B.u32_le(U32.xor(a, B.get(subs, 2n))),
                B.u32_le(U32.xor(b, B.get(subs, 3n)))])

def enc_core(+s: Sched, +blk: List<&2, U32>) -> List<&2, U32>:
  match s:
    case Sched{+subs, +sbx, k}:
      enc_out(enc_go(16n, 0n, xin(blk, subs), subs, sbx, k), subs)

def dec_core(+s: Sched, +blk: List<&2, U32>) -> List<&2, U32>:
  match s:
    case Sched{+subs, +sbx, k}:
      dec_out(dec_go(16n, 15n, dec_in(blk, subs), subs, sbx, k), subs)

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  enc_core(expand(key), blk)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  dec_core(expand(key), blk)

