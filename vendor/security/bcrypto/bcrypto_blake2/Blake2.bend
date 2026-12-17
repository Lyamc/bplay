# Blake2: BLAKE2s (RFC 7693) and BLAKE2b (RFC 7693), unkeyed and keyed with a
# configurable digest length, one-shot over byte strings.
#
# BLAKE2s works on U32 words, like BLAKE3. BLAKE2b needs 64-bit words, which
# Bend lacks: W64 is a Data pair (hi, lo) of U32 halves, with a carrying add,
# xor and the four rotation helpers. The byte counter is a Nat, split into
# halves the same way. The parameter block (digest length, key length,
# fanout = 1, depth = 1) is XORed into h[0] per RFC 7693.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# ------------------------------------------------------------ number helpers

def two32() -> Nat:
  Nat.add(4294967295n, 1n)

def two64() -> Nat:
  Nat.mul(two32(), two32())

def low32(+n: Nat) -> U32:
  U32.from_nat(Nat.mod(n, two32()))

def high32(+n: Nat) -> U32:
  U32.from_nat(Nat.div(n, two32()))

# Number of blocks the BLAKE2 padding produces: at least one, then ceil(n/bs).
def nblocks(+n: Nat, +bs: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_eq(n, 0n), 1n,
    Nat.div(Nat.add(n, Nat.sub(bs, 1n)), bs))

# Key block: the key zero-padded to one block (empty when there is no key).
def key_block(+key: List<&2, U32>, +bs: Nat) -> List<&2, U32>:
  +n = B.length(key)
  Bool.pick(List<&2, U32>, Nat.is_eq(n, 0n), Nil{},
    B.append(B.take(key, bs), B.zeros(Nat.sub(bs, n))))

# ------------------------------------------------------- message schedule

