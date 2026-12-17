# Sha3: Keccak-f[1600], SHA-3 (FIPS 202) and SHAKE, one-shot over byte
# strings (List<&2, U32>, big-endian bytes). This is the single SHA-3 of
# bcrypto: everything imports it from here.
#
# Bend has no U64, so a 64-bit Keccak lane is a Data pair of two U32 halves:
# Lane{hi, lo} is the value hi * 2^32 + lo. Every lane operation below is
# written on that representation.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type Lane is Data:
  Lane{hi: U32, lo: U32}

def zeros25() -> List<&2, Lane>:
  List.replicate(Lane, 25n, Lane{0, 0})

# Lane arithmetic
# ---------------

def xor_lane(a: Lane, b: Lane) -> Lane:
  match a:
    case Lane{hi, lo}:
      match b:
        case Lane{hi2, lo2}:
          Lane{U32.xor(hi, hi2), U32.xor(lo, lo2)}

# 64-bit addition: add the low halves, carry into the high halves.
def add_lane(a: Lane, b: Lane) -> Lane:
  match a:
    case Lane{hi, +lo}:
      match b:
        case Lane{hi2, lo2}:
          +slo = U32.add(lo, lo2)
          +carry = Bool.pick(U32, U32.is_lt(slo, lo), 1, 0)
          Lane{U32.add(U32.add(hi, hi2), carry), slo}

def and_lane(a: Lane, b: Lane) -> Lane:
  match a:
    case Lane{hi, lo}:
      match b:
        case Lane{hi2, lo2}:
          Lane{U32.and(hi, hi2), U32.and(lo, lo2)}

def not_lane(v: Lane) -> Lane:
  match v:
    case Lane{hi, lo}:
      Lane{U32.not(hi), U32.not(lo)}

def swap_lane(v: Lane) -> Lane:
  match v:
    case Lane{hi, lo}:
      Lane{lo, hi}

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
          +s = Nat.sub(32n, rr)
          Lane{U32.or(U32.shln(hi, rr), U32.shrn(lo, s)),
               U32.or(U32.shln(lo, rr), U32.shrn(hi, s))}

# Rotate a 64-bit lane left by n, with 0 <= n < 64. A rotation by 32 swaps the
# halves; the rest is a rotation by n mod 32 of each half.
def rotl_lane(+v: Lane, n: Nat) -> Lane:
  match n:
    case 0n:
      v
    case 1n+p:
      +n2 : Nat = 1n+p
      +half = Bool.pick(Lane, Nat.is_ge(n2, 32n), swap_lane(v), v)
      rotl32_lane(half, Nat.mod(n2, 32n))

# State indexing
# --------------

def get_lane.go(xs: List<&2, Lane>, i: Nat) -> Lane:
  match xs:
    case Nil{}:
      Lane{0, 0}
    case Con{h, t}:
      match i:
        case 0n:
          h
        case 1n+p:
          get_lane.go(t, p)

def get_lane(xs: List<&2, Lane>, i: Nat) -> Lane:
  get_lane.go(xs, i)

# Rotation offsets for rho, indexed by the source lane x + 5y.
def rho_offsets() -> List<&2, U32>:
  [0, 1, 62, 28, 27, 36, 44, 6, 55, 20, 3, 10, 43, 25, 39, 41, 45, 15, 21, 8, 18, 2, 61, 56, 14]

# theta
# -----

# Parity of column x: A[x,0] ^ A[x,1] ^ ... ^ A[x,4].
def col(+s: List<&2, Lane>, fuel: Nat, +i: Nat, acc: Lane) -> Lane:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      col(s, f, Nat.add(i, 5n), xor_lane(acc, get_lane(s, i)))

def d_at(+cs: List<&2, Lane>, +x: Nat) -> Lane:
  +p = get_lane(cs, Nat.mod(Nat.add(x, 4n), 5n))
  +q = get_lane(cs, Nat.mod(Nat.add(x, 1n), 5n))
  xor_lane(p, rotl_lane(q, 1n))

def theta_apply.go(+s: List<&2, Lane>, +ds: List<&2, Lane>, fuel: Nat, +i: Nat, acc: List<&2, Lane>) -> List<&2, Lane>:
  match fuel:
    case 0n:
      List.reverse(&2, Lane, acc)
    case 1n+f:
      +v = xor_lane(get_lane(s, i), get_lane(ds, Nat.mod(i, 5n)))
      theta_apply.go(s, ds, f, Nat.add(i, 1n), v <> acc)

