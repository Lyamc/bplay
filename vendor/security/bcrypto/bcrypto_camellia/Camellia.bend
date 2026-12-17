# Camellia: the Camellia block cipher (RFC 3713), 128-bit block,
# 128/192/256-bit keys, encryption and decryption.
# The single Camellia of bcrypto.
#
# A 64-bit value is X2 (two big-endian U32 words), a 128-bit value is X4
# (four big-endian U32 words).  The data randomizing part keeps the four
# state words in one X4 and updates them in a single pass per round.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# SBOX1 of RFC 3713 2.4.1; SBOX2/3/4 are derived from it below.
def sbox() -> List<&2, U32>:
  [112, 130, 44, 236, 179, 39, 192, 229, 228, 133, 87, 53, 234, 12, 174, 65, 35, 239, 107, 147, 69, 25, 165, 33, 237, 14, 79, 78, 29, 101, 146, 189, 134, 184, 175, 143, 124, 235, 31, 206, 62, 48, 220, 95, 94, 197, 11, 26, 166, 225, 57, 202, 213, 71, 93, 61, 217, 1, 90, 214, 81, 86, 108, 77, 139, 13, 154, 102, 251, 204, 176, 45, 116, 18, 43, 32, 240, 177, 132, 153, 223, 76, 203, 194, 52, 126, 118, 5, 109, 183, 169, 49, 209, 23, 4, 215, 20, 88, 58, 97, 222, 27, 17, 28, 50, 15, 156, 22, 83, 24, 242, 34, 254, 68, 207, 178, 195, 181, 122, 145, 36, 8, 232, 168, 96, 252, 105, 80, 170, 208, 160, 125, 161, 137, 98, 151, 84, 91, 30, 149, 224, 255, 100, 210, 16, 196, 0, 72, 163, 247, 117, 219, 138, 3, 230, 218, 9, 63, 221, 148, 135, 92, 131, 2, 205, 74, 144, 51, 115, 103, 246, 243, 157, 127, 191, 226, 82, 155, 216, 38, 200, 55, 198, 59, 129, 150, 111, 75, 19, 190, 99, 46, 233, 121, 167, 140, 159, 110, 188, 142, 41, 245, 249, 182, 47, 253, 180, 89, 120, 152, 6, 106, 231, 70, 113, 186, 212, 37, 171, 66, 136, 162, 141, 250, 114, 7, 185, 85, 248, 238, 172, 10, 54, 73, 42, 104, 60, 56, 241, 164, 64, 40, 211, 123, 187, 201, 67, 193, 21, 227, 173, 244, 119, 199, 128, 158]

# 64-bit and 128-bit words.
type X2 is Data:
  X2{h: U32, l: U32}

type X4 is Data:
  X4{a: U32, b: U32, c: U32, d: U32}

# kw: pre/post whitening words; ks: 64-bit round keys; ke: FL keys.
type Sched is Data:
  Sched{kw: List<&2, U32>, ks: List<&2, U32>, ke: List<&2, U32>, segs: Nat}

# SBOX1, SBOX2 = SBOX1 <<< 1, SBOX3 = SBOX1 <<< 7, SBOX4[x] = SBOX1[x <<< 1].
def s1(+s: List<&2, U32>, +x: U32) -> U32:
  B.get(s, U32.to_nat(x))

def s2(+s: List<&2, U32>, +x: U32) -> U32:
  +v = B.get(s, U32.to_nat(x))
  U32.and(U32.or(U32.shln(v, 1n), U32.shrn(v, 7n)), 255)

def s3(+s: List<&2, U32>, +x: U32) -> U32:
  +v = B.get(s, U32.to_nat(x))
  U32.and(U32.or(U32.shrn(v, 1n), U32.shln(v, 7n)), 255)

def s4(+s: List<&2, U32>, +x: U32) -> U32:
  B.get(s, U32.to_nat(U32.and(U32.or(U32.shln(x, 1n), U32.shrn(x, 7n)), 255)))

