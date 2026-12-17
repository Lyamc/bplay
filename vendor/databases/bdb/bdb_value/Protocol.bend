import Base

def bool_text(b: Bool) -> String:
  Bool.pick(String, b, "t", "f")


# bdb_value: the SQL value algebra used by every other bdb package.
# INTEGER is a two's-complement U32, REAL is IEEE-754 F32, TEXT is a Bend
# string, BLOB is a list of octets, and NULL has no payload. Values are
# Data, so a whole database snapshot can be copied for a transaction.

type SqlValue is Data:
  Null{}
  Bool{v: Bool}
  Int{v: U32}
  Real{v: F32}
  Int64{hi: U32, lo: U32}
  Real64{hi: U32, lo: U32}
  Str{v: String}
  Blob{v: List<&2, U32>}

# Constructors and predicates.

def null_value() -> SqlValue:
  Null{}

def int_value(v: U32) -> SqlValue:
  Int{v}

def real_value(v: F32) -> SqlValue:
  Real{v}

def int64_value(hi: U32, lo: U32) -> SqlValue:
  Int64{hi, lo}

def real64_value(hi: U32, lo: U32) -> SqlValue:
  Real64{hi, lo}

def text_value(v: String) -> SqlValue:
  Str{v}

def blob_value(v: List<&2, U32>) -> SqlValue:
  Blob{v}

def is_null(v: SqlValue) -> Bool:
  match v:
    case Null{}:
      True{}
    case _:
      False{}

def is_number(v: SqlValue) -> Bool:
  match v:
    case Int{_}:
      True{}
    case Real{_}:
      True{}
    case Int64{_, _}:
      True{}
    case Real64{_, _}:
      True{}
    case _:
      False{}

def is_text(v: SqlValue) -> Bool:
  match v:
    case Str{_}:
      True{}
    case _:
      False{}

def rank(v: SqlValue) -> U32:
  match v:
    case Null{}:
      0
    case Bool{_}:
      1
    case Int{_}:
      1
    case Real{_}:
      1
    case Int64{_, _}:
      1
    case Real64{_, _}:
      1
    case Str{_}:
      2
    case Blob{_}:
      3

# Sign of a two's-complement integer: 1 for negative, 0 otherwise.

def isIntNeg(v: U32) -> Bool:
  U32.is_eq(U32.shrn(v, 31n), 1)

def negate_int(v: U32) -> U32:
  (0 - v : U32)

def abs_neg(v: U32, neg: Bool) -> U32:
  match neg:
    case True{}:
      negate_int(v)
    case False{}:
      v

def signed_abs(+v: U32) -> U32:
  abs_neg(v, isIntNeg(v))

def int_sign_choose(v: U32, neg: Bool) -> String:
  match neg:
    case True{}:
      "-" ++ U32.show(negate_int(v))
    case False{}:
      U32.show(v)

def int_show(+v: U32) -> String:
  int_sign_choose(v, isIntNeg(v))

def float_sign_choose(v: U32, neg: Bool) -> F32:
  match neg:
    case True{}:
      F32.neg(F32.from_nat(U32.to_nat(negate_int(v))))
    case False{}:
      F32.from_nat(U32.to_nat(v))

def int_to_f32(+v: U32) -> F32:
  float_sign_choose(v, isIntNeg(v))

def blob_len(xs: List<&2, U32>) -> U32:
  match xs:
    case Nil{}:
      0
    case _ <> t:
      U32.add(1, blob_len(t))

def quote_char_choose(c: Char, same: Bool) -> String:
  match same:
    case True{}:
      "''"
    case False{}:
      SCon{c, SNil{}}

def quote_char(+c: Char) -> String:
  quote_char_choose(c, Char.is_eq(c, '\''))

def escape_go(s: String, acc: String) -> String:
  match s:
    case SNil{}:
      String.reverse(acc)
    case SCon{c, t}:
      escape_go(t, String.append(quote_char(c), acc))

def escape_text(s: String) -> String:
  escape_go(s, SNil{})

def hex_digit_choose(n: U32, small: Bool) -> Char:
  match small:
    case True{}:
      Char.from_u32(U32.add(n, 48))
    case False{}:
      Char.from_u32(U32.add(n, 87))

def hex_digit(+n: U32) -> Char:
  hex_digit_choose(n, U32.is_lt(n, 10))

def hex_byte(+n: U32) -> String:
  SCon{hex_digit(U32.shrn(n, 4n)), SCon{hex_digit(U32.and(n, 15)), SNil{}}}

def hex8(+v: U32) -> String:
  hex_byte(U32.and(U32.shrn(v, 24n), 255)) ++ hex_byte(U32.and(U32.shrn(v, 16n), 255)) ++ hex_byte(U32.and(U32.shrn(v, 8n), 255)) ++ hex_byte(U32.and(v, 255))

def f64_label(+hi: U32, +lo: U32) -> String:
  "D" ++ hex8(hi) ++ hex8(lo)

def hex_bytes(xs: List<&2, U32>) -> String:
  match xs:
    case Nil{}:
      SNil{}
    case h <> t:
      String.append(hex_byte(U32.and(h, 255)), hex_bytes(t))

# SQL display form. Text is printed unquoted, as a client would show a cell.

def digit_char(v: U32) -> Char:
  Char.from_u32(U32.add(48, U32.mod(v, 10)))

def digits_zero_choose(+acc: String, empty: Bool) -> String:
  match empty:
    case True{}:
      "0"
    case False{}:
      acc

def digits_of_nat_fin(+acc: String) -> String:
  digits_zero_choose(acc, String.is_empty(acc))

def digits_of_u32(fuel: Nat, +v: U32, acc: String, zero: Bool) -> String:
  match fuel:
    case 0n:
      digits_of_nat_fin(acc)
    case 1n+f:
      match zero:
        case True{}:
          digits_of_nat_fin(acc)
        case False{}:
          +dv = U32.div(v, 10)
          digits_of_u32(f, dv, String.append(SCon{digit_char(v), SNil{}}, acc), U32.is_zero(dv))

def digits_of_nat(n: Nat) -> String:
  +v = U32.from_nat(n)
  digits_of_u32(10n, v, SNil{}, U32.is_zero(v))
def u64_hi(p: U32 & U32) -> U32:
  (h, l) = p
  h

def u64_lo(p: U32 & U32) -> U32:
  (h, l) = p
  l

def cmp_u64_fin(lo1: U32, lo2: U32, c: Cmp) -> Cmp:
  match c:
    case EQ{}:
      U32.cmp(lo1, lo2)
    case other:
      other

