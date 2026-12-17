# Sha512: SHA-512 (FIPS 180-4) in pure Bend. This is the single SHA-512 of
# bcrypto, consolidated from bnet_smb/sha512.bend.
#
# Bend 2 has no U64 primitive, so a 64-bit word is a Data pair of two U32
# halves (high, low).
import Base
import ../bcrypto_bytes/Bytes.bend as B

type W64 is Data:
  W64{h: U32, l: U32}

type State8 is Data:
  State8{a: W64, b: W64, c: W64, d: W64, e: W64, f: W64, g: W64, h: W64}

# ---------------------------------------------------------------- 64-bit ops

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

def and64(a: W64, b: W64) -> W64:
  match a b:
    case W64{ah, al} W64{bh, bl}:
      W64{U32.and(ah, bh), U32.and(al, bl)}

def or64(a: W64, b: W64) -> W64:
  match a b:
    case W64{ah, al} W64{bh, bl}:
      W64{U32.or(ah, bh), U32.or(al, bl)}

def xor64(a: W64, b: W64) -> W64:
  match a b:
    case W64{ah, al} W64{bh, bl}:
      W64{U32.xor(ah, bh), U32.xor(al, bl)}

def not64(a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.not(h), U32.not(l)}

def h64(w: W64) -> U32:
  match w:
    case W64{h, l}:
      h

def l64(w: W64) -> U32:
  match w:
    case W64{h, l}:
      l

# Right shift by a compile-time Nat in [0, 63].
def shr64_63(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 31n)}
    case W64{h, l} 1n+p:
      W64{0, 0}

def shr64_62(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 30n)}
    case W64{h, l} 1n+p:
      shr64_63(W64{h, l}, p)

def shr64_61(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 29n)}
    case W64{h, l} 1n+p:
      shr64_62(W64{h, l}, p)

def shr64_60(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 28n)}
    case W64{h, l} 1n+p:
      shr64_61(W64{h, l}, p)

def shr64_59(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 27n)}
    case W64{h, l} 1n+p:
      shr64_60(W64{h, l}, p)

def shr64_58(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 26n)}
    case W64{h, l} 1n+p:
      shr64_59(W64{h, l}, p)

def shr64_57(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 25n)}
    case W64{h, l} 1n+p:
      shr64_58(W64{h, l}, p)

def shr64_56(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 24n)}
    case W64{h, l} 1n+p:
      shr64_57(W64{h, l}, p)

def shr64_55(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 23n)}
    case W64{h, l} 1n+p:
      shr64_56(W64{h, l}, p)

def shr64_54(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 22n)}
    case W64{h, l} 1n+p:
      shr64_55(W64{h, l}, p)

def shr64_53(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 21n)}
    case W64{h, l} 1n+p:
      shr64_54(W64{h, l}, p)

def shr64_52(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 20n)}
    case W64{h, l} 1n+p:
      shr64_53(W64{h, l}, p)

def shr64_51(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 19n)}
    case W64{h, l} 1n+p:
      shr64_52(W64{h, l}, p)

def shr64_50(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 18n)}
    case W64{h, l} 1n+p:
      shr64_51(W64{h, l}, p)

def shr64_49(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 17n)}
    case W64{h, l} 1n+p:
      shr64_50(W64{h, l}, p)

def shr64_48(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 16n)}
    case W64{h, l} 1n+p:
      shr64_49(W64{h, l}, p)

def shr64_47(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 15n)}
    case W64{h, l} 1n+p:
      shr64_48(W64{h, l}, p)

def shr64_46(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 14n)}
    case W64{h, l} 1n+p:
      shr64_47(W64{h, l}, p)

def shr64_45(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 13n)}
    case W64{h, l} 1n+p:
      shr64_46(W64{h, l}, p)

def shr64_44(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 12n)}
    case W64{h, l} 1n+p:
      shr64_45(W64{h, l}, p)

def shr64_43(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 11n)}
    case W64{h, l} 1n+p:
      shr64_44(W64{h, l}, p)

def shr64_42(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 10n)}
    case W64{h, l} 1n+p:
      shr64_43(W64{h, l}, p)

def shr64_41(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 9n)}
    case W64{h, l} 1n+p:
      shr64_42(W64{h, l}, p)

def shr64_40(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 8n)}
    case W64{h, l} 1n+p:
      shr64_41(W64{h, l}, p)