# The F function of RFC 3713 2.4.1.
def f(x: X2, k: X2) -> X2:
  match x:
    case X2{h, l}:
      match k:
        case X2{kh, kl}:
          +s = sbox()
          +xh = U32.xor(h, kh)
          +xl = U32.xor(l, kl)
          +t1 = s1(s, U32.shrn(xh, 24n))
          +t2 = s2(s, U32.and(U32.shrn(xh, 16n), 255))
          +t3 = s3(s, U32.and(U32.shrn(xh, 8n), 255))
          +t4 = s4(s, U32.and(xh, 255))
          +t5 = s2(s, U32.shrn(xl, 24n))
          +t6 = s3(s, U32.and(U32.shrn(xl, 16n), 255))
          +t7 = s4(s, U32.and(U32.shrn(xl, 8n), 255))
          +t8 = s1(s, U32.and(xl, 255))
          +y1 = U32.xor(U32.xor(U32.xor(t1, t3), U32.xor(t4, t6)), U32.xor(t7, t8))
          +y2 = U32.xor(U32.xor(U32.xor(t1, t2), U32.xor(t4, t5)), U32.xor(t7, t8))
          +y3 = U32.xor(U32.xor(U32.xor(t1, t2), U32.xor(t3, t5)), U32.xor(t6, t8))
          +y4 = U32.xor(U32.xor(U32.xor(t2, t3), U32.xor(t4, t5)), U32.xor(t6, t7))
          +y5 = U32.xor(U32.xor(U32.xor(t1, t2), U32.xor(t6, t7)), t8)
          +y6 = U32.xor(U32.xor(U32.xor(t2, t3), U32.xor(t5, t7)), t8)
          +y7 = U32.xor(U32.xor(U32.xor(t3, t4), U32.xor(t5, t6)), t8)
          +y8 = U32.xor(U32.xor(U32.xor(t1, t4), U32.xor(t5, t6)), t7)
          X2{U32.or(U32.or(U32.shln(y1, 24n), U32.shln(y2, 16n)),
                    U32.or(U32.shln(y3, 8n), y4)),
             U32.or(U32.or(U32.shln(y5, 24n), U32.shln(y6, 16n)),
                    U32.or(U32.shln(y7, 8n), y8))}

def xor2(x: X2, y: X2) -> X2:
  match x:
    case X2{xh, xl}:
      match y:
        case X2{yh, yl}:
          X2{U32.xor(xh, yh), U32.xor(xl, yl)}

def xor4(x: X4, y: X4) -> X4:
  match x:
    case X4{a, b, c, d}:
      match y:
        case X4{e, g, i, j}:
          X4{U32.xor(a, e), U32.xor(b, g), U32.xor(c, i), U32.xor(d, j)}

def mk4(x: X2, y: X2) -> X4:
  match x:
    case X2{xh, xl}:
      match y:
        case X2{yh, yl}:
          X4{xh, xl, yh, yl}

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

def subkey_go(x: X4, i: Nat) -> U32:
  match x:
    case X4{a, b, c, d}:
      match i:
        case 0n:
          a
        case 1n:
          b
        case 2n:
          c
        case _:
          d

def subkey(x: X4, n: Nat, i: Nat) -> U32:
  subkey_go(rot128(x, n), i)

# The Sigma constants of RFC 3713 2.2.
def sigma1() -> X2:
  X2{2694735487, 1003262091}

def sigma2() -> X2:
  X2{3061508184, 1286239154}

def sigma3() -> X2:
  X2{3337565999, 3914302142}

def sigma4() -> X2:
  X2{1426019237, 4057165596}

def sigma5() -> X2:
  X2{283453434, 3731369245}

def sigma6() -> X2:
  X2{2958461122, 3018244605}

def xor_f(fv: X2, y: X2) -> X2:
  match fv:
    case X2{fh, fl}:
      match y:
        case X2{yh, yl}:
          X2{U32.xor(fh, yh), U32.xor(fl, yl)}

