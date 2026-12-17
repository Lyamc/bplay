# Skein (SHA-3 finalist) in pure Bend: Skein-256-256 and Skein-512-256.
#
# Threefish-256/512 over 64-bit words held as (high, low) U32 pairs, in
# the UBI chaining mode.  Words are little-endian in the byte stream.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type W64 is Data:
  W64{h: U32, l: U32}

def add64(a: W64, b: W64) -> W64:
  match a b:
    case W64{+ah, +al} W64{+bh, +bl}:
      +lo = U32.add(al, bl)
      +carry = Bool.to_u32(U32.is_lt(lo, al))
      W64{U32.add(U32.add(ah, bh), carry), lo}

def sub64(a: W64, b: W64) -> W64:
  match a b:
    case W64{+ah, +al} W64{+bh, +bl}:
      +lo = U32.sub(al, bl)
      +borrow = Bool.to_u32(U32.is_gt(bl, al))
      W64{U32.sub(U32.sub(ah, bh), borrow), lo}

def xor64(a: W64, b: W64) -> W64:
  match a b:
    case W64{ah, al} W64{bh, bl}:
      W64{U32.xor(ah, bh), U32.xor(al, bl)}

def rotl64_5(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 5n), U32.shrn(l, 27n)), U32.or(U32.shln(l, 5n), U32.shrn(h, 27n))}

def rotl64_8(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 8n), U32.shrn(l, 24n)), U32.or(U32.shln(l, 8n), U32.shrn(h, 24n))}

def rotl64_9(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 9n), U32.shrn(l, 23n)), U32.or(U32.shln(l, 9n), U32.shrn(h, 23n))}

def rotl64_10(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 10n), U32.shrn(l, 22n)), U32.or(U32.shln(l, 10n), U32.shrn(h, 22n))}

def rotl64_12(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 12n), U32.shrn(l, 20n)), U32.or(U32.shln(l, 12n), U32.shrn(h, 20n))}

def rotl64_13(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 13n), U32.shrn(l, 19n)), U32.or(U32.shln(l, 13n), U32.shrn(h, 19n))}

def rotl64_14(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 14n), U32.shrn(l, 18n)), U32.or(U32.shln(l, 14n), U32.shrn(h, 18n))}

def rotl64_16(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 16n), U32.shrn(l, 16n)), U32.or(U32.shln(l, 16n), U32.shrn(h, 16n))}

def rotl64_17(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 17n), U32.shrn(l, 15n)), U32.or(U32.shln(l, 17n), U32.shrn(h, 15n))}

def rotl64_19(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 19n), U32.shrn(l, 13n)), U32.or(U32.shln(l, 19n), U32.shrn(h, 13n))}

def rotl64_22(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 22n), U32.shrn(l, 10n)), U32.or(U32.shln(l, 22n), U32.shrn(h, 10n))}

def rotl64_23(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 23n), U32.shrn(l, 9n)), U32.or(U32.shln(l, 23n), U32.shrn(h, 9n))}

def rotl64_24(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 24n), U32.shrn(l, 8n)), U32.or(U32.shln(l, 24n), U32.shrn(h, 8n))}

def rotl64_25(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 25n), U32.shrn(l, 7n)), U32.or(U32.shln(l, 25n), U32.shrn(h, 7n))}

def rotl64_27(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 27n), U32.shrn(l, 5n)), U32.or(U32.shln(l, 27n), U32.shrn(h, 5n))}

def rotl64_29(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 29n), U32.shrn(l, 3n)), U32.or(U32.shln(l, 29n), U32.shrn(h, 3n))}

def rotl64_30(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 30n), U32.shrn(l, 2n)), U32.or(U32.shln(l, 30n), U32.shrn(h, 2n))}

def rotl64_32(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{l, h}

def rotl64_33(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 1n), U32.shrn(h, 31n)), U32.or(U32.shln(h, 1n), U32.shrn(l, 31n))}

def rotl64_34(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 2n), U32.shrn(h, 30n)), U32.or(U32.shln(h, 2n), U32.shrn(l, 30n))}

def rotl64_35(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 3n), U32.shrn(h, 29n)), U32.or(U32.shln(h, 3n), U32.shrn(l, 29n))}