def shr64_39(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 7n)}
    case W64{h, l} 1n+p:
      shr64_40(W64{h, l}, p)

def shr64_38(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 6n)}
    case W64{h, l} 1n+p:
      shr64_39(W64{h, l}, p)

def shr64_37(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 5n)}
    case W64{h, l} 1n+p:
      shr64_38(W64{h, l}, p)

def shr64_36(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 4n)}
    case W64{h, l} 1n+p:
      shr64_37(W64{h, l}, p)

def shr64_35(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 3n)}
    case W64{h, l} 1n+p:
      shr64_36(W64{h, l}, p)

def shr64_34(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 2n)}
    case W64{h, l} 1n+p:
      shr64_35(W64{h, l}, p)

def shr64_33(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, U32.shrn(h, 1n)}
    case W64{h, l} 1n+p:
      shr64_34(W64{h, l}, p)

def shr64_32(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{0, h}
    case W64{h, l} 1n+p:
      shr64_33(W64{h, l}, p)

def shr64_31(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 31n), U32.or(U32.shln(U32.and(h, 2147483647), 1n), U32.shrn(l, 31n))}
    case W64{h, l} 1n+p:
      shr64_32(W64{h, l}, p)

def shr64_30(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 30n), U32.or(U32.shln(U32.and(h, 1073741823), 2n), U32.shrn(l, 30n))}
    case W64{h, l} 1n+p:
      shr64_31(W64{h, l}, p)

def shr64_29(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 29n), U32.or(U32.shln(U32.and(h, 536870911), 3n), U32.shrn(l, 29n))}
    case W64{h, l} 1n+p:
      shr64_30(W64{h, l}, p)

def shr64_28(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 28n), U32.or(U32.shln(U32.and(h, 268435455), 4n), U32.shrn(l, 28n))}
    case W64{h, l} 1n+p:
      shr64_29(W64{h, l}, p)

def shr64_27(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 27n), U32.or(U32.shln(U32.and(h, 134217727), 5n), U32.shrn(l, 27n))}
    case W64{h, l} 1n+p:
      shr64_28(W64{h, l}, p)

def shr64_26(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 26n), U32.or(U32.shln(U32.and(h, 67108863), 6n), U32.shrn(l, 26n))}
    case W64{h, l} 1n+p:
      shr64_27(W64{h, l}, p)

def shr64_25(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 25n), U32.or(U32.shln(U32.and(h, 33554431), 7n), U32.shrn(l, 25n))}
    case W64{h, l} 1n+p:
      shr64_26(W64{h, l}, p)

def shr64_24(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 24n), U32.or(U32.shln(U32.and(h, 16777215), 8n), U32.shrn(l, 24n))}
    case W64{h, l} 1n+p:
      shr64_25(W64{h, l}, p)

def shr64_23(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 23n), U32.or(U32.shln(U32.and(h, 8388607), 9n), U32.shrn(l, 23n))}
    case W64{h, l} 1n+p:
      shr64_24(W64{h, l}, p)

def shr64_22(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 22n), U32.or(U32.shln(U32.and(h, 4194303), 10n), U32.shrn(l, 22n))}
    case W64{h, l} 1n+p:
      shr64_23(W64{h, l}, p)

def shr64_21(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 21n), U32.or(U32.shln(U32.and(h, 2097151), 11n), U32.shrn(l, 21n))}
    case W64{h, l} 1n+p:
      shr64_22(W64{h, l}, p)

def shr64_20(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 20n), U32.or(U32.shln(U32.and(h, 1048575), 12n), U32.shrn(l, 20n))}
    case W64{h, l} 1n+p:
      shr64_21(W64{h, l}, p)

def shr64_19(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 19n), U32.or(U32.shln(U32.and(h, 524287), 13n), U32.shrn(l, 19n))}
    case W64{h, l} 1n+p:
      shr64_20(W64{h, l}, p)

def shr64_18(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 18n), U32.or(U32.shln(U32.and(h, 262143), 14n), U32.shrn(l, 18n))}
    case W64{h, l} 1n+p:
      shr64_19(W64{h, l}, p)

def shr64_17(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 17n), U32.or(U32.shln(U32.and(h, 131071), 15n), U32.shrn(l, 17n))}
    case W64{h, l} 1n+p:
      shr64_18(W64{h, l}, p)