# KA = (D1 << 64) | D2 after the four F steps of RFC 3713 2.2.
def ka_chain(+d1: X2, +d2: X2, +kl: X4) -> X4:
  match kl:
    case X4{kh, kl2, kh2, kl3}:
      +e2 = xor_f(f(d1, sigma1()), d2)
      +e1 = xor_f(f(e2, sigma2()), d1)
      +g1 = xor2(X2{kh, kl2}, e1)
      +g2 = xor2(X2{kh2, kl3}, e2)
      +h2 = xor_f(f(g1, sigma3()), g2)
      mk4(xor_f(f(h2, sigma4()), g1), h2)

def ka_start(kx: X4, +kl: X4) -> X4:
  match kx:
    case X4{a, b, c, d}:
      ka_chain(X2{a, b}, X2{c, d}, kl)

def ka_of(+kl: X4, kr: X4) -> X4:
  ka_start(xor4(kl, kr), kl)

# KB from KA and KR.
def kb_go(kx: X4) -> X4:
  match kx:
    case X4{+a, +b, +c, +d}:
      +e2 = xor_f(f(X2{a, b}, sigma5()), X2{c, d})
      +e1 = xor_f(f(e2, sigma6()), X2{a, b})
      mk4(e1, e2)

def kb_of(ka: X4, kr: X4) -> X4:
  kb_go(xor4(ka, kr))

# The subkey lists of RFC 3713 2.2, flattened to big-endian U32 words.
def sched128(+kl: X4) -> Sched:
  +ka = ka_of(kl, X4{0, 0, 0, 0})
  Sched{
    [subkey(kl, 0n, 0n), subkey(kl, 0n, 1n), subkey(kl, 0n, 2n), subkey(kl, 0n, 3n),
     subkey(ka, 111n, 0n), subkey(ka, 111n, 1n), subkey(ka, 111n, 2n), subkey(ka, 111n, 3n)],
    [subkey(ka, 0n, 0n), subkey(ka, 0n, 1n), subkey(ka, 0n, 2n), subkey(ka, 0n, 3n),
     subkey(kl, 15n, 0n), subkey(kl, 15n, 1n), subkey(kl, 15n, 2n), subkey(kl, 15n, 3n),
     subkey(ka, 15n, 0n), subkey(ka, 15n, 1n), subkey(ka, 15n, 2n), subkey(ka, 15n, 3n),
     subkey(kl, 45n, 0n), subkey(kl, 45n, 1n), subkey(kl, 45n, 2n), subkey(kl, 45n, 3n),
     subkey(ka, 45n, 0n), subkey(ka, 45n, 1n),
     subkey(kl, 60n, 2n), subkey(kl, 60n, 3n),
     subkey(ka, 60n, 0n), subkey(ka, 60n, 1n), subkey(ka, 60n, 2n), subkey(ka, 60n, 3n),
     subkey(kl, 94n, 0n), subkey(kl, 94n, 1n), subkey(kl, 94n, 2n), subkey(kl, 94n, 3n),
     subkey(ka, 94n, 0n), subkey(ka, 94n, 1n), subkey(ka, 94n, 2n), subkey(ka, 94n, 3n),
     subkey(kl, 111n, 0n), subkey(kl, 111n, 1n), subkey(kl, 111n, 2n), subkey(kl, 111n, 3n)],
    [subkey(ka, 30n, 0n), subkey(ka, 30n, 1n), subkey(ka, 30n, 2n), subkey(ka, 30n, 3n),
     subkey(kl, 77n, 0n), subkey(kl, 77n, 1n), subkey(kl, 77n, 2n), subkey(kl, 77n, 3n)],
    3n}