def cmp_u64(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> Cmp:
  cmp_u64_fin(lo1, lo2, U32.cmp(hi1, hi2))

def i64_cmp_sign(n1: Bool, n2: Bool, h1: U32, l1: U32, h2: U32, l2: U32) -> Cmp:
  match n1 n2:
    case True{} False{}:
      LT{}
    case False{} True{}:
      GT{}
    case True{} True{}:
      cmp_u64(h2, l2, h1, l1)
    case False{} False{}:
      cmp_u64(h1, l1, h2, l2)

def pick_nat(a: Nat, b: Nat, cond: Bool) -> Nat:
  match cond:
    case True{}:
      a
    case False{}:
      b

def pick_u32(a: U32, b: U32, cond: Bool) -> U32:
  match cond:
    case True{}:
      b
    case False{}:
      a

def u64_add(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  +newlo = U32.add(lo1, lo2)
  +carry = U32.is_lt(newlo, lo1)
  (U32.add(U32.add(hi1, hi2), pick_u32(0, 1, carry)), newlo)

def u64_sub(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  +newlo = U32.sub(lo1, lo2)
  +borrow = U32.is_lt(lo1, lo2)
  (U32.sub(U32.sub(hi1, hi2), pick_u32(0, 1, borrow)), newlo)

def u64_neg(+hi: U32, +lo: U32) -> U32 & U32:
  +nlo = (0 - lo : U32)
  +nonzero = Bool.not(U32.is_zero(lo))
  ((U32.sub((0 - hi : U32), pick_u32(0, 1, nonzero))), nlo)

def u64_mul(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  +a1 = U32.shrn(lo1, 16n)
  +a0 = U32.and(lo1, 65535)
  +b1 = U32.shrn(lo2, 16n)
  +b0 = U32.and(lo2, 65535)
  +p0 = U32.mul(a0, b0)
  +p1 = U32.mul(a0, b1)
  +p2 = U32.mul(a1, b0)
  +p3 = U32.mul(a1, b1)
  +mid = U32.add(U32.add(U32.shrn(p0, 16n), U32.and(p1, 65535)), U32.and(p2, 65535))
  +carry_lo = U32.add(U32.add(p3, U32.add(U32.shrn(p1, 16n), U32.shrn(p2, 16n))), U32.shrn(mid, 16n))
  +res_lo = U32.or(U32.shln(U32.and(mid, 65535), 16n), U32.and(p0, 65535))
  +res_hi = U32.add(U32.add(U32.mul(hi1, lo2), U32.mul(lo1, hi2)), carry_lo)
  (res_hi, res_lo)

def i64_add(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  u64_add(hi1, lo1, hi2, lo2)

def i64_sub(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  u64_sub(hi1, lo1, hi2, lo2)

def i64_mul(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  u64_mul(hi1, lo1, hi2, lo2)

def i64_negate(+hi: U32, +lo: U32) -> U32 & U32:
  u64_neg(hi, lo)

def u64_add_pair(p: U32 & U32, +hi2: U32, +lo2: U32) -> U32 & U32:
  (h, l) = p
  u64_add(h, l, hi2, lo2)

def u64_mul10_add(+hi: U32, +lo: U32, +d: U32) -> U32 & U32:
  u64_add_pair(u64_mul(hi, lo, 0, 10), 0, d)

type U64 is Data:
  U64{hi: U32, lo: U32}

def u64h_hi(m: U64) -> U32:
  match m:
    case U64{hi, lo}:
      hi

def u64h_lo(m: U64) -> U32:
  match m:
    case U64{hi, lo}:
      lo

def p2u(p: U32 & U32) -> U64:
  (h, l) = p
  U64{h, l}

def u64_is_ge(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> Bool:
  Cmp.is_ge(cmp_u64(hi1, lo1, hi2, lo2))

def u64_div_step(fuel: Nat, +nhi: U32, +nlo: U32, +dhi: U32, +dlo: U32, +qhi: U32, +qlo: U32, +rhi: U32, +rlo: U32) -> U32 & U32:
  match fuel:
    case 0n:
      (qhi, qlo)
    case 1n+f:
      +bit = U32.shrn(nhi, 31n)
      +n_hi2 = U32.or(U32.shln(nhi, 1n), U32.shrn(nlo, 31n))
      +n_lo2 = U32.shln(nlo, 1n)
      +r_hi2 = U32.or(U32.shln(rhi, 1n), U32.shrn(rlo, 31n))
      +r_lo2 = U32.or(U32.shln(rlo, 1n), bit)
      +ge = u64_is_ge(r_hi2, r_lo2, dhi, dlo)
      +sr = p2u(u64_sub(r_hi2, r_lo2, dhi, dlo))
      +nr_hi = pick_u32(r_hi2, u64h_hi(sr), ge)
      +nr_lo = pick_u32(r_lo2, u64h_lo(sr), ge)
      +nq_hi = U32.or(U32.shln(qhi, 1n), U32.shrn(qlo, 31n))
      +nq_lo = U32.or(U32.shln(qlo, 1n), pick_u32(0, 1, ge))
      u64_div_step(f, n_hi2, n_lo2, dhi, dlo, nq_hi, nq_lo, nr_hi, nr_lo)

def u64_div(+nhi: U32, +nlo: U32, +dhi: U32, +dlo: U32) -> U32 & U32:
  u64_div_step(64n, nhi, nlo, dhi, dlo, 0, 0, 0, 0)

type Div10 is Data:
  Div10{qhi: U32, qlo: U32, rem: U32}

def u64_divmod10(+hi: U32, +lo: U32) -> Div10:
  +qhi = U32.div(hi, 10)
  +rhi = U32.mod(hi, 10)
  +part1 = U32.add(U32.mul(rhi, 65536), U32.shrn(lo, 16n))
  +q1 = U32.div(part1, 10)
  +r1 = U32.mod(part1, 10)
  +part2 = U32.add(U32.mul(r1, 65536), U32.and(lo, 65535))
  +q2 = U32.div(part2, 10)
  +r2 = U32.mod(part2, 10)
  +qlo = U32.add(U32.mul(q1, 65536), q2)
  Div10{qhi, qlo, r2}

def i64_negative(+hi: U32) -> Bool:
  U32.is_ge(hi, 2147483648)

def i64_mag_choose(+hi: U32, +lo: U32, negated: U32 & U32, +neg: Bool) -> U32 & U32:
  (nh, nl) = negated
  (pick_u32(hi, nh, neg), pick_u32(lo, nl, neg))

def i64_magnitude(+hi: U32, +lo: U32) -> U32 & U32:
  neg = i64_negative(hi)
  i64_mag_choose(hi, lo, u64_neg(hi, lo), neg)
def cmp_mags(n1: Bool, n2: Bool, m1: U32 & U32, m2: U32 & U32) -> Cmp:
  (h1, l1) = m1
  (h2, l2) = m2
  i64_cmp_sign(n1, n2, h1, l1, h2, l2)

def i64_cmp(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> Cmp:
  n1 = i64_negative(hi1)
  n2 = i64_negative(hi2)
  cmp_mags(n1, n2, i64_magnitude(hi1, lo1), i64_magnitude(hi2, lo2))
def int64_from_pair(p: U32 & U32) -> SqlValue:
  match p:
    case (h, l):
      Int64{h, l}

def digit_to_char(+n: U32) -> Char:
  Char.from_u32(U32.add(n, 48))

def i64_digits(fuel: Nat, mode: Nat, +hi: U32, +lo: U32, acc: String, +qhi: U32, +qlo: U32, +r: U32, div: Div10) -> String:
  match fuel:
    case 0n:
      String.reverse(acc)
    case 1n+f:
      match mode:
        case 0n:
          i64_digits(f, 2n, hi, lo, acc, 0, 0, 0, u64_divmod10(hi, lo))
        case 2n:
          match div:
            case Div10{dqhi, dqlo, drem}:
              i64_digits(f, 1n, hi, lo, acc, dqhi, dqlo, drem, Div10{0, 0, 0})
        case 1n:
          +digit : String = String.from_list(digit_to_char(r) <> Nil{})
          +done = Bool.and(U32.is_zero(qhi), U32.is_zero(qlo))
          +next = pick_nat(3n, 0n, done)
          i64_digits(f, next, qhi, qlo, String.append(acc, digit), 0, 0, 0, Div10{0, 0, 0})
        case _:
          String.reverse(acc)

def first_lo(p: U32 & U32 & U32) -> U32:
  (h, rest) = p
  (l, r) = rest
  l

def first_rem(p: U32 & U32 & U32) -> U32:
  (h, rest) = p
  (l, r) = rest
  r

def i64_show_fin(+digits: String, neg: Bool) -> String:
  match neg:
    case True{}:
      "-" ++ digits
    case False{}:
      digits

def mag_show(mag: U32 & U32, +neg: Bool) -> String:
  (h, l) = mag
  i64_show_fin(i64_digits(100n, 0n, h, l, "", 0, 0, 0, Div10{0, 0, 0}), neg)

def u64_show(+hi: U32, +lo: U32) -> String:
  i64_digits(100n, 0n, hi, lo, "", 0, 0, 0, Div10{0, 0, 0})

def i64_show(+hi: U32, +lo: U32) -> String:
  neg = i64_negative(hi)
  mag_show(i64_magnitude(hi, lo), neg)

def i64_div_fin(q: U32 & U32, +neg: Bool) -> SqlValue:
  (+qh, +ql) = q
  +np = p2u(u64_neg(qh, ql))
  Int64{pick_u32(qh, u64h_hi(np), neg), pick_u32(ql, u64h_lo(np), neg)}

def i64_div_nonzero(+h1: U32, +l1: U32, +h2: U32, +l2: U32, zero: Bool) -> SqlValue:
  match zero:
    case True{}:
      Null{}
    case False{}:
      +n1 = i64_negative(h1)
      +n2 = i64_negative(h2)
      +m1 = p2u(i64_magnitude(h1, l1))
      +m2 = p2u(i64_magnitude(h2, l2))
      +neg = Bool.xor(n1, n2)
      i64_div_fin(u64_div(u64h_hi(m1), u64h_lo(m1), u64h_hi(m2), u64h_lo(m2)), neg)

def i64_div_vals(+h1: U32, +l1: U32, +h2: U32, +l2: U32) -> SqlValue:
  i64_div_nonzero(h1, l1, h2, l2, Bool.and(U32.is_zero(h2), U32.is_zero(l2)))

def f64_sign(+hi: U32) -> Bool:
  U32.is_ge(hi, 2147483648)

def f64_magnitude(+hi: U32) -> U32:
  U32.and(hi, 2147483647)

def f64_is_zero(+hi: U32, +lo: U32) -> Bool:
  Bool.and(U32.is_zero(f64_magnitude(hi)), U32.is_zero(lo))

def f64_is_nan(+hi: U32, +lo: U32) -> Bool:
  +exp = U32.and(U32.shrn(hi, 20n), 2047)
  +mant = U32.or(U32.and(hi, 1048575), lo)
  Bool.and(U32.is_eq(exp, 2047), Bool.not(U32.is_zero(mant)))

def f64_neg(+hi: U32, +lo: U32) -> SqlValue:
  Real64{U32.xor(hi, 2147483648), lo}

def f64_cmp_sign(s1: Bool, s2: Bool, m1: U32, l1: U32, m2: U32, l2: U32) -> Cmp:
  match s1 s2:
    case True{} False{}:
      LT{}
    case False{} True{}:
      GT{}
    case True{} True{}:
      cmp_u64(m2, l2, m1, l1)
    case False{} False{}:
      cmp_u64(m1, l1, m2, l2)

def f64_cmp_nonnan(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32, both_zero: Bool) -> Cmp:
  match both_zero:
    case True{}:
      EQ{}
    case False{}:
      f64_cmp_sign(f64_sign(hi1), f64_sign(hi2), f64_magnitude(hi1), lo1, f64_magnitude(hi2), lo2)

def f64_cmp_nan_choose(n1: Bool, n2: Bool, +hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> Cmp:
  match n1 n2:
    case True{} True{}:
      EQ{}
    case True{} False{}:
      LT{}
    case False{} True{}:
      GT{}
    case False{} False{}:
      f64_cmp_nonnan(hi1, lo1, hi2, lo2, Bool.and(f64_is_zero(hi1, lo1), f64_is_zero(hi2, lo2)))

def f64_cmp(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> Cmp:
  f64_cmp_nan_choose(f64_is_nan(hi1, lo1), f64_is_nan(hi2, lo2), hi1, lo1, hi2, lo2)

def f64_from_f32_parts(+sign: U32, +exp8: U32, +frac23: U32) -> U64:
  +sbit = U32.shln(sign, 31n)
  +is_zero = U32.is_zero(exp8)
  +is_inf = U32.is_eq(exp8, 255)
  +exp11 = U32.add(exp8, 896)
  +nhi = U32.or(U32.or(sbit, U32.shln(exp11, 20n)), U32.shrn(frac23, 3n))
  +nlo = U32.shln(frac23, 29n)
  +ihi = U32.or(U32.or(sbit, U32.shln(2047, 20n)), U32.shrn(frac23, 3n))
  +hi1 = pick_u32(nhi, ihi, is_inf)
  U64{pick_u32(hi1, sbit, is_zero), pick_u32(nlo, 0, is_zero)}

def f64_from_f32(+x: F32) -> U64:
  +b = F32.bits(x)
  f64_from_f32_parts(U32.shrn(b, 31n), U32.and(U32.shrn(b, 23n), 255), U32.and(b, 8388607))

def u64_shl_pair(fuel: Nat, +h: U32, +l: U32) -> U64:
  match fuel:
    case 0n:
      U64{h, l}
    case 1n+f:
      u64_shl_pair(f, U32.or(U32.shln(h, 1n), U32.shrn(l, 31n)), U32.shln(l, 1n))

def u64_shr_pair(fuel: Nat, +h: U32, +l: U32) -> U64:
  match fuel:
    case 0n:
      U64{h, l}
    case 1n+f:
      u64_shr_pair(f, U32.shrn(h, 1n), U32.or(U32.shln(h, 31n), U32.shrn(l, 1n)))

def msb32_fast(fuel: Nat, +x: U32, +n: Nat, +stop: Bool) -> Nat:
  match fuel:
    case 0n:
      Nat.sub(n, 1n)
    case 1n+f:
      +zero = U32.is_zero(x)
      +stop2 = Bool.or(stop, zero)
      +x2 = Bool.pick(U32, stop2, 0, U32.shrn(x, 1n))
      +n2 = Bool.pick(Nat, stop2, n, Nat.add(n, 1n))
      msb32_fast(f, x2, n2, stop2)

def msb64_fast(+h: U32, +l: U32) -> Nat:
  +lo = msb32_fast(32n, l, 0n, False{})
  +hi = msb32_fast(32n, h, 0n, False{})
  Bool.pick(Nat, U32.is_zero(h), lo, Nat.add(32n, hi))

def f64_from_u64_norm(+neg: Bool, +mh: U32, +ml: U32) -> U64:
  +p = msb64_fast(mh, ml)
  +wide = Nat.is_gt(p, 52n)
  +sh = u64_shl_pair(Nat.sub(52n, p), mh, ml)
  +sr = u64_shr_pair(Nat.sub(p, 52n), mh, ml)
  +mhi = pick_u32(u64h_hi(sh), u64h_hi(sr), wide)
  +mlo = pick_u32(u64h_lo(sh), u64h_lo(sr), wide)
  +exp = U32.add(U32.from_nat(p), 1023)
  +sbit = U32.shln(Bool.to_u32(neg), 31n)
  U64{U32.or(U32.or(sbit, U32.shln(exp, 20n)), U32.and(mhi, 1048575)), mlo}

def f64_from_i64(+hi: U32, +lo: U32) -> U64:
  +zero = Bool.and(U32.is_zero(hi), U32.is_zero(lo))
  +neg = i64_negative(hi)
  +m = p2u(i64_magnitude(hi, lo))
  +n = f64_from_u64_norm(neg, u64h_hi(m), u64h_lo(m))
  U64{pick_u32(u64h_hi(n), 0, zero), pick_u32(u64h_lo(n), 0, zero)}

def f64_norm_mant(fuel: Nat, done: Bool, +exp: U32, +mh: U32, +ml: U32, +neg: Bool) -> U64:
  match fuel:
    case 0n:
      +zero = Bool.and(U32.is_zero(mh), U32.is_zero(ml))
      +sbit = U32.shln(Bool.to_u32(neg), 31n)
      U64{pick_u32(U32.or(U32.or(sbit, U32.shln(exp, 20n)), U32.and(mh, 1048575)), sbit, zero), pick_u32(ml, 0, zero)}
    case 1n+f:
      match done:
        case True{}:
          +zero = Bool.and(U32.is_zero(mh), U32.is_zero(ml))
          +sbit = U32.shln(Bool.to_u32(neg), 31n)
          U64{pick_u32(U32.or(U32.or(sbit, U32.shln(exp, 20n)), U32.and(mh, 1048575)), sbit, zero), pick_u32(ml, 0, zero)}
        case False{}:
          +zero = Bool.and(U32.is_zero(mh), U32.is_zero(ml))
          +too_hi = U32.is_ge(mh, 2097152)
          +too_lo = Bool.and(Bool.not(zero), U32.is_lt(mh, 1048576))
          +is_done = Bool.or(zero, Bool.and(Bool.not(too_hi), Bool.not(too_lo)))
          +rp = u64_shr_pair(1n, mh, ml)
          +lp = u64_shl_pair(1n, mh, ml)
          +nh = pick_u32(pick_u32(mh, u64h_hi(lp), too_lo), u64h_hi(rp), too_hi)
          +nl = pick_u32(pick_u32(ml, u64h_lo(lp), too_lo), u64h_lo(rp), too_hi)
          +ne = pick_u32(pick_u32(exp, U32.sub(exp, 1), too_lo), U32.add(exp, 1), too_hi)
          f64_norm_mant(f, is_done, ne, nh, nl, neg)

def f64_add_aligned(+s1: Bool, +s2: Bool, +e: U32, +m1h: U32, +m1l: U32, +m2h: U32, +m2l: U32) -> U64:
  +same = Bool.not(Bool.xor(s1, s2))
  +ap = p2u(u64_add(m1h, m1l, m2h, m2l))
  +ge12 = u64_is_ge(m1h, m1l, m2h, m2l)
  +d1 = p2u(u64_sub(m1h, m1l, m2h, m2l))
  +d2 = p2u(u64_sub(m2h, m2l, m1h, m1l))
  +sh = pick_u32(u64h_hi(d2), u64h_hi(d1), ge12)
  +sl = pick_u32(u64h_lo(d2), u64h_lo(d1), ge12)
  +ds = Bool.pick(Bool, ge12, s1, s2)
  +rh = pick_u32(sh, u64h_hi(ap), same)
  +rl = pick_u32(sl, u64h_lo(ap), same)
  +rs = Bool.pick(Bool, same, s1, ds)
  f64_norm_mant(60n, False{}, e, rh, rl, rs)

def f64_add_pair(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U64:
  +z1 = f64_is_zero(hi1, lo1)
  +z2 = f64_is_zero(hi2, lo2)
  +s1 = f64_sign(hi1)
  +s2 = f64_sign(hi2)
  +e1 = U32.and(U32.shrn(hi1, 20n), 2047)
  +e2 = U32.and(U32.shrn(hi2, 20n), 2047)
  +m1h = U32.or(U32.and(hi1, 1048575), 1048576)
  +m2h = U32.or(U32.and(hi2, 1048575), 1048576)
  +ge = U32.is_ge(e1, e2)
  +ebig = pick_u32(e2, e1, ge)
  +diff = pick_u32(U32.sub(e2, e1), U32.sub(e1, e2), ge)
  +clamped = U32.min(diff, 60)
  +am2 = u64_shr_pair(U32.to_nat(clamped), m2h, lo2)
  +am1 = u64_shr_pair(U32.to_nat(clamped), m1h, lo1)
  +fm1h = pick_u32(u64h_hi(am1), m1h, ge)
  +fm1l = pick_u32(u64h_lo(am1), lo1, ge)
  +fm2h = pick_u32(m2h, u64h_hi(am2), ge)
  +fm2l = pick_u32(lo2, u64h_lo(am2), ge)
  +rp = f64_add_aligned(s1, s2, ebig, fm1h, fm1l, fm2h, fm2l)
  +oh = pick_u32(pick_u32(u64h_hi(rp), hi1, z2), hi2, z1)
  +ol = pick_u32(pick_u32(u64h_lo(rp), lo1, z2), lo2, z1)
  U64{oh, ol}

def f64_sub_pair(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U64:
  f64_add_pair(hi1, lo1, U32.xor(hi2, 2147483648), lo2)

def f64_mul_pair(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> U64:
  +z = Bool.or(f64_is_zero(hi1, lo1), f64_is_zero(hi2, lo2))
  +s = Bool.xor(f64_sign(hi1), f64_sign(hi2))
  +e1 = U32.and(U32.shrn(hi1, 20n), 2047)
  +e2 = U32.and(U32.shrn(hi2, 20n), 2047)
  +m1h = U32.or(U32.and(hi1, 1048575), 1048576)
  +m2h = U32.or(U32.and(hi2, 1048575), 1048576)
  +a1 = U32.or(U32.shln(m1h, 6n), U32.shrn(lo1, 26n))
  +a0 = U32.and(lo1, 67108863)
  +b1 = U32.or(U32.shln(m2h, 6n), U32.shrn(lo2, 26n))
  +b0 = U32.and(lo2, 67108863)
  +hh = p2u(u64_mul(0, a1, 0, b1))
  +hl = p2u(u64_mul(0, a1, 0, b0))
  +lh = p2u(u64_mul(0, a0, 0, b1))
  +ll = p2u(u64_mul(0, a0, 0, b0))
  +c1 = p2u(u64_add(u64h_hi(hl), u64h_lo(hl), u64h_hi(lh), u64h_lo(lh)))
  +ll_s = u64_shr_pair(26n, u64h_hi(ll), u64h_lo(ll))
  +mid = p2u(u64_add(u64h_hi(c1), u64h_lo(c1), u64h_hi(ll_s), u64h_lo(ll_s)))
  +mid_s = u64_shr_pair(26n, u64h_hi(mid), u64h_lo(mid))
  +pp = p2u(u64_add(u64h_hi(hh), u64h_lo(hh), u64h_hi(mid_s), u64h_lo(mid_s)))
  +e_sum = U32.sub(U32.add(e1, e2), 1023)
  +np = f64_norm_mant(60n, False{}, e_sum, u64h_hi(pp), u64h_lo(pp), s)
  +sbit = U32.shln(Bool.to_u32(s), 31n)
  U64{pick_u32(u64h_hi(np), sbit, z), pick_u32(u64h_lo(np), 0, z)}

def f64_div_bits(fuel: Nat, +rh: U32, +rl: U32, +dh: U32, +dl: U32, +qh: U32, +ql: U32) -> U64:
  match fuel:
    case 0n:
      U64{qh, ql}
    case 1n+f:
      +ge = u64_is_ge(rh, rl, dh, dl)
      +sp = p2u(u64_sub(rh, rl, dh, dl))
      +nr_h0 = pick_u32(rh, u64h_hi(sp), ge)
      +nr_l0 = pick_u32(rl, u64h_lo(sp), ge)
      +nrp = u64_shl_pair(1n, nr_h0, nr_l0)
      +nq_h = U32.or(U32.shln(qh, 1n), U32.shrn(ql, 31n))
      +nq_l = U32.or(U32.shln(ql, 1n), pick_u32(0, 1, ge))
      f64_div_bits(f, u64h_hi(nrp), u64h_lo(nrp), dh, dl, nq_h, nq_l)

def f64_div_nz(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32, z2: Bool) -> SqlValue:
  match z2:
    case True{}:
      Null{}
    case False{}:
      +z1 = f64_is_zero(hi1, lo1)
      +s = Bool.xor(f64_sign(hi1), f64_sign(hi2))
      +e1 = U32.and(U32.shrn(hi1, 20n), 2047)
      +e2 = U32.and(U32.shrn(hi2, 20n), 2047)
      +m1h = U32.or(U32.and(hi1, 1048575), 1048576)
      +m2h = U32.or(U32.and(hi2, 1048575), 1048576)
      +qp = f64_div_bits(54n, m1h, lo1, m2h, lo2, 0, 0)
      +e_diff = U32.sub(U32.add(e1, 1022), e2)
      +np = f64_norm_mant(60n, False{}, e_diff, u64h_hi(qp), u64h_lo(qp), s)
      +sbit = U32.shln(Bool.to_u32(s), 31n)
      Real64{pick_u32(u64h_hi(np), sbit, z1), pick_u32(u64h_lo(np), 0, z1)}

def f64_div_pair(+hi1: U32, +lo1: U32, +hi2: U32, +lo2: U32) -> SqlValue:
  f64_div_nz(hi1, lo1, hi2, lo2, f64_is_zero(hi2, lo2))

def f64_trim_zeros_rev(s: String) -> String:
  match s:
    case SNil{}:
      "0"
    case SCon{+c, +t}:
      +z = Char.is_eq(c, '0')
      Bool.pick(String, z, Bool.pick(String, String.is_empty(t), "0", f64_trim_zeros_rev(t)), String.reverse(SCon{c, t}))

def f64_frac_step(fuel: Nat, zero: Bool, +fh: U32, +fl: U32, +sh: Nat, acc: String) -> String:
  match fuel:
    case 0n:
      f64_trim_zeros_rev(acc)
    case 1n+f:
      match zero:
        case True{}:
          f64_trim_zeros_rev(acc)
        case False{}:
          +mp = p2u(u64_mul(fh, fl, 0, 10))
          +dp = u64_shr_pair(sh, u64h_hi(mp), u64h_lo(mp))
          +dig = U32.and(u64h_lo(dp), 15)
          +subp = u64_shl_pair(sh, u64h_hi(dp), u64h_lo(dp))
          +remp = p2u(u64_sub(u64h_hi(mp), u64h_lo(mp), u64h_hi(subp), u64h_lo(subp)))
          +rz = Bool.and(U32.is_zero(u64h_hi(remp)), U32.is_zero(u64h_lo(remp)))
          f64_frac_step(f, rz, u64h_hi(remp), u64h_lo(remp), sh, SCon{digit_to_char(dig), acc})

def f64_frac_digits(+fh: U32, +fl: U32, +sh: Nat) -> String:
  f64_frac_step(15n, Bool.and(U32.is_zero(fh), U32.is_zero(fl)), fh, fl, sh, SNil{})

def f64_show_pos_e(+prefix: String, +e: U32, +mh: U32, +ml: U32, over52: Bool) -> String:
  match over52:
    case True{}:
      +ip = u64_shl_pair(U32.to_nat(U32.sub(e, 52)), mh, ml)
      prefix ++ u64_show(u64h_hi(ip), u64h_lo(ip)) ++ ".0"
    case False{}:
      +sh = U32.to_nat(U32.sub(52, e))
      +ip = u64_shr_pair(sh, mh, ml)
      +isp = u64_shl_pair(sh, u64h_hi(ip), u64h_lo(ip))
      +fp = p2u(u64_sub(mh, ml, u64h_hi(isp), u64h_lo(isp)))
      prefix ++ u64_show(u64h_hi(ip), u64h_lo(ip)) ++ "." ++ f64_frac_digits(u64h_hi(fp), u64h_lo(fp), sh)

def f64_show_ge0(+hi: U32, +lo: U32, +prefix: String, +e: U32, +mh: U32, +ml: U32, big: Bool) -> String:
  match big:
    case True{}:
      f64_label(hi, lo)
    case False{}:
      f64_show_pos_e(prefix, e, mh, ml, U32.is_gt(e, 52))

def f64_show_lt0(+hi: U32, +lo: U32, +prefix: String, +ne: U32, +mh: U32, +ml: U32, tiny: Bool) -> String:
  match tiny:
    case True{}:
      f64_label(hi, lo)
    case False{}:
      +sh = Nat.add(52n, U32.to_nat(ne))
      prefix ++ "0." ++ f64_frac_digits(mh, ml, sh)

def f64_show_normal(+hi: U32, +lo: U32, +neg: Bool, +exp: U32, +mh: U32, +ml: U32, ge0: Bool) -> String:
  match ge0:
    case True{}:
      +e = U32.sub(exp, 1023)
      f64_show_ge0(hi, lo, Bool.pick(String, neg, "-", ""), e, mh, ml, U32.is_gt(e, 63))
    case False{}:
      +ne = U32.sub(1023, exp)
      f64_show_lt0(hi, lo, Bool.pick(String, neg, "-", ""), ne, mh, ml, U32.is_gt(ne, 11))

def f64_show_special(+neg: Bool, is_nan: Bool) -> String:
  match is_nan:
    case True{}:
      "NaN"
    case False{}:
      Bool.pick(String, neg, "-Inf", "Inf")

def f64_show_sub(+hi: U32, +lo: U32, +neg: Bool, +exp: U32, +mant_hi: U32, is_sub: Bool) -> String:
  match is_sub:
    case True{}:
      f64_label(hi, lo)
    case False{}:
      f64_show_normal(hi, lo, neg, exp, U32.or(mant_hi, 1048576), lo, U32.is_ge(exp, 1023))

def f64_show_inf(+hi: U32, +lo: U32, +neg: Bool, +exp: U32, +mant_hi: U32, is_inf: Bool) -> String:
  match is_inf:
    case True{}:
      f64_show_special(neg, f64_is_nan(hi, lo))
    case False{}:
      f64_show_sub(hi, lo, neg, exp, mant_hi, U32.is_zero(exp))

def f64_show_zero(+hi: U32, +lo: U32, +neg: Bool, is_z: Bool) -> String:
  match is_z:
    case True{}:
      Bool.pick(String, neg, "-0.0", "0.0")
    case False{}:
      +exp = U32.and(U32.shrn(hi, 20n), 2047)
      +mant_hi = U32.and(hi, 1048575)
      f64_show_inf(hi, lo, neg, exp, mant_hi, U32.is_eq(exp, 2047))

def f64_show(+hi: U32, +lo: U32) -> String:
  f64_show_zero(hi, lo, f64_sign(hi), f64_is_zero(hi, lo))

# Numeric operations. Int + Int stays exact; a Real/Real64/Int64 operand promotes.

def u64_of_int(+x: U32) -> U32 & U32:
  +neg = isIntNeg(x)
  (pick_u32(0, 4294967295, neg), x)

def i64_add_pair(+hi: U32, +lo: U32, p: U32 & U32) -> U32 & U32:
  (h, l) = p
  i64_add(hi, lo, h, l)

def i64_sub_pair(+hi: U32, +lo: U32, p: U32 & U32) -> U32 & U32:
  (h, l) = p
  i64_sub(hi, lo, h, l)

def i64_sub_from_pair(p: U32 & U32, +hi: U32, +lo: U32) -> U32 & U32:
  (h, l) = p
  i64_sub(h, l, hi, lo)

def i64_mul_pair(+hi: U32, +lo: U32, p: U32 & U32) -> U32 & U32:
  (h, l) = p
  i64_mul(hi, lo, h, l)

def i64_add_int(+hi: U32, +lo: U32, +x: U32) -> U32 & U32:
  i64_add_pair(hi, lo, u64_of_int(x))

def f64_of_val(v: SqlValue) -> Maybe<&2, U64>:
  match v:
    case Real64{hi, lo}:
      Some{U64{hi, lo}}
    case Real{x}:
      Some{f64_from_f32(x)}
    case Int64{hi, lo}:
      Some{f64_from_i64(hi, lo)}
    case Int{x}:
      +p = p2u(u64_of_int(x))
      Some{f64_from_i64(u64h_hi(p), u64h_lo(p))}
    case Bool{b}:
      Some{f64_from_i64(0, Bool.to_u32(b))}
    case _:
      None{}

def f64_bin_add(a: Maybe<&2, U64>, b: Maybe<&2, U64>) -> SqlValue:
  match a b:
    case Some{U64{h1, l1}} Some{U64{h2, l2}}:
      +r = f64_add_pair(h1, l1, h2, l2)
      Real64{u64h_hi(r), u64h_lo(r)}
    case _ _:
      Null{}

def f64_bin_sub(a: Maybe<&2, U64>, b: Maybe<&2, U64>) -> SqlValue:
  match a b:
    case Some{U64{h1, l1}} Some{U64{h2, l2}}:
      +r = f64_sub_pair(h1, l1, h2, l2)
      Real64{u64h_hi(r), u64h_lo(r)}
    case _ _:
      Null{}

def f64_bin_mul(a: Maybe<&2, U64>, b: Maybe<&2, U64>) -> SqlValue:
  match a b:
    case Some{U64{h1, l1}} Some{U64{h2, l2}}:
      +r = f64_mul_pair(h1, l1, h2, l2)
      Real64{u64h_hi(r), u64h_lo(r)}
    case _ _:
      Null{}

def f64_bin_div(a: Maybe<&2, U64>, b: Maybe<&2, U64>) -> SqlValue:
  match a b:
    case Some{U64{h1, l1}} Some{U64{h2, l2}}:
      f64_div_pair(h1, l1, h2, l2)
    case _ _:
      Null{}

def add_values(a: SqlValue, b: SqlValue) -> SqlValue:
  match a b:
    case Int{x} Int{y}:
      Int{(x + y : U32)}
    case Int64{h1, l1} Int64{h2, l2}:
      int64_from_pair(i64_add(h1, l1, h2, l2))
    case Int64{h, l} Int{x}:
      int64_from_pair(i64_add_int(h, l, x))
    case Int{x} Int64{h, l}:
      int64_from_pair(i64_add_int(h, l, x))
    case Int{x} Real{y}:
      Real{F32.add(int_to_f32(x), y)}
    case Real{x} Int{y}:
      Real{F32.add(x, int_to_f32(y))}
    case Real{x} Real{y}:
      Real{F32.add(x, y)}
    case Real64{h1, l1} other:
      f64_bin_add(Some{U64{h1, l1}}, f64_of_val(other))
    case other Real64{h2, l2}:
      f64_bin_add(f64_of_val(other), Some{U64{h2, l2}})
    case Int64{h, l} Real{y}:
      f64_bin_add(Some{f64_from_i64(h, l)}, Some{f64_from_f32(y)})
    case Real{x} Int64{h, l}:
      f64_bin_add(Some{f64_from_f32(x)}, Some{f64_from_i64(h, l)})
    case _ _:
      Null{}

def sub_values(a: SqlValue, b: SqlValue) -> SqlValue:
  match a b:
    case Int{x} Int{y}:
      Int{(x - y : U32)}
    case Int64{h1, l1} Int64{h2, l2}:
      int64_from_pair(i64_sub(h1, l1, h2, l2))
    case Int64{h, l} Int{x}:
      int64_from_pair(i64_sub_pair(h, l, u64_of_int(x)))
    case Int{x} Int64{h, l}:
      int64_from_pair(i64_sub_from_pair(u64_of_int(x), h, l))
    case Int{x} Real{y}:
      Real{F32.sub(int_to_f32(x), y)}
    case Real{x} Int{y}:
      Real{F32.sub(x, int_to_f32(y))}
    case Real{x} Real{y}:
      Real{F32.sub(x, y)}
    case Real64{h1, l1} other:
      f64_bin_sub(Some{U64{h1, l1}}, f64_of_val(other))
    case other Real64{h2, l2}:
      f64_bin_sub(f64_of_val(other), Some{U64{h2, l2}})
    case Int64{h, l} Real{y}:
      f64_bin_sub(Some{f64_from_i64(h, l)}, Some{f64_from_f32(y)})
    case Real{x} Int64{h, l}:
      f64_bin_sub(Some{f64_from_f32(x)}, Some{f64_from_i64(h, l)})
    case _ _:
      Null{}

def mul_values(a: SqlValue, b: SqlValue) -> SqlValue:
  match a b:
    case Int{x} Int{y}:
      Int{(x * y : U32)}
    case Int64{h1, l1} Int64{h2, l2}:
      int64_from_pair(i64_mul(h1, l1, h2, l2))
    case Int64{h, l} Int{x}:
      int64_from_pair(i64_mul_pair(h, l, u64_of_int(x)))
    case Int{x} Int64{h, l}:
      int64_from_pair(i64_mul_pair(h, l, u64_of_int(x)))
    case Int{x} Real{y}:
      Real{F32.mul(int_to_f32(x), y)}
    case Real{x} Int{y}:
      Real{F32.mul(x, int_to_f32(y))}
    case Real{x} Real{y}:
      Real{F32.mul(x, y)}
    case Real64{h1, l1} other:
      f64_bin_mul(Some{U64{h1, l1}}, f64_of_val(other))
    case other Real64{h2, l2}:
      f64_bin_mul(f64_of_val(other), Some{U64{h2, l2}})
    case Int64{h, l} Real{y}:
      f64_bin_mul(Some{f64_from_i64(h, l)}, Some{f64_from_f32(y)})
    case Real{x} Int64{h, l}:
      f64_bin_mul(Some{f64_from_f32(x)}, Some{f64_from_i64(h, l)})
    case _ _:
      Null{}

def signed_i32_div(+x: U32, +y: U32) -> U32:
  +nx = isIntNeg(x)
  +ny = isIntNeg(y)
  +q = U32.div(signed_abs(x), signed_abs(y))
  pick_u32(q, negate_int(q), Bool.xor(nx, ny))

def div_zero_choose(+x: U32, +y: U32, zero: Bool) -> SqlValue:
  match zero:
    case True{}:
      Null{}
    case False{}:
      Int{signed_i32_div(x, y)}

def f32_div_nz(+x: F32, +y: F32, zero: Bool) -> SqlValue:
  match zero:
    case True{}:
      Null{}
    case False{}:
      Real{F32.div(x, y)}

def f32_div_checked(+x: F32, +y: F32) -> SqlValue:
  f32_div_nz(x, y, F32.is_eq(y, F32.from_nat(0n)))

def div_values(a: SqlValue, b: SqlValue) -> SqlValue:
  match a b:
    case Int{x} Int{+y}:
      div_zero_choose(x, y, U32.is_zero(y))
    case Int64{h1, l1} Int64{h2, l2}:
      i64_div_vals(h1, l1, h2, l2)
    case Int64{h1, l1} Int{y}:
      +p2 = p2u(u64_of_int(y))
      i64_div_vals(h1, l1, u64h_hi(p2), u64h_lo(p2))
    case Int{x} Int64{h2, l2}:
      +p1 = p2u(u64_of_int(x))
      i64_div_vals(u64h_hi(p1), u64h_lo(p1), h2, l2)
    case Int{x} Real{y}:
      f32_div_checked(int_to_f32(x), y)
    case Real{x} Int{y}:
      f32_div_checked(x, int_to_f32(y))
    case Real{x} Real{y}:
      f32_div_checked(x, y)
    case Real64{h1, l1} other:
      f64_bin_div(Some{U64{h1, l1}}, f64_of_val(other))
    case other Real64{h2, l2}:
      f64_bin_div(f64_of_val(other), Some{U64{h2, l2}})
    case Int64{h, l} Real{y}:
      f64_bin_div(Some{f64_from_i64(h, l)}, Some{f64_from_f32(y)})
    case Real{x} Int64{h, l}:
      f64_bin_div(Some{f64_from_f32(x)}, Some{f64_from_i64(h, l)})
    case _ _:
      Null{}

def neg_value(v: SqlValue) -> SqlValue:
  match v:
    case Int{x}:
      Int{(0 - x : U32)}
    case Real{x}:
      Real{F32.neg(x)}
    case Int64{hi, lo}:
      int64_from_pair(i64_negate(hi, lo))
    case Real64{hi, lo}:
      f64_neg(hi, lo)
    case _:
      Null{}

# Ordering follows SQLite: NULL < numbers < text < blob.

def compare_sign_neg(neg: Bool) -> Cmp:
  match neg:
    case True{}:
      LT{}
    case False{}:
      GT{}

def compare_sign_choose(x: U32, y: U32, same: Bool) -> Cmp:
  match same:
    case True{}:
      U32.cmp(x, y)
    case False{}:
      compare_sign_neg(isIntNeg(x))

def compare_int(+x: U32, +y: U32) -> Cmp:
  compare_sign_choose(x, y, Cmp.is_eq(Bool.cmp(isIntNeg(x), isIntNeg(y))))

def cmp_select(a: Cmp, b: Cmp, eq: Bool) -> Cmp:
  match eq:
    case True{}:
      a
    case False{}:
      b

def compare_blob(xs: List<&2, U32>, ys: List<&2, U32>) -> Cmp:
  match xs ys:
    case Nil{} Nil{}:
      EQ{}
    case Nil{} _:
      LT{}
    case _ Nil{}:
      GT{}
    case x <> xt y <> yt:
      +c = U32.cmp(x, y)
      cmp_select(compare_blob(xt, yt), c, Cmp.is_eq(c))

def real_eq_choose(+x: F32, +y: F32, eq: Bool) -> Cmp:
  match eq:
    case True{}:
      EQ{}
    case False{}:
      GT{}

def real_lt_choose(+x: F32, +y: F32, lt: Bool) -> Cmp:
  match lt:
    case True{}:
      LT{}
    case False{}:
      real_eq_choose(x, y, F32.is_eq(x, y))

def cmp_real(+x: F32, +y: F32) -> Cmp:
  real_lt_choose(x, y, F32.is_lt(x, y))

def i64_cmp_pair(+hi: U32, +lo: U32, p: U32 & U32) -> Cmp:
  (h, l) = p
  i64_cmp(hi, lo, h, l)

def i64_cmp_int(+hi: U32, +lo: U32, +x: U32) -> Cmp:
  i64_cmp_pair(hi, lo, u64_of_int(x))

def flip_cmp(c: Cmp) -> Cmp:
  match c:
    case LT{}:
      GT{}
    case GT{}:
      LT{}
    case EQ{}:
      EQ{}

def f64_cmp_maybe(a: Maybe<&2, U64>, b: Maybe<&2, U64>) -> Cmp:
  match a b:
    case Some{U64{h1, l1}} Some{U64{h2, l2}}:
      f64_cmp(h1, l1, h2, l2)
    case _ _:
      EQ{}

def cross_num(a: SqlValue, b: SqlValue) -> Cmp:
  match a b:
    case Bool{x} Bool{y}:
      Bool.cmp(x, y)
    case Bool{x} Int{y}:
      compare_int(Bool.to_u32(x), y)
    case Int{x} Bool{y}:
      compare_int(x, Bool.to_u32(y))
    case Bool{x} Int64{h, l}:
      i64_cmp(0, Bool.to_u32(x), h, l)
    case Int64{h, l} Bool{y}:
      i64_cmp(h, l, 0, Bool.to_u32(y))
    case Int64{h, l} Int{x}:
      i64_cmp_int(h, l, x)
    case Int{x} Int64{h, l}:
      flip_cmp(i64_cmp_int(h, l, x))
    case Int64{h1, l1} Int64{h2, l2}:
      i64_cmp(h1, l1, h2, l2)
    case Real64{h1, l1} Real64{h2, l2}:
      f64_cmp(h1, l1, h2, l2)
    case Int{x} Int{y}:
      compare_int(x, y)
    case Int{x} Real{y}:
      cmp_real(int_to_f32(x), y)
    case Real{x} Int{y}:
      cmp_real(x, int_to_f32(y))
    case Real{x} Real{y}:
      cmp_real(x, y)
    case other1 other2:
      f64_cmp_maybe(f64_of_val(other1), f64_of_val(other2))

def string_cmp_of(a: SqlValue, b: SqlValue) -> Cmp:
  match a b:
    case Str{x} Str{y}:
      String.order(x, y)
    case _ _:
      EQ{}

def blob_cmp_of(a: SqlValue, b: SqlValue) -> Cmp:
  match a b:
    case Blob{x} Blob{y}:
      compare_blob(x, y)
    case _ _:
      EQ{}

def rank_smaller(+x: U32, +y: U32, smaller: Bool) -> Cmp:
  match smaller:
    case True{}:
      LT{}
    case False{}:
      GT{}

def rank_choose(ra: U32, rb: U32, sc: Cmp, bc: Cmp, num: Cmp) -> Cmp:
  match ra rb:
    case 0 0:
      EQ{}
    case 0 rb2:
      LT{}
    case ra2 0:
      GT{}
    case 1 1:
      num
    case 2 2:
      sc
    case 3 3:
      bc
    case +x +y:
      rank_smaller(x, y, U32.is_lt(x, y))

def cmp_values(+a: SqlValue, +b: SqlValue) -> Cmp:
  rank_choose(rank(a), rank(b), string_cmp_of(a, b), blob_cmp_of(a, b), cross_num(a, b))

def eq_values(+a: SqlValue, +b: SqlValue) -> Bool:
  Cmp.is_eq(cmp_values(a, b))

def lt_values(+a: SqlValue, +b: SqlValue) -> Bool:
  Cmp.is_lt(cmp_values(a, b))

def le_values(+a: SqlValue, +b: SqlValue) -> Bool:
  Cmp.is_le(cmp_values(a, b))

def gt_values(+a: SqlValue, +b: SqlValue) -> Bool:
  Cmp.is_gt(cmp_values(a, b))

def ge_values(+a: SqlValue, +b: SqlValue) -> Bool:
  Cmp.is_ge(cmp_values(a, b))

# Literal parsing from an unquoted token. Quoted strings are decoded by the
# SQL lexer and passed straight to text_value.

def digits_to_u32(s: String, acc: U32) -> U32:
  match s:
    case SNil{}:
      acc
    case SCon{c, t}:
      code = Char.to_u32(c)
      digits_to_u32(t, U32.add(U32.mul(acc, 10), U32.sub(code, 48)))

def dot_real(parsed: Maybe<&2, F32>) -> SqlValue:
  match parsed:
    case Some{x}:
      Real{x}
    case None{}:
      Null{}

def pick_value(a: SqlValue, b: SqlValue, cond: Bool) -> SqlValue:
  match cond:
    case True{}:
      b
    case False{}:
      a

def show(+v: SqlValue) -> String:
  match v:
    case Null{}:
      "NULL"
    case Bool{b}:
      bool_text(b)
    case Int{x}:
      int_show(x)
    case Real{x}:
      F32.show(x)
    case Int64{hi, lo}:
      i64_show(hi, lo)
    case Real64{hi, lo}:
      f64_show(hi, lo)
    case Str{x}:
      x
    case Blob{x}:
      "BLOB(" ++ U32.show(blob_len(x)) ++ ")"
    case _:
      "?"

def label(+v: SqlValue) -> String:
  match v:
    case Null{}:
      "NULL"
    case Int{x}:
      int_show(x)
    case Real{x}:
      F32.show(x)
    case Int64{hi, lo}:
      i64_show(hi, lo)
    case Real64{hi, lo}:
      f64_show(hi, lo)
    case Str{x}:
      "'" ++ escape_text(x) ++ "'"
    case Blob{x}:
      "X'" ++ hex_bytes(x) ++ "'"
    case Bool{b}:
      bool_text(b)
    case _:
      "?"

def neg_value_pair(p: U32 & U32) -> SqlValue:
  match p:
    case (h, l):
      Int64{h, l}

def neg_pair_value(p: U32 & U32) -> SqlValue:
  (h, l) = p
  neg_value_pair(u64_neg(h, l))

def digits_to_u64(fuel: Nat, +s: String, +hi: U32, +lo: U32) -> U32 & U32:
  match fuel:
    case 0n:
      (hi, lo)
    case 1n+f:
      match s:
        case SNil{}:
          (hi, lo)
        case SCon{c, t}:
          +d = U32.sub(Char.to_u32(c), 48)
          +a = U32.shrn(lo, 16n)
          +b = U32.and(lo, 65535)
          +t1 = U32.mul(b, 10)
          +highpart = U32.add(U32.mul(a, 10), U32.shrn(t1, 16n))
          +newlo0 = U32.add(U32.and(t1, 65535), U32.mul(U32.and(highpart, 65535), 65536))
          +newhi0 = U32.add(U32.mul(hi, 10), U32.shrn(highpart, 16n))
          +newlo = U32.add(newlo0, d)
          +carry = U32.is_lt(newlo, newlo0)
          +newhi = U32.add(newhi0, pick_u32(0, 1, carry))
          digits_to_u64(f, t, newhi, newlo)
def pair_value(p: U32 & U32) -> SqlValue:
  match p:
    case (h, l):
      Int64{h, l}

def signed_pair(p: U32 & U32, +neg: Bool) -> SqlValue:
  match neg:
    case True{}:
      neg_pair_value(p)
    case False{}:
      pair_value(p)

def choose_u64_result(p: U32 & U32, +neg: Bool) -> SqlValue:
  (+hi, +lo) = p
  +fits_pos = Bool.and(U32.is_zero(hi), U32.is_lt(lo, 2147483648))
  +fits_neg = Bool.and(U32.is_zero(hi), U32.is_le(lo, 2147483648))
  +fits32 = Bool.pick(Bool, neg, fits_neg, fits_pos)
  +neglo = (0 - lo : U32)
  +smallv = pick_u32(lo, neglo, neg)
  pick_value(signed_pair(p, neg), Int{smallv}, fits32)
def sign_body(+s: String, +neg: Bool) -> String:
  match neg:
    case True{}:
      String.drop(s, 1n)
    case False{}:
      s

def signed_choose(+s: String, +neg: Bool) -> SqlValue:
  +body = sign_body(s, neg)
  choose_u64_result(digits_to_u64(1000n, body, 0, 0), neg)
def has_dot_choose(+s: String, dot: Bool) -> SqlValue:
  match dot:
    case True{}:
      dot_real(F32.read(s))
    case False{}:
      signed_choose(s, String.starts_with(s, "-"))

# Decimal literals with a fraction become IEEE-754 binary64 values. The
# mantissa is accumulated with U32 pairs, so no floating-point parsing is
# needed and the result keeps double precision.
type DecParts is Data:
  DecParts{neg: Bool, ints: String, fracs: String}

def index_of_char_go(fuel: Nat, cs: List<&2, Char>, +i: Nat, +want: Char, +found: Nat) -> Nat:
  match fuel:
    case 0n:
      found
    case 1n+f:
      match cs:
        case Nil{}:
          found
        case c <> t:
          +hit = Char.is_eq(c, want)
          +next = Bool.pick(Nat, hit, i, found)
          index_of_char_go(f, t, Nat.add(i, 1n), want, next)

def index_of_char(s: String, want: Char) -> Nat:
  index_of_char_go(1000n, String.to_list(s), 0n, want, 0n)

def decimal_split(has_dot: Bool, +body: String, +neg: Bool) -> DecParts:
  match has_dot:
    case False{}:
      DecParts{neg, body, ""}
    case True{}:
      +pos = index_of_char(body, '.')
      DecParts{neg, String.take(body, pos), String.drop(body, Nat.add(pos, 1n))}

def decimal_parts(+s: String) -> DecParts:
  +neg = String.starts_with(s, "-")
  +body = Bool.pick(String, neg, String.drop(s, 1n), s)
  decimal_split(String.contains(body, "."), body, neg)

def digit_go(cs: List<&2, Char>, +acc: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case c <> t:
      digit_go(t, U32.sub(Char.to_u32(c), 48) <> acc)

def digit_list(+s: String) -> List<&2, U32>:
  digit_go(String.to_list(s), Nil{})

type FracStep is Data:
  FracStep{digits: List<&2, U32>, bit: U32}

# Double a decimal fraction (least-significant digit first) and extract the
# carried 0/1 bit. Repeating this yields the binary digits after the point.
def frac_double(ds: List<&2, U32>, +carry: U32, +out: List<&2, U32>) -> FracStep:
  match ds:
    case Nil{}:
      FracStep{List.reverse(&2, U32, out), carry}
    case d <> t:
      +v = U32.add(U32.mul(d, 2), carry)
      frac_double(t, U32.div(v, 10), U32.mod(v, 10) <> out)

def shl1_or(m: U64, bit: U32) -> U64:
  match m:
    case U64{hi, +lo}:
      U64{U32.or(U32.shln(hi, 1n), U32.shrn(lo, 31n)), U32.or(U32.shln(lo, 1n), bit)}

type FracState is Data:
  FracState{digits: List<&2, U32>, mant: U64}

def frac_step_once(step: FracStep, m: U64) -> FracState:
  match step:
    case FracStep{digits, bit}:
      FracState{digits, shl1_or(m, bit)}

def frac_step_state(st: FracState) -> FracState:
  match st:
    case FracState{digits, mant}:
      frac_step_once(frac_double(digits, 0, Nil{}), mant)

def frac_mant(st: FracState) -> U64:
  match st:
    case FracState{digits, mant}:
      mant

def frac_bits_go(fuel: Nat, st: FracState) -> U64:
  match fuel:
    case 0n:
      frac_mant(st)
    case 1n+f:
      frac_bits_go(f, frac_step_state(st))

def u64_shl_go(fuel: Nat, h: U32, +l: U32) -> U64:
  match fuel:
    case 0n:
      U64{h, l}
    case 1n+f:
      u64_shl_go(f, U32.or(U32.shln(h, 1n), U32.shrn(l, 31n)), U32.shln(l, 1n))

def u64_shr_go(fuel: Nat, +h: U32, +l: U32) -> U64:
  match fuel:
    case 0n:
      U64{h, l}
    case 1n+f:
      u64_shr_go(f, U32.shrn(h, 1n), U32.or(U32.shln(h, 31n), U32.shrn(l, 1n)))

def msb32_go(fuel: Nat, +x: U32, +n: Nat, +stop: Bool) -> Nat:
  match fuel:
    case 0n:
      Nat.sub(n, 1n)
    case 1n+f:
      +zero = U32.is_zero(x)
      +stop2 = Bool.or(stop, zero)
      +x2 = Bool.pick(U32, stop2, 0, U32.shrn(x, 1n))
      +n2 = Bool.pick(Nat, stop2, n, Nat.add(n, 1n))
      msb32_go(f, x2, n2, stop2)

def msb_of_parts(+h: U32, +l: U32) -> Nat:
  +lo = msb32_go(32n, l, 0n, False{})
  +hi = msb32_go(32n, h, 0n, False{})
  +zero = U32.is_zero(h)
  Bool.pick(Nat, zero, lo, Nat.add(32n, hi))

def msb_pair_go(pair: U32 & U32) -> Nat:
  (h, l) = pair
  msb_of_parts(h, l)

def u64_msb(pair: U32 & U32) -> Nat:
  msb_pair_go(pair)

def f64_assemble(sign: Bool, exponent: Nat, +mantissa: U64) -> SqlValue:
  match mantissa:
    case U64{mhi, mlo}:
      +exp = U32.add(U32.from_nat(exponent), 1023)
      +sbit = U32.shln(Bool.to_u32(sign), 31n)
      +hi = U32.or(U32.or(sbit, U32.shln(exp, 20n)), U32.and(mhi, 1048575))
      Real64{hi, mlo}


def or_u64(a: U64, b: U64) -> U64:
  match a b:
    case U64{ah, al} U64{bh, bl}:
      U64{U32.or(ah, bh), U32.or(al, bl)}

def u64_inc(hi: U32, +lo: U32) -> U64:
  +nl = U32.add(lo, 1)
  +ov = Bool.and(U32.is_zero(nl), U32.is_eq(lo, 4294967295))
  U64{U32.add(hi, Bool.to_u32(ov)), nl}

def u64_pick(a: U64, b: U64, cond: Bool) -> U64:
  match cond:
    case True{}:
      b
    case False{}:
      a

def mant_inc(m: U64, rb: U32) -> U64:
  match m:
    case U64{+hi, +lo}:
      u64_pick(m, u64_inc(hi, lo), U32.is_eq(rb, 1))

def frac_step_digits(step: FracStep) -> List<&2, U32>:
  match step:
    case FracStep{nds, _}:
      nds

def frac_step_bit(step: FracStep) -> U32:
  match step:
    case FracStep{_, bit}:
      bit

def frac_skip_lead(fuel: Nat, found: Bool, ds: List<&2, U32>, +lz: U32) -> List<&2, U32> & U32:
  match fuel:
    case 0n:
      (ds, lz)
    case 1n+f:
      match found:
        case True{}:
          (ds, lz)
        case False{}:
          +st = frac_double(ds, 0, Nil{})
          frac_skip_lead(f, U32.is_eq(frac_step_bit(st), 1), frac_step_digits(st), U32.add(lz, 1))

def f64_assemble_exp(sign: Bool, +exp: U32, +mantissa: U64) -> SqlValue:
  match mantissa:
    case U64{mhi, mlo}:
      +sbit = U32.shln(Bool.to_u32(sign), 31n)
      +hi = U32.or(U32.or(sbit, U32.shln(exp, 20n)), U32.and(mhi, 1048575))
      Real64{hi, mlo}

def frac_all_zero(ds: List<&2, U32>) -> Bool:
  match ds:
    case Nil{}:
      True{}
    case d <> t:
      Bool.and(U32.is_zero(d), frac_all_zero(t))

def real64_sub1_fin(pair: List<&2, U32> & U32, +neg: Bool) -> SqlValue:
  (nds, +lz) = pair
  +fbits = frac_bits_go(53n, FracState{nds, U64{0, 0}})
  +m = u64_shr_go(1n, u64h_hi(fbits), u64h_lo(fbits))
  +rb = U32.and(u64h_lo(fbits), 1)
  +mant = mant_inc(m, rb)
  +exp = U32.sub(1023, lz)
  f64_assemble_exp(neg, exp, mant)

def real64_sub1(all_zero: Bool, +ds: List<&2, U32>, +neg: Bool) -> SqlValue:
  match all_zero:
    case True{}:
      Real64{U32.shln(Bool.to_u32(neg), 31n), 0}
    case False{}:
      real64_sub1_fin(frac_skip_lead(1022n, False{}, ds, 0), neg)

def mant_wide(+p: Nat, +hi: U32, +lo: U32, +neg: Bool) -> SqlValue:
  +sh = Nat.sub(p, 52n)
  +m = u64_shr_go(sh, hi, lo)
  +d = u64_shr_go(Nat.sub(sh, 1n), hi, lo)
  +rb = U32.and(u64h_lo(d), 1)
  +mant = mant_inc(m, rb)
  f64_assemble(neg, p, mant)

def mant_hl_choose(wide: Bool, +p: Nat, +hi: U32, +lo: U32, +fracs: String, +neg: Bool) -> SqlValue:
  match wide:
    case True{}:
      mant_wide(p, hi, lo, neg)
    case False{}:
      +shift = Nat.sub(52n, p)
      +m = u64_shl_go(shift, hi, lo)
      +fbits = frac_bits_go(53n, FracState{List.reverse(&2, U32, digit_list(fracs)), U64{0, 0}})
      +align = Nat.add(p, 1n)
      +aligned = u64_shr_go(align, u64h_hi(fbits), u64h_lo(fbits))
      +discard = u64_shr_go(p, u64h_hi(fbits), u64h_lo(fbits))
      +roundbit = U32.and(u64h_lo(discard), 1)
      +mant = mant_inc(or_u64(m, aligned), roundbit)
      f64_assemble(neg, p, mant)

def mant_hl(+p: Nat, +hi: U32, +lo: U32, +fracs: String, +neg: Bool) -> SqlValue:
  mant_hl_choose(Nat.is_gt(p, 52n), p, hi, lo, fracs, neg)

def mant_split(p: Nat, whole: U32 & U32, +fracs: String, +neg: Bool) -> SqlValue:
  (h, l) = whole
  mant_hl(p, h, l, fracs, neg)

def real64_hl_zero(is_zero: Bool, +hi: U32, +lo: U32, +fracs: String, +neg: Bool) -> SqlValue:
  match is_zero:
    case True{}:
      +ds = List.reverse(&2, U32, digit_list(fracs))
      real64_sub1(frac_all_zero(ds), ds, neg)
    case False{}:
      +p = msb_of_parts(hi, lo)
      mant_hl(p, hi, lo, fracs, neg)

def real64_hl(+hi: U32, +lo: U32, +fracs: String, +neg: Bool) -> SqlValue:
  real64_hl_zero(Bool.and(U32.is_zero(hi), U32.is_zero(lo)), hi, lo, fracs, neg)

def real64_whole(pair: U32 & U32, +fracs: String, +neg: Bool) -> SqlValue:
  (h, l) = pair
  real64_hl(h, l, fracs, neg)

def real64_from_ints(+neg: Bool, +ints: String, +fracs: String) -> SqlValue:
  real64_whole(digits_to_u64(1000n, ints, 0, 0), fracs, neg)

def real64_parts(p: DecParts) -> SqlValue:
  match p:
    case DecParts{neg, ints, fracs}:
      real64_from_ints(neg, ints, fracs)

def real64_decimal(+s: String) -> SqlValue:
  real64_parts(decimal_parts(s))

def parse_number(+s: String) -> SqlValue:
  has_dot_choose(s, String.contains(s, "."))



def lower_choose(s: String, lower: String) -> SqlValue:
  match lower:
    case "null":
      Null{}
    case "true":
      Int{1}
    case "false":
      Int{0}
    case _:
      parse_number(s)


def parse_value(+s: String) -> SqlValue:
  lower_choose(s, String.to_lower(s))

# Long decimal literals keep binary64 precision; short ones stay F32 for
# backwards compatibility with the engine's float arithmetic.
def number_literal(+s: String) -> SqlValue:
  +fragment = String.contains(s, ".")
  +n = U32.from_nat(String.length(s))
  +wide = Bool.and(fragment, U32.is_ge(n, 12))
  Bool.pick(SqlValue, wide, real64_decimal(s), parse_value(s))

# Length-prefixed encoding, shared by the storage layer and the wire
# protocol. A cell is <tag><payload> where text and blob payloads start
# with an octet count followed by ':'.

def encode(+v: SqlValue) -> String:
  match v:
    case Bool{b}:
      Bool.pick(String, b, "BT;", "BF;")
    case Null{}:
      "N;"
    case Int{x}:
      String.append("I", String.append(int_show(x), ";"))
    case Real{x}:
      String.append("R", String.append(F32.show(x), ";"))
    case Int64{hi, lo}:
      String.append("J", String.append(hex8(hi), hex8(lo)))
    case Real64{hi, lo}:
      String.append("D", String.append(hex8(hi), hex8(lo)))
    case Str{x}:
      +n = String.length(x)
      String.append("T", String.append(digits_of_nat(n), String.append(":", x)))
    case Blob{x}:
      +n = blob_len(x)
      String.append("B", String.append(U32.show(n), String.append(":", hex_bytes(x))))

def pair_select(a: Nat & String, b: Nat & String, digit: Bool) -> Nat & String:
  match digit:
    case True{}:
      a
    case False{}:
      b

def take_digits_mode(fuel: Nat, mode: Nat, is_dig: Bool, s: String, +c: Char, +acc: Nat) -> Nat & String:
  match fuel:
    case 0n:
      (acc, s)
    case 1n+f:
      match mode:
        case 0n:
          match s:
            case SNil{}:
              (acc, SNil{})
            case SCon{+ch, t}:
              +code = Char.to_u32(ch)
              +dig = Bool.and(U32.is_ge(code, 48), U32.is_le(code, 57))
              take_digits_mode(f, 1n, dig, t, ch, acc)
        case _:
          match is_dig:
            case True{}:
              +d = Nat.add(Nat.mul(acc, 10n), U32.to_nat(U32.sub(Char.to_u32(c), 48)))
              take_digits_mode(f, 0n, False{}, s, c, d)
            case False{}:
              (acc, SCon{c, s})

def take_digits(+s: String, +acc: Nat) -> Nat & String:
  take_digits_mode(Nat.add(Nat.mul(String.length(s), 2n), 2n), 0n, False{}, s, '0', acc)

def decode_length_rest(n: Nat, rest: String) -> Maybe<&1, Nat & String>:
  match rest:
    case SCon{':', body}:
      Some{(n, body)}
    case _:
      None{}

def decode_length_fin(got: Nat & String) -> Maybe<&1, Nat & String>:
  (n, rest) = got
  decode_length_rest(n, rest)

def decode_length(s: String) -> Maybe<&1, Nat & String>:
  decode_length_fin(take_digits(s, 0n))

def length_ok(n: Nat, cut: String, after: String, ok: Bool) -> Maybe<&1, String & String>:
  match ok:
    case True{}:
      Some{(cut, after)}
    case False{}:
      None{}

def decode_tail(+n: Nat, +body: String) -> Maybe<&1, String & String>:
  +cut = String.take(body, n)
  +rest = String.drop(body, n)
  length_ok(n, cut, rest, Nat.is_eq(String.length(cut), n))

def hex_lower(+x: U32, ok: Bool) -> Maybe<&2, U32>:
  match ok:
    case True{}:
      Some{U32.sub(x, 87)}
    case False{}:
      None{}

def hex_upper(+x: U32, ok: Bool) -> Maybe<&2, U32>:
  match ok:
    case True{}:
      Some{U32.sub(x, 55)}
    case False{}:
      hex_lower(x, Bool.and(U32.is_ge(x, 97), U32.is_le(x, 102)))

def hex_val_choose(+x: U32, digit: Bool) -> Maybe<&2, U32>:
  match digit:
    case True{}:
      Some{U32.sub(x, 48)}
    case False{}:
      hex_upper(x, Bool.and(U32.is_ge(x, 65), U32.is_le(x, 70)))

def hex_val(c: Char) -> Maybe<&2, U32>:
  +x = Char.to_u32(c)
  hex_val_choose(x, Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57)))

def unhex_pair(hi: Maybe<&2, U32>, lo: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match hi lo:
    case Some{h} Some{l}:
      Some{U32.add(U32.mul(h, 16), l)}
    case _ _:
      None{}

def pair_or(pair: Maybe<&2, U32>, default: U32) -> U32:
  match pair:
    case Some{v}:
      v
    case None{}:
      default

def unhex(s: String, acc: List<&2, U32>) -> List<&2, U32>:
  match s:
    case SCon{a, SCon{b, t}}:
      v = pair_or(unhex_pair(hex_val(a), hex_val(b)), 0)
      unhex(t, v <> acc)
    case _:
      List.reverse(&2, U32, acc)

def pick_semi(a: Maybe<&1, String & String>, b: Maybe<&1, String & String>, cond: Bool) -> Maybe<&1, String & String>:
  match cond:
    case True{}:
      a
    case False{}:
      b

def take_until_semi_go(s: String, +acc: String) -> Maybe<&1, String & String>:
  match s:
    case SNil{}:
      None{}
    case SCon{+c, +t}:
      pick_semi(Some{(String.reverse(acc), t)}, take_until_semi_go(t, SCon{c, acc}), Char.is_eq(c, ';'))

def decode_real_parsed(after: String, parsed: Maybe<&2, F32>) -> Maybe<&1, SqlValue & String>:
  match parsed:
    case Some{x}:
      Some{(Real{x}, after)}
    case None{}:
      None{}

def decode_real_semi(got: Maybe<&1, String & String>) -> Maybe<&1, SqlValue & String>:
  match got:
    case Some{(raw, after)}:
      decode_real_parsed(after, F32.read(raw))
    case None{}:
      None{}

def decode_int_signed_ok(after: String, neg: Bool, body: String, all_digits: Bool) -> Maybe<&1, SqlValue & String>:
  match all_digits:
    case True{}:
      +v = digits_to_u32(body, 0)
      +sv = pick_u32(v, negate_int(v), neg)
      Some{(Int{sv}, after)}
    case False{}:
      None{}

def all_ascii_digits(s: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{c, t}:
      +code = Char.to_u32(c)
      Bool.and(Bool.and(U32.is_ge(code, 48), U32.is_le(code, 57)), all_ascii_digits(t))

def decode_int_nonempty(after: String, neg: Bool, +body: String, empty: Bool) -> Maybe<&1, SqlValue & String>:
  match empty:
    case True{}:
      None{}
    case False{}:
      decode_int_signed_ok(after, neg, body, all_ascii_digits(body))

def decode_int_raw(+raw: String, after: String) -> Maybe<&1, SqlValue & String>:
  +neg = String.starts_with(raw, "-")
  +body = Bool.pick(String, neg, String.drop(raw, 1n), raw)
  decode_int_nonempty(after, neg, body, String.is_empty(body))

def decode_int_semi(got: Maybe<&1, String & String>) -> Maybe<&1, SqlValue & String>:
  match got:
    case Some{(raw, after)}:
      decode_int_raw(raw, after)
    case None{}:
      None{}

def decode_text_fin(got: Maybe<&1, String & String>) -> Maybe<&1, SqlValue & String>:
  match got:
    case Some{(cut, after)}:
      Some{(Str{cut}, after)}
    case None{}:
      None{}

def decode_text(n: Nat, body: String) -> Maybe<&1, SqlValue & String>:
  decode_text_fin(decode_tail(n, body))

def decode_blob_fin(got: Maybe<&1, String & String>) -> Maybe<&1, SqlValue & String>:
  match got:
    case Some{(cut, after)}:
      Some{(Blob{unhex(cut, Nil{})}, after)}
    case None{}:
      None{}

def decode_blob(n: Nat, body: String) -> Maybe<&1, SqlValue & String>:
  decode_blob_fin(decode_tail(Nat.mul(n, 2n), body))

def decode_prefixed(n: Nat, body: String, text: Bool) -> Maybe<&1, SqlValue & String>:
  match text:
    case True{}:
      decode_text(n, body)
    case False{}:
      decode_blob(n, body)

def decode_length_case(rest: String, text: Bool, dl: Maybe<&1, Nat & String>) -> Maybe<&1, SqlValue & String>:
  match dl:
    case Some{(n, body)}:
      decode_prefixed(n, body, text)
    case None{}:
      None{}

def decode_bool_or_blob(+rest: String) -> Maybe<&1, SqlValue & String>:
  match rest:
    case SCon{'T', SCon{';', after}}:
      Some{(Bool{True{}}, after)}
    case SCon{'F', SCon{';', after}}:
      Some{(Bool{False{}}, after)}
    case other:
      decode_length_case(other, False{}, decode_length(other))

def is_some_u32(m: Maybe<&2, U32>) -> Bool:
  match m:
    case Some{_}:
      True{}
    case None{}:
      False{}

def all_hex_chars(s: String) -> Bool:
  match s:
    case SNil{}:
      True{}
    case SCon{c, t}:
      Bool.and(is_some_u32(hex_val(c)), all_hex_chars(t))

def hex_to_u32_go(s: String, acc: U32) -> U32:
  match s:
    case SNil{}:
      acc
    case SCon{c, t}:
      hex_to_u32_go(t, U32.add(U32.mul(acc, 16), pair_or(hex_val(c), 0)))

def hex_to_u32(fuel: Nat, mode: Nat, +s: String, acc: U32, empty: Bool) -> U32:
  hex_to_u32_go(s, acc)

def bits_value(tag: U32, +hi: U32, +lo: U32) -> SqlValue:
  match tag:
    case 74:
      Int64{hi, lo}
    case _:
      Real64{hi, lo}

def decode_bits64_ok(tag: U32, +rest: String, ok: Bool) -> Maybe<&1, SqlValue & String>:
  match ok:
    case True{}:
      +hi_text = String.take(rest, 8n)
      +lo_text = String.take(String.drop(rest, 8n), 8n)
      +after = String.drop(rest, 16n)
      +hi = hex_to_u32_go(hi_text, 0)
      +lo = hex_to_u32_go(lo_text, 0)
      +v : SqlValue = bits_value(tag, hi, lo)
      Some{(v, after)}
    case False{}:
      None{}

def decode_bits64(tag: U32, +rest: String) -> Maybe<&1, SqlValue & String>:
  +head16 = String.take(rest, 16n)
  +ok = Bool.and(Nat.is_eq(String.length(head16), 16n), all_hex_chars(head16))
  decode_bits64_ok(tag, rest, ok)

def decode_null_semi(rest: String) -> Maybe<&1, SqlValue & String>:
  match rest:
    case SCon{';', after}:
      Some{(Null{}, after)}
    case _:
      None{}

def decode_body(tag: Char, +rest: String, code: U32) -> Maybe<&1, SqlValue & String>:
  match code:
    case 78:
      decode_null_semi(rest)
    case 73:
      decode_int_semi(take_until_semi_go(rest, SNil{}))
    case 74:
      decode_bits64(74, rest)
    case 68:
      decode_bits64(68, rest)
    case 82:
      decode_real_semi(take_until_semi_go(rest, SNil{}))
    case 84:
      decode_length_case(rest, True{}, decode_length(rest))
    case 66:
      decode_bool_or_blob(rest)
    case _:
      None{}

def decode_one_tail(got: Maybe<&1, SqlValue & String>) -> Maybe<&2, SqlValue>:
  match got:
    case Some{(v, _)}:
      Some{v}
    case None{}:
      None{}

def decode(s: String) -> Maybe<&1, SqlValue & String>:
  match s:
    case SNil{}:
      None{}
    case SCon{+tag, rest}:
      decode_body(tag, rest, Char.to_u32(tag))

def decode_one(s: String) -> Maybe<&2, SqlValue>:
  decode_one_tail(decode(s))
