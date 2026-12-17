# Salsa20: the Salsa20/20 stream core and the Salsa20/8 core used by scrypt
# (RFC 7914). The 4x4 state is kept as four column groups, so a column round is
# a quarter-round per group and a row round is the same after a transpose.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type Q is Data:
  Q{a: U32, b: U32, c: U32, d: U32}

type M is Data:
  M{c0: Q, c1: Q, c2: Q, c3: Q}

# One Salsa quarter-round.
def qr(q: Q) -> Q:
  match q:
    case Q{+a, +b, +c, +d}:
      +b1 = U32.xor(b, B.rotl(U32.add(a, d), 7n))
      +c1 = U32.xor(c, B.rotl(U32.add(b1, a), 9n))
      +d1 = U32.xor(d, B.rotl(U32.add(c1, b1), 13n))
      +a1 = U32.xor(a, B.rotl(U32.add(d1, c1), 18n))
      Q{a1, b1, c1, d1}

def col_step(m: M) -> M:
  match m:
    case M{c0, c1, c2, c3}:
      M{qr(c0), qr(c1), qr(c2), qr(c3)}

def transpose(m: M) -> M:
  match m:
    case M{Q{a0, b0, c0, d0}, Q{a1, b1, c1, d1}, Q{a2, b2, c2, d2}, Q{a3, b3, c3, d3}}:
      M{Q{a0, d1, c2, b3}, Q{a1, d2, c3, b0}, Q{a2, d3, c0, b1}, Q{a3, d0, c1, b2}}

def double_round(m: M) -> M:
  transpose(col_step(transpose(col_step(m))))

def rounds(fuel: Nat, m: M) -> M:
  match fuel:
    case 0n:
      m
    case 1n+f:
      rounds(f, double_round(m))

# 16 words, row-major, into the official column groups.
def from_words(+ws: List<&2, U32>) -> M:
  M{Q{B.get(ws, 0n), B.get(ws, 4n), B.get(ws, 8n), B.get(ws, 12n)},
    Q{B.get(ws, 5n), B.get(ws, 9n), B.get(ws, 13n), B.get(ws, 1n)},
    Q{B.get(ws, 10n), B.get(ws, 14n), B.get(ws, 2n), B.get(ws, 6n)},
    Q{B.get(ws, 15n), B.get(ws, 3n), B.get(ws, 7n), B.get(ws, 11n)}}

def to_words(m: M) -> List<&2, U32>:
  match m:
    case M{Q{a0, b0, c0, d0}, Q{a1, b1, c1, d1}, Q{a2, b2, c2, d2}, Q{a3, b3, c3, d3}}:
      [a0, d1, c2, b3, b0, a1, d2, c3, c0, b1, a2, d3, d0, c1, b2, a3]

def add_words(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  match xs ys:
    case Con{x, t} Con{y, u}:
      U32.add(x, y) <> add_words(t, u)
    case _ _:
      Nil{}

def core(double_rounds: Nat, block: List<&2, U32>) -> List<&2, U32>:
  +orig = block
  add_words(to_words(rounds(double_rounds, from_words(orig))), orig)

# Salsa20/8, the scrypt core. Input and output are 16 words (64 bytes).
def salsa20_8(block: List<&2, U32>) -> List<&2, U32>:
  core(4n, block)

# Salsa20/20.
def salsa20_20(block: List<&2, U32>) -> List<&2, U32>:
  core(10n, block)

# Salsa20 stream cipher
# ---------------------

def two32() -> Nat:
  Nat.add(4294967295n, 1n)

def salsa20_state(+key: List<&2, U32>, +nonce: List<&2, U32>, +counter: Nat) -> List<&2, U32>:
  [1634760805,
   B.u32le_at(key, 0n), B.u32le_at(key, 4n), B.u32le_at(key, 8n), B.u32le_at(key, 12n),
   857760878,
   B.u32le_at(nonce, 0n), B.u32le_at(nonce, 4n),
   U32.from_nat(Nat.mod(counter, two32())), U32.from_nat(Nat.div(counter, two32())),
   2036477234,
   B.u32le_at(key, 16n), B.u32le_at(key, 20n), B.u32le_at(key, 24n), B.u32le_at(key, 28n),
   1797285236]

def salsa20_block(+key: List<&2, U32>, +nonce: List<&2, U32>, +counter: Nat) -> List<&2, U32>:
  salsa20_20(salsa20_state(key, nonce, counter))

def keystream_go(fuel: Nat, +key: List<&2, U32>, +nonce: List<&2, U32>, +counter: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +blk = salsa20_block(key, nonce, counter)
      keystream_go(f, key, nonce, Nat.add(counter, 1n), B.append(acc, blk))

def keystream(+key: List<&2, U32>, +nonce: List<&2, U32>, +counter: Nat, +nblocks: Nat) -> List<&2, U32>:
  keystream_go(nblocks, key, nonce, counter, Nil{})

# Encrypt or decrypt (the same XOR) a message.
def salsa20(+key: List<&2, U32>, +nonce: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +nb = Nat.div(Nat.add(B.length(msg), 63n), 64n)
  B.xor(msg, B.words_to_bytes(keystream(key, nonce, 0n, nb)))