def shr64_16(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 16n), U32.or(U32.shln(U32.and(h, 65535), 16n), U32.shrn(l, 16n))}
    case W64{h, l} 1n+p:
      shr64_17(W64{h, l}, p)

def shr64_15(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 15n), U32.or(U32.shln(U32.and(h, 32767), 17n), U32.shrn(l, 15n))}
    case W64{h, l} 1n+p:
      shr64_16(W64{h, l}, p)

def shr64_14(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 14n), U32.or(U32.shln(U32.and(h, 16383), 18n), U32.shrn(l, 14n))}
    case W64{h, l} 1n+p:
      shr64_15(W64{h, l}, p)

def shr64_13(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 13n), U32.or(U32.shln(U32.and(h, 8191), 19n), U32.shrn(l, 13n))}
    case W64{h, l} 1n+p:
      shr64_14(W64{h, l}, p)

def shr64_12(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 12n), U32.or(U32.shln(U32.and(h, 4095), 20n), U32.shrn(l, 12n))}
    case W64{h, l} 1n+p:
      shr64_13(W64{h, l}, p)

def shr64_11(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 11n), U32.or(U32.shln(U32.and(h, 2047), 21n), U32.shrn(l, 11n))}
    case W64{h, l} 1n+p:
      shr64_12(W64{h, l}, p)

def shr64_10(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 10n), U32.or(U32.shln(U32.and(h, 1023), 22n), U32.shrn(l, 10n))}
    case W64{h, l} 1n+p:
      shr64_11(W64{h, l}, p)

def shr64_9(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 9n), U32.or(U32.shln(U32.and(h, 511), 23n), U32.shrn(l, 9n))}
    case W64{h, l} 1n+p:
      shr64_10(W64{h, l}, p)

def shr64_8(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 8n), U32.or(U32.shln(U32.and(h, 255), 24n), U32.shrn(l, 8n))}
    case W64{h, l} 1n+p:
      shr64_9(W64{h, l}, p)

def shr64_7(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 7n), U32.or(U32.shln(U32.and(h, 127), 25n), U32.shrn(l, 7n))}
    case W64{h, l} 1n+p:
      shr64_8(W64{h, l}, p)

def shr64_6(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 6n), U32.or(U32.shln(U32.and(h, 63), 26n), U32.shrn(l, 6n))}
    case W64{h, l} 1n+p:
      shr64_7(W64{h, l}, p)

def shr64_5(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 5n), U32.or(U32.shln(U32.and(h, 31), 27n), U32.shrn(l, 5n))}
    case W64{h, l} 1n+p:
      shr64_6(W64{h, l}, p)

def shr64_4(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 4n), U32.or(U32.shln(U32.and(h, 15), 28n), U32.shrn(l, 4n))}
    case W64{h, l} 1n+p:
      shr64_5(W64{h, l}, p)

def shr64_3(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 3n), U32.or(U32.shln(U32.and(h, 7), 29n), U32.shrn(l, 3n))}
    case W64{h, l} 1n+p:
      shr64_4(W64{h, l}, p)

def shr64_2(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 2n), U32.or(U32.shln(U32.and(h, 3), 30n), U32.shrn(l, 2n))}
    case W64{h, l} 1n+p:
      shr64_3(W64{h, l}, p)

def shr64_1(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shrn(h, 1n), U32.or(U32.shln(U32.and(h, 1), 31n), U32.shrn(l, 1n))}
    case W64{h, l} 1n+p:
      shr64_2(W64{h, l}, p)

def shr64_0(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      a
    case W64{h, l} 1n+p:
      shr64_1(W64{h, l}, p)

def shl64_63(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 31n), 0}
    case W64{h, l} 1n+p:
      W64{0, 0}

def shl64_62(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 30n), 0}
    case W64{h, l} 1n+p:
      shl64_63(W64{h, l}, p)

def shl64_61(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 29n), 0}
    case W64{h, l} 1n+p:
      shl64_62(W64{h, l}, p)

def shl64_60(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 28n), 0}
    case W64{h, l} 1n+p:
      shl64_61(W64{h, l}, p)

def shl64_59(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 27n), 0}
    case W64{h, l} 1n+p:
      shl64_60(W64{h, l}, p)

def shl64_58(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 26n), 0}
    case W64{h, l} 1n+p:
      shl64_59(W64{h, l}, p)

