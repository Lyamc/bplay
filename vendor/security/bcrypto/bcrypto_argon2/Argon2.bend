# Argon2: Argon2d, Argon2i and Argon2id (RFC 9106), pure Bend on BLAKE2b.
#
# The memory is a list of 1024-byte blocks; a block is 128 64-bit words, each
# the W64 pair of U32 halves from bcrypto_blake2 (which also supplies BLAKE2b
# for H0, H' and the initial blocks). The compression function is Argon2's
# BLAKE2b-based permutation P with the BlaMka addition, applied to the rows
# and then the columns of the block.
#
# The three variants differ only in how the reference block is chosen:
# Argon2d reads it from the previous block (data-dependent), Argon2i from a
# separately generated address block (data-independent), and Argon2id uses
# Argon2i addressing for the first half of the first pass and Argon2d after.
#
# Memory is in KiB; m is rounded down to a multiple of 4*p as the RFC does.
# The caller supplies valid parameters (p >= 1, m >= 8*p, t >= 1, tag >= 4).
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_blake2/Blake2.bend as H

# ---------------------------------------------------------------- parameters

type Argon2Type is Data:
  Argon2d{}
  Argon2i{}
  Argon2id{}

def version() -> U32:
  19

def type_code(y: Argon2Type) -> U32:
  match y:
    case Argon2d{}:
      0
    case Argon2i{}:
      1
    case Argon2id{}:
      2

# ------------------------------------------------------------------- blocks
# A block is 128 64-bit words (1024 bytes), each the W64 pair from Blake2.

def zero_block() -> List<&2, H.W64>:
  List.replicate(H.W64, 128n, H.W64{0, 0})

def zeros_words(n: Nat) -> List<&2, H.W64>:
  List.replicate(H.W64, n, H.W64{0, 0})

# -------------------------------------------------------------- 64-bit words

def w_hi(+w: H.W64) -> U32:
  match w:
    case H.W64{h, l}:
      h

def w_lo(+w: H.W64) -> U32:
  match w:
    case H.W64{h, l}:
      l

# High 32 bits of a 32x32 product, from 16-bit halves.
def mulhi(+a: U32, +b: U32) -> U32:
  +a0 = U32.and(a, 65535)
  +a1 = U32.shrn(a, 16n)
  +b0 = U32.and(b, 65535)
  +b1 = U32.shrn(b, 16n)
  +p00 = U32.mul(a0, b0)
  +p01 = U32.mul(a0, b1)
  +p10 = U32.mul(a1, b0)
  +p11 = U32.mul(a1, b1)
  +mid = U32.add(U32.shrn(p00, 16n), U32.add(U32.and(p01, 65535), U32.and(p10, 65535)))
  U32.add(p11, U32.add(U32.shrn(p01, 16n), U32.add(U32.shrn(p10, 16n), U32.shrn(mid, 16n))))

# fBlaMka(x, y) = x + y + 2 * low32(x) * low32(y)  (mod 2^64)
def fblamka(+x: H.W64, +y: H.W64) -> H.W64:
  +xl = w_lo(x)
  +yl = w_lo(y)
  +plo = U32.mul(xl, yl)
  +phi = mulhi(xl, yl)
  +carry : H.W64 = H.W64{U32.or(U32.shl(phi), U32.shrn(plo, 31n)), U32.shl(plo)}
  H.w_add(H.w_add(x, y), carry)

# One BlaMka G quarter-round, the BLAKE2b round without message words.
def g(+a: H.W64, +b: H.W64, +c: H.W64, +d: H.W64) -> List<&2, H.W64>:
  +a1 = fblamka(a, b)
  +d1 = H.w_ror32(H.w_xor(d, a1))
  +c1 = fblamka(c, d1)
  +b1 = H.w_ror24(H.w_xor(b, c1))
  +a2 = fblamka(a1, b1)
  +d2 = H.w_ror16(H.w_xor(d1, a2))
  +c2 = fblamka(c1, d2)
  +b2 = H.w_rol1(H.w_xor(b1, c2))
  [a2, b2, c2, d2]

