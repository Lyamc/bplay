# Whirlpool (ISO/IEC 10118-3), 512-bit digest, in pure Bend.
#
# The 8x8 byte state is a flat big-endian byte list of 64 entries.  The
# round is rho[k] = sigma[k] . theta . pi . gamma over bytes, and the
# compression is Miyaguchi-Preneel: H' = W_H(M) ^ H ^ M.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# The 256-byte S-box, as 16 rows of 16 (a row is read by the high nibble).
def s_rows() -> List<&2, List<&2, U32>>:
  [[24, 35, 198, 232, 135, 184, 1, 79, 54, 166, 210, 245, 121, 111, 145, 82],
   [96, 188, 155, 142, 163, 12, 123, 53, 29, 224, 215, 194, 46, 75, 254, 87],
   [21, 119, 55, 229, 159, 240, 74, 218, 88, 201, 41, 10, 177, 160, 107, 133],
   [189, 93, 16, 244, 203, 62, 5, 103, 228, 39, 65, 139, 167, 125, 149, 216],
   [251, 238, 124, 102, 221, 23, 71, 158, 202, 45, 191, 7, 173, 90, 131, 51],
   [99, 2, 170, 113, 200, 25, 73, 217, 242, 227, 91, 136, 154, 38, 50, 176],
   [233, 15, 213, 128, 190, 205, 52, 72, 255, 122, 144, 95, 32, 104, 26, 174],
   [180, 84, 147, 34, 100, 241, 115, 18, 64, 8, 195, 236, 219, 161, 141, 61],
   [151, 0, 207, 43, 118, 130, 214, 27, 181, 175, 106, 80, 69, 243, 48, 239],
   [63, 85, 162, 234, 101, 186, 47, 192, 222, 28, 253, 77, 146, 117, 6, 138],
   [178, 230, 14, 31, 98, 212, 168, 150, 249, 197, 37, 89, 132, 114, 57, 76],
   [94, 120, 56, 140, 209, 165, 226, 97, 179, 33, 156, 30, 67, 199, 252, 4],
   [81, 153, 109, 13, 250, 223, 126, 36, 59, 171, 206, 17, 143, 78, 183, 235],
   [60, 129, 148, 247, 185, 19, 44, 211, 231, 110, 196, 3, 86, 68, 127, 169],
   [42, 187, 193, 83, 220, 11, 157, 108, 49, 116, 246, 70, 172, 137, 20, 225],
   [22, 58, 105, 9, 112, 182, 208, 237, 204, 66, 152, 164, 40, 92, 248, 134]]

def srow(i: Nat) -> List<&2, U32>:
  Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, s_rows(), i), Nil{})

def sbox(+x: U32) -> U32:
  B.get(srow(U32.to_nat(U32.shrn(x, 4n))), U32.to_nat(U32.and(x, 15)))

# Multiply by x in GF(2^8) modulo x^8 + x^4 + x^3 + x^2 + 1 (0x11d).
def xtime(+b: U32) -> U32:
  +s = U32.and(U32.shln(b, 1n), 255)
  U32.xor(s, Bool.pick(U32, U32.is_ge(b, 128), 29, 0))

def xor8(a: U32, b: U32, c: U32, d: U32, e: U32, f: U32, g: U32, h: U32) -> U32:
  U32.xor(U32.xor(U32.xor(a, b), U32.xor(c, d)), U32.xor(U32.xor(e, f), U32.xor(g, h)))