def shl64_57(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 25n), 0}
    case W64{h, l} 1n+p:
      shl64_58(W64{h, l}, p)

def shl64_56(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 24n), 0}
    case W64{h, l} 1n+p:
      shl64_57(W64{h, l}, p)

def shl64_55(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 23n), 0}
    case W64{h, l} 1n+p:
      shl64_56(W64{h, l}, p)

def shl64_54(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 22n), 0}
    case W64{h, l} 1n+p:
      shl64_55(W64{h, l}, p)

def shl64_53(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 21n), 0}
    case W64{h, l} 1n+p:
      shl64_54(W64{h, l}, p)

def shl64_52(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 20n), 0}
    case W64{h, l} 1n+p:
      shl64_53(W64{h, l}, p)

def shl64_51(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 19n), 0}
    case W64{h, l} 1n+p:
      shl64_52(W64{h, l}, p)

def shl64_50(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 18n), 0}
    case W64{h, l} 1n+p:
      shl64_51(W64{h, l}, p)

def shl64_49(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 17n), 0}
    case W64{h, l} 1n+p:
      shl64_50(W64{h, l}, p)

def shl64_48(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 16n), 0}
    case W64{h, l} 1n+p:
      shl64_49(W64{h, l}, p)

def shl64_47(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 15n), 0}
    case W64{h, l} 1n+p:
      shl64_48(W64{h, l}, p)

def shl64_46(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 14n), 0}
    case W64{h, l} 1n+p:
      shl64_47(W64{h, l}, p)

def shl64_45(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 13n), 0}
    case W64{h, l} 1n+p:
      shl64_46(W64{h, l}, p)

def shl64_44(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 12n), 0}
    case W64{h, l} 1n+p:
      shl64_45(W64{h, l}, p)

def shl64_43(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 11n), 0}
    case W64{h, l} 1n+p:
      shl64_44(W64{h, l}, p)

def shl64_42(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 10n), 0}
    case W64{h, l} 1n+p:
      shl64_43(W64{h, l}, p)

def shl64_41(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 9n), 0}
    case W64{h, l} 1n+p:
      shl64_42(W64{h, l}, p)

def shl64_40(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 8n), 0}
    case W64{h, l} 1n+p:
      shl64_41(W64{h, l}, p)

def shl64_39(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 7n), 0}
    case W64{h, l} 1n+p:
      shl64_40(W64{h, l}, p)

def shl64_38(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 6n), 0}
    case W64{h, l} 1n+p:
      shl64_39(W64{h, l}, p)

def shl64_37(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 5n), 0}
    case W64{h, l} 1n+p:
      shl64_38(W64{h, l}, p)

def shl64_36(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 4n), 0}
    case W64{h, l} 1n+p:
      shl64_37(W64{h, l}, p)

def shl64_35(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 3n), 0}
    case W64{h, l} 1n+p:
      shl64_36(W64{h, l}, p)

def shl64_34(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 2n), 0}
    case W64{h, l} 1n+p:
      shl64_35(W64{h, l}, p)

def shl64_33(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.shln(l, 1n), 0}
    case W64{h, l} 1n+p:
      shl64_34(W64{h, l}, p)

def shl64_32(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{l, 0}
    case W64{h, l} 1n+p:
      shl64_33(W64{h, l}, p)

def shl64_31(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 31n), U32.shrn(l, 1n)), U32.shln(l, 31n)}
    case W64{h, l} 1n+p:
      shl64_32(W64{h, l}, p)

def shl64_30(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 30n), U32.shrn(l, 2n)), U32.shln(l, 30n)}
    case W64{h, l} 1n+p:
      shl64_31(W64{h, l}, p)

def shl64_29(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 29n), U32.shrn(l, 3n)), U32.shln(l, 29n)}
    case W64{h, l} 1n+p:
      shl64_30(W64{h, l}, p)

def shl64_28(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 28n), U32.shrn(l, 4n)), U32.shln(l, 28n)}
    case W64{h, l} 1n+p:
      shl64_29(W64{h, l}, p)

def shl64_27(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 27n), U32.shrn(l, 5n)), U32.shln(l, 27n)}
    case W64{h, l} 1n+p:
      shl64_28(W64{h, l}, p)

def shl64_26(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 26n), U32.shrn(l, 6n)), U32.shln(l, 26n)}
    case W64{h, l} 1n+p:
      shl64_27(W64{h, l}, p)