# Replace words i0..i3 of v by one G over them.
def g_set(+v: List<&2, H.W64>, +i0: Nat, +i1: Nat, +i2: Nat, +i3: Nat) -> List<&2, H.W64>:
  +q = g(H.w_get(v, i0), H.w_get(v, i1), H.w_get(v, i2), H.w_get(v, i3))
  H.w_set(H.w_set(H.w_set(H.w_set(v, i0, H.w_get(q, 0n)), i1, H.w_get(q, 1n)), i2, H.w_get(q, 2n)), i3, H.w_get(q, 3n))

# The 16-word permutation P (BLAKE2_ROUND_NOMSG).
def p16(+v: List<&2, H.W64>) -> List<&2, H.W64>:
  +v1 = g_set(v, 0n, 4n, 8n, 12n)
  +v2 = g_set(v1, 1n, 5n, 9n, 13n)
  +v3 = g_set(v2, 2n, 6n, 10n, 14n)
  +v4 = g_set(v3, 3n, 7n, 11n, 15n)
  +v5 = g_set(v4, 0n, 5n, 10n, 15n)
  +v6 = g_set(v5, 1n, 6n, 11n, 12n)
  +v7 = g_set(v6, 2n, 7n, 8n, 13n)
  g_set(v7, 3n, 4n, 9n, 14n)

# ------------------------------------------------------------ the block mix
# P over the 8 rows of 16 consecutive words, then over the 8 columns
# (2*i, 2*i+1, 2*i+16, 2*i+17, ..., 2*i+112, 2*i+113).

def permute_rows(fuel: Nat, +st: List<&2, H.W64>, acc: List<&2, H.W64>) -> List<&2, H.W64>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      permute_rows(f, H.w_drop(st, 16n), H.w_append(acc, p16(H.w_take(st, 16n))))

def col_gather(+fuel: Nat, +st: List<&2, H.W64>, +i: Nat, acc: List<&2, H.W64>) -> List<&2, H.W64>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +off = Nat.add(Nat.mul(f, 16n), Nat.mul(i, 2n))
      col_gather(f, st, i, H.w_get(st, off) <> H.w_get(st, Nat.add(off, 1n)) <> acc)

def col_scatter(+fuel: Nat, +st: List<&2, H.W64>, +i: Nat, +vals: List<&2, H.W64>) -> List<&2, H.W64>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      +off = Nat.add(Nat.mul(f, 16n), Nat.mul(i, 2n))
      col_scatter(f,
        H.w_set(H.w_set(st, off, H.w_get(vals, Nat.mul(f, 2n))),
                Nat.add(off, 1n), H.w_get(vals, Nat.add(Nat.mul(f, 2n), 1n))),
        i, vals)

def permute_cols(fuel: Nat, +st: List<&2, H.W64>, +i: Nat) -> List<&2, H.W64>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      permute_cols(f, col_scatter(8n, st, i, p16(col_gather(8n, st, i, Nil{}))), Nat.add(i, 1n))

def permute(+st: List<&2, H.W64>) -> List<&2, H.W64>:
  permute_cols(8n, permute_rows(8n, st, Nil{}), 0n)

def block_xor(+xs: List<&2, H.W64>, +ys: List<&2, H.W64>) -> List<&2, H.W64>:
  H.w_xor_lists(xs, ys, Nil{})

def xor_if(+b: Bool, +r: List<&2, H.W64>, +old: List<&2, H.W64>) -> List<&2, H.W64>:
  match b:
    case True{}:
      block_xor(r, old)
    case False{}:
      r

# G(prev, ref, old, with_xor):
#   R = prev xor ref;  result = (R [xor old]) xor P(R)
def compress(+prev: List<&2, H.W64>, +ref: List<&2, H.W64>, +old: List<&2, H.W64>, +with_xor: Bool) -> List<&2, H.W64>:
  +r = block_xor(ref, prev)
  block_xor(xor_if(with_xor, r, old), permute(r))

# ----------------------------------------------------- serialization helpers

