# Aria: the ARIA block cipher (RFC 5794), 128-bit block,
# 128/192/256-bit keys, encryption and decryption.
# The single ARIA of bcrypto.
#
# The 128-bit state is X4 (four big-endian U32 words).  A round unpacks the
# state to 16 bytes, substitutes, diffuses and packs it again, so every
# state update is one shallow pass over four words.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def sb1() -> List<&2, U32>:
  [99, 124, 119, 123, 242, 107, 111, 197, 48, 1, 103, 43, 254, 215, 171, 118, 202, 130, 201, 125, 250, 89, 71, 240, 173, 212, 162, 175, 156, 164, 114, 192, 183, 253, 147, 38, 54, 63, 247, 204, 52, 165, 229, 241, 113, 216, 49, 21, 4, 199, 35, 195, 24, 150, 5, 154, 7, 18, 128, 226, 235, 39, 178, 117, 9, 131, 44, 26, 27, 110, 90, 160, 82, 59, 214, 179, 41, 227, 47, 132, 83, 209, 0, 237, 32, 252, 177, 91, 106, 203, 190, 57, 74, 76, 88, 207, 208, 239, 170, 251, 67, 77, 51, 133, 69, 249, 2, 127, 80, 60, 159, 168, 81, 163, 64, 143, 146, 157, 56, 245, 188, 182, 218, 33, 16, 255, 243, 210, 205, 12, 19, 236, 95, 151, 68, 23, 196, 167, 126, 61, 100, 93, 25, 115, 96, 129, 79, 220, 34, 42, 144, 136, 70, 238, 184, 20, 222, 94, 11, 219, 224, 50, 58, 10, 73, 6, 36, 92, 194, 211, 172, 98, 145, 149, 228, 121, 231, 200, 55, 109, 141, 213, 78, 169, 108, 86, 244, 234, 101, 122, 174, 8, 186, 120, 37, 46, 28, 166, 180, 198, 232, 221, 116, 31, 75, 189, 139, 138, 112, 62, 181, 102, 72, 3, 246, 14, 97, 53, 87, 185, 134, 193, 29, 158, 225, 248, 152, 17, 105, 217, 142, 148, 155, 30, 135, 233, 206, 85, 40, 223, 140, 161, 137, 13, 191, 230, 66, 104, 65, 153, 45, 15, 176, 84, 187, 22]

def sb2() -> List<&2, U32>:
  [226, 78, 84, 252, 148, 194, 74, 204, 98, 13, 106, 70, 60, 77, 139, 209, 94, 250, 100, 203, 180, 151, 190, 43, 188, 119, 46, 3, 211, 25, 89, 193, 29, 6, 65, 107, 85, 240, 153, 105, 234, 156, 24, 174, 99, 223, 231, 187, 0, 115, 102, 251, 150, 76, 133, 228, 58, 9, 69, 170, 15, 238, 16, 235, 45, 127, 244, 41, 172, 207, 173, 145, 141, 120, 200, 149, 249, 47, 206, 205, 8, 122, 136, 56, 92, 131, 42, 40, 71, 219, 184, 199, 147, 164, 18, 83, 255, 135, 14, 49, 54, 33, 88, 72, 1, 142, 55, 116, 50, 202, 233, 177, 183, 171, 12, 215, 196, 86, 66, 38, 7, 152, 96, 217, 182, 185, 17, 64, 236, 32, 140, 189, 160, 201, 132, 4, 73, 35, 241, 79, 80, 31, 19, 220, 216, 192, 158, 87, 227, 195, 123, 101, 59, 2, 143, 62, 232, 37, 146, 229, 21, 221, 253, 23, 169, 191, 212, 154, 126, 197, 57, 103, 254, 118, 157, 67, 167, 225, 208, 245, 104, 242, 27, 52, 112, 5, 163, 138, 213, 121, 134, 168, 48, 198, 81, 75, 30, 166, 39, 246, 53, 210, 110, 36, 22, 130, 95, 218, 230, 117, 162, 239, 44, 178, 28, 159, 93, 111, 128, 10, 114, 68, 155, 108, 144, 11, 91, 51, 125, 90, 82, 243, 97, 161, 247, 176, 214, 63, 124, 109, 237, 20, 224, 165, 61, 34, 179, 248, 137, 222, 113, 26, 175, 186, 181, 129]