def rotl64_36(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 4n), U32.shrn(h, 28n)), U32.or(U32.shln(h, 4n), U32.shrn(l, 28n))}

def rotl64_37(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 5n), U32.shrn(h, 27n)), U32.or(U32.shln(h, 5n), U32.shrn(l, 27n))}

def rotl64_39(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 7n), U32.shrn(h, 25n)), U32.or(U32.shln(h, 7n), U32.shrn(l, 25n))}

def rotl64_40(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 8n), U32.shrn(h, 24n)), U32.or(U32.shln(h, 8n), U32.shrn(l, 24n))}

def rotl64_42(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 10n), U32.shrn(h, 22n)), U32.or(U32.shln(h, 10n), U32.shrn(l, 22n))}

def rotl64_43(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 11n), U32.shrn(h, 21n)), U32.or(U32.shln(h, 11n), U32.shrn(l, 21n))}

def rotl64_44(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 12n), U32.shrn(h, 20n)), U32.or(U32.shln(h, 12n), U32.shrn(l, 20n))}

def rotl64_46(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 14n), U32.shrn(h, 18n)), U32.or(U32.shln(h, 14n), U32.shrn(l, 18n))}

def rotl64_49(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 17n), U32.shrn(h, 15n)), U32.or(U32.shln(h, 17n), U32.shrn(l, 15n))}

def rotl64_50(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 18n), U32.shrn(h, 14n)), U32.or(U32.shln(h, 18n), U32.shrn(l, 14n))}

def rotl64_52(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 20n), U32.shrn(h, 12n)), U32.or(U32.shln(h, 20n), U32.shrn(l, 12n))}

def rotl64_54(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 22n), U32.shrn(h, 10n)), U32.or(U32.shln(h, 22n), U32.shrn(l, 10n))}

def rotl64_56(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 24n), U32.shrn(h, 8n)), U32.or(U32.shln(h, 24n), U32.shrn(l, 8n))}

def rotl64_57(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 25n), U32.shrn(h, 7n)), U32.or(U32.shln(h, 25n), U32.shrn(l, 7n))}

def rotl64_58(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(l, 26n), U32.shrn(h, 6n)), U32.or(U32.shln(h, 26n), U32.shrn(l, 6n))}

def z4() -> List<&2, W64>:
  [W64{0, 0}, W64{0, 0}, W64{0, 0}, W64{0, 0}]

def z8() -> List<&2, W64>:
  [W64{0, 0}, W64{0, 0}, W64{0, 0}, W64{0, 0}, W64{0, 0}, W64{0, 0}, W64{0, 0}, W64{0, 0}]

def nthw(+xs: List<&2, W64>, i: Nat) -> W64:
  Maybe.default(&2, W64, List.get(&2, W64, xs, i), W64{0, 0})

def xor_words(+a: List<&2, W64>, +b: List<&2, W64>) -> List<&2, W64>:
  match a b:
    case Nil{} _:
      Nil{}
    case _ Nil{}:
      Nil{}
    case x <> xs y <> ys:
      xor64(x, y) <> xor_words(xs, ys)

def fold_xor(+xs: List<&2, W64>, acc: W64) -> W64:
  match xs:
    case Nil{}:
      acc
    case x <> t:
      fold_xor(t, xor64(acc, x))

def w64_nat(s: Nat) -> W64:
  W64{0, U32.from_nat(s)}

def w64_from_le(+bs: List<&2, U32>) -> W64:
  W64{B.le32(B.drop(bs, 4n)), B.le32(bs)}

