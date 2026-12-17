# Groestl (SHA-3 finalist) in pure Bend: Groestl-256 and Groestl-512.
#
# The state is a list of 8-byte columns; a message block splits into
# columns directly (x[i][j] = block[8j+i]).  Each permutation round is
# AddRoundConstant, SubBytes, ShiftBytes, MixBytes; the compression is
# h' = h ^ P(h ^ m) ^ Q(m), and the output is the tail of h ^ P(h).
import Base
import ../bcrypto_bytes/Bytes.bend as B

# AES S-box (also Groestl's), as 16 rows of 16.
def s_rows() -> List<&2, List<&2, U32>>:
  [[99, 124, 119, 123, 242, 107, 111, 197, 48, 1, 103, 43, 254, 215, 171, 118],
   [202, 130, 201, 125, 250, 89, 71, 240, 173, 212, 162, 175, 156, 164, 114, 192],
   [183, 253, 147, 38, 54, 63, 247, 204, 52, 165, 229, 241, 113, 216, 49, 21],
   [4, 199, 35, 195, 24, 150, 5, 154, 7, 18, 128, 226, 235, 39, 178, 117],
   [9, 131, 44, 26, 27, 110, 90, 160, 82, 59, 214, 179, 41, 227, 47, 132],
   [83, 209, 0, 237, 32, 252, 177, 91, 106, 203, 190, 57, 74, 76, 88, 207],
   [208, 239, 170, 251, 67, 77, 51, 133, 69, 249, 2, 127, 80, 60, 159, 168],
   [81, 163, 64, 143, 146, 157, 56, 245, 188, 182, 218, 33, 16, 255, 243, 210],
   [205, 12, 19, 236, 95, 151, 68, 23, 196, 167, 126, 61, 100, 93, 25, 115],
   [96, 129, 79, 220, 34, 42, 144, 136, 70, 238, 184, 20, 222, 94, 11, 219],
   [224, 50, 58, 10, 73, 6, 36, 92, 194, 211, 172, 98, 145, 149, 228, 121],
   [231, 200, 55, 109, 141, 213, 78, 169, 108, 86, 244, 234, 101, 122, 174, 8],
   [186, 120, 37, 46, 28, 166, 180, 198, 232, 221, 116, 31, 75, 189, 139, 138],
   [112, 62, 181, 102, 72, 3, 246, 14, 97, 53, 87, 185, 134, 193, 29, 158],
   [225, 248, 152, 17, 105, 217, 142, 148, 155, 30, 135, 233, 206, 85, 40, 223],
   [140, 161, 137, 13, 191, 230, 66, 104, 65, 153, 45, 15, 176, 84, 187, 22]]

def srow(i: Nat) -> List<&2, U32>:
  Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, s_rows(), i), Nil{})

def sbox(+x: U32) -> U32:
  B.get(srow(U32.to_nat(U32.shrn(x, 4n))), U32.to_nat(U32.and(x, 15)))

def col_get(cols: List<&2, List<&2, U32>>, i: Nat) -> List<&2, U32>:
  Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, cols, i), Nil{})