def theta(+s: List<&2, Lane>) -> List<&2, Lane>:
  +cs : List<&2, Lane> = [col(s, 5n, 0n, Lane{0, 0}), col(s, 5n, 1n, Lane{0, 0}),
         col(s, 5n, 2n, Lane{0, 0}), col(s, 5n, 3n, Lane{0, 0}),
         col(s, 5n, 4n, Lane{0, 0})]
  +ds : List<&2, Lane> = [d_at(cs, 0n), d_at(cs, 1n), d_at(cs, 2n), d_at(cs, 3n), d_at(cs, 4n)]
  theta_apply.go(s, ds, 25n, 0n, Nil{})

# rho and pi
# ----------
# B[y, (2x + 3y) mod 5] = rotl(A[x, y], rho[x + 5y]). Build B in destination
# order: for destination (dx, dy) the source is y = dx and x = (dx + 3dy) mod 5.

def rho_pi.go(+s: List<&2, Lane>, +rs: List<&2, U32>, fuel: Nat, +j: Nat, acc: List<&2, Lane>) -> List<&2, Lane>:
  match fuel:
    case 0n:
      List.reverse(&2, Lane, acc)
    case 1n+f:
      +dx = Nat.mod(j, 5n)
      +dy = Nat.div(j, 5n)
      +x = Nat.mod(Nat.add(dx, Nat.mul(3n, dy)), 5n)
      +src = Nat.add(x, Nat.mul(5n, dx))
      +v = rotl_lane(get_lane(s, src), U32.to_nat(B.get(rs, src)))
      rho_pi.go(s, rs, f, Nat.add(j, 1n), v <> acc)

def rho_pi(s: List<&2, Lane>) -> List<&2, Lane>:
  rho_pi.go(s, rho_offsets(), 25n, 0n, Nil{})

# chi
# ---
# A'[x, y] = B[x, y] ^ (~B[x+1, y] & B[x+2, y]).

def chi.go(+b: List<&2, Lane>, fuel: Nat, +i: Nat, acc: List<&2, Lane>) -> List<&2, Lane>:
  match fuel:
    case 0n:
      List.reverse(&2, Lane, acc)
    case 1n+f:
      +x = Nat.mod(i, 5n)
      +y = Nat.div(i, 5n)
      +i1 = Nat.add(Nat.mod(Nat.add(x, 1n), 5n), Nat.mul(5n, y))
      +i2 = Nat.add(Nat.mod(Nat.add(x, 2n), 5n), Nat.mul(5n, y))
      +v = xor_lane(get_lane(b, i), and_lane(not_lane(get_lane(b, i1)), get_lane(b, i2)))
      chi.go(b, f, Nat.add(i, 1n), v <> acc)

def chi(b: List<&2, Lane>) -> List<&2, Lane>:
  chi.go(b, 25n, 0n, Nil{})

# iota
# ----

def iota(xs: List<&2, Lane>, rc: Lane) -> List<&2, Lane>:
  match xs:
    case Nil{}:
      Nil{}
    case Con{h, t}:
      xor_lane(h, rc) <> t

# The 24 round constants, as (hi, lo) halves.
def rcs() -> List<&2, Lane>:
  [Lane{0, 1}, Lane{0, 32898}, Lane{2147483648, 32906}, Lane{2147483648, 2147516416},
   Lane{0, 32907}, Lane{0, 2147483649}, Lane{2147483648, 2147516545}, Lane{2147483648, 32777},
   Lane{0, 138}, Lane{0, 136}, Lane{0, 2147516425}, Lane{0, 2147483658},
   Lane{0, 2147516555}, Lane{2147483648, 139}, Lane{2147483648, 32905}, Lane{2147483648, 32771},
   Lane{2147483648, 32770}, Lane{2147483648, 128}, Lane{0, 32778}, Lane{2147483648, 2147483658},
   Lane{2147483648, 2147516545}, Lane{2147483648, 32896}, Lane{0, 2147483649}, Lane{2147483648, 2147516424}]

def round(s: List<&2, Lane>, rc: Lane) -> List<&2, Lane>:
  iota(chi(rho_pi(theta(s))), rc)

def rounds.go(fuel: Nat, s: List<&2, Lane>, +rcs: List<&2, Lane>, +i: Nat) -> List<&2, Lane>:
  match fuel:
    case 0n:
      s
    case 1n+f:
      rounds.go(f, round(s, get_lane(rcs, i)), rcs, Nat.add(i, 1n))

def permute(s: List<&2, Lane>) -> List<&2, Lane>:
  rounds.go(24n, s, rcs(), 0n)