def words_to_bytes(+ws: List<&2, W64>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      Nil{}
    case w <> t:
      match w:
        case W64{h, l}:
          B.append(B.u32_le(l), B.append(B.u32_le(h), words_to_bytes(t)))

def tweak1(+typ: U32, +first: Bool, +last: Bool) -> W64:
  +hi = U32.or(U32.or(U32.shln(typ, 24n), Bool.pick(U32, first, 1073741824, 0)), Bool.pick(U32, last, 2147483648, 0))
  W64{hi, 0}

def pos_final(+last: Bool, +pos: W64, +pad: Nat) -> W64:
  match last:
    case True{}:
      sub64(pos, W64{0, U32.from_nat(pad)})
    case False{}:
      pos

def config() -> List<&2, U32>:
  B.concat([B.ascii_bytes("SHA3"), [1, 0, 0, 0], [0, 1, 0, 0, 0, 0, 0, 0], [0, 0, 0], B.zeros(13n)])

# ---------------------------------------------------------------- Skein-256

def kexp256(+key: List<&2, W64>) -> List<&2, W64>:
  List.append(&2, W64, key, [fold_xor(key, W64{466688986, 2851871266})])

def subkeys256.go(fuel: Nat, +s: Nat, +k: List<&2, W64>, +t: List<&2, W64>, acc: List<&2, List<&2, W64>>) -> List<&2, List<&2, W64>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, W64>, acc)
    case 1n+f:
      +sk : List<&2, W64> = [nthw(k, Nat.mod(Nat.add(s, 0n), 5n)), add64(nthw(k, Nat.mod(Nat.add(s, 1n), 5n)), nthw(t, Nat.mod(s, 3n))), add64(nthw(k, Nat.mod(Nat.add(s, 2n), 5n)), nthw(t, Nat.mod(Nat.add(s, 1n), 3n))), add64(nthw(k, Nat.mod(Nat.add(s, 3n), 5n)), w64_nat(s))]
      subkeys256.go(f, Nat.add(s, 1n), k, t, sk <> acc)

def subkeys256(+key: List<&2, W64>, +t0: W64, +t1: W64) -> List<&2, List<&2, W64>>:
  subkeys256.go(19n, 0n, kexp256(key), [t0, t1, xor64(t0, t1)], Nil{})