def words_from_bytes(fuel: Nat, +bs: List<&2, U32>, acc: List<&2, H.W64>) -> List<&2, H.W64>:
  match fuel:
    case 0n:
      List.reverse(&2, H.W64, acc)
    case 1n+f:
      +w : H.W64 = H.W64{B.u32le_at(bs, 4n), B.u32le_at(bs, 0n)}
      words_from_bytes(f, B.drop(bs, 8n), w <> acc)

def block_of_bytes(+bs: List<&2, U32>) -> List<&2, H.W64>:
  words_from_bytes(128n, bs, Nil{})

def bytes_of_block(+blk: List<&2, H.W64>) -> List<&2, U32>:
  H.words_bytes_b(blk, Nil{})

# ------------------------------------------------------------ H' and H0
# H'(X) = BLAKE2b(LE32(tau) || X, tau) when tau <= 64, and otherwise r =
# ceil(tau/32)-2 chained 64-byte hashes whose first 32 bytes are emitted,
# followed by one final hash of the remaining tau - 32*r bytes.

def h_prime_go(fuel: Nat, +v: List<&2, U32>, +remaining: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc # unreachable: out_len > 64 means r >= 1
    case 1n:
      B.append(B.append(acc, B.take(v, 32n)), H.blake2b_keyed(Nil{}, v, Nat.sub(remaining, 32n)))
    case 1n+f:
      h_prime_go(f, H.blake2b_512(v), Nat.sub(remaining, 32n), B.append(acc, B.take(v, 32n)))

def h_prime_choose(+short: Bool, +pfx: List<&2, U32>, +out_len: Nat) -> List<&2, U32>:
  match short:
    case True{}:
      H.blake2b_keyed(Nil{}, pfx, out_len)
    case False{}:
      h_prime_go(Nat.sub(Nat.div(Nat.add(out_len, 31n), 32n), 2n),
                 H.blake2b_512(pfx), out_len, Nil{})

def h_prime(x: List<&2, U32>, +out_len: Nat) -> List<&2, U32>:
  +pfx = B.append(B.u32_le(U32.from_nat(out_len)), x)
  h_prime_choose(Nat.is_le(out_len, 64n), pfx, out_len)

def h0(+y: Argon2Type, +password: List<&2, U32>, +salt: List<&2, U32>, +secret: List<&2, U32>, +ad: List<&2, U32>, +t: Nat, +m: Nat, +p: Nat, +taglen: Nat) -> List<&2, U32>:
  H.blake2b_512(B.concat([
    B.u32_le(U32.from_nat(p)),
    B.u32_le(U32.from_nat(taglen)),
    B.u32_le(U32.from_nat(m)),
    B.u32_le(U32.from_nat(t)),
    B.u32_le(version()),
    B.u32_le(type_code(y)),
    B.u32_le(U32.from_nat(B.length(password))), password,
    B.u32_le(U32.from_nat(B.length(salt))), salt,
    B.u32_le(U32.from_nat(B.length(secret))), secret,
    B.u32_le(U32.from_nat(B.length(ad))), ad]))

# ------------------------------------------------------------------- memory
# One flat list of m' blocks; lane l owns [l*lane_len, (l+1)*lane_len).

def memory_blocks(+m: Nat, +p: Nat) -> Nat:
  +four_p = Nat.mul(4n, p)
  Nat.mul(four_p, Nat.div(m, four_p))

def mem_get.go(+xs: List<&2, List<&2, H.W64>>, +i: Nat) -> List<&2, H.W64>:
  match xs:
    case Nil{}:
      Nil{}
    case Con{h, t}:
      match i:
        case 0n:
          h
        case 1n+k:
          mem_get.go(t, k)

def mem_get(+mem: List<&2, List<&2, H.W64>>, +i: Nat) -> List<&2, H.W64>:
  mem_get.go(mem, i)

def mem_set(+mem: List<&2, List<&2, H.W64>>, +i: Nat, +v: List<&2, H.W64>) -> List<&2, List<&2, H.W64>>:
  List.append(&2, List<&2, H.W64>, List.take(&2, List<&2, H.W64>, mem, i),
              v <> List.drop(&2, List<&2, H.W64>, mem, Nat.add(i, 1n)))

def mem_append(xs: List<&2, List<&2, H.W64>>, ys: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  List.append(&2, List<&2, H.W64>, xs, ys)

def zero_blocks(n: Nat) -> List<&2, List<&2, H.W64>>:
  match n:
    case 0n:
      Nil{}
    case 1n+p:
      zero_block() <> zero_blocks(p)

def lane_init(+h0v: List<&2, U32>, +lane: Nat, +lane_len: Nat) -> List<&2, List<&2, H.W64>>:
  +b0 = block_of_bytes(h_prime(B.concat([h0v, B.u32_le(0), B.u32_le(U32.from_nat(lane))]), 1024n))
  +b1 = block_of_bytes(h_prime(B.concat([h0v, B.u32_le(1), B.u32_le(U32.from_nat(lane))]), 1024n))
  mem_append(mem_append([b0, b1], zero_blocks(Nat.sub(lane_len, 2n))), Nil{})

def init_lanes(fuel: Nat, +h0v: List<&2, U32>, +lane: Nat, +lane_len: Nat, acc: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      init_lanes(f, h0v, Nat.add(lane, 1n), lane_len,
                 mem_append(acc, lane_init(h0v, lane, lane_len)))

def init_memory(+h0v: List<&2, U32>, +p: Nat, +lane_len: Nat) -> List<&2, List<&2, H.W64>>:
  init_lanes(p, h0v, 0n, lane_len, Nil{})

# ------------------------------------------------------------- address block
# The Argon2i input block: (pass, lane, slice, m', t, type, counter) then
# zeros; two compressions against the zero block turn it into 128 addresses.

def addr_input(+pass: Nat, +lane: Nat, +slice: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +counter: Nat) -> List<&2, H.W64>:
  +hdr : List<&2, H.W64> =
    [H.W64{0, U32.from_nat(pass)},
     H.W64{0, U32.from_nat(lane)},
     H.W64{0, U32.from_nat(slice)},
     H.W64{0, U32.from_nat(mprime)},
     H.W64{0, U32.from_nat(t)},
     H.W64{0, type_code(y)},
     H.W64{0, U32.from_nat(counter)}]
  List.append(&2, H.W64, hdr, zeros_words(121n))

def next_addresses(+pass: Nat, +lane: Nat, +slice: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +counter: Nat) -> List<&2, H.W64>:
  +zb = zero_block()
  +a1 = compress(zb, addr_input(pass, lane, slice, mprime, t, y, counter), Nil{}, False{})
  compress(zb, a1, Nil{}, False{})

def addr_init(+indep: Bool, +pass: Nat, +lane: Nat, +slice: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type) -> List<&2, H.W64>:
  match indep:
    case True{}:
      next_addresses(pass, lane, slice, mprime, t, y, 1n)
    case False{}:
      zero_block()

# The address block in use at index i is the (i / 128 + 1)-th one; it is
# regenerated at each multiple of 128 (i = 0 already has the first).
def addr_update(+need: Bool, +pass: Nat, +lane: Nat, +slice: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +addr: List<&2, H.W64>, +i: Nat) -> List<&2, H.W64>:
  match need:
    case True{}:
      next_addresses(pass, lane, slice, mprime, t, y, Nat.add(Nat.div(i, 128n), 1n))
    case False{}:
      addr

# ---------------------------------------------------------------- indexing

def is_independent(y: Argon2Type, pass: Nat, slice: Nat) -> Bool:
  match y:
    case Argon2d{}:
      False{}
    case Argon2i{}:
      True{}
    case Argon2id{}:
      Bool.and(Nat.is_eq(pass, 0n), Nat.is_lt(slice, 2n))

# Size of the reference window (RFC 9106, section 3.4.1.3).
def ref_area(+pass: Nat, +slice: Nat, +i: Nat, +lane_len: Nat, +seg_len: Nat, +same: Bool) -> Nat:
  match pass:
    case 0n:
      match slice:
        case 0n:
          Nat.sub(i, 1n)
        case _:
          match same:
            case True{}:
              Nat.sub(Nat.add(Nat.mul(slice, seg_len), i), 1n)
            case False{}:
              Nat.sub(Nat.mul(slice, seg_len), Bool.pick(Nat, Nat.is_eq(i, 0n), 1n, 0n))
    case _:
      match same:
        case True{}:
          Nat.sub(Nat.add(Nat.sub(lane_len, seg_len), i), 1n)
        case False{}:
          Nat.sub(Nat.sub(lane_len, seg_len), Bool.pick(Nat, Nat.is_eq(i, 0n), 1n, 0n))

# Map the 32-bit J1 into [0, area), then rotate to an absolute lane position.
# The multiply-high steps are 32-bit ((a * b) >> 32), so they stay bit-level.
def index_map(+area: Nat, +pseudo: U32, +pass: Nat, +slice: Nat, +seg_len: Nat, +lane_len: Nat) -> Nat:
  +areau = U32.from_nat(area)
  +rel1 = mulhi(pseudo, pseudo)
  +rel2 = U32.to_nat(U32.sub(U32.sub(areau, 1), mulhi(areau, rel1)))
  +start = Bool.pick(Nat, Bool.not(Nat.is_eq(pass, 0n)),
                     Bool.pick(Nat, Nat.is_eq(slice, 3n), 0n, Nat.mul(Nat.add(slice, 1n), seg_len)),
                     0n)
  Nat.mod(Nat.add(start, rel2), lane_len)

def pseudo_rand(+indep: Bool, +addr: List<&2, H.W64>, +i: Nat, +prev: List<&2, H.W64>) -> H.W64:
  match indep:
    case True{}:
      H.w_get(addr, Nat.mod(i, 128n))
    case False{}:
      H.w_get(prev, 0n)

# --------------------------------------------------------------- the fill

# (x - 1) mod lane_len for 0 <= x < lane_len, without a saturating subtraction.
def prev_index(+x: Nat, +lane_len: Nat) -> Nat:
  match x:
    case 0n:
      Nat.sub(lane_len, 1n)
    case 1n+k:
      k

def seg_go(fuel: Nat, +pass: Nat, +slice: Nat, +lane: Nat, +i: Nat, +p: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +indep: Bool, +addr: List<&2, H.W64>, +mem: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  match fuel:
    case 0n:
      mem
    case 1n+f:
      +lane_len = Nat.div(mprime, p)
      +seg_len = Nat.div(lane_len, 4n)
      +curr = Nat.add(Nat.add(Nat.mul(lane, lane_len), Nat.mul(slice, seg_len)), i)
      +prev = Nat.add(Nat.mul(lane, lane_len),
                      prev_index(Nat.add(Nat.mul(slice, seg_len), i), lane_len))
      +prev_block = mem_get(mem, prev)
      +rand = pseudo_rand(indep, addr, i, prev_block)
      +j1 = w_lo(rand)
      +j2 = w_hi(rand)
      +ref_lane = Bool.pick(Nat,
        Bool.and(Nat.is_eq(pass, 0n), Nat.is_eq(slice, 0n)),
        lane, U32.to_nat(U32.mod(j2, U32.from_nat(p))))
      +area = ref_area(pass, slice, i, lane_len, seg_len, Nat.is_eq(ref_lane, lane))
      +ref_index = index_map(area, j1, pass, slice, seg_len, lane_len)
      +ref_block = mem_get(mem, Nat.add(Nat.mul(ref_lane, lane_len), ref_index))
      +old_block = mem_get(mem, curr)
      +new_block = compress(prev_block, ref_block, old_block, Bool.not(Nat.is_eq(pass, 0n)))
      +need = Bool.and(indep, Bool.and(Nat.is_eq(Nat.mod(i, 128n), 0n), Bool.not(Nat.is_eq(i, 0n))))
      seg_go(f, pass, slice, lane, Nat.add(i, 1n), p, mprime, t, y, indep,
             addr_update(need, pass, lane, slice, mprime, t, y, addr, i),
             mem_set(mem, curr, new_block))

def fill_segment(+pass: Nat, +slice: Nat, +lane: Nat, +p: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +mem: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  +lane_len = Nat.div(mprime, p)
  +seg_len = Nat.div(lane_len, 4n)
  +start = Bool.pick(Nat, Bool.and(Nat.is_eq(pass, 0n), Nat.is_eq(slice, 0n)), 2n, 0n)
  +indep = is_independent(y, pass, slice)
  seg_go(Nat.sub(seg_len, start), pass, slice, lane, start, p, mprime, t, y, indep,
         addr_init(indep, pass, lane, slice, mprime, t, y), mem)

def fill_lanes(+fuel: Nat, +pass: Nat, +slice: Nat, +lane: Nat, +p: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +mem: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  match fuel:
    case 0n:
      mem
    case 1n+f:
      fill_lanes(f, pass, slice, Nat.add(lane, 1n), p, mprime, t, y,
                 fill_segment(pass, slice, lane, p, mprime, t, y, mem))

def fill_slices(+fuel: Nat, +pass: Nat, +p: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +mem: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  match fuel:
    case 0n:
      mem
    case 1n+f:
      +slice = Nat.sub(4n, fuel)
      fill_slices(f, pass, p, mprime, t, y, fill_lanes(p, pass, slice, 0n, p, mprime, t, y, mem))

def fill_passes(fuel: Nat, +pass: Nat, +p: Nat, +mprime: Nat, +t: Nat, +y: Argon2Type, +mem: List<&2, List<&2, H.W64>>) -> List<&2, List<&2, H.W64>>:
  match fuel:
    case 0n:
      mem
    case 1n+f:
      fill_passes(f, Nat.add(pass, 1n), p, mprime, t, y,
                  fill_slices(4n, pass, p, mprime, t, y, mem))

# XOR the last block of every lane.
def final_xor(fuel: Nat, +lane: Nat, +lane_len: Nat, +mem: List<&2, List<&2, H.W64>>, acc: List<&2, H.W64>) -> List<&2, H.W64>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +last = mem_get(mem, Nat.sub(Nat.mul(Nat.add(lane, 1n), lane_len), 1n))
      final_xor(f, Nat.add(lane, 1n), lane_len, mem, block_xor(acc, last))

# --------------------------------------------------------------- public API

def argon2(+y: Argon2Type, +password: List<&2, U32>, +salt: List<&2, U32>, +secret: List<&2, U32>, +ad: List<&2, U32>, +t: Nat, +m: Nat, +p: Nat, +taglen: Nat) -> List<&2, U32>:
  +h0v = h0(y, password, salt, secret, ad, t, m, p, taglen)
  +mprime = memory_blocks(m, p)
  +lane_len = Nat.div(mprime, p)
  +mem = fill_passes(t, 0n, p, mprime, t, y, init_memory(h0v, p, lane_len))
  +last = final_xor(p, 0n, lane_len, mem, zero_block())
  h_prime(bytes_of_block(last), taglen)

def argon2d(+password: List<&2, U32>, +salt: List<&2, U32>, +secret: List<&2, U32>, +ad: List<&2, U32>, +t: Nat, +m: Nat, +p: Nat, +taglen: Nat) -> List<&2, U32>:
  argon2(Argon2d{}, password, salt, secret, ad, t, m, p, taglen)

def argon2i(+password: List<&2, U32>, +salt: List<&2, U32>, +secret: List<&2, U32>, +ad: List<&2, U32>, +t: Nat, +m: Nat, +p: Nat, +taglen: Nat) -> List<&2, U32>:
  argon2(Argon2i{}, password, salt, secret, ad, t, m, p, taglen)

def argon2id(+password: List<&2, U32>, +salt: List<&2, U32>, +secret: List<&2, U32>, +ad: List<&2, U32>, +t: Nat, +m: Nat, +p: Nat, +taglen: Nat) -> List<&2, U32>:
  argon2(Argon2id{}, password, salt, secret, ad, t, m, p, taglen)
