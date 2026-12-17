# Blake3: BLAKE3 (BLAKE3 team, 2020) over byte strings, with the keyed mode,
# the extendable output, and derive_key. The single BLAKE3 of bcrypto.
#
# The compression is BLAKE2s-shaped on U32 words; the tree is built from
# 1024-byte chunks, each split into 64-byte blocks. Bend has no U64, so the
# 64-bit counter is carried as a Nat and split into low/high U32 halves.
# The 16-word compression state is kept as four 4-word groups, and a round is
# column G, diagonalize, diagonal G, undiagonalize.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# Domain flags (the spec's section 2.3).
def chunk_start() -> U32:
  1

def chunk_end() -> U32:
  2

def parent_flag() -> U32:
  4

def root_flag() -> U32:
  8

def keyed_flag() -> U32:
  16

def derive_context_flag() -> U32:
  32

def derive_material_flag() -> U32:
  64

def iv() -> List<&2, U32>:
  [1779033703, 3144134277, 1013904242, 2773480762, 1359893119, 2600822924, 528734635, 1541459225]

def two32() -> Nat:
  Nat.add(4294967295n, 1n)

# ---------------------------------------------------------------- compression

# The quarter-round G on four words, returned as a 4-word list.
def gq(+a: U32, +b: U32, +c: U32, +d: U32, mx: U32, my: U32) -> List<&2, U32>:
  +a1 = U32.add(U32.add(a, b), mx)
  +d1 = B.rotr(U32.xor(d, a1), 16n)
  +c1 = U32.add(c, d1)
  +b1 = B.rotr(U32.xor(b, c1), 12n)
  +a2 = U32.add(U32.add(a1, b1), my)
  +d2 = B.rotr(U32.xor(d1, a2), 8n)
  +c2 = U32.add(c1, d2)
  +b2 = B.rotr(U32.xor(b1, c2), 7n)
  [a2, b2, c2, d2]

def gq_list(+q: List<&2, U32>, mx: U32, my: U32) -> List<&2, U32>:
  gq(B.get(q, 0n), B.get(q, 1n), B.get(q, 2n), B.get(q, 3n), mx, my)

def rot_l(+n: Nat, +q: List<&2, U32>) -> List<&2, U32>:
  B.append(B.drop(q, n), B.take(q, n))

# Rotate rows 1, 2 and 3 left by n1, n2 and n3 (the diagonalize step).
def rows_rot(+st: List<&2, U32>, n1: Nat, n2: Nat, n3: Nat) -> List<&2, U32>:
  B.concat([B.take(st, 4n),
            rot_l(n1, B.take(B.drop(st, 4n), 4n)),
            rot_l(n2, B.take(B.drop(st, 8n), 4n)),
            rot_l(n3, B.take(B.drop(st, 12n), 4n))])

# Column i of the flat state: (v_i, v_{i+4}, v_{i+8}, v_{i+12}).
def col_at(+st: List<&2, U32>, +i: Nat) -> List<&2, U32>:
  [B.get(st, i), B.get(st, Nat.add(i, 4n)), B.get(st, Nat.add(i, 8n)), B.get(st, Nat.add(i, 12n))]

# Transpose four 4-word columns back into the flat state.
def zip4(+q0: List<&2, U32>, +q1: List<&2, U32>, +q2: List<&2, U32>, +q3: List<&2, U32>) -> List<&2, U32>:
  B.concat([
    [B.get(q0, 0n), B.get(q1, 0n), B.get(q2, 0n), B.get(q3, 0n)],
    [B.get(q0, 1n), B.get(q1, 1n), B.get(q2, 1n), B.get(q3, 1n)],
    [B.get(q0, 2n), B.get(q1, 2n), B.get(q2, 2n), B.get(q3, 2n)],
    [B.get(q0, 3n), B.get(q1, 3n), B.get(q2, 3n), B.get(q3, 3n)]])

# Apply G to the four columns, reading message words from `off`.
def col_step_at(+st: List<&2, U32>, +m: List<&2, U32>, +off: Nat) -> List<&2, U32>:
  +q0 = gq_list(col_at(st, 0n), B.get(m, Nat.add(off, 0n)), B.get(m, Nat.add(off, 1n)))
  +q1 = gq_list(col_at(st, 1n), B.get(m, Nat.add(off, 2n)), B.get(m, Nat.add(off, 3n)))
  +q2 = gq_list(col_at(st, 2n), B.get(m, Nat.add(off, 4n)), B.get(m, Nat.add(off, 5n)))
  +q3 = gq_list(col_at(st, 3n), B.get(m, Nat.add(off, 6n)), B.get(m, Nat.add(off, 7n)))
  zip4(q0, q1, q2, q3)