# theta (MixRows) on one row: out_j = XOR_k in_k * C[(j-k) mod 8].
def mix_row(+row: List<&2, U32>) -> List<&2, U32>:
  match row:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> Nil{}:
      +x2_0 = xtime(b0)
      +x4_0 = xtime(x2_0)
      +x8_0 = xtime(x4_0)
      +x5_0 = U32.xor(x4_0, b0)
      +x9_0 = U32.xor(x8_0, b0)
      +x2_1 = xtime(b1)
      +x4_1 = xtime(x2_1)
      +x8_1 = xtime(x4_1)
      +x5_1 = U32.xor(x4_1, b1)
      +x9_1 = U32.xor(x8_1, b1)
      +x2_2 = xtime(b2)
      +x4_2 = xtime(x2_2)
      +x8_2 = xtime(x4_2)
      +x5_2 = U32.xor(x4_2, b2)
      +x9_2 = U32.xor(x8_2, b2)
      +x2_3 = xtime(b3)
      +x4_3 = xtime(x2_3)
      +x8_3 = xtime(x4_3)
      +x5_3 = U32.xor(x4_3, b3)
      +x9_3 = U32.xor(x8_3, b3)
      +x2_4 = xtime(b4)
      +x4_4 = xtime(x2_4)
      +x8_4 = xtime(x4_4)
      +x5_4 = U32.xor(x4_4, b4)
      +x9_4 = U32.xor(x8_4, b4)
      +x2_5 = xtime(b5)
      +x4_5 = xtime(x2_5)
      +x8_5 = xtime(x4_5)
      +x5_5 = U32.xor(x4_5, b5)
      +x9_5 = U32.xor(x8_5, b5)
      +x2_6 = xtime(b6)
      +x4_6 = xtime(x2_6)
      +x8_6 = xtime(x4_6)
      +x5_6 = U32.xor(x4_6, b6)
      +x9_6 = U32.xor(x8_6, b6)
      +x2_7 = xtime(b7)
      +x4_7 = xtime(x2_7)
      +x8_7 = xtime(x4_7)
      +x5_7 = U32.xor(x4_7, b7)
      +x9_7 = U32.xor(x8_7, b7)
      [xor8(b0, x9_1, x2_2, x5_3, x8_4, b5, x4_6, b7), xor8(b0, b1, x9_2, x2_3, x5_4, x8_5, b6, x4_7), xor8(x4_0, b1, b2, x9_3, x2_4, x5_5, x8_6, b7), xor8(b0, x4_1, b2, b3, x9_4, x2_5, x5_6, x8_7), xor8(x8_0, b1, x4_2, b3, b4, x9_5, x2_6, x5_7), xor8(x5_0, x8_1, b2, x4_3, b4, b5, x9_6, x2_7), xor8(x2_0, x5_1, x8_2, b3, x4_4, b5, b6, x9_7), xor8(x9_0, x2_1, x5_2, x8_3, b4, x4_5, b6, b7)]
    case _:
      Nil{}

# gamma then pi: out[8i+j] = S(in[8((i-j) mod 8) + j]).
def gamma_pi(+s: List<&2, U32>) -> List<&2, U32>:
  [sbox(B.get(s, 0n)), sbox(B.get(s, 57n)), sbox(B.get(s, 50n)), sbox(B.get(s, 43n)), sbox(B.get(s, 36n)), sbox(B.get(s, 29n)), sbox(B.get(s, 22n)), sbox(B.get(s, 15n)), sbox(B.get(s, 8n)), sbox(B.get(s, 1n)), sbox(B.get(s, 58n)), sbox(B.get(s, 51n)), sbox(B.get(s, 44n)), sbox(B.get(s, 37n)), sbox(B.get(s, 30n)), sbox(B.get(s, 23n)), sbox(B.get(s, 16n)), sbox(B.get(s, 9n)), sbox(B.get(s, 2n)), sbox(B.get(s, 59n)), sbox(B.get(s, 52n)), sbox(B.get(s, 45n)), sbox(B.get(s, 38n)), sbox(B.get(s, 31n)), sbox(B.get(s, 24n)), sbox(B.get(s, 17n)), sbox(B.get(s, 10n)), sbox(B.get(s, 3n)), sbox(B.get(s, 60n)), sbox(B.get(s, 53n)), sbox(B.get(s, 46n)), sbox(B.get(s, 39n)), sbox(B.get(s, 32n)), sbox(B.get(s, 25n)), sbox(B.get(s, 18n)), sbox(B.get(s, 11n)), sbox(B.get(s, 4n)), sbox(B.get(s, 61n)), sbox(B.get(s, 54n)), sbox(B.get(s, 47n)), sbox(B.get(s, 40n)), sbox(B.get(s, 33n)), sbox(B.get(s, 26n)), sbox(B.get(s, 19n)), sbox(B.get(s, 12n)), sbox(B.get(s, 5n)), sbox(B.get(s, 62n)), sbox(B.get(s, 55n)), sbox(B.get(s, 48n)), sbox(B.get(s, 41n)), sbox(B.get(s, 34n)), sbox(B.get(s, 27n)), sbox(B.get(s, 20n)), sbox(B.get(s, 13n)), sbox(B.get(s, 6n)), sbox(B.get(s, 63n)), sbox(B.get(s, 56n)), sbox(B.get(s, 49n)), sbox(B.get(s, 42n)), sbox(B.get(s, 35n)), sbox(B.get(s, 28n)), sbox(B.get(s, 21n)), sbox(B.get(s, 14n)), sbox(B.get(s, 7n))]