def group256(+v: List<&2, W64>, +ka: List<&2, W64>, +kb: List<&2, W64>) -> List<&2, W64>:
  match v:
    case x0_0 <> x0_1 <> x0_2 <> x0_3 <> Nil{}:
      match ka:
        case a0 <> a1 <> a2 <> a3 <> Nil{}:
          match kb:
            case b0 <> b1 <> b2 <> b3 <> Nil{}:
              +m0_0 = add64(x0_0, x0_1)
              +m0_1 = xor64(rotl64_14(x0_1), m0_0)
              +m0_2 = add64(x0_2, x0_3)
              +m0_3 = xor64(rotl64_16(x0_3), m0_2)
              +p0_0 = m0_0
              +x1_0 = p0_0
              +p0_1 = m0_3
              +x1_1 = p0_1
              +p0_2 = m0_2
              +x1_2 = p0_2
              +p0_3 = m0_1
              +x1_3 = p0_3
              +m1_0 = add64(x1_0, x1_1)
              +m1_1 = xor64(rotl64_52(x1_1), m1_0)
              +m1_2 = add64(x1_2, x1_3)
              +m1_3 = xor64(rotl64_57(x1_3), m1_2)
              +p1_0 = m1_0
              +x2_0 = p1_0
              +p1_1 = m1_3
              +x2_1 = p1_1
              +p1_2 = m1_2
              +x2_2 = p1_2
              +p1_3 = m1_1
              +x2_3 = p1_3
              +m2_0 = add64(x2_0, x2_1)
              +m2_1 = xor64(rotl64_23(x2_1), m2_0)
              +m2_2 = add64(x2_2, x2_3)
              +m2_3 = xor64(rotl64_40(x2_3), m2_2)
              +p2_0 = m2_0
              +x3_0 = p2_0
              +p2_1 = m2_3
              +x3_1 = p2_1
              +p2_2 = m2_2
              +x3_2 = p2_2
              +p2_3 = m2_1
              +x3_3 = p2_3
              +m3_0 = add64(x3_0, x3_1)
              +m3_1 = xor64(rotl64_5(x3_1), m3_0)
              +m3_2 = add64(x3_2, x3_3)
              +m3_3 = xor64(rotl64_37(x3_3), m3_2)
              +p3_0 = m3_0
              +x4_0 = add64(p3_0, a0)
              +p3_1 = m3_3
              +x4_1 = add64(p3_1, a1)
              +p3_2 = m3_2
              +x4_2 = add64(p3_2, a2)
              +p3_3 = m3_1
              +x4_3 = add64(p3_3, a3)
              +m4_0 = add64(x4_0, x4_1)
              +m4_1 = xor64(rotl64_25(x4_1), m4_0)
              +m4_2 = add64(x4_2, x4_3)
              +m4_3 = xor64(rotl64_33(x4_3), m4_2)
              +p4_0 = m4_0
              +x5_0 = p4_0
              +p4_1 = m4_3
              +x5_1 = p4_1
              +p4_2 = m4_2
              +x5_2 = p4_2
              +p4_3 = m4_1
              +x5_3 = p4_3
              +m5_0 = add64(x5_0, x5_1)
              +m5_1 = xor64(rotl64_46(x5_1), m5_0)
              +m5_2 = add64(x5_2, x5_3)
              +m5_3 = xor64(rotl64_12(x5_3), m5_2)
              +p5_0 = m5_0
              +x6_0 = p5_0
              +p5_1 = m5_3
              +x6_1 = p5_1
              +p5_2 = m5_2
              +x6_2 = p5_2
              +p5_3 = m5_1
              +x6_3 = p5_3
              +m6_0 = add64(x6_0, x6_1)
              +m6_1 = xor64(rotl64_58(x6_1), m6_0)
              +m6_2 = add64(x6_2, x6_3)
              +m6_3 = xor64(rotl64_22(x6_3), m6_2)
              +p6_0 = m6_0
              +x7_0 = p6_0
              +p6_1 = m6_3
              +x7_1 = p6_1
              +p6_2 = m6_2
              +x7_2 = p6_2
              +p6_3 = m6_1
              +x7_3 = p6_3
              +m7_0 = add64(x7_0, x7_1)
              +m7_1 = xor64(rotl64_32(x7_1), m7_0)
              +m7_2 = add64(x7_2, x7_3)
              +m7_3 = xor64(rotl64_32(x7_3), m7_2)
              +p7_0 = m7_0
              +x8_0 = p7_0
              +p7_1 = m7_3
              +x8_1 = p7_1
              +p7_2 = m7_2
              +x8_2 = p7_2
              +p7_3 = m7_1
              +x8_3 = p7_3
              +e0 = add64(x8_0, b0)
              +e1 = add64(x8_1, b1)
              +e2 = add64(x8_2, b2)
              +e3 = add64(x8_3, b3)
              [e0, e1, e2, e3]
            case _:
              Nil{}
        case _:
          Nil{}
    case _:
      Nil{}

def inject256(+v: List<&2, W64>, +sk: List<&2, W64>) -> List<&2, W64>:
  match v:
    case x0 <> x1 <> x2 <> x3 <> Nil{}:
      match sk:
        case a0 <> a1 <> a2 <> a3 <> Nil{}:
          [add64(x0, a0), add64(x1, a1), add64(x2, a2), add64(x3, a3)]
        case _:
          Nil{}
    case _:
      Nil{}

def tf256.go(fuel: Nat, +v: List<&2, W64>, +ks: List<&2, List<&2, W64>>) -> List<&2, W64>:
  match fuel:
    case 0n:
      v
    case 1n+f:
      match ks:
        case ka <> kb <> rest:
          tf256.go(f, group256(v, ka, kb), rest)
        case _:
          v

def tf256.start(+v: List<&2, W64>, +ks: List<&2, List<&2, W64>>) -> List<&2, W64>:
  match ks:
    case sk0 <> rest:
      tf256.go(9n, inject256(v, sk0), rest)
    case _:
      v

def tf256(+key: List<&2, W64>, +t0: W64, +t1: W64, +blk: List<&2, W64>) -> List<&2, W64>:
  tf256.start(blk, subkeys256(key, t0, t1))

def words256(+bs: List<&2, U32>) -> List<&2, W64>:
  [w64_from_le(B.drop(bs, 0n)), w64_from_le(B.drop(bs, 8n)), w64_from_le(B.drop(bs, 16n)), w64_from_le(B.drop(bs, 24n))]