def cols_of.go(fuel: Nat, +xs: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      cols_of.go(f, B.drop(xs, 8n), B.take(xs, 8n) <> acc)

def cols_of(+xs: List<&2, U32>, +n: Nat) -> List<&2, List<&2, U32>>:
  cols_of.go(n, xs, Nil{})

def flat_of(cols: List<&2, List<&2, U32>>) -> List<&2, U32>:
  B.concat(cols)

# Shift amounts per row for the four P/Q variants.
def shifts_p512() -> List<&2, Nat>:
  [0n, 1n, 2n, 3n, 4n, 5n, 6n, 7n]
def shifts_q512() -> List<&2, Nat>:
  [1n, 3n, 5n, 7n, 0n, 2n, 4n, 6n]
def shifts_p1024() -> List<&2, Nat>:
  [0n, 1n, 2n, 3n, 4n, 5n, 6n, 11n]
def shifts_q1024() -> List<&2, Nat>:
  [1n, 3n, 5n, 11n, 0n, 2n, 4n, 6n]

# AddRoundConstant for P: column j, byte 0 ^= (j<<4) ^ round.
def add_const_p.go(fuel: Nat, +j: U32, +r: U32, +cols: List<&2, List<&2, U32>>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      match cols:
        case c <> t:
          match c:
            case b0 <> bt:
              +rc = U32.xor(U32.shln(j, 4n), r)
              add_const_p.go(f, U32.add(j, 1), r, t, (U32.xor(b0, rc) <> bt) <> acc)
            case _:
              add_const_p.go(f, U32.add(j, 1), r, t, acc)
        case Nil{}:
          List.reverse(&2, List<&2, U32>, acc)

def add_const_p(+cols: List<&2, List<&2, U32>>, +r: U32, +n: Nat) -> List<&2, List<&2, U32>>:
  add_const_p.go(n, 0, r, cols, Nil{})

# AddRoundConstant for Q: bytes 0..6 ^= 0xff, byte 7 ^= (j<<4) ^ 0xff ^ round.
def add_const_q.go(fuel: Nat, +j: U32, +r: U32, +cols: List<&2, List<&2, U32>>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      match cols:
        case c <> t:
          match c:
            case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> Nil{}:
              +rc = U32.xor(U32.xor(U32.shln(j, 4n), 255), r)
              add_const_q.go(f, U32.add(j, 1), r, t, [U32.xor(b0, 255), U32.xor(b1, 255), U32.xor(b2, 255), U32.xor(b3, 255), U32.xor(b4, 255), U32.xor(b5, 255), U32.xor(b6, 255), U32.xor(b7, rc)] <> acc)
            case _:
              add_const_q.go(f, U32.add(j, 1), r, t, acc)
        case Nil{}:
          List.reverse(&2, List<&2, U32>, acc)

def add_const_q(+cols: List<&2, List<&2, U32>>, +r: U32, +n: Nat) -> List<&2, List<&2, U32>>:
  add_const_q.go(n, 0, r, cols, Nil{})

# ShiftBytes fused with SubBytes:
# new_col[j][i] = S(old_col[(j + shift_i) mod n][i]).
def shift_sbox.go(fuel: Nat, +j: Nat, +cols: List<&2, List<&2, U32>>, +s0: Nat, +s1: Nat, +s2: Nat, +s3: Nat, +s4: Nat, +s5: Nat, +s6: Nat, +s7: Nat, +n: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      +i0 = Nat.mod(Nat.add(j, s0), n)
      +i1 = Nat.mod(Nat.add(j, s1), n)
      +i2 = Nat.mod(Nat.add(j, s2), n)
      +i3 = Nat.mod(Nat.add(j, s3), n)
      +i4 = Nat.mod(Nat.add(j, s4), n)
      +i5 = Nat.mod(Nat.add(j, s5), n)
      +i6 = Nat.mod(Nat.add(j, s6), n)
      +i7 = Nat.mod(Nat.add(j, s7), n)
      +col : List<&2, U32> = [sbox(B.get(col_get(cols, i0), 0n)), sbox(B.get(col_get(cols, i1), 1n)), sbox(B.get(col_get(cols, i2), 2n)), sbox(B.get(col_get(cols, i3), 3n)), sbox(B.get(col_get(cols, i4), 4n)), sbox(B.get(col_get(cols, i5), 5n)), sbox(B.get(col_get(cols, i6), 6n)), sbox(B.get(col_get(cols, i7), 7n))]
      shift_sbox.go(f, Nat.add(j, 1n), cols, s0, s1, s2, s3, s4, s5, s6, s7, n, col <> acc)

def shift_sbox(+cols: List<&2, List<&2, U32>>, +shifts: List<&2, Nat>, +n: Nat) -> List<&2, List<&2, U32>>:
  match shifts:
    case s0 <> s1 <> s2 <> s3 <> s4 <> s5 <> s6 <> s7 <> Nil{}:
      shift_sbox.go(n, 0n, cols, s0, s1, s2, s3, s4, s5, s6, s7, n, Nil{})
    case _:
      Nil{}

# Multiply by x in GF(2^8) modulo the AES polynomial 0x11b.
def xtime(+b: U32) -> U32:
  +s = U32.and(U32.shln(b, 1n), 255)
  U32.xor(s, Bool.pick(U32, U32.is_ge(b, 128), 27, 0))

def xor8(a: U32, b: U32, c: U32, d: U32, e: U32, f: U32, g: U32, h: U32) -> U32:
  U32.xor(U32.xor(U32.xor(a, b), U32.xor(c, d)), U32.xor(U32.xor(e, f), U32.xor(g, h)))

# MixBytes on one column: out_j = XOR_k coef_k * in_[(j+k) mod 8],
# coef = (2, 2, 3, 4, 5, 3, 5, 7).
def mix_col(+col: List<&2, U32>) -> List<&2, U32>:
  match col:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> Nil{}:
      +x2_0 = xtime(b0)
      +x3_0 = U32.xor(x2_0, b0)
      +x4_0 = xtime(x2_0)
      +x5_0 = U32.xor(x4_0, b0)
      +x7_0 = U32.xor(x4_0, x3_0)
      +x2_1 = xtime(b1)
      +x3_1 = U32.xor(x2_1, b1)
      +x4_1 = xtime(x2_1)
      +x5_1 = U32.xor(x4_1, b1)
      +x7_1 = U32.xor(x4_1, x3_1)
      +x2_2 = xtime(b2)
      +x3_2 = U32.xor(x2_2, b2)
      +x4_2 = xtime(x2_2)
      +x5_2 = U32.xor(x4_2, b2)
      +x7_2 = U32.xor(x4_2, x3_2)
      +x2_3 = xtime(b3)
      +x3_3 = U32.xor(x2_3, b3)
      +x4_3 = xtime(x2_3)
      +x5_3 = U32.xor(x4_3, b3)
      +x7_3 = U32.xor(x4_3, x3_3)
      +x2_4 = xtime(b4)
      +x3_4 = U32.xor(x2_4, b4)
      +x4_4 = xtime(x2_4)
      +x5_4 = U32.xor(x4_4, b4)
      +x7_4 = U32.xor(x4_4, x3_4)
      +x2_5 = xtime(b5)
      +x3_5 = U32.xor(x2_5, b5)
      +x4_5 = xtime(x2_5)
      +x5_5 = U32.xor(x4_5, b5)
      +x7_5 = U32.xor(x4_5, x3_5)
      +x2_6 = xtime(b6)
      +x3_6 = U32.xor(x2_6, b6)
      +x4_6 = xtime(x2_6)
      +x5_6 = U32.xor(x4_6, b6)
      +x7_6 = U32.xor(x4_6, x3_6)
      +x2_7 = xtime(b7)
      +x3_7 = U32.xor(x2_7, b7)
      +x4_7 = xtime(x2_7)
      +x5_7 = U32.xor(x4_7, b7)
      +x7_7 = U32.xor(x4_7, x3_7)
      [xor8(x2_0, x2_1, x3_2, x4_3, x5_4, x3_5, x5_6, x7_7), xor8(x2_1, x2_2, x3_3, x4_4, x5_5, x3_6, x5_7, x7_0), xor8(x2_2, x2_3, x3_4, x4_5, x5_6, x3_7, x5_0, x7_1), xor8(x2_3, x2_4, x3_5, x4_6, x5_7, x3_0, x5_1, x7_2), xor8(x2_4, x2_5, x3_6, x4_7, x5_0, x3_1, x5_2, x7_3), xor8(x2_5, x2_6, x3_7, x4_0, x5_1, x3_2, x5_3, x7_4), xor8(x2_6, x2_7, x3_0, x4_1, x5_2, x3_3, x5_4, x7_5), xor8(x2_7, x2_0, x3_1, x4_2, x5_3, x3_4, x5_5, x7_6)]
    case _:
      Nil{}

def mix_cols.go(cols: List<&2, List<&2, U32>>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match cols:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, acc)
    case c <> t:
      mix_cols.go(t, mix_col(c) <> acc)

def mix_cols(cols: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  mix_cols.go(cols, Nil{})

def add_const(+cols: List<&2, List<&2, U32>>, +r: U32, +n: Nat, +q: Bool) -> List<&2, List<&2, U32>>:
  match q:
    case True{}:
      add_const_q(cols, r, n)
    case False{}:
      add_const_p(cols, r, n)

# One permutation: `rounds` rounds over a state of n columns.
def perm.go(fuel: Nat, +r: U32, +cols: List<&2, List<&2, U32>>, +shifts: List<&2, Nat>, +n: Nat, +q: Bool) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      cols
    case 1n+f:
      +c1 = add_const(cols, r, n, q)
      perm.go(f, U32.add(r, 1), mix_cols(shift_sbox(c1, shifts, n)), shifts, n, q)

def perm(+flat: List<&2, U32>, +rounds: Nat, +shifts: List<&2, Nat>, +n: Nat, +q: Bool) -> List<&2, U32>:
  flat_of(perm.go(rounds, 0, cols_of(flat, n), shifts, n, q))

def p256(+flat: List<&2, U32>) -> List<&2, U32>:
  perm(flat, 10n, shifts_p512(), 8n, False{})
def q256(+flat: List<&2, U32>) -> List<&2, U32>:
  perm(flat, 10n, shifts_q512(), 8n, True{})
def p512(+flat: List<&2, U32>) -> List<&2, U32>:
  perm(flat, 14n, shifts_p1024(), 16n, False{})
def q512(+flat: List<&2, U32>) -> List<&2, U32>:
  perm(flat, 14n, shifts_q1024(), 16n, True{})

def compress256(+h: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  B.xor(h, B.xor(p256(B.xor(h, m)), q256(m)))

def compress512(+h: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  B.xor(h, B.xor(p512(B.xor(h, m)), q512(m)))

def blocks_n.go(fuel: Nat, +xs: List<&2, U32>, +n: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      blocks_n.go(f, B.drop(xs, n), n, B.take(xs, n) <> acc)

def blocks_n(+xs: List<&2, U32>, +n: Nat) -> List<&2, List<&2, U32>>:
  blocks_n.go(Nat.div(B.length(xs), n), xs, n, Nil{})

# 0x80, zeros, then the 64-bit block count (the reference's length padding).
def pad(+bs: List<&2, U32>, +n: Nat) -> List<&2, U32>:
  +l = B.length(bs)
  +rem = Nat.mod(l, n)
  +two = Nat.is_gt(Nat.add(rem, 1n), Nat.sub(n, 8n))
  +padlen = Nat.mod(Nat.sub(n, Nat.mod(Nat.add(rem, 9n), n)), n)
  +blocks = Nat.add(Nat.div(l, n), Bool.pick(Nat, two, 2n, 1n))
  B.concat([bs, [128], B.zeros(padlen), B.u64_be(blocks)])

def fold256(fuel: Nat, xss: List<&2, List<&2, U32>>, h: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      h
    case 1n+f:
      match xss:
        case Nil{}:
          h
        case blk <> t:
          fold256(f, t, compress256(h, blk))

def fold512(fuel: Nat, xss: List<&2, List<&2, U32>>, h: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      h
    case 1n+f:
      match xss:
        case Nil{}:
          h
        case blk <> t:
          fold512(f, t, compress512(h, blk))

# IV: zero state with the digest size in the last column's last 4 bytes.
def iv256() -> List<&2, U32>:
  B.append(B.zeros(60n), [0, 0, 1, 0])

def iv512() -> List<&2, U32>:
  B.append(B.zeros(124n), [0, 0, 2, 0])

def hash256(+bs: List<&2, U32>) -> List<&2, U32>:
  +xss = blocks_n(pad(bs, 64n), 64n)
  +h = fold256(List.length(&2, List<&2, U32>, xss), xss, iv256())
  B.drop(B.xor(h, p256(h)), 32n)

def hash512(+bs: List<&2, U32>) -> List<&2, U32>:
  +xss = blocks_n(pad(bs, 128n), 128n)
  +h = fold512(List.length(&2, List<&2, U32>, xss), xss, iv512())
  B.drop(B.xor(h, p512(h)), 64n)
