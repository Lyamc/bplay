# Ascon: Ascon-Hash256 and Ascon-AEAD128 (NIST SP 800-232) in pure Bend.
#
# Bend has no U64, so a 64-bit Ascon lane is a Data pair of two U32 halves:
# Lane{hi, lo} is the value hi * 2^32 + lo. Bytes load into a lane
# little-endian (lo from bytes 0..3, hi from bytes 4..7), matching the
# reference's memcpy + little-endian U64 reads.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type Lane is Data:
  Lane{hi: U32, lo: U32}

type State is Data:
  State{x0: Lane, x1: Lane, x2: Lane, x3: Lane, x4: Lane}

# Lane arithmetic and byte conversion
# -----------------------------------

def xor_lane(a: Lane, b: Lane) -> Lane:
  match a:
    case Lane{hi, lo}:
      match b:
        case Lane{hi2, lo2}:
          Lane{U32.xor(hi, hi2), U32.xor(lo, lo2)}

def and_lane(a: Lane, b: Lane) -> Lane:
  match a:
    case Lane{hi, lo}:
      match b:
        case Lane{hi2, lo2}:
          Lane{U32.and(hi, hi2), U32.and(lo, lo2)}

def or_lane(a: Lane, b: Lane) -> Lane:
  match a:
    case Lane{hi, lo}:
      match b:
        case Lane{hi2, lo2}:
          Lane{U32.or(hi, hi2), U32.or(lo, lo2)}

def not_lane(v: Lane) -> Lane:
  match v:
    case Lane{hi, lo}:
      Lane{U32.not(hi), U32.not(lo)}

def swap_lane(v: Lane) -> Lane:
  match v:
    case Lane{hi, lo}:
      Lane{lo, hi}

# Read 8 bytes little-endian into a lane (missing bytes read as zero).
def lane_of_bytes(+bs: List<&2, U32>) -> Lane:
  Lane{B.u32le_at(bs, 4n), B.u32le_at(bs, 0n)}

# Write a lane as 8 bytes little-endian.
def lane_bytes(v: Lane) -> List<&2, U32>:
  match v:
    case Lane{hi, lo}:
      B.append(B.u32_le(lo), B.u32_le(hi))

# Rotate the two U32 halves of a lane left by r, with 0 <= r < 32.
# Both shift amounts stay in 1..31, so no U32 shift ever reaches 32.
def rotl32_lane(v: Lane, r: Nat) -> Lane:
  match v:
    case Lane{+hi, +lo}:
      match r:
        case 0n:
          Lane{hi, lo}
        case 1n+p:
          +rr : Nat = 1n+p
          +sh = Nat.sub(32n, rr)
          Lane{U32.or(U32.shln(hi, rr), U32.shrn(lo, sh)),
               U32.or(U32.shln(lo, rr), U32.shrn(hi, sh))}

# Rotate a 64-bit lane left by n, with 0 <= n < 64. A rotation by 32 swaps
# the halves; the rest is a rotation of each half by n mod 32.
def rotl64(+v: Lane, n: Nat) -> Lane:
  match n:
    case 0n:
      v
    case 1n+p:
      +n2 : Nat = 1n+p
      +half = Bool.pick(Lane, Nat.is_ge(n2, 32n), swap_lane(v), v)
      rotl32_lane(half, Nat.mod(n2, 32n))

# Rotate right by n, as the Ascon linear layer is written in the reference.
def rotr64(+v: Lane, +n: Nat) -> Lane:
  match n:
    case 0n:
      v
    case 1n+p:
      rotl64(v, Nat.sub(64n, 1n+p))

# PAD(n) = 1 << (8n): the padding bit after n trailing bytes. For n >= 4 the
# bit lives in the high half, so the shift is taken modulo 32.
def pad_lane(+n: Nat) -> Lane:
  +sh = Nat.mod(Nat.mul(8n, n), 32n)
  +bit = U32.shln(1, sh)
  Bool.pick(Lane, Nat.is_lt(n, 4n), Lane{0, bit}, Lane{bit, 0})

