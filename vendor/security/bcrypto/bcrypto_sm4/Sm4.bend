# Sm4: SM4 (GB/T 32907-2016) block cipher, 128-bit key and block, 32 rounds.
# The single SM4 of bcrypto.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def sbox() -> List<&2, U32>:
  [214, 144, 233, 254, 204, 225, 61, 183, 22, 182, 20, 194, 40, 251, 44, 5, 43, 103, 154, 118, 42, 190, 4, 195, 170, 68, 19, 38, 73, 134, 6, 153, 156, 66, 80, 244, 145, 239, 152, 122, 51, 84, 11, 67, 237, 207, 172, 98, 228, 179, 28, 169, 201, 8, 232, 149, 128, 223, 148, 250, 117, 143, 63, 166, 71, 7, 167, 252, 243, 115, 23, 186, 131, 89, 60, 25, 230, 133, 79, 168, 104, 107, 129, 178, 113, 100, 218, 139, 248, 235, 15, 75, 112, 86, 157, 53, 30, 36, 14, 94, 99, 88, 209, 162, 37, 34, 124, 59, 1, 33, 120, 135, 212, 0, 70, 87, 159, 211, 39, 82, 76, 54, 2, 231, 160, 196, 200, 158, 234, 191, 138, 210, 64, 199, 56, 181, 163, 247, 242, 206, 249, 97, 21, 161, 224, 174, 93, 164, 155, 52, 26, 85, 173, 147, 50, 48, 245, 140, 177, 227, 29, 246, 226, 46, 130, 102, 202, 96, 192, 41, 35, 171, 13, 83, 78, 111, 213, 219, 55, 69, 222, 253, 142, 47, 3, 255, 106, 114, 109, 108, 91, 81, 141, 27, 175, 146, 187, 221, 188, 127, 17, 217, 92, 65, 31, 16, 90, 216, 10, 193, 49, 136, 165, 205, 123, 189, 45, 116, 208, 18, 184, 229, 180, 176, 137, 105, 151, 74, 12, 150, 119, 126, 101, 185, 241, 9, 197, 110, 198, 132, 24, 240, 125, 236, 58, 220, 77, 32, 121, 238, 95, 62, 215, 203, 57, 72]

def fk() -> List<&2, U32>:
  [2746333894, 1453994832, 1736282519, 2993693404]

def ck() -> List<&2, U32>:
  [462357, 472066609, 943670861, 1415275113, 1886879365, 2358483617, 2830087869, 3301692121, 3773296373, 4228057617, 404694573, 876298825, 1347903077, 1819507329, 2291111581, 2762715833, 3234320085, 3705924337, 4177462797, 337322537, 808926789, 1280531041, 1752135293, 2223739545, 2695343797, 3166948049, 3638552301, 4110090761, 269950501, 741554753, 1213159005, 1684763257]

type X4 is Data:
  X4{a: U32, b: U32, c: U32, d: U32}

# The nonlinear byte substitution on all four bytes.
def tau(+w: U32) -> U32:
  +s = sbox()
  U32.or(
    U32.or(B.get(s, U32.to_nat(U32.and(w, 255))),
           U32.shln(B.get(s, U32.to_nat(U32.and(U32.shrn(w, 8n), 255))), 8n)),
    U32.or(U32.shln(B.get(s, U32.to_nat(U32.and(U32.shrn(w, 16n), 255))), 16n),
           U32.shln(B.get(s, U32.to_nat(U32.shrn(w, 24n))), 24n)))

# Round transform T.
def t_transform(+w: U32) -> U32:
  +t = tau(w)
  U32.xor(U32.xor(U32.xor(U32.xor(t, B.rotl(t, 2n)), B.rotl(t, 10n)), B.rotl(t, 18n)), B.rotl(t, 24n))

# Key-schedule transform T'.
def l_key(+w: U32) -> U32:
  +t = tau(w)
  U32.xor(U32.xor(t, B.rotl(t, 13n)), B.rotl(t, 23n))

def round(x: X4, +rk: U32) -> X4:
  match x:
    case X4{a, +b, +c, +d}:
      +t = t_transform(U32.xor(U32.xor(U32.xor(b, c), d), rk))
      X4{b, c, d, U32.xor(a, t)}

# Key expansion: 32 round keys.
def key_go(fuel: Nat, k: X4, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      match k:
        case X4{a, +b, +c, +d}:
          +rk = U32.xor(a, l_key(U32.xor(U32.xor(U32.xor(b, c), d), B.get(ck(), i))))
          key_go(f, X4{b, c, d, rk}, Nat.add(i, 1n), rk <> acc)

def expand(+key: List<&2, U32>) -> List<&2, U32>:
  +ks = fk()
  key_go(32n,
    X4{U32.xor(B.u32be_at(key, 0n), B.get(ks, 0n)),
       U32.xor(B.u32be_at(key, 4n), B.get(ks, 1n)),
       U32.xor(B.u32be_at(key, 8n), B.get(ks, 2n)),
       U32.xor(B.u32be_at(key, 12n), B.get(ks, 3n))},
    0n, Nil{})

def crypt(fuel: Nat, x: X4, +rks: List<&2, U32>, +i: Nat) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+f:
      crypt(f, round(x, B.get(rks, i)), rks, Nat.add(i, 1n))

# After 32 encryption rounds the output words are X35, X34, X33, X32; after
# 32 decryption rounds they are already X0, X1, X2, X3.
def fin_rev(x: X4) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_be(d), B.u32_be(c), B.u32_be(b), B.u32_be(a)])

def fin_fwd(x: X4) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_be(a), B.u32_be(b), B.u32_be(c), B.u32_be(d)])

def x_of(+blk: List<&2, U32>) -> X4:
  X4{B.u32be_at(blk, 0n), B.u32be_at(blk, 4n), B.u32be_at(blk, 8n), B.u32be_at(blk, 12n)}

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  fin_rev(crypt(32n, x_of(blk), expand(key), 0n))

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  fin_rev(crypt(32n, x_of(blk), List.reverse(&2, U32, expand(key)), 0n))