# Sponge
# ------

# pad10*1 with a domain byte: msg || domain || 0* || 0x80, to a multiple of rate.
# When only one byte of room is left, domain and 0x80 share that byte.
def pad_suffix(+rem: Nat, +rate: Nat, +domain: U32) -> List<&2, U32>:
  +z = Nat.mod(Nat.sub(Nat.sub(rate, 2n), rem), rate)
  Bool.pick(List<&2, U32>, Nat.is_eq(rem, Nat.sub(rate, 1n)),
    [U32.or(domain, 128)],
    B.append([domain], B.append(B.zeros(z), [128])))

def pad(+bs: List<&2, U32>, +rate: Nat, domain: U32) -> List<&2, U32>:
  +n = B.length(bs)
  B.append(bs, pad_suffix(Nat.mod(n, rate), rate, domain))

# Group bytes eight at a time into little-endian lanes.
def bytes_to_lanes.go(blk: List<&2, U32>, acc: List<&2, Lane>) -> List<&2, Lane>:
  match blk:
    case Nil{}:
      List.reverse(&2, Lane, acc)
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> rest:
      lo = U32.or(b0, U32.or(U32.shln(b1, 8n), U32.or(U32.shln(b2, 16n), U32.shln(b3, 24n))))
      hi = U32.or(b4, U32.or(U32.shln(b5, 8n), U32.or(U32.shln(b6, 16n), U32.shln(b7, 24n))))
      bytes_to_lanes.go(rest, Lane{hi, lo} <> acc)
    case _:
      List.reverse(&2, Lane, acc)

def bytes_to_lanes(blk: List<&2, U32>) -> List<&2, Lane>:
  bytes_to_lanes.go(blk, Nil{})

# XOR a block's lanes into the front of the state, keeping the rest.
def xor_prefix(bs: List<&2, Lane>, state: List<&2, Lane>) -> List<&2, Lane>:
  match bs:
    case Nil{}:
      state
    case Con{h, t}:
      match state:
        case Nil{}:
          Nil{}
        case Con{s, st}:
          xor_lane(h, s) <> xor_prefix(t, st)

# Absorb rate-byte blocks. `fuel` counts the slots left in the current block.
def absorb.go(bs: List<&2, U32>, state: List<&2, Lane>, fuel: Nat, block: List<&2, U32>, +rate: Nat) -> List<&2, Lane>:
  match bs:
    case Nil{}:
      state
    case Con{h, t}:
      match fuel:
        case 0n:
          absorb.go(t, permute(xor_prefix(bytes_to_lanes(List.reverse(&2, U32, block)), state)), rate, [h], Nat.sub(rate, 1n))
        case 1n+f:
          match f:
            case 0n:
              absorb.go(t, permute(xor_prefix(bytes_to_lanes(List.reverse(&2, U32, h <> block)), state)), rate, Nil{}, rate)
            case 1n+f2:
              absorb.go(t, state, 1n+f2, h <> block, rate)

def absorb(bs: List<&2, U32>, rate: Nat) -> List<&2, Lane>:
  +r = rate
  absorb.go(bs, zeros25(), r, Nil{}, r)

# Serialize lanes to bytes, little-endian within each lane.
def lane_bytes(v: Lane) -> List<&2, U32>:
  match v:
    case Lane{hi, lo}:
      B.append(B.u32_le(lo), B.u32_le(hi))