# Mask keeping the bytes above the low n (0 <= n < 8).
def mask_lane(+n: Nat) -> Lane:
  +full = U32.not(0)
  +sh = Nat.mod(Nat.mul(8n, n), 32n)
  +sh_hi = Nat.mod(Nat.mul(8n, Nat.sub(n, 4n)), 32n)
  Bool.pick(Lane, Nat.is_lt(n, 4n), Lane{full, U32.shln(full, sh)},
    Lane{U32.shln(full, sh_hi), 0})

# State field access and updates
# ------------------------------

def get0(s: State) -> Lane:
  match s:
    case State{v, _, _, _, _}:
      v

def get1(s: State) -> Lane:
  match s:
    case State{_, v, _, _, _}:
      v

def get2(s: State) -> Lane:
  match s:
    case State{_, _, v, _, _}:
      v

def get3(s: State) -> Lane:
  match s:
    case State{_, _, _, v, _}:
      v

def get4(s: State) -> Lane:
  match s:
    case State{_, _, _, _, v}:
      v

def xor0(s: State, v: Lane) -> State:
  match s:
    case State{a, b, c, d, e}:
      State{xor_lane(a, v), b, c, d, e}

def xor1(s: State, v: Lane) -> State:
  match s:
    case State{a, b, c, d, e}:
      State{a, xor_lane(b, v), c, d, e}

def xor2(s: State, v: Lane) -> State:
  match s:
    case State{a, b, c, d, e}:
      State{a, b, xor_lane(c, v), d, e}

def xor3(s: State, v: Lane) -> State:
  match s:
    case State{a, b, c, d, e}:
      State{a, b, c, xor_lane(d, v), e}

def xor4(s: State, v: Lane) -> State:
  match s:
    case State{a, b, c, d, e}:
      State{a, b, c, d, xor_lane(e, v)}

# The permutation
# ---------------
# Round constants for the 12 rounds (SP 800-232).

def rcs() -> List<&2, U32>:
  [240, 225, 210, 195, 180, 165, 150, 135, 120, 105, 90, 75]

def round(+s: State, +rc: U32) -> State:
  match s:
    case State{+x0, +x1, +x2, +x3, +x4}:
      # Constant addition and the pre-mix.
      +w0 = xor_lane(x0, x4)
      +w4 = xor_lane(x4, x3)
      +w2 = xor_lane(xor_lane(x2, Lane{0, rc}), x1)
      # Chi (with ~ on the operand, exactly as in the reference).
      +t0 = xor_lane(w0, and_lane(not_lane(x1), w2))
      +t1 = xor_lane(x1, and_lane(not_lane(w2), x3))
      +t2 = xor_lane(w2, and_lane(not_lane(x3), w4))
      +t3 = xor_lane(x3, and_lane(not_lane(w4), w0))
      +t4 = xor_lane(w4, and_lane(not_lane(w0), x1))
      # Post-mix.
      +u1 = xor_lane(t1, t0)
      +u0 = xor_lane(t0, t4)
      +u3 = xor_lane(t3, t2)
      +u2 = not_lane(t2)
      # Linear layer.
      State{xor_lane(u0, xor_lane(rotr64(u0, 19n), rotr64(u0, 28n))),
            xor_lane(u1, xor_lane(rotr64(u1, 61n), rotr64(u1, 39n))),
            xor_lane(u2, xor_lane(rotr64(u2, 1n), rotr64(u2, 6n))),
            xor_lane(u3, xor_lane(rotr64(u3, 10n), rotr64(u3, 17n))),
            xor_lane(t4, xor_lane(rotr64(t4, 7n), rotr64(t4, 41n)))}

def perm.go(fuel: Nat, +s: State, +rcs: List<&2, U32>, +i: Nat) -> State:
  match fuel:
    case 0n:
      s
    case 1n+f:
      perm.go(f, round(s, B.get(rcs, i)), rcs, Nat.add(i, 1n))

# P12 (nr = 12), P8 (nr = 8) or P6 (nr = 6): nr rounds starting at RC[12 - nr].
def perm(+s: State, +nr: Nat) -> State:
  perm.go(nr, s, rcs(), Nat.sub(12n, nr))

# Ascon-Hash256 (rate 8)
# ---------------------