def mix_rows(+s: List<&2, U32>) -> List<&2, U32>:
  +t1 = B.drop(s, 8n)
  +t2 = B.drop(t1, 8n)
  +t3 = B.drop(t2, 8n)
  +t4 = B.drop(t3, 8n)
  +t5 = B.drop(t4, 8n)
  +t6 = B.drop(t5, 8n)
  +t7 = B.drop(t6, 8n)
  B.concat([mix_row(B.take(s, 8n)), mix_row(B.take(t1, 8n)), mix_row(B.take(t2, 8n)), mix_row(B.take(t3, 8n)),
             mix_row(B.take(t4, 8n)), mix_row(B.take(t5, 8n)), mix_row(B.take(t6, 8n)), mix_row(B.take(t7, 8n))])

def rho(+s: List<&2, U32>, +k: List<&2, U32>) -> List<&2, U32>:
  B.xor(mix_rows(gamma_pi(s)), k)

# Round constant c^r: S[8(r-1)..8(r-1)+7] in the first row, zeros below.
def rc(r: Nat) -> List<&2, U32>:
  +i = U32.from_nat(Nat.mul(Nat.sub(r, 1n), 8n))
  B.append([sbox(i), sbox(U32.add(i, 1)), sbox(U32.add(i, 2)), sbox(U32.add(i, 3)),
            sbox(U32.add(i, 4)), sbox(U32.add(i, 5)), sbox(U32.add(i, 6)), sbox(U32.add(i, 7))], B.zeros(56n))

def key_schedule.go(fuel: Nat, +r: Nat, +k: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      +k2 = rho(k, rc(r))
      key_schedule.go(f, Nat.add(r, 1n), k2, k2 <> acc)

def key_schedule(+k0: List<&2, U32>) -> List<&2, List<&2, U32>>:
  key_schedule.go(10n, 1n, k0, [k0])

def cipher.go(fuel: Nat, +s: List<&2, U32>, +ks: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match fuel:
    case 0n:
      s
    case 1n+f:
      match ks:
        case k <> rest:
          cipher.go(f, rho(s, k), rest)
        case Nil{}:
          s

def encrypt.go(+msg: List<&2, U32>, +ks: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match ks:
    case k0 <> rest:
      cipher.go(10n, B.xor(msg, k0), rest)
    case Nil{}:
      msg

def encrypt(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  encrypt.go(msg, key_schedule(key))

def compress(+h: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  +w = encrypt(h, m)
  B.xor(B.xor(w, h), m)

# Padding: 0x80, zeros, then the 256-bit big-endian bit length.
def pad(+bs: List<&2, U32>) -> List<&2, U32>:
  +n = B.length(bs)
  +l = Nat.mod(Nat.add(n, 1n), 64n)
  +k = Nat.mod(Nat.add(Nat.sub(64n, l), 32n), 64n)
  +len = B.concat([B.zeros(24n), B.u64_be(Nat.mul(n, 8n))])
  B.append(B.append(B.append(bs, [128]), B.zeros(k)), len)

def fold(fuel: Nat, xss: List<&2, List<&2, U32>>, h: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      h
    case 1n+f:
      match xss:
        case Nil{}:
          h
        case blk <> t:
          fold(f, t, compress(h, blk))

def hash(bs: List<&2, U32>) -> List<&2, U32>:
  +xss = B.blocks(pad(bs))
  fold(List.length(&2, List<&2, U32>, xss), xss, B.zeros(64n))

def hash_hex(bs: List<&2, U32>) -> String:
  B.hex(hash(bs))