def ubi256.go(fuel: Nat, +i: Nat, +nb: Nat, +l: Nat, +h: List<&2, W64>, +data: List<&2, U32>, +typ: U32, +pos: W64) -> List<&2, W64>:
  match fuel:
    case 0n:
      h
    case 1n+f:
      +blk = B.take(data, 32n)
      +ws = words256(blk)
      +last = Nat.is_eq(Nat.add(i, 1n), nb)
      +pos1 = add64(pos, W64{0, 32})
      +pad = Nat.sub(Nat.mul(nb, 32n), l)
      +pos2 = pos_final(last, pos1, pad)
      +t0 = pos2
      +t1 = tweak1(typ, Nat.is_eq(i, 0n), last)
      +c = tf256(h, t0, t1, ws)
      ubi256.go(f, Nat.add(i, 1n), nb, l, xor_words(c, ws), B.drop(data, 32n), typ, pos2)

def ubi256(+g: List<&2, W64>, +msg: List<&2, U32>, +typ: U32) -> List<&2, W64>:
  +l = B.length(msg)
  +pad = Bool.pick(Nat, Nat.is_eq(l, 0n), 32n, Nat.mod(Nat.sub(32n, Nat.mod(l, 32n)), 32n))
  +m = B.append(msg, B.zeros(pad))
  ubi256.go(Nat.div(B.length(m), 32n), 0n, Nat.div(B.length(m), 32n), l, g, m, typ, W64{0, 0})

def skein256(+bs: List<&2, U32>) -> List<&2, U32>:
  +g1 = ubi256(z4, config(), 4)
  +g2 = ubi256(g1, bs, 48)
  +out = ubi256(g2, [0, 0, 0, 0, 0, 0, 0, 0], 63)
  B.take(words_to_bytes(out), 32n)

# ---------------------------------------------------------------- Skein-512

def kexp512(+key: List<&2, W64>) -> List<&2, W64>:
  List.append(&2, W64, key, [fold_xor(key, W64{466688986, 2851871266})])

def subkeys512.go(fuel: Nat, +s: Nat, +k: List<&2, W64>, +t: List<&2, W64>, acc: List<&2, List<&2, W64>>) -> List<&2, List<&2, W64>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, W64>, acc)
    case 1n+f:
      +sk : List<&2, W64> = [nthw(k, Nat.mod(Nat.add(s, 0n), 9n)), nthw(k, Nat.mod(Nat.add(s, 1n), 9n)), nthw(k, Nat.mod(Nat.add(s, 2n), 9n)), nthw(k, Nat.mod(Nat.add(s, 3n), 9n)), nthw(k, Nat.mod(Nat.add(s, 4n), 9n)), add64(nthw(k, Nat.mod(Nat.add(s, 5n), 9n)), nthw(t, Nat.mod(s, 3n))), add64(nthw(k, Nat.mod(Nat.add(s, 6n), 9n)), nthw(t, Nat.mod(Nat.add(s, 1n), 3n))), add64(nthw(k, Nat.mod(Nat.add(s, 7n), 9n)), w64_nat(s))]
      subkeys512.go(f, Nat.add(s, 1n), k, t, sk <> acc)

def subkeys512(+key: List<&2, W64>, +t0: W64, +t1: W64) -> List<&2, List<&2, W64>>:
  subkeys512.go(19n, 0n, kexp512(key), [t0, t1, xor64(t0, t1)], Nil{})