def shl64_25(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 25n), U32.shrn(l, 7n)), U32.shln(l, 25n)}
    case W64{h, l} 1n+p:
      shl64_26(W64{h, l}, p)

def shl64_24(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 24n), U32.shrn(l, 8n)), U32.shln(l, 24n)}
    case W64{h, l} 1n+p:
      shl64_25(W64{h, l}, p)

def shl64_23(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 23n), U32.shrn(l, 9n)), U32.shln(l, 23n)}
    case W64{h, l} 1n+p:
      shl64_24(W64{h, l}, p)

def shl64_22(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 22n), U32.shrn(l, 10n)), U32.shln(l, 22n)}
    case W64{h, l} 1n+p:
      shl64_23(W64{h, l}, p)

def shl64_21(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 21n), U32.shrn(l, 11n)), U32.shln(l, 21n)}
    case W64{h, l} 1n+p:
      shl64_22(W64{h, l}, p)

def shl64_20(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 20n), U32.shrn(l, 12n)), U32.shln(l, 20n)}
    case W64{h, l} 1n+p:
      shl64_21(W64{h, l}, p)

def shl64_19(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 19n), U32.shrn(l, 13n)), U32.shln(l, 19n)}
    case W64{h, l} 1n+p:
      shl64_20(W64{h, l}, p)

def shl64_18(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 18n), U32.shrn(l, 14n)), U32.shln(l, 18n)}
    case W64{h, l} 1n+p:
      shl64_19(W64{h, l}, p)

def shl64_17(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 17n), U32.shrn(l, 15n)), U32.shln(l, 17n)}
    case W64{h, l} 1n+p:
      shl64_18(W64{h, l}, p)

def shl64_16(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 16n), U32.shrn(l, 16n)), U32.shln(l, 16n)}
    case W64{h, l} 1n+p:
      shl64_17(W64{h, l}, p)

def shl64_15(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 15n), U32.shrn(l, 17n)), U32.shln(l, 15n)}
    case W64{h, l} 1n+p:
      shl64_16(W64{h, l}, p)

def shl64_14(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 14n), U32.shrn(l, 18n)), U32.shln(l, 14n)}
    case W64{h, l} 1n+p:
      shl64_15(W64{h, l}, p)

def shl64_13(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 13n), U32.shrn(l, 19n)), U32.shln(l, 13n)}
    case W64{h, l} 1n+p:
      shl64_14(W64{h, l}, p)

def shl64_12(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 12n), U32.shrn(l, 20n)), U32.shln(l, 12n)}
    case W64{h, l} 1n+p:
      shl64_13(W64{h, l}, p)

def shl64_11(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 11n), U32.shrn(l, 21n)), U32.shln(l, 11n)}
    case W64{h, l} 1n+p:
      shl64_12(W64{h, l}, p)

def shl64_10(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 10n), U32.shrn(l, 22n)), U32.shln(l, 10n)}
    case W64{h, l} 1n+p:
      shl64_11(W64{h, l}, p)

def shl64_9(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 9n), U32.shrn(l, 23n)), U32.shln(l, 9n)}
    case W64{h, l} 1n+p:
      shl64_10(W64{h, l}, p)

def shl64_8(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 8n), U32.shrn(l, 24n)), U32.shln(l, 8n)}
    case W64{h, l} 1n+p:
      shl64_9(W64{h, l}, p)

def shl64_7(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 7n), U32.shrn(l, 25n)), U32.shln(l, 7n)}
    case W64{h, l} 1n+p:
      shl64_8(W64{h, l}, p)

def shl64_6(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 6n), U32.shrn(l, 26n)), U32.shln(l, 6n)}
    case W64{h, l} 1n+p:
      shl64_7(W64{h, l}, p)

def shl64_5(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 5n), U32.shrn(l, 27n)), U32.shln(l, 5n)}
    case W64{h, l} 1n+p:
      shl64_6(W64{h, l}, p)

def shl64_4(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 4n), U32.shrn(l, 28n)), U32.shln(l, 4n)}
    case W64{h, l} 1n+p:
      shl64_5(W64{h, l}, p)

def shl64_3(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 3n), U32.shrn(l, 29n)), U32.shln(l, 3n)}
    case W64{h, l} 1n+p:
      shl64_4(W64{h, l}, p)