def sb3() -> List<&2, U32>:
  [82, 9, 106, 213, 48, 54, 165, 56, 191, 64, 163, 158, 129, 243, 215, 251, 124, 227, 57, 130, 155, 47, 255, 135, 52, 142, 67, 68, 196, 222, 233, 203, 84, 123, 148, 50, 166, 194, 35, 61, 238, 76, 149, 11, 66, 250, 195, 78, 8, 46, 161, 102, 40, 217, 36, 178, 118, 91, 162, 73, 109, 139, 209, 37, 114, 248, 246, 100, 134, 104, 152, 22, 212, 164, 92, 204, 93, 101, 182, 146, 108, 112, 72, 80, 253, 237, 185, 218, 94, 21, 70, 87, 167, 141, 157, 132, 144, 216, 171, 0, 140, 188, 211, 10, 247, 228, 88, 5, 184, 179, 69, 6, 208, 44, 30, 143, 202, 63, 15, 2, 193, 175, 189, 3, 1, 19, 138, 107, 58, 145, 17, 65, 79, 103, 220, 234, 151, 242, 207, 206, 240, 180, 230, 115, 150, 172, 116, 34, 231, 173, 53, 133, 226, 249, 55, 232, 28, 117, 223, 110, 71, 241, 26, 113, 29, 41, 197, 137, 111, 183, 98, 14, 170, 24, 190, 27, 252, 86, 62, 75, 198, 210, 121, 32, 154, 219, 192, 254, 120, 205, 90, 244, 31, 221, 168, 51, 136, 7, 199, 49, 177, 18, 16, 89, 39, 128, 236, 95, 96, 81, 127, 169, 25, 181, 74, 13, 45, 229, 122, 159, 147, 201, 156, 239, 160, 224, 59, 77, 174, 42, 245, 176, 200, 235, 187, 60, 131, 83, 153, 97, 23, 43, 4, 126, 186, 119, 214, 38, 225, 105, 20, 99, 85, 33, 12, 125]

def sb4() -> List<&2, U32>:
  [48, 104, 153, 27, 135, 185, 33, 120, 80, 57, 219, 225, 114, 9, 98, 60, 62, 126, 94, 142, 241, 160, 204, 163, 42, 29, 251, 182, 214, 32, 196, 141, 129, 101, 245, 137, 203, 157, 119, 198, 87, 67, 86, 23, 212, 64, 26, 77, 192, 99, 108, 227, 183, 200, 100, 106, 83, 170, 56, 152, 12, 244, 155, 237, 127, 34, 118, 175, 221, 58, 11, 88, 103, 136, 6, 195, 53, 13, 1, 139, 140, 194, 230, 95, 2, 36, 117, 147, 102, 30, 229, 226, 84, 216, 16, 206, 122, 232, 8, 44, 18, 151, 50, 171, 180, 39, 10, 35, 223, 239, 202, 217, 184, 250, 220, 49, 107, 209, 173, 25, 73, 189, 81, 150, 238, 228, 168, 65, 218, 255, 205, 85, 134, 54, 190, 97, 82, 248, 187, 14, 130, 72, 105, 154, 224, 71, 158, 92, 4, 75, 52, 21, 121, 38, 167, 222, 41, 174, 146, 215, 132, 233, 210, 186, 93, 243, 197, 176, 191, 164, 59, 113, 68, 70, 43, 252, 235, 111, 213, 246, 20, 254, 124, 112, 90, 125, 253, 47, 24, 131, 22, 165, 145, 31, 5, 149, 116, 169, 193, 91, 74, 133, 109, 19, 7, 79, 78, 69, 178, 15, 201, 28, 166, 188, 236, 115, 144, 123, 207, 89, 143, 161, 249, 45, 242, 177, 0, 148, 55, 159, 208, 46, 156, 110, 40, 63, 128, 240, 61, 211, 37, 138, 181, 231, 66, 179, 199, 234, 247, 76, 17, 51, 3, 162, 172, 96]

type X4 is Data:
  X4{a: U32, b: U32, c: U32, d: U32}

type Tables is Data:
  Tables{s1: List<&2, U32>, s2: List<&2, U32>, s3: List<&2, U32>, s4: List<&2, U32>}

type CK3 is Data:
  CK3{k1: X4, k2: X4, k3: X4}