def group512(+v: List<&2, W64>, +ka: List<&2, W64>, +kb: List<&2, W64>) -> List<&2, W64>:
  match v:
    case x0_0 <> x0_1 <> x0_2 <> x0_3 <> x0_4 <> x0_5 <> x0_6 <> x0_7 <> Nil{}:
      match ka:
        case a0 <> a1 <> a2 <> a3 <> a4 <> a5 <> a6 <> a7 <> Nil{}:
          match kb:
            case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> Nil{}:
              +m0_0 = add64(x0_0, x0_1)
              +m0_1 = xor64(rotl64_46(x0_1), m0_0)
              +m0_2 = add64(x0_2, x0_3)
              +m0_3 = xor64(rotl64_36(x0_3), m0_2)
              +m0_4 = add64(x0_4, x0_5)
              +m0_5 = xor64(rotl64_19(x0_5), m0_4)
              +m0_6 = add64(x0_6, x0_7)
              +m0_7 = xor64(rotl64_37(x0_7), m0_6)
              +p0_0 = m0_2
              +x1_0 = p0_0
              +p0_1 = m0_1
              +x1_1 = p0_1
              +p0_2 = m0_4
              +x1_2 = p0_2
              +p0_3 = m0_7
              +x1_3 = p0_3
              +p0_4 = m0_6
              +x1_4 = p0_4
              +p0_5 = m0_5
              +x1_5 = p0_5
              +p0_6 = m0_0
              +x1_6 = p0_6
              +p0_7 = m0_3
              +x1_7 = p0_7
              +m1_0 = add64(x1_0, x1_1)
              +m1_1 = xor64(rotl64_33(x1_1), m1_0)
              +m1_2 = add64(x1_2, x1_3)
              +m1_3 = xor64(rotl64_27(x1_3), m1_2)
              +m1_4 = add64(x1_4, x1_5)
              +m1_5 = xor64(rotl64_14(x1_5), m1_4)
              +m1_6 = add64(x1_6, x1_7)
              +m1_7 = xor64(rotl64_42(x1_7), m1_6)
              +p1_0 = m1_2
              +x2_0 = p1_0
              +p1_1 = m1_1
              +x2_1 = p1_1
              +p1_2 = m1_4
              +x2_2 = p1_2
              +p1_3 = m1_7
              +x2_3 = p1_3
              +p1_4 = m1_6
              +x2_4 = p1_4
              +p1_5 = m1_5
              +x2_5 = p1_5
              +p1_6 = m1_0
              +x2_6 = p1_6
              +p1_7 = m1_3
              +x2_7 = p1_7
              +m2_0 = add64(x2_0, x2_1)
              +m2_1 = xor64(rotl64_17(x2_1), m2_0)
              +m2_2 = add64(x2_2, x2_3)
              +m2_3 = xor64(rotl64_49(x2_3), m2_2)
              +m2_4 = add64(x2_4, x2_5)
              +m2_5 = xor64(rotl64_36(x2_5), m2_4)
              +m2_6 = add64(x2_6, x2_7)
              +m2_7 = xor64(rotl64_39(x2_7), m2_6)
              +p2_0 = m2_2
              +x3_0 = p2_0
              +p2_1 = m2_1
              +x3_1 = p2_1
              +p2_2 = m2_4
              +x3_2 = p2_2
              +p2_3 = m2_7
              +x3_3 = p2_3
              +p2_4 = m2_6
              +x3_4 = p2_4
              +p2_5 = m2_5
              +x3_5 = p2_5
              +p2_6 = m2_0
              +x3_6 = p2_6
              +p2_7 = m2_3
              +x3_7 = p2_7
              +m3_0 = add64(x3_0, x3_1)
              +m3_1 = xor64(rotl64_44(x3_1), m3_0)
              +m3_2 = add64(x3_2, x3_3)
              +m3_3 = xor64(rotl64_9(x3_3), m3_2)
              +m3_4 = add64(x3_4, x3_5)
              +m3_5 = xor64(rotl64_54(x3_5), m3_4)
              +m3_6 = add64(x3_6, x3_7)
              +m3_7 = xor64(rotl64_56(x3_7), m3_6)
              +p3_0 = m3_2
              +x4_0 = add64(p3_0, a0)
              +p3_1 = m3_1
              +x4_1 = add64(p3_1, a1)
              +p3_2 = m3_4
              +x4_2 = add64(p3_2, a2)
              +p3_3 = m3_7
              +x4_3 = add64(p3_3, a3)
              +p3_4 = m3_6
              +x4_4 = add64(p3_4, a4)
              +p3_5 = m3_5
              +x4_5 = add64(p3_5, a5)
              +p3_6 = m3_0
              +x4_6 = add64(p3_6, a6)
              +p3_7 = m3_3
              +x4_7 = add64(p3_7, a7)
              +m4_0 = add64(x4_0, x4_1)
              +m4_1 = xor64(rotl64_39(x4_1), m4_0)
              +m4_2 = add64(x4_2, x4_3)
              +m4_3 = xor64(rotl64_30(x4_3), m4_2)
              +m4_4 = add64(x4_4, x4_5)
              +m4_5 = xor64(rotl64_34(x4_5), m4_4)
              +m4_6 = add64(x4_6, x4_7)
              +m4_7 = xor64(rotl64_24(x4_7), m4_6)
              +p4_0 = m4_2
              +x5_0 = p4_0
              +p4_1 = m4_1
              +x5_1 = p4_1
              +p4_2 = m4_4
              +x5_2 = p4_2
              +p4_3 = m4_7
              +x5_3 = p4_3
              +p4_4 = m4_6
              +x5_4 = p4_4
              +p4_5 = m4_5
              +x5_5 = p4_5
              +p4_6 = m4_0
              +x5_6 = p4_6
              +p4_7 = m4_3
              +x5_7 = p4_7
              +m5_0 = add64(x5_0, x5_1)
              +m5_1 = xor64(rotl64_13(x5_1), m5_0)
              +m5_2 = add64(x5_2, x5_3)
              +m5_3 = xor64(rotl64_50(x5_3), m5_2)
              +m5_4 = add64(x5_4, x5_5)
              +m5_5 = xor64(rotl64_10(x5_5), m5_4)
              +m5_6 = add64(x5_6, x5_7)
              +m5_7 = xor64(rotl64_17(x5_7), m5_6)
              +p5_0 = m5_2
              +x6_0 = p5_0
              +p5_1 = m5_1
              +x6_1 = p5_1
              +p5_2 = m5_4
              +x6_2 = p5_2
              +p5_3 = m5_7
              +x6_3 = p5_3
              +p5_4 = m5_6
              +x6_4 = p5_4
              +p5_5 = m5_5
              +x6_5 = p5_5
              +p5_6 = m5_0
              +x6_6 = p5_6
              +p5_7 = m5_3
              +x6_7 = p5_7
              +m6_0 = add64(x6_0, x6_1)
              +m6_1 = xor64(rotl64_25(x6_1), m6_0)
              +m6_2 = add64(x6_2, x6_3)
              +m6_3 = xor64(rotl64_29(x6_3), m6_2)
              +m6_4 = add64(x6_4, x6_5)
              +m6_5 = xor64(rotl64_39(x6_5), m6_4)
              +m6_6 = add64(x6_6, x6_7)
              +m6_7 = xor64(rotl64_43(x6_7), m6_6)
              +p6_0 = m6_2
              +x7_0 = p6_0
              +p6_1 = m6_1
              +x7_1 = p6_1
              +p6_2 = m6_4
              +x7_2 = p6_2
              +p6_3 = m6_7
              +x7_3 = p6_3
              +p6_4 = m6_6
              +x7_4 = p6_4
              +p6_5 = m6_5
              +x7_5 = p6_5
              +p6_6 = m6_0
              +x7_6 = p6_6
              +p6_7 = m6_3
              +x7_7 = p6_7
              +m7_0 = add64(x7_0, x7_1)
              +m7_1 = xor64(rotl64_8(x7_1), m7_0)
              +m7_2 = add64(x7_2, x7_3)
              +m7_3 = xor64(rotl64_35(x7_3), m7_2)
              +m7_4 = add64(x7_4, x7_5)
              +m7_5 = xor64(rotl64_56(x7_5), m7_4)
              +m7_6 = add64(x7_6, x7_7)
              +m7_7 = xor64(rotl64_22(x7_7), m7_6)
              +p7_0 = m7_2
              +x8_0 = p7_0
              +p7_1 = m7_1
              +x8_1 = p7_1
              +p7_2 = m7_4
              +x8_2 = p7_2
              +p7_3 = m7_7
              +x8_3 = p7_3
              +p7_4 = m7_6
              +x8_4 = p7_4
              +p7_5 = m7_5
              +x8_5 = p7_5
              +p7_6 = m7_0
              +x8_6 = p7_6
              +p7_7 = m7_3
              +x8_7 = p7_7
              +e0 = add64(x8_0, b0)
              +e1 = add64(x8_1, b1)
              +e2 = add64(x8_2, b2)
              +e3 = add64(x8_3, b3)
              +e4 = add64(x8_4, b4)
              +e5 = add64(x8_5, b5)
              +e6 = add64(x8_6, b6)
              +e7 = add64(x8_7, b7)
              [e0, e1, e2, e3, e4, e5, e6, e7]
            case _:
              Nil{}
        case _:
          Nil{}
    case _:
      Nil{}