def sched_b(+ka: X4, +kl: X4, +kr: X4) -> Sched:
  +kb = kb_of(ka, kr)
  Sched{
    [subkey(kl, 0n, 0n), subkey(kl, 0n, 1n), subkey(kl, 0n, 2n), subkey(kl, 0n, 3n),
     subkey(kb, 111n, 0n), subkey(kb, 111n, 1n), subkey(kb, 111n, 2n), subkey(kb, 111n, 3n)],
    [subkey(kb, 0n, 0n), subkey(kb, 0n, 1n), subkey(kb, 0n, 2n), subkey(kb, 0n, 3n),
     subkey(kr, 15n, 0n), subkey(kr, 15n, 1n), subkey(kr, 15n, 2n), subkey(kr, 15n, 3n),
     subkey(ka, 15n, 0n), subkey(ka, 15n, 1n), subkey(ka, 15n, 2n), subkey(ka, 15n, 3n),
     subkey(kb, 30n, 0n), subkey(kb, 30n, 1n), subkey(kb, 30n, 2n), subkey(kb, 30n, 3n),
     subkey(kl, 45n, 0n), subkey(kl, 45n, 1n), subkey(kl, 45n, 2n), subkey(kl, 45n, 3n),
     subkey(ka, 45n, 0n), subkey(ka, 45n, 1n), subkey(ka, 45n, 2n), subkey(ka, 45n, 3n),
     subkey(kr, 60n, 0n), subkey(kr, 60n, 1n), subkey(kr, 60n, 2n), subkey(kr, 60n, 3n),
     subkey(kb, 60n, 0n), subkey(kb, 60n, 1n), subkey(kb, 60n, 2n), subkey(kb, 60n, 3n),
     subkey(kl, 77n, 0n), subkey(kl, 77n, 1n), subkey(kl, 77n, 2n), subkey(kl, 77n, 3n),
     subkey(kr, 94n, 0n), subkey(kr, 94n, 1n), subkey(kr, 94n, 2n), subkey(kr, 94n, 3n),
     subkey(ka, 94n, 0n), subkey(ka, 94n, 1n), subkey(ka, 94n, 2n), subkey(ka, 94n, 3n),
     subkey(kl, 111n, 0n), subkey(kl, 111n, 1n), subkey(kl, 111n, 2n), subkey(kl, 111n, 3n)],
    [subkey(kr, 30n, 0n), subkey(kr, 30n, 1n), subkey(kr, 30n, 2n), subkey(kr, 30n, 3n),
     subkey(kl, 60n, 0n), subkey(kl, 60n, 1n), subkey(kl, 60n, 2n), subkey(kl, 60n, 3n),
     subkey(ka, 77n, 0n), subkey(ka, 77n, 1n), subkey(ka, 77n, 2n), subkey(ka, 77n, 3n)],
    4n}

def kl_of(+key: List<&2, U32>) -> X4:
  X4{B.u32be_at(key, 0n), B.u32be_at(key, 4n), B.u32be_at(key, 8n), B.u32be_at(key, 12n)}

def kr_of(n: Nat, +key: List<&2, U32>) -> X4:
  match n:
    case 16n:
      X4{0, 0, 0, 0}
    case 24n:
      +p = B.u32be_at(key, 16n)
      +q = B.u32be_at(key, 20n)
      X4{p, q, U32.xor(p, 4294967295), U32.xor(q, 4294967295)}
    case _:
      X4{B.u32be_at(key, 16n), B.u32be_at(key, 20n), B.u32be_at(key, 24n), B.u32be_at(key, 28n)}

def expand(n: Nat, +key: List<&2, U32>) -> Sched:
  match n:
    case 16n:
      sched128(kl_of(key))
    case 24n:
      +kl = kl_of(key)
      +kr = kr_of(24n, key)
      sched_b(ka_of(kl, kr), kl, kr)
    case _:
      +kl = kl_of(key)
      +kr = kr_of(32n, key)
      sched_b(ka_of(kl, kr), kl, kr)

# The i-th 64-bit key of a flattened subkey list.
def kget(+xs: List<&2, U32>, i: Nat) -> X2:
  +p = Nat.mul(i, 2n)
  X2{B.get(xs, p), B.get(xs, Nat.add(p, 1n))}

# FL and FLINV of RFC 3713 2.4.2.
def fl(x: X4, k: X2) -> X4:
  match x:
    case X4{+a, b, c, d}:
      match k:
        case X2{k1, k2}:
          +b2 = U32.xor(b, B.rotl(U32.and(a, k1), 1n))
          X4{U32.xor(a, U32.or(b2, k2)), b2, c, d}