def hash_iv() -> State:
  # ASCON_HASH_IV = 0x0000080100cc0002
  State{Lane{2049, 13369346}, Lane{0, 0}, Lane{0, 0}, Lane{0, 0}, Lane{0, 0}}

# Absorb 8-byte blocks, then the final (< 8 byte) chunk with its padding bit.
def hash_absorb(msg: List<&2, U32>, +s: State) -> State:
  match msg:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> rest:
      hash_absorb(rest, perm(xor0(s, lane_of_bytes([b0, b1, b2, b3, b4, b5, b6, b7])), 12n))
    case +rem:
      +n = B.length(rem)
      perm(xor0(s, xor_lane(lane_of_bytes(rem), pad_lane(n))), 12n)

def squeeze.go(fuel: Nat, +s: State, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      match f:
        case 0n:
          B.append(acc, lane_bytes(get0(s)))
        case _:
          squeeze.go(f, perm(s, 12n), B.append(acc, lane_bytes(get0(s))))

def hash256(msg: List<&2, U32>) -> List<&2, U32>:
  squeeze.go(4n, hash_absorb(msg, perm(hash_iv(), 12n)), Nil{})

# Ascon-AEAD128 (rate 16)
# ----------------------

def aead_iv() -> Lane:
  # ASCON_128A_IV = 0x00001000808c0001
  Lane{4096, 2156658689}

# Domain separation constant: 0x80 in the top byte (0x80 << 56).
def dsep() -> Lane:
  Lane{2147483648, 0}

def aead_init(+key: List<&2, U32>, +nonce: List<&2, U32>) -> State:
  +k0 = lane_of_bytes(key)
  +k1 = lane_of_bytes(B.drop(key, 8n))
  +s = perm(State{aead_iv(), k0, k1, lane_of_bytes(nonce), lane_of_bytes(B.drop(nonce, 8n))}, 12n)
  xor4(xor3(s, k0), k1)

def ad_tail(+ad: List<&2, U32>, +s: State) -> State:
  +n = B.length(ad)
  +s_hi = xor1(xor0(s, lane_of_bytes(ad)),
               xor_lane(lane_of_bytes(B.drop(ad, 8n)), pad_lane(Nat.sub(n, 8n))))
  +s_lo = xor0(s, xor_lane(lane_of_bytes(ad), pad_lane(n)))
  perm(Bool.pick(State, Nat.is_ge(n, 8n), s_hi, s_lo), 8n)

# Full 16-byte AD blocks, then the padded tail (always, once AD is non-empty).
def ad_blocks(ad: List<&2, U32>, +s: State) -> State:
  match ad:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> rest:
      ad_blocks(rest, perm(xor1(xor0(s, lane_of_bytes([b0, b1, b2, b3, b4, b5, b6, b7])),
                                 lane_of_bytes([b8, b9, b10, b11, b12, b13, b14, b15])), 8n))
    case +rem:
      ad_tail(rem, s)

def absorb_ad(+ad: List<&2, U32>, +s: State) -> State:
  match ad:
    case Nil{}:
      s
    case +rem:
      ad_blocks(rem, s)

def finalize(+s: State, +k0: Lane, +k1: Lane) -> State:
  +s1 = xor3(xor2(s, k0), k1)
  +s2 = perm(s1, 12n)
  xor4(xor3(s2, k0), k1)

def enc_tail(+msg: List<&2, U32>, +s: State, +acc: List<&2, U32>, +k0: Lane, +k1: Lane) -> List<&2, U32>:
  +n = B.length(msg)
  +ge8 = Nat.is_ge(n, 8n)
  # n >= 8: the message fills x0 and part of x1.
  +sx_hi = xor1(xor0(s, lane_of_bytes(msg)), lane_of_bytes(B.drop(msg, 8n)))
  +cx_hi = B.append(acc, B.append(lane_bytes(get0(sx_hi)),
                                  B.take(lane_bytes(get1(sx_hi)), Nat.sub(n, 8n))))
  +sp_hi = xor1(sx_hi, pad_lane(Nat.sub(n, 8n)))
  # n < 8: the message fills part of x0.
  +sx_lo = xor0(s, lane_of_bytes(msg))
  +cx_lo = B.append(acc, B.take(lane_bytes(get0(sx_lo)), n))
  +sp_lo = xor0(sx_lo, pad_lane(n))
  +sf = finalize(Bool.pick(State, ge8, sp_hi, sp_lo), k0, k1)
  B.append(Bool.pick(List<&2, U32>, ge8, cx_hi, cx_lo),
           B.append(lane_bytes(get3(sf)), lane_bytes(get4(sf))))

def enc_msg(msg: List<&2, U32>, +s: State, +acc: List<&2, U32>, +k0: Lane, +k1: Lane) -> List<&2, U32>:
  match msg:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> rest:
      +s2 = xor1(xor0(s, lane_of_bytes([b0, b1, b2, b3, b4, b5, b6, b7])),
                     lane_of_bytes([b8, b9, b10, b11, b12, b13, b14, b15]))
      +out = B.append(acc, B.append(lane_bytes(get0(s2)), lane_bytes(get1(s2))))
      enc_msg(rest, perm(s2, 8n), out, k0, k1)
    case rem:
      enc_tail(rem, s, acc, k0, k1)

# Returns ciphertext || 16-byte tag.
def aead_encrypt(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +s = xor4(absorb_ad(ad, aead_init(key, nonce)), dsep())
  enc_msg(msg, s, Nil{}, lane_of_bytes(key), lane_of_bytes(B.drop(key, 8n)))

def dec_tail(+ct: List<&2, U32>, +s: State, +acc: List<&2, U32>, +k0: Lane, +k1: Lane, +tag: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  +n = B.length(ct)
  +ge8 = Nat.is_ge(n, 8n)
  +c0 = lane_of_bytes(ct)
  +c1 = lane_of_bytes(B.drop(ct, 8n))
  # n >= 8 branch.
  +m_hi = B.append(acc, B.append(lane_bytes(xor_lane(get0(s), c0)),
                                 B.take(lane_bytes(xor_lane(get1(s), c1)), Nat.sub(n, 8n))))
  +s1_hi = xor_lane(or_lane(and_lane(get1(s), mask_lane(Nat.sub(n, 8n))), c1),
                    pad_lane(Nat.sub(n, 8n)))
  +st_hi : State = State{c0, s1_hi, get2(s), get3(s), get4(s)}
  # n < 8 branch.
  +m_lo = B.append(acc, B.take(lane_bytes(xor_lane(get0(s), c0)), n))
  +s0_lo = xor_lane(or_lane(and_lane(get0(s), mask_lane(n)), c0), pad_lane(n))
  +st_lo : State = State{s0_lo, get1(s), get2(s), get3(s), get4(s)}
  +sf = finalize(Bool.pick(State, ge8, st_hi, st_lo), k0, k1)
  +ok = B.eq(B.append(lane_bytes(get3(sf)), lane_bytes(get4(sf))), tag)
  Bool.pick(Maybe<&2, List<&2, U32>>, ok,
    Some{Bool.pick(List<&2, U32>, ge8, m_hi, m_lo)}, None{})

def dec_msg(ct: List<&2, U32>, +s: State, +acc: List<&2, U32>, +k0: Lane, +k1: Lane, +tag: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ct:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> rest:
      +c0 = lane_of_bytes([b0, b1, b2, b3, b4, b5, b6, b7])
      +c1 = lane_of_bytes([b8, b9, b10, b11, b12, b13, b14, b15])
      +m = B.append(lane_bytes(xor_lane(get0(s), c0)), lane_bytes(xor_lane(get1(s), c1)))
      dec_msg(rest, perm(State{c0, c1, get2(s), get3(s), get4(s)}, 8n), B.append(acc, m), k0, k1, tag)
    case rem:
      dec_tail(rem, s, acc, k0, k1, tag)

# Returns the plaintext when the tag matches, None otherwise.
def aead_decrypt(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  +n = B.length(ct)
  +body = B.take(ct, Nat.sub(n, 16n))
  +tag = B.drop(ct, Nat.sub(n, 16n))
  +k0 = lane_of_bytes(key)
  +k1 = lane_of_bytes(B.drop(key, 8n))
  +s = xor4(absorb_ad(ad, aead_init(key, nonce)), dsep())
  dec_msg(body, s, Nil{}, k0, k1, tag)