def inject512(+v: List<&2, W64>, +sk: List<&2, W64>) -> List<&2, W64>:
  match v:
    case x0 <> x1 <> x2 <> x3 <> x4 <> x5 <> x6 <> x7 <> Nil{}:
      match sk:
        case a0 <> a1 <> a2 <> a3 <> a4 <> a5 <> a6 <> a7 <> Nil{}:
          [add64(x0, a0), add64(x1, a1), add64(x2, a2), add64(x3, a3), add64(x4, a4), add64(x5, a5), add64(x6, a6), add64(x7, a7)]
        case _:
          Nil{}
    case _:
      Nil{}

def tf512.go(fuel: Nat, +v: List<&2, W64>, +ks: List<&2, List<&2, W64>>) -> List<&2, W64>:
  match fuel:
    case 0n:
      v
    case 1n+f:
      match ks:
        case ka <> kb <> rest:
          tf512.go(f, group512(v, ka, kb), rest)
        case _:
          v

def tf512.start(+v: List<&2, W64>, +ks: List<&2, List<&2, W64>>) -> List<&2, W64>:
  match ks:
    case sk0 <> rest:
      tf512.go(9n, inject512(v, sk0), rest)
    case _:
      v

def tf512(+key: List<&2, W64>, +t0: W64, +t1: W64, +blk: List<&2, W64>) -> List<&2, W64>:
  tf512.start(blk, subkeys512(key, t0, t1))