# eks: encryption round keys; pairs: (rounds - 1) / 2.
type Sched is Data:
  Sched{eks: List<&2, X4>, pairs: Nat}

def tables() -> Tables:
  Tables{sb1(), sb2(), sb3(), sb4()}

def xor4(x: X4, y: X4) -> X4:
  match x:
    case X4{a, b, c, d}:
      match y:
        case X4{e, g, i, j}:
          X4{U32.xor(a, e), U32.xor(b, g), U32.xor(c, i), U32.xor(d, j)}

def bytes_of(x: X4) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_be(a), B.u32_be(b), B.u32_be(c), B.u32_be(d)])

def x_of(+bs: List<&2, U32>) -> X4:
  X4{B.u32be_at(bs, 0n), B.u32be_at(bs, 4n), B.u32be_at(bs, 8n), B.u32be_at(bs, 12n)}

# Substitution layer words: SL1 cycles SB1,SB2,SB3,SB4; SL2 starts at SB3.
def sl1_word(+w: U32, +tb: Tables) -> U32:
  match tb:
    case Tables{s1, s2, s3, s4}:
      +b0 = U32.and(U32.shrn(w, 24n), 255)
      +b1 = U32.and(U32.shrn(w, 16n), 255)
      +b2 = U32.and(U32.shrn(w, 8n), 255)
      +b3 = U32.and(w, 255)
      U32.or(U32.or(U32.shln(B.get(s1, U32.to_nat(b0)), 24n),
                    U32.shln(B.get(s2, U32.to_nat(b1)), 16n)),
             U32.or(U32.shln(B.get(s3, U32.to_nat(b2)), 8n),
                    B.get(s4, U32.to_nat(b3))))

def sl2_word(+w: U32, +tb: Tables) -> U32:
  match tb:
    case Tables{s1, s2, s3, s4}:
      +b0 = U32.and(U32.shrn(w, 24n), 255)
      +b1 = U32.and(U32.shrn(w, 16n), 255)
      +b2 = U32.and(U32.shrn(w, 8n), 255)
      +b3 = U32.and(w, 255)
      U32.or(U32.or(U32.shln(B.get(s3, U32.to_nat(b0)), 24n),
                    U32.shln(B.get(s4, U32.to_nat(b1)), 16n)),
             U32.or(U32.shln(B.get(s1, U32.to_nat(b2)), 8n),
                    B.get(s2, U32.to_nat(b3))))