def flinv(x: X4, k: X2) -> X4:
  match x:
    case X4{a, b, c, +d}:
      match k:
        case X2{k1, k2}:
          +c2 = U32.xor(c, U32.or(d, k2))
          X4{a, b, c2, U32.xor(d, B.rotl(U32.and(c2, k1), 1n))}

def round_a(x: X4, +k: X2) -> X4:
  match x:
    case X4{+a, +b, c, d}:
      mk4(X2{a, b}, xor_f(f(X2{a, b}, k), X2{c, d}))

def round_b(x: X4, +k: X2) -> X4:
  match x:
    case X4{a, b, +c, +d}:
      mk4(xor_f(f(X2{c, d}, k), X2{a, b}), X2{c, d})

def round(x: X4, +k: X2, even: Bool) -> X4:
  match even:
    case True{}:
      round_a(x, k)
    case False{}:
      round_b(x, k)

def rounds6(fuel: Nat, x: X4, +ks: List<&2, U32>, +i: Nat, +even: Bool) -> X4:
  match fuel:
    case 0n:
      x
    case 1n+p:
      rounds6(p, round(x, kget(ks, i), even), ks, Nat.add(i, 1n), Bool.not(even))

def enc_go(segs: Nat, x: X4, +ks: List<&2, U32>, +ke: List<&2, U32>, +i: Nat, +j: Nat) -> X4:
  match segs:
    case 0n:
      x
    case 1n+s:
      match s:
        case 0n:
          rounds6(6n, x, ks, i, True{})
        case _:
          +x2 = rounds6(6n, x, ks, i, True{})
          enc_go(s, flinv(fl(x2, kget(ke, j)), kget(ke, Nat.add(j, 1n))),
            ks, ke, Nat.add(i, 6n), Nat.add(j, 2n))

def core_in(+blk: List<&2, U32>, +kw: List<&2, U32>) -> X4:
  X4{U32.xor(B.u32be_at(blk, 0n), B.get(kw, 0n)),
     U32.xor(B.u32be_at(blk, 4n), B.get(kw, 1n)),
     U32.xor(B.u32be_at(blk, 8n), B.get(kw, 2n)),
     U32.xor(B.u32be_at(blk, 12n), B.get(kw, 3n))}

def core_out(x: X4, +kw: List<&2, U32>) -> List<&2, U32>:
  match x:
    case X4{a, b, c, d}:
      B.concat([B.u32_be(U32.xor(c, B.get(kw, 4n))),
                B.u32_be(U32.xor(d, B.get(kw, 5n))),
                B.u32_be(U32.xor(a, B.get(kw, 6n))),
                B.u32_be(U32.xor(b, B.get(kw, 7n)))])

def core(+sched: Sched, +blk: List<&2, U32>) -> List<&2, U32>:
  match sched:
    case Sched{+kw, +ks, +ke, segs}:
      core_out(enc_go(segs, core_in(blk, kw), ks, ke, 0n, 0n), kw)

def swap_kw(+kw: List<&2, U32>) -> List<&2, U32>:
  [B.get(kw, 4n), B.get(kw, 5n), B.get(kw, 6n), B.get(kw, 7n),
   B.get(kw, 0n), B.get(kw, 1n), B.get(kw, 2n), B.get(kw, 3n)]

# Reverse a flat list of 64-bit keys (two U32 words each).
def rev2(+xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      acc
    case Con{h, t}:
      match t:
        case Con{h2, t2}:
          rev2(t2, h <> h2 <> acc)
        case Nil{}:
          h <> acc

def decrypt_sched(s: Sched, +blk: List<&2, U32>) -> List<&2, U32>:
  match s:
    case Sched{+kw, +ks, +ke, segs}:
      core(Sched{swap_kw(kw), rev2(ks, Nil{}), rev2(ke, Nil{}), segs}, blk)

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  core(expand(B.length(key), key), blk)

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  decrypt_sched(expand(B.length(key), key), blk)