def serialize.go(xs: List<&2, Lane>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      acc
    case Con{h, t}:
      serialize.go(t, B.append(acc, lane_bytes(h)))

def serialize(xs: List<&2, Lane>) -> List<&2, U32>:
  serialize.go(xs, Nil{})

# Generate k output blocks, then take the requested prefix.
def squeeze_blocks.go(k: Nat, +state: List<&2, Lane>, +rate: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match k:
    case 0n:
      acc
    case 1n+p:
      +blk = B.take(serialize(state), rate)
      squeeze_blocks.go(p, permute(state), rate, B.append(acc, blk))

def squeeze(state: List<&2, Lane>, need: Nat, rate: Nat) -> List<&2, U32>:
  +n = need
  +r = rate
  +k = Nat.div(Nat.add(n, Nat.sub(r, 1n)), r)
  B.take(squeeze_blocks.go(k, state, r, Nil{}), n)

def sponge(msg: List<&2, U32>, rate: Nat, domain: U32, out: Nat) -> List<&2, U32>:
  +r = rate
  squeeze(absorb(pad(msg, r, domain), r), out, r)

# SHA-3, SHAKE and Keccak-256
# --------------------------

def sha3_224(msg: List<&2, U32>) -> List<&2, U32>:
  sponge(msg, 144n, 6, 28n)

def sha3_256(msg: List<&2, U32>) -> List<&2, U32>:
  sponge(msg, 136n, 6, 32n)

def sha3_384(msg: List<&2, U32>) -> List<&2, U32>:
  sponge(msg, 104n, 6, 48n)

def sha3_512(msg: List<&2, U32>) -> List<&2, U32>:
  sponge(msg, 72n, 6, 64n)

def shake128(msg: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  sponge(msg, 168n, 31, out_len)

def shake256(msg: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  sponge(msg, 136n, 31, out_len)

# Ethereum's Keccak-256 (original Keccak padding, domain 0x01).
def keccak256(msg: List<&2, U32>) -> List<&2, U32>:
  sponge(msg, 136n, 1, 32n)

# cSHAKE and KMAC (NIST SP 800-185)
# --------------------------------
# Minimal big-endian byte length of x (1..8).

def byte_len(+x: Nat) -> Nat:
  +p2 : Nat = 65536n
  +p4 : Nat = Nat.mul(p2, p2)
  Bool.pick(Nat, Nat.is_lt(x, 256n), 1n,
    Bool.pick(Nat, Nat.is_lt(x, p2), 2n,
      Bool.pick(Nat, Nat.is_lt(x, 16777216n), 3n,
        Bool.pick(Nat, Nat.is_lt(x, p4), 4n,
          Bool.pick(Nat, Nat.is_lt(x, Nat.mul(p4, 256n)), 5n,
            Bool.pick(Nat, Nat.is_lt(x, Nat.mul(p4, p2)), 6n,
              Bool.pick(Nat, Nat.is_lt(x, Nat.mul(p4, 16777216n)), 7n, 8n)))))))

def left_encode(+x: Nat) -> List<&2, U32>:
  +n = byte_len(x)
  B.append([U32.from_nat(n)], B.take(B.drop(B.u64_be(x), Nat.sub(8n, n)), n))

def right_encode(+x: Nat) -> List<&2, U32>:
  +n = byte_len(x)
  B.append(B.take(B.drop(B.u64_be(x), Nat.sub(8n, n)), n), [U32.from_nat(n)])

def encode_string(+s: List<&2, U32>) -> List<&2, U32>:
  B.append(left_encode(Nat.mul(B.length(s), 8n)), s)

def bytepad(+x: List<&2, U32>, +w: Nat) -> List<&2, U32>:
  +le = left_encode(w)
  +n = B.length(le)
  +m = B.length(x)
  +z = Nat.mod(Nat.sub(w, Nat.mod(Nat.add(n, m), w)), w)
  B.append(B.append(le, x), B.zeros(z))

def cshake_raw(+msg: List<&2, U32>, +out_len: Nat, +n_name: String, +s_custom: String, +rate: Nat) -> List<&2, U32>:
  +nb = B.ascii_bytes(n_name)
  +sb = B.ascii_bytes(s_custom)
  +empty = Bool.and(B.is_empty(nb), B.is_empty(sb))
  +prefix = bytepad(B.append(encode_string(nb), encode_string(sb)), rate)
  sponge(B.append(prefix, msg), rate, Bool.pick(U32, empty, 31, 4), out_len)

def cshake128(+msg: List<&2, U32>, +out_len: Nat, +n_name: String, +s_custom: String) -> List<&2, U32>:
  cshake_raw(msg, out_len, n_name, s_custom, 168n)

def cshake256(+msg: List<&2, U32>, +out_len: Nat, +n_name: String, +s_custom: String) -> List<&2, U32>:
  cshake_raw(msg, out_len, n_name, s_custom, 136n)

def kmac(+key: List<&2, U32>, +msg: List<&2, U32>, +l_bits: Nat, +s_custom: String, +rate: Nat) -> List<&2, U32>:
  +kp = bytepad(encode_string(key), rate)
  cshake_raw(B.append(B.append(kp, msg), right_encode(l_bits)), Nat.div(l_bits, 8n), "KMAC", s_custom, rate)

def kmac128(+key: List<&2, U32>, +msg: List<&2, U32>, +l_bits: Nat, +s_custom: String) -> List<&2, U32>:
  kmac(key, msg, l_bits, s_custom, 168n)

def kmac256(+key: List<&2, U32>, +msg: List<&2, U32>, +l_bits: Nat, +s_custom: String) -> List<&2, U32>:
  kmac(key, msg, l_bits, s_custom, 136n)