def words512(+bs: List<&2, U32>) -> List<&2, W64>:
  [w64_from_le(B.drop(bs, 0n)), w64_from_le(B.drop(bs, 8n)), w64_from_le(B.drop(bs, 16n)), w64_from_le(B.drop(bs, 24n)), w64_from_le(B.drop(bs, 32n)), w64_from_le(B.drop(bs, 40n)), w64_from_le(B.drop(bs, 48n)), w64_from_le(B.drop(bs, 56n))]

def ubi512.go(fuel: Nat, +i: Nat, +nb: Nat, +l: Nat, +h: List<&2, W64>, +data: List<&2, U32>, +typ: U32, +pos: W64) -> List<&2, W64>:
  match fuel:
    case 0n:
      h
    case 1n+f:
      +blk = B.take(data, 64n)
      +ws = words512(blk)
      +last = Nat.is_eq(Nat.add(i, 1n), nb)
      +pos1 = add64(pos, W64{0, 64})
      +pad = Nat.sub(Nat.mul(nb, 64n), l)
      +pos2 = pos_final(last, pos1, pad)
      +t0 = pos2
      +t1 = tweak1(typ, Nat.is_eq(i, 0n), last)
      +c = tf512(h, t0, t1, ws)
      ubi512.go(f, Nat.add(i, 1n), nb, l, xor_words(c, ws), B.drop(data, 64n), typ, pos2)

def ubi512(+g: List<&2, W64>, +msg: List<&2, U32>, +typ: U32) -> List<&2, W64>:
  +l = B.length(msg)
  +pad = Bool.pick(Nat, Nat.is_eq(l, 0n), 64n, Nat.mod(Nat.sub(64n, Nat.mod(l, 64n)), 64n))
  +m = B.append(msg, B.zeros(pad))
  ubi512.go(Nat.div(B.length(m), 64n), 0n, Nat.div(B.length(m), 64n), l, g, m, typ, W64{0, 0})

def skein512(+bs: List<&2, U32>) -> List<&2, U32>:
  +g1 = ubi512(z8, config(), 4)
  +g2 = ubi512(g1, bs, 48)
  +out = ubi512(g2, [0, 0, 0, 0, 0, 0, 0, 0], 63)
  B.take(words_to_bytes(out), 32n)