# Substitution layers on the four state words: SL1 cycles SB1,SB2,SB3,SB4
# within every word; SL2 starts at SB3.
def sl1(x: X4, +tb: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{sl1_word(a, tb), sl1_word(b, tb), sl1_word(c, tb), sl1_word(d, tb)}

def sl2(x: X4, +tb: Tables) -> X4:
  match x:
    case X4{a, b, c, d}:
      X4{sl2_word(a, tb), sl2_word(b, tb), sl2_word(c, tb), sl2_word(d, tb)}

# Diffusion layer A (RFC 5794 2.4.3): y_i is the xor of seven input bytes.
def pick_xor(+bs: List<&2, U32>, +idx: List<&2, U32>, acc: U32) -> U32:
  match idx:
    case Nil{}:
      acc
    case Con{h, t}:
      pick_xor(bs, t, U32.xor(acc, B.get(bs, U32.to_nat(h))))

def diffuse(+bs: List<&2, U32>) -> List<&2, U32>:
  [pick_xor(bs, [3, 4, 6, 8, 9, 13, 14], 0),
   pick_xor(bs, [2, 5, 7, 8, 9, 12, 15], 0),
   pick_xor(bs, [1, 4, 6, 10, 11, 12, 15], 0),
   pick_xor(bs, [0, 5, 7, 10, 11, 13, 14], 0),
   pick_xor(bs, [0, 2, 5, 8, 11, 14, 15], 0),
   pick_xor(bs, [1, 3, 4, 9, 10, 14, 15], 0),
   pick_xor(bs, [0, 2, 7, 9, 10, 12, 13], 0),
   pick_xor(bs, [1, 3, 6, 8, 11, 12, 13], 0),
   pick_xor(bs, [0, 1, 4, 7, 10, 13, 15], 0),
   pick_xor(bs, [0, 1, 5, 6, 11, 12, 14], 0),
   pick_xor(bs, [2, 3, 5, 6, 8, 13, 15], 0),
   pick_xor(bs, [2, 3, 4, 7, 9, 12, 14], 0),
   pick_xor(bs, [1, 2, 6, 7, 9, 11, 12], 0),
   pick_xor(bs, [0, 3, 6, 7, 8, 10, 13], 0),
   pick_xor(bs, [0, 3, 4, 5, 9, 11, 14], 0),
   pick_xor(bs, [1, 2, 4, 5, 8, 10, 15], 0)]

# Odd and even round functions.
def fo(x: X4, rk: X4, +tb: Tables) -> X4:
  x_of(diffuse(bytes_of(sl1(xor4(x, rk), tb))))

def fe(x: X4, rk: X4, +tb: Tables) -> X4:
  x_of(diffuse(bytes_of(sl2(xor4(x, rk), tb))))

def a_of(x: X4) -> X4:
  x_of(diffuse(bytes_of(x)))

# 128-bit left rotation by n bits (n is a schedule constant).
def rot128(x: X4, n: Nat) -> X4:
  match x:
    case X4{+a, +b, +c, +d}:
      +r = Nat.mod(n, 128n)
      +s = Nat.mod(r, 64n)
      +sw = Nat.is_ge(r, 64n)
      +a2 = Bool.pick(U32, sw, c, a)
      +b2 = Bool.pick(U32, sw, d, b)
      +c2 = Bool.pick(U32, sw, a, c)
      +d2 = Bool.pick(U32, sw, b, d)
      +o = Nat.sub(32n, s)
      +le = Nat.is_le(s, 32n)
      +u = Nat.sub(s, 32n)
      +o2 = Nat.sub(32n, u)
      X4{Bool.pick(U32, le, U32.or(U32.shln(a2, s), U32.shrn(b2, o)), U32.or(U32.shln(b2, u), U32.shrn(c2, o2))),
         Bool.pick(U32, le, U32.or(U32.shln(b2, s), U32.shrn(c2, o)), U32.or(U32.shln(c2, u), U32.shrn(d2, o2))),
         Bool.pick(U32, le, U32.or(U32.shln(c2, s), U32.shrn(d2, o)), U32.or(U32.shln(d2, u), U32.shrn(a2, o2))),
         Bool.pick(U32, le, U32.or(U32.shln(d2, s), U32.shrn(a2, o)), U32.or(U32.shln(a2, u), U32.shrn(b2, o2)))}

def c1() -> X4:
  X4{1367130551, 656542356, 4262702056, 4204424928}

def c2() -> X4:
  X4{1840335564, 2653014048, 4280857045, 4015907504}

def c3() -> X4:
  X4{3683792669, 556198256, 52729717, 82364686}

def cks(n: Nat) -> CK3:
  match n:
    case 16n:
      CK3{c1(), c2(), c3()}
    case 24n:
      CK3{c2(), c3(), c1()}
    case _:
      CK3{c3(), c1(), c2()}

def kl_of(+key: List<&2, U32>) -> X4:
  X4{B.u32be_at(key, 0n), B.u32be_at(key, 4n), B.u32be_at(key, 8n), B.u32be_at(key, 12n)}

def kr_of(n: Nat, +key: List<&2, U32>) -> X4:
  match n:
    case 16n:
      X4{0, 0, 0, 0}
    case 24n:
      X4{B.u32be_at(key, 16n), B.u32be_at(key, 20n), 0, 0}
    case _:
      X4{B.u32be_at(key, 16n), B.u32be_at(key, 20n), B.u32be_at(key, 24n), B.u32be_at(key, 28n)}

def w1_of(w0: X4, kr: X4, ck1: X4, +tb: Tables) -> X4:
  xor4(fo(w0, ck1, tb), kr)

def w2_of(w1: X4, w0: X4, ck2: X4, +tb: Tables) -> X4:
  xor4(fe(w1, ck2, tb), w0)

def w3_of(w2: X4, w1: X4, ck3: X4, +tb: Tables) -> X4:
  xor4(fo(w2, ck3, tb), w1)

def eks_of(+w0: X4, +w1: X4, +w2: X4, +w3: X4) -> List<&2, X4>:
  [xor4(w0, rot128(w1, 109n)), xor4(w1, rot128(w2, 109n)),
   xor4(w2, rot128(w3, 109n)), xor4(rot128(w0, 109n), w3),
   xor4(w0, rot128(w1, 97n)), xor4(w1, rot128(w2, 97n)),
   xor4(w2, rot128(w3, 97n)), xor4(rot128(w0, 97n), w3),
   xor4(w0, rot128(w1, 61n)), xor4(w1, rot128(w2, 61n)),
   xor4(w2, rot128(w3, 61n)), xor4(rot128(w0, 61n), w3),
   xor4(w0, rot128(w1, 31n)), xor4(w1, rot128(w2, 31n)),
   xor4(w2, rot128(w3, 31n)), xor4(rot128(w0, 31n), w3),
   xor4(w0, rot128(w1, 19n))]

def pairs_of(n: Nat) -> Nat:
  match n:
    case 16n:
      5n
    case 24n:
      6n
    case _:
      7n

def sched_w(n: Nat, kl: X4, kr: X4, ck: CK3, +tb: Tables) -> Sched:
  match ck:
    case CK3{k1, k2, k3}:
      +w0 = kl
      +w1 = w1_of(w0, kr, k1, tb)
      +w2 = w2_of(w1, w0, k2, tb)
      +w3 = w3_of(w2, w1, k3, tb)
      Sched{eks_of(w0, w1, w2, w3), pairs_of(n)}

def schedule(+key: List<&2, U32>) -> Sched:
  +n = B.length(key)
  +tb = tables()
  sched_w(n, kl_of(key), kr_of(n, key), cks(n), tb)

def kget4(xs: List<&2, X4>, i: Nat) -> X4:
  match xs:
    case Nil{}:
      X4{0, 0, 0, 0}
    case Con{h, t}:
      match i:
        case 0n:
          h
        case 1n+p:
          kget4(t, p)

def pairs_go(fuel: Nat, x: X4, +eks: List<&2, X4>, +i: Nat, +tb: Tables) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+p:
      +x1 = fo(x, kget4(eks, i), tb)
      +x2 = fe(x1, kget4(eks, Nat.add(i, 1n)), tb)
      pairs_go(p, x2, eks, Nat.add(i, 2n), tb)

def final_round(x: X4, rk1: X4, rk2: X4, +tb: Tables) -> X4:
  xor4(sl2(xor4(x, rk1), tb), rk2)

def enc_core(+pairs: Nat, x: X4, +eks: List<&2, X4>, +tb: Tables) -> X4:
  +y = pairs_go(pairs, x, eks, 0n, tb)
  +p = Nat.mul(pairs, 2n)
  +z = fo(y, kget4(eks, p), tb)
  final_round(z, kget4(eks, Nat.add(p, 1n)), kget4(eks, Nat.add(p, 2n)), tb)

def out_of(x: X4) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_be(a), B.u32_be(b), B.u32_be(c), B.u32_be(d)])