def shl64_2(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 2n), U32.shrn(l, 30n)), U32.shln(l, 2n)}
    case W64{h, l} 1n+p:
      shl64_3(W64{h, l}, p)

def shl64_1(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      W64{U32.or(U32.shln(h, 1n), U32.shrn(l, 31n)), U32.shln(l, 1n)}
    case W64{h, l} 1n+p:
      shl64_2(W64{h, l}, p)

def shl64_0(+a: W64, n: Nat) -> W64:
  match a n:
    case W64{+h, +l} 0n:
      a
    case W64{h, l} 1n+p:
      shl64_1(W64{h, l}, p)

def shr64(a: W64, n: Nat) -> W64:
  shr64_0(a, n)

def shl64(a: W64, n: Nat) -> W64:
  shl64_0(a, n)

def rotr64(+a: W64, +n: Nat) -> W64:
  or64(shr64(a, n), shl64(a, Nat.sub(64n, n)))

def rotl64(+a: W64, +n: Nat) -> W64:
  or64(shl64(a, n), shr64(a, Nat.sub(64n, n)))

# ---------------------------------------------------------------- SHA-512 core

def h0() -> State8:
  State8{W64{1779033703, 4089235720}, W64{3144134277, 2227873595}, W64{1013904242, 4271175723}, W64{2773480762, 1595750129}, W64{1359893119, 2917565137}, W64{2600822924, 725511199}, W64{528734635, 4215389547}, W64{1541459225, 327033209}}

def h0_224() -> State8:
  State8{W64{2352822216, 424955298}, W64{1944164710, 2312950998}, W64{502970286, 855612546}, W64{1738396948, 1479516111}, W64{258812777, 2077511080}, W64{2011393907, 79989058}, W64{1067287976, 1780299464}, W64{286451373, 2446758561}}

def h0_256() -> State8:
  State8{W64{573645204, 4230739756}, W64{2673172387, 3360449730}, W64{596883563, 1867755857}, W64{2520282905, 1497426621}, W64{2519219938, 2827943907}, W64{3193839141, 1401305490}, W64{721525244, 746961066}, W64{246885852, 2177182882}}

def h0_384() -> State8:
  State8{W64{3418070365, 3238371032}, W64{1654270250, 914150663}, W64{2438529370, 812702999}, W64{355462360, 4144912697}, W64{1731405415, 4290775857}, W64{2394180231, 1750603025}, W64{3675008525, 1694076839}, W64{1203062813, 3204075428}}

def k512() -> List<&2, W64>:
  [W64{1116352408, 3609767458}, W64{1899447441, 602891725}, W64{3049323471, 3964484399}, W64{3921009573, 2173295548}, W64{961987163, 4081628472}, W64{1508970993, 3053834265}, W64{2453635748, 2937671579}, W64{2870763221, 3664609560}, W64{3624381080, 2734883394}, W64{310598401, 1164996542}, W64{607225278, 1323610764}, W64{1426881987, 3590304994}, W64{1925078388, 4068182383}, W64{2162078206, 991336113}, W64{2614888103, 633803317}, W64{3248222580, 3479774868}, W64{3835390401, 2666613458}, W64{4022224774, 944711139}, W64{264347078, 2341262773}, W64{604807628, 2007800933}, W64{770255983, 1495990901}, W64{1249150122, 1856431235}, W64{1555081692, 3175218132}, W64{1996064986, 2198950837}, W64{2554220882, 3999719339}, W64{2821834349, 766784016}, W64{2952996808, 2566594879}, W64{3210313671, 3203337956}, W64{3336571891, 1034457026}, W64{3584528711, 2466948901}, W64{113926993, 3758326383}, W64{338241895, 168717936}, W64{666307205, 1188179964}, W64{773529912, 1546045734}, W64{1294757372, 1522805485}, W64{1396182291, 2643833823}, W64{1695183700, 2343527390}, W64{1986661051, 1014477480}, W64{2177026350, 1206759142}, W64{2456956037, 344077627}, W64{2730485921, 1290863460}, W64{2820302411, 3158454273}, W64{3259730800, 3505952657}, W64{3345764771, 106217008}, W64{3516065817, 3606008344}, W64{3600352804, 1432725776}, W64{4094571909, 1467031594}, W64{275423344, 851169720}, W64{430227734, 3100823752}, W64{506948616, 1363258195}, W64{659060556, 3750685593}, W64{883997877, 3785050280}, W64{958139571, 3318307427}, W64{1322822218, 3812723403}, W64{1537002063, 2003034995}, W64{1747873779, 3602036899}, W64{1955562222, 1575990012}, W64{2024104815, 1125592928}, W64{2227730452, 2716904306}, W64{2361852424, 442776044}, W64{2428436474, 593698344}, W64{2756734187, 3733110249}, W64{3204031479, 2999351573}, W64{3329325298, 3815920427}, W64{3391569614, 3928383900}, W64{3515267271, 566280711}, W64{3940187606, 3454069534}, W64{4118630271, 4000239992}, W64{116418474, 1914138554}, W64{174292421, 2731055270}, W64{289380356, 3203993006}, W64{460393269, 320620315}, W64{685471733, 587496836}, W64{852142971, 1086792851}, W64{1017036298, 365543100}, W64{1126000580, 2618297676}, W64{1288033470, 3409855158}, W64{1501505948, 4234509866}, W64{1607167915, 987167468}, W64{1816402316, 1246189591}]

def word_at(+blk: List<&2, U32>, +i: Nat) -> W64:
  W64{B.u32be_at(blk, i), B.u32be_at(blk, Nat.add(i, 4n))}

def words_at(fuel: Nat, +i: Nat, +blk: List<&2, U32>, acc: List<&2, W64>) -> List<&2, W64>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      words_at(f, Nat.add(i, 8n), blk, List.append(&2, W64, acc, [word_at(blk, i)]))

def big_sigma0(+x: W64) -> W64:
  xor64(xor64(rotr64(x, 28n), rotr64(x, 34n)), rotr64(x, 39n))

def big_sigma1(+x: W64) -> W64:
  xor64(xor64(rotr64(x, 14n), rotr64(x, 18n)), rotr64(x, 41n))

def small_sigma0(+x: W64) -> W64:
  xor64(xor64(rotr64(x, 1n), rotr64(x, 8n)), shr64(x, 7n))

def small_sigma1(+x: W64) -> W64:
  xor64(xor64(rotr64(x, 19n), rotr64(x, 61n)), shr64(x, 6n))

def choose(+e: W64, +f: W64, +g: W64) -> W64:
  xor64(and64(e, f), and64(not64(e), g))

def majority(+a: W64, +b: W64, +c: W64) -> W64:
  xor64(xor64(and64(a, b), and64(a, c)), and64(b, c))

def nth64(xs: List<&2, W64>, i: Nat) -> W64:
  match xs:
    case x <> t:
      match i:
        case 0n:
          x
        case 1n+p:
          nth64(t, p)
    case Nil{}:
      W64{0, 0}

def sched(fuel: Nat, +i: Nat, +ws: List<&2, W64>) -> List<&2, W64>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +w2 = nth64(ws, Nat.sub(i, 2n))
      +w7 = nth64(ws, Nat.sub(i, 7n))
      +w15 = nth64(ws, Nat.sub(i, 15n))
      +w16 = nth64(ws, Nat.sub(i, 16n))
      +w = add64(add64(add64(small_sigma1(w2), w7), small_sigma0(w15)), w16)
      sched(f, Nat.add(i, 1n), List.append(&2, W64, ws, [w]))

def block_words(+blk: List<&2, U32>) -> List<&2, W64>:
  sched(64n, 16n, words_at(16n, 0n, blk, Nil{}))

def round(fuel: Nat, +i: Nat, +a: W64, +b: W64, +c: W64, +d: W64, +e: W64, +f: W64, +g: W64, h: W64, +ws: List<&2, W64>, +ks: List<&2, W64>) -> State8:
  match fuel:
    case 0n:
      State8{a, b, c, d, e, f, g, h}
    case 1n+f2:
      +t1 = add64(add64(add64(add64(h, big_sigma1(e)), choose(e, f, g)), nth64(ks, i)), nth64(ws, i))
      +t2 = add64(big_sigma0(a), majority(a, b, c))
      round(f2, Nat.add(i, 1n), add64(t1, t2), a, b, c, add64(d, t1), e, f, g, ws, ks)

def add_state(m: State8, +a: W64, +b: W64, +c: W64, +d: W64, +e: W64, +f: W64, +g: W64, +h: W64) -> State8:
  match m:
    case State8{a2, b2, c2, d2, e2, f2, g2, h2}:
      State8{add64(a, a2), add64(b, b2), add64(c, c2), add64(d, d2), add64(e, e2), add64(f, f2), add64(g, g2), add64(h, h2)}

def compress(m: State8, +blk: List<&2, U32>) -> State8:
  match m:
    case State8{+a, +b, +c, +d, +e, +f, +g, +h}:
      add_state(round(80n, 0n, a, b, c, d, e, f, g, h, block_words(blk), k512()), a, b, c, d, e, f, g, h)

# ---------------------------------------------------------------- padding/IO

def len64be_bytes(n: Nat) -> List<&2, U32>:
  +lo : U32 = U32.from_nat(Nat.mul(n, 8n))
  B.concat([B.u32_be(0), B.u32_be(lo)])

def pad512b(+bs: List<&2, U32>) -> List<&2, U32>:
  +n = List.length(&2, U32, bs)
  +rem = Nat.mod(Nat.add(n, 1n), 128n)
  +k = Bool.pick(Nat, Nat.is_le(rem, 112n), Nat.sub(112n, rem), Nat.sub(240n, rem))
  +tail = B.concat([[128], List.replicate(U32, k, 0), List.replicate(U32, 8n, 0), len64be_bytes(n)])
  B.concat([bs, tail])

def take128(bs: List<&2, U32>, fuel: Nat, acc: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match bs fuel:
    case Nil{} n:
      (List.reverse(&2, U32, acc), Nil{})
    case (b <> t) 0n:
      (List.reverse(&2, U32, acc), b <> t)
    case (b <> t) 1n+f:
      take128(t, f, b <> acc)

def fst_pair(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (a, b) = p
  a

def snd_pair(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (a, b) = p
  b

def blocks128_fuel(fuel: Nat, +bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      fst_pair(take128(bs, 128n, Nil{})) <> blocks128_fuel(f, snd_pair(take128(bs, 128n, Nil{})))

def blocks128(+bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  +n = List.length(&2, U32, bs)
  blocks128_fuel(Nat.div(n, 128n), bs)

def fold_blocks(fuel: Nat, xss: List<&2, List<&2, U32>>, m: State8) -> State8:
  match fuel:
    case 0n:
      m
    case 1n+f:
      match xss:
        case Nil{}:
          m
        case blk <> t:
          fold_blocks(f, t, compress(m, blk))

def be64(x: W64) -> List<&2, U32>:
  match x:
    case W64{h, l}:
      B.append(B.u32_be(h), B.u32_be(l))

def fin(m: State8) -> List<&2, U32>:
  match m:
    case State8{a, b, c, d, e, f, g, h}:
      B.concat([be64(a), be64(b), be64(c), be64(d), be64(e), be64(f), be64(g), be64(h)])

def sha512(bs: List<&2, U32>) -> List<&2, U32>:
  +xss = blocks128(pad512b(bs))
  fin(fold_blocks(List.length(&2, List<&2, U32>, xss), xss, h0()))

def sha512_224(bs: List<&2, U32>) -> List<&2, U32>:
  +xss = blocks128(pad512b(bs))
  B.take(fin(fold_blocks(List.length(&2, List<&2, U32>, xss), xss, h0_224())), 28n)

def sha512_256(bs: List<&2, U32>) -> List<&2, U32>:
  +xss = blocks128(pad512b(bs))
  B.take(fin(fold_blocks(List.length(&2, List<&2, U32>, xss), xss, h0_256())), 32n)

def sha384(bs: List<&2, U32>) -> List<&2, U32>:
  +xss = blocks128(pad512b(bs))
  B.take(fin(fold_blocks(List.length(&2, List<&2, U32>, xss), xss, h0_384())), 48n)

# HMAC-SHA512 (128-byte block).
def key_block(+key: List<&2, U32>) -> List<&2, U32>:
  +kb = Bool.pick(List<&2, U32>, Nat.is_lt(B.length(key), 129n), key, sha512(key))
  B.append(kb, B.zeros(Nat.sub(128n, B.length(kb))))

def hmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +kb = key_block(key)
  +inner = sha512(B.append(B.xor(kb, B.repeat_byte(54, 128n)), msg))
  sha512(B.append(B.xor(kb, B.repeat_byte(92, 128n)), inner))