def round(st: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  +c = col_step_at(st, m, 0n)
  +d = col_step_at(rows_rot(c, 1n, 2n, 3n), m, 8n)
  rows_rot(d, 3n, 2n, 1n)

# The message permutation applied between rounds.
def permute(+m: List<&2, U32>) -> List<&2, U32>:
  [B.get(m, 2n), B.get(m, 6n), B.get(m, 3n), B.get(m, 10n),
   B.get(m, 7n), B.get(m, 0n), B.get(m, 4n), B.get(m, 13n),
   B.get(m, 1n), B.get(m, 11n), B.get(m, 12n), B.get(m, 5n),
   B.get(m, 9n), B.get(m, 14n), B.get(m, 15n), B.get(m, 8n)]

def rounds(fuel: Nat, st: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      rounds(f, round(st, m), permute(m))

# Pad a chunk's last block to 64 bytes and read it as 16 little-endian words.
def block_words(+blk: List<&2, U32>) -> List<&2, U32>:
  +n = B.length(blk)
  +p = B.append(B.take(blk, 64n), B.zeros(Nat.sub(64n, n)))
  [B.u32le_at(p, 0n), B.u32le_at(p, 4n), B.u32le_at(p, 8n), B.u32le_at(p, 12n),
   B.u32le_at(p, 16n), B.u32le_at(p, 20n), B.u32le_at(p, 24n), B.u32le_at(p, 28n),
   B.u32le_at(p, 32n), B.u32le_at(p, 36n), B.u32le_at(p, 40n), B.u32le_at(p, 44n),
   B.u32le_at(p, 48n), B.u32le_at(p, 52n), B.u32le_at(p, 56n), B.u32le_at(p, 60n)]

def init_state(+cv: List<&2, U32>, +counter: Nat, +blen: U32, +flags: U32) -> List<&2, U32>:
  B.concat([cv, B.append(B.take(iv(), 4n),
    [U32.from_nat(Nat.mod(counter, two32())), U32.from_nat(Nat.div(counter, two32())), blen, flags])])

def out(+v: List<&2, U32>, +cv: List<&2, U32>) -> List<&2, U32>:
  B.append(
    [U32.xor(B.get(v, 0n), B.get(v, 8n)), U32.xor(B.get(v, 1n), B.get(v, 9n)),
     U32.xor(B.get(v, 2n), B.get(v, 10n)), U32.xor(B.get(v, 3n), B.get(v, 11n)),
     U32.xor(B.get(v, 4n), B.get(v, 12n)), U32.xor(B.get(v, 5n), B.get(v, 13n)),
     U32.xor(B.get(v, 6n), B.get(v, 14n)), U32.xor(B.get(v, 7n), B.get(v, 15n))],
    [U32.xor(B.get(v, 8n), B.get(cv, 0n)), U32.xor(B.get(v, 9n), B.get(cv, 1n)),
     U32.xor(B.get(v, 10n), B.get(cv, 2n)), U32.xor(B.get(v, 11n), B.get(cv, 3n)),
     U32.xor(B.get(v, 12n), B.get(cv, 4n)), U32.xor(B.get(v, 13n), B.get(cv, 5n)),
     U32.xor(B.get(v, 14n), B.get(cv, 6n)), U32.xor(B.get(v, 15n), B.get(cv, 7n))])

# The full 16-word output of one compression. `m` is the 16-word message.
def compress16(+cv: List<&2, U32>, m: List<&2, U32>, +counter: Nat, +blen: U32, +flags: U32) -> List<&2, U32>:
  out(rounds(7n, init_state(cv, counter, blen, flags), m), cv)

def compress_cv(cv: List<&2, U32>, blk: List<&2, U32>, counter: Nat, blen: U32, flags: U32) -> List<&2, U32>:
  B.take(compress16(cv, blk, counter, blen, flags), 8n)

# ------------------------------------------------------------------- chunking

# A tree node still to be compressed: the chaining value before its last
# block, that block, and the parameters of the compression.
type Node is Data:
  Node{cv: List<&2, U32>, blk: List<&2, U32>, blen: U32, counter: Nat, flags: U32}

# A chunk is at most 1024 bytes; `fuel` is the number of blocks left.
def chunk_go(fuel: Nat, +rem: List<&2, U32>, +idx: Nat, +blk_i: Nat, cv: List<&2, U32>, +base: U32) -> Node:
  match fuel:
    case 1n:
      +blk = B.take(rem, 64n)
      +flags = U32.or(U32.or(base, Bool.pick(U32, Nat.is_eq(blk_i, 0n), chunk_start(), 0)), chunk_end())
      Node{cv, block_words(blk), U32.from_nat(B.length(blk)), idx, flags}
    case 1n+f:
      +blk = B.take(rem, 64n)
      +flags = U32.or(base, Bool.pick(U32, Nat.is_eq(blk_i, 0n), chunk_start(), 0))
      chunk_go(f, B.drop(rem, 64n), idx, Nat.add(blk_i, 1n),
               compress_cv(cv, block_words(blk), idx, U32.from_nat(B.length(blk)), flags), base)
    case 0n:
      Node{cv, Nil{}, 0, idx, base}

def chunk_node(+chunk: List<&2, U32>, +idx: Nat, cv: List<&2, U32>, +base: U32) -> Node:
  +n = B.length(chunk)
  +nb = Bool.pick(Nat, Nat.is_eq(n, 0n), 1n, Nat.div(Nat.add(n, 63n), 64n))
  chunk_go(nb, chunk, idx, 0n, cv, base)

# Split the message into 1024-byte chunks, `fuel` being how many remain.
def chunk_nodes(fuel: Nat, +rem: List<&2, U32>, +idx: Nat, +cv: List<&2, U32>, +base: U32, acc: List<&2, Node>) -> List<&2, Node>:
  match fuel:
    case 0n:
      List.reverse(&2, Node, acc)
    case 1n+f:
      +chunk = B.take(rem, 1024n)
      chunk_nodes(f, B.drop(rem, 1024n), Nat.add(idx, 1n), cv, base,
                  chunk_node(chunk, idx, cv, base) <> acc)

# ---------------------------------------------------------------------- tree

# The chaining value a node contributes to its parent: compress its last
# block (without the root flag).
def final_cv(n: Node) -> List<&2, U32>:
  match n:
    case Node{cv, blk, blen, counter, flags}:
      compress_cv(cv, blk, counter, blen, flags)

def parent(l: Node, r: Node, +base: U32) -> Node:
  Node{iv(), B.append(final_cv(l), final_cv(r)), 64, 0n, U32.or(base, parent_flag())}

# One level of the tree: pair adjacent nodes, carrying an odd tail up.
def pair_level(nodes: List<&2, Node>, +base: U32, acc: List<&2, Node>) -> List<&2, Node>:
  match nodes:
    case Nil{}:
      List.reverse(&2, Node, acc)
    case Con{x, Nil{}}:
      List.reverse(&2, Node, x <> acc)
    case Con{x, Con{y, t}}:
      pair_level(t, base, parent(x, y, base) <> acc)

# Collapse the levels. `fuel` just bounds the recursion; the node count
# halves every level, so one node is left long before fuel runs out.
def reduce(fuel: Nat, +nodes: List<&2, Node>, +base: U32) -> Node:
  match fuel:
    case 1n:
      match nodes:
        case Con{only, Nil{}}:
          only
        case _:
          Node{iv(), Nil{}, 0, 0n, base}
    case 1n+f:
      reduce(f, pair_level(nodes, base, Nil{}), base)
    case 0n:
      Node{iv(), Nil{}, 0, 0n, base}

# -------------------------------------------------------------------- output

def words_bytes(ws: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case Con{w, t}:
      words_bytes(t, B.append(acc, B.u32_le(w)))

def out_go(fuel: Nat, +cv: List<&2, U32>, +blk: List<&2, U32>, +blen: U32, +flags: U32, +out_len: Nat, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +words16 = compress16(cv, blk, i, blen, flags)
      +bytes = words_bytes(words16, Nil{})
      +need = Nat.sub(out_len, Nat.mul(i, 64n))
      out_go(f, cv, blk, blen, flags, out_len, Nat.add(i, 1n), B.append(acc, B.take(bytes, need)))

def output(node: Node, +out_len: Nat) -> List<&2, U32>:
  match node:
    case Node{cv, blk, blen, _, flags}:
      +nb = Nat.div(Nat.add(out_len, 63n), 64n)
      out_go(nb, cv, blk, blen, U32.or(flags, root_flag()), out_len, 0n, Nil{})

# --------------------------------------------------------------- public API

def hash_with(cv: List<&2, U32>, +base: U32, +msg: List<&2, U32>, +out_len: Nat) -> List<&2, U32>:
  +n = B.length(msg)
  +nchunks = Bool.pick(Nat, Nat.is_eq(n, 0n), 1n, Nat.div(Nat.add(n, 1023n), 1024n))
  +nodes = chunk_nodes(nchunks, msg, 0n, cv, base, Nil{})
  output(reduce(nchunks, nodes, base), out_len)

def hash(msg: List<&2, U32>) -> List<&2, U32>:
  hash_with(iv(), 0, msg, 32n)

def hash_xof(msg: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  hash_with(iv(), 0, msg, out_len)

def key_words(+key: List<&2, U32>) -> List<&2, U32>:
  [B.u32le_at(key, 0n), B.u32le_at(key, 4n), B.u32le_at(key, 8n), B.u32le_at(key, 12n),
   B.u32le_at(key, 16n), B.u32le_at(key, 20n), B.u32le_at(key, 24n), B.u32le_at(key, 28n)]

def keyed_hash(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  hash_with(key_words(key), keyed_flag(), msg, 32n)

def derive_key(context: String, material: String) -> List<&2, U32>:
  +ctx = hash_with(iv(), derive_context_flag(), B.ascii_bytes(context), 32n)
  hash_with(key_words(ctx), derive_material_flag(), B.ascii_bytes(material), 32n)