def map_a(xs: List<&2, X4>, acc: List<&2, X4>) -> List<&2, X4>:
  match xs:
    case Nil{}:
      List.reverse(&2, X4, acc)
    case Con{h, t}:
      map_a(t, a_of(h) <> acc)

# Decryption keys: ek_{r+1}, A(ek_r), ..., A(ek_2), ek_1.
def dk_of(+eks: List<&2, X4>, +pairs: Nat) -> List<&2, X4>:
  +n = Nat.add(Nat.mul(pairs, 2n), 3n)
  +rev = List.reverse(&2, X4, List.take(&2, X4, eks, n))
  +head = List.take(&2, X4, rev, 1n)
  +mid = List.take(&2, X4, List.drop(&2, X4, rev, 1n), Nat.sub(n, 2n))
  +last = List.drop(&2, X4, rev, Nat.sub(n, 1n))
  List.append(&2, X4, head, List.append(&2, X4, map_a(mid, Nil{}), last))

def enc_sched(s: Sched, +blk: List<&2, U32>) -> List<&2, U32>:
  match s:
    case Sched{+eks, pairs}:
      +tb = tables()
      out_of(enc_core(pairs, x_of(blk), eks, tb))

def dec_sched(s: Sched, +blk: List<&2, U32>) -> List<&2, U32>:
  match s:
    case Sched{+eks, +pairs}:
      +tb = tables()
      out_of(enc_core(pairs, x_of(blk), dk_of(eks, pairs), tb))

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  enc_sched(schedule(key), blk)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  dec_sched(schedule(key), blk)