def sigma_s() -> List<&2, List<&2, U32>>:
  [[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
   [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
   [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
   [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
   [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
   [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
   [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
   [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
   [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
   [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0]]

# BLAKE2b runs 12 rounds: the 10 rows again, then rows 0 and 1.
def sigma_b() -> List<&2, List<&2, U32>>:
  [[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
   [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
   [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
   [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
   [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
   [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
   [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
   [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
   [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
   [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
   [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
   [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3]]

# ---------------------------------------------------------------- 64-bit words

# A 64-bit word as its high and low U32 halves.
type W64 is Data:
  W64{hi: U32, lo: U32}

def w_add(+a: W64, +b: W64) -> W64:
  match a b:
    case W64{ah, al} W64{bh, bl}:
      +lo = U32.add(al, bl)
      +carry = Bool.pick(U32, U32.is_lt(lo, al), 1, 0)
      W64{U32.add(U32.add(ah, bh), carry), lo}

def w_xor(+a: W64, +b: W64) -> W64:
  match a b:
    case W64{ah, al} W64{bh, bl}:
      W64{U32.xor(ah, bh), U32.xor(al, bl)}

def w_ror32(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{l, h}

def w_ror24(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shrn(h, 24n), U32.shln(l, 8n)),
          U32.or(U32.shrn(l, 24n), U32.shln(h, 8n))}

def w_ror16(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shrn(h, 16n), U32.shln(l, 16n)),
          U32.or(U32.shrn(l, 16n), U32.shln(h, 16n))}

# Rotate right by 63, which is rotate left by 1.
def w_rol1(+a: W64) -> W64:
  match a:
    case W64{h, l}:
      W64{U32.or(U32.shln(h, 1n), U32.shrn(l, 31n)),
          U32.or(U32.shln(l, 1n), U32.shrn(h, 31n))}

def w64_of_nat(+n: Nat) -> W64:
  W64{high32(n), low32(n)}

# W64 list helpers, mirroring the Bytes ones.
def w_append(+xs: List<&2, W64>, +ys: List<&2, W64>) -> List<&2, W64>:
  List.append(&2, W64, xs, ys)

def w_take(+xs: List<&2, W64>, +n: Nat) -> List<&2, W64>:
  List.take(&2, W64, xs, n)

def w_drop(+xs: List<&2, W64>, +n: Nat) -> List<&2, W64>:
  List.drop(&2, W64, xs, n)

def w_get(+xs: List<&2, W64>, +i: Nat) -> W64:
  Maybe.default(&2, W64, List.get(&2, W64, xs, i), W64{0, 0})

def w_set(+xs: List<&2, W64>, +i: Nat, +v: W64) -> List<&2, W64>:
  w_append(w_append(w_take(xs, i), [v]), w_drop(xs, Nat.add(i, 1n)))

def w_concat(xss: List<&2, List<&2, W64>>) -> List<&2, W64>:
  match xss:
    case Nil{}:
      Nil{}
    case Con{h, t}:
      w_append(h, w_concat(t))

def w_xor_lists(xs: List<&2, W64>, ys: List<&2, W64>, acc: List<&2, W64>) -> List<&2, W64>:
  match xs ys:
    case Nil{} _:
      List.reverse(&2, W64, acc)
    case _ Nil{}:
      List.reverse(&2, W64, acc)
    case Con{x, t} Con{y, u}:
      w_xor_lists(t, u, w_xor(x, y) <> acc)

# ------------------------------------------------------------------- BLAKE2s

def iv_s() -> List<&2, U32>:
  [1779033703, 3144134277, 1013904242, 2773480762,
   1359893119, 2600822924, 528734635, 1541459225]

# h[0] ^= digest_length | key_length << 8 | fanout << 16 | depth << 24.
def param_s(+h: List<&2, U32>, +kk: U32, +nn: U32) -> List<&2, U32>:
  B.set(h, 0n, U32.xor(B.get(h, 0n),
    U32.xor(16842752, U32.xor(U32.shln(kk, 8n), nn))))

# The G quarter-round on four U32 words, returned as a 4-word list.
def gq_s(+a: U32, +b: U32, +c: U32, +d: U32, mx: U32, my: U32) -> List<&2, U32>:
  +a1 = U32.add(U32.add(a, b), mx)
  +d1 = B.rotr(U32.xor(d, a1), 16n)
  +c1 = U32.add(c, d1)
  +b1 = B.rotr(U32.xor(b, c1), 12n)
  +a2 = U32.add(U32.add(a1, b1), my)
  +d2 = B.rotr(U32.xor(d1, a2), 8n)
  +c2 = U32.add(c1, d2)
  +b2 = B.rotr(U32.xor(b1, c2), 7n)
  [a2, b2, c2, d2]

def gq_list_s(+q: List<&2, U32>, mx: U32, my: U32) -> List<&2, U32>:
  gq_s(B.get(q, 0n), B.get(q, 1n), B.get(q, 2n), B.get(q, 3n), mx, my)

def rot_l_s(+n: Nat, +q: List<&2, U32>) -> List<&2, U32>:
  B.append(B.drop(q, n), B.take(q, n))

# Rotate rows 1, 2 and 3 left by n1, n2 and n3 (the diagonalize step).
def rows_rot_s(+st: List<&2, U32>, n1: Nat, n2: Nat, n3: Nat) -> List<&2, U32>:
  B.concat([B.take(st, 4n),
            rot_l_s(n1, B.take(B.drop(st, 4n), 4n)),
            rot_l_s(n2, B.take(B.drop(st, 8n), 4n)),
            rot_l_s(n3, B.take(B.drop(st, 12n), 4n))])

# Column i of the flat state: (v_i, v_{i+4}, v_{i+8}, v_{i+12}).
def col_at_s(+st: List<&2, U32>, +i: Nat) -> List<&2, U32>:
  [B.get(st, i), B.get(st, Nat.add(i, 4n)),
   B.get(st, Nat.add(i, 8n)), B.get(st, Nat.add(i, 12n))]

# Transpose four 4-word columns back into the flat state.
def zip4_s(+q0: List<&2, U32>, +q1: List<&2, U32>, +q2: List<&2, U32>, +q3: List<&2, U32>) -> List<&2, U32>:
  B.concat([
    [B.get(q0, 0n), B.get(q1, 0n), B.get(q2, 0n), B.get(q3, 0n)],
    [B.get(q0, 1n), B.get(q1, 1n), B.get(q2, 1n), B.get(q3, 1n)],
    [B.get(q0, 2n), B.get(q1, 2n), B.get(q2, 2n), B.get(q3, 2n)],
    [B.get(q0, 3n), B.get(q1, 3n), B.get(q2, 3n), B.get(q3, 3n)]])

def col_step_at_s(+st: List<&2, U32>, +m: List<&2, U32>, +off: Nat) -> List<&2, U32>:
  +q0 = gq_list_s(col_at_s(st, 0n), B.get(m, Nat.add(off, 0n)), B.get(m, Nat.add(off, 1n)))
  +q1 = gq_list_s(col_at_s(st, 1n), B.get(m, Nat.add(off, 2n)), B.get(m, Nat.add(off, 3n)))
  +q2 = gq_list_s(col_at_s(st, 2n), B.get(m, Nat.add(off, 4n)), B.get(m, Nat.add(off, 5n)))
  +q3 = gq_list_s(col_at_s(st, 3n), B.get(m, Nat.add(off, 6n)), B.get(m, Nat.add(off, 7n)))
  zip4_s(q0, q1, q2, q3)

def round_s(st: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  +c = col_step_at_s(st, m, 0n)
  +d = col_step_at_s(rows_rot_s(c, 1n, 2n, 3n), m, 8n)
  rows_rot_s(d, 3n, 2n, 1n)

# Reorder the 16 message words by one SIGMA row.
def reorder(+m: List<&2, U32>, +s: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match s:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{i, t}:
      reorder(m, t, B.get(m, U32.to_nat(i)) <> acc)

def rounds_s(fuel: Nat, +st: List<&2, U32>, +m: List<&2, U32>, +rows: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      match rows:
        case Nil{}:
          st
        case Con{s, rest}:
          rounds_s(f, round_s(st, reorder(m, s, Nil{})), m, rest)

def block_words_s(+blk: List<&2, U32>) -> List<&2, U32>:
  [B.u32le_at(blk, 0n), B.u32le_at(blk, 4n), B.u32le_at(blk, 8n), B.u32le_at(blk, 12n),
   B.u32le_at(blk, 16n), B.u32le_at(blk, 20n), B.u32le_at(blk, 24n), B.u32le_at(blk, 28n),
   B.u32le_at(blk, 32n), B.u32le_at(blk, 36n), B.u32le_at(blk, 40n), B.u32le_at(blk, 44n),
   B.u32le_at(blk, 48n), B.u32le_at(blk, 52n), B.u32le_at(blk, 56n), B.u32le_at(blk, 60n)]

def final_s(final: Bool, +v: List<&2, U32>) -> List<&2, U32>:
  match final:
    case True{}:
      B.set(v, 14n, U32.xor(B.get(v, 14n), U32.not(0)))
    case False{}:
      v

def compress_s(+h: List<&2, U32>, +blk: List<&2, U32>, +t: Nat, final: Bool) -> List<&2, U32>:
  +v0 = B.append(h, iv_s())
  +v1 = B.set(v0, 12n, U32.xor(B.get(v0, 12n), low32(t)))
  +v2 = B.set(v1, 13n, U32.xor(B.get(v1, 13n), high32(t)))
  +v = rounds_s(10n, final_s(final, v2), block_words_s(blk), sigma_s())
  B.xor(h, B.xor(B.take(v, 8n), B.drop(v, 8n)))

def blocks_s(fuel: Nat, +rem: List<&2, U32>, +t: Nat, +h: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      h
    case 1n:
      +blk = B.append(B.take(rem, 64n), B.zeros(Nat.sub(64n, B.length(rem))))
      compress_s(h, blk, Nat.add(t, B.length(rem)), True{})
    case 1n+f:
      +blk = B.take(rem, 64n)
      blocks_s(f, B.drop(rem, 64n), Nat.add(t, 64n),
               compress_s(h, blk, Nat.add(t, 64n), False{}))

def words_bytes_s(ws: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case Con{w, t}:
      words_bytes_s(t, B.append(acc, B.u32_le(w)))

# ------------------------------------------------------------------- BLAKE2b

def iv_b() -> List<&2, W64>:
  [W64{1779033703, 4089235720}, W64{3144134277, 2227873595},
   W64{1013904242, 4271175723}, W64{2773480762, 1595750129},
   W64{1359893119, 2917565137}, W64{2600822924, 725511199},
   W64{528734635, 4215389547}, W64{1541459225, 327033209}]

def param_b(+h: List<&2, W64>, +kk: U32, +nn: U32) -> List<&2, W64>:
  +p = U32.xor(16842752, U32.xor(U32.shln(kk, 8n), nn))
  w_set(h, 0n, w_xor(w_get(h, 0n), W64{0, p}))

def gq_b(+a: W64, +b: W64, +c: W64, +d: W64, mx: W64, my: W64) -> List<&2, W64>:
  +a1 = w_add(w_add(a, b), mx)
  +d1 = w_ror32(w_xor(d, a1))
  +c1 = w_add(c, d1)
  +b1 = w_ror24(w_xor(b, c1))
  +a2 = w_add(w_add(a1, b1), my)
  +d2 = w_ror16(w_xor(d1, a2))
  +c2 = w_add(c1, d2)
  +b2 = w_rol1(w_xor(b1, c2))
  [a2, b2, c2, d2]

def gq_list_b(+q: List<&2, W64>, mx: W64, my: W64) -> List<&2, W64>:
  gq_b(w_get(q, 0n), w_get(q, 1n), w_get(q, 2n), w_get(q, 3n), mx, my)

def rot_l_w(+n: Nat, +q: List<&2, W64>) -> List<&2, W64>:
  w_append(w_drop(q, n), w_take(q, n))

def rows_rot_b(+st: List<&2, W64>, n1: Nat, n2: Nat, n3: Nat) -> List<&2, W64>:
  w_concat([w_take(st, 4n),
            rot_l_w(n1, w_take(w_drop(st, 4n), 4n)),
            rot_l_w(n2, w_take(w_drop(st, 8n), 4n)),
            rot_l_w(n3, w_take(w_drop(st, 12n), 4n))])

def col_at_b(+st: List<&2, W64>, +i: Nat) -> List<&2, W64>:
  [w_get(st, i), w_get(st, Nat.add(i, 4n)),
   w_get(st, Nat.add(i, 8n)), w_get(st, Nat.add(i, 12n))]

def zip4_b(+q0: List<&2, W64>, +q1: List<&2, W64>, +q2: List<&2, W64>, +q3: List<&2, W64>) -> List<&2, W64>:
  w_concat([
    [w_get(q0, 0n), w_get(q1, 0n), w_get(q2, 0n), w_get(q3, 0n)],
    [w_get(q0, 1n), w_get(q1, 1n), w_get(q2, 1n), w_get(q3, 1n)],
    [w_get(q0, 2n), w_get(q1, 2n), w_get(q2, 2n), w_get(q3, 2n)],
    [w_get(q0, 3n), w_get(q1, 3n), w_get(q2, 3n), w_get(q3, 3n)]])

def col_step_at_b(+st: List<&2, W64>, +m: List<&2, W64>, +off: Nat) -> List<&2, W64>:
  +q0 = gq_list_b(col_at_b(st, 0n), w_get(m, Nat.add(off, 0n)), w_get(m, Nat.add(off, 1n)))
  +q1 = gq_list_b(col_at_b(st, 1n), w_get(m, Nat.add(off, 2n)), w_get(m, Nat.add(off, 3n)))
  +q2 = gq_list_b(col_at_b(st, 2n), w_get(m, Nat.add(off, 4n)), w_get(m, Nat.add(off, 5n)))
  +q3 = gq_list_b(col_at_b(st, 3n), w_get(m, Nat.add(off, 6n)), w_get(m, Nat.add(off, 7n)))
  zip4_b(q0, q1, q2, q3)

def round_b(st: List<&2, W64>, +m: List<&2, W64>) -> List<&2, W64>:
  +c = col_step_at_b(st, m, 0n)
  +d = col_step_at_b(rows_rot_b(c, 1n, 2n, 3n), m, 8n)
  rows_rot_b(d, 3n, 2n, 1n)

def reorder_b(+m: List<&2, W64>, +s: List<&2, U32>, acc: List<&2, W64>) -> List<&2, W64>:
  match s:
    case Nil{}:
      List.reverse(&2, W64, acc)
    case Con{i, t}:
      reorder_b(m, t, w_get(m, U32.to_nat(i)) <> acc)

def rounds_b(fuel: Nat, +st: List<&2, W64>, +m: List<&2, W64>, +rows: List<&2, List<&2, U32>>) -> List<&2, W64>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      match rows:
        case Nil{}:
          st
        case Con{s, rest}:
          rounds_b(f, round_b(st, reorder_b(m, s, Nil{})), m, rest)

def block_words_b(+blk: List<&2, U32>) -> List<&2, W64>:
  [W64{B.u32le_at(blk, 4n), B.u32le_at(blk, 0n)},
   W64{B.u32le_at(blk, 12n), B.u32le_at(blk, 8n)},
   W64{B.u32le_at(blk, 20n), B.u32le_at(blk, 16n)},
   W64{B.u32le_at(blk, 28n), B.u32le_at(blk, 24n)},
   W64{B.u32le_at(blk, 36n), B.u32le_at(blk, 32n)},
   W64{B.u32le_at(blk, 44n), B.u32le_at(blk, 40n)},
   W64{B.u32le_at(blk, 52n), B.u32le_at(blk, 48n)},
   W64{B.u32le_at(blk, 60n), B.u32le_at(blk, 56n)},
   W64{B.u32le_at(blk, 68n), B.u32le_at(blk, 64n)},
   W64{B.u32le_at(blk, 76n), B.u32le_at(blk, 72n)},
   W64{B.u32le_at(blk, 84n), B.u32le_at(blk, 80n)},
   W64{B.u32le_at(blk, 92n), B.u32le_at(blk, 88n)},
   W64{B.u32le_at(blk, 100n), B.u32le_at(blk, 96n)},
   W64{B.u32le_at(blk, 108n), B.u32le_at(blk, 104n)},
   W64{B.u32le_at(blk, 116n), B.u32le_at(blk, 112n)},
   W64{B.u32le_at(blk, 124n), B.u32le_at(blk, 120n)}]

def final_b(final: Bool, +v: List<&2, W64>) -> List<&2, W64>:
  match final:
    case True{}:
      w_set(v, 14n, w_xor(w_get(v, 14n), W64{4294967295, 4294967295}))
    case False{}:
      v

def compress_b(+h: List<&2, W64>, +blk: List<&2, U32>, +t: Nat, final: Bool) -> List<&2, W64>:
  +v0 = w_append(h, iv_b())
  +v1 = w_set(v0, 12n, w_xor(w_get(v0, 12n), w64_of_nat(t)))
  +v2 = w_set(v1, 13n, w_xor(w_get(v1, 13n), w64_of_nat(Nat.div(t, two64()))))
  +v = rounds_b(12n, final_b(final, v2), block_words_b(blk), sigma_b())
  w_xor_lists(h, w_xor_lists(w_take(v, 8n), w_drop(v, 8n), Nil{}), Nil{})

def blocks_b(fuel: Nat, +rem: List<&2, U32>, +t: Nat, +h: List<&2, W64>) -> List<&2, W64>:
  match fuel:
    case 0n:
      h
    case 1n:
      +blk = B.append(B.take(rem, 128n), B.zeros(Nat.sub(128n, B.length(rem))))
      compress_b(h, blk, Nat.add(t, B.length(rem)), True{})
    case 1n+f:
      +blk = B.take(rem, 128n)
      blocks_b(f, B.drop(rem, 128n), Nat.add(t, 128n),
               compress_b(h, blk, Nat.add(t, 128n), False{}))

def words_bytes_b(ws: List<&2, W64>, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case Con{W64{h, l}, t}:
      words_bytes_b(t, B.append(B.append(acc, B.u32_le(l)), B.u32_le(h)))

# --------------------------------------------------------------- public API

def blake2s_keyed(+key: List<&2, U32>, +msg: List<&2, U32>, +out_len: Nat) -> List<&2, U32>:
  +h = param_s(iv_s(), U32.from_nat(B.length(key)), U32.from_nat(out_len))
  +input = B.append(key_block(key, 64n), msg)
  +n = B.length(input)
  +hfin = blocks_s(nblocks(n, 64n), input, 0n, h)
  B.take(words_bytes_s(hfin, Nil{}), out_len)

def blake2s_256(msg: List<&2, U32>) -> List<&2, U32>:
  blake2s_keyed(Nil{}, msg, 32n)

def blake2b_keyed(+key: List<&2, U32>, +msg: List<&2, U32>, +out_len: Nat) -> List<&2, U32>:
  +h = param_b(iv_b(), U32.from_nat(B.length(key)), U32.from_nat(out_len))
  +input = B.append(key_block(key, 128n), msg)
  +n = B.length(input)
  +hfin = blocks_b(nblocks(n, 128n), input, 0n, h)
  B.take(words_bytes_b(hfin, Nil{}), out_len)

def blake2b_512(msg: List<&2, U32>) -> List<&2, U32>:
  blake2b_keyed(Nil{}, msg, 64n)
