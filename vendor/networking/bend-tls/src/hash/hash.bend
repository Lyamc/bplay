# hash: SHA-256, SHA-384 and SHA-512 (FIPS 180-4) as one running hash.
#
#   import ../hash/hash.bend as Hash          (from src/<module>/x.bend)
#
#   +st = Hash.update(Hash.update(Hash.init(Hash.Sha256{}), a), b)
#   th  = Hash.read(st)            the digest of a ++ b; st is still usable
#   d   = Hash.hash(Hash.Sha384{}, m)
#
# The running state is Data: write `+st` and keep, copy, read and feed it
# again (RFC 8446 §4.4.1 reads the transcript at several points of one
# handshake). It holds the chaining value, the words of the block being
# filled, and the count of bytes fed (a Nat).
#
# How the laws follow from the shape (LAWS.bend):
# - update feeds one byte at a time (push), by structural recursion on the
#   bytes, so feeding a then b is feeding a ++ b by induction on a alone
#   (update_append), whatever push does inside;
# - read feeds the padding of FIPS 180-4 §5.1.1 to a copy of the state and
#   takes the digest, so the state reads and feeds on (transcript_messages:
#   a read after each message is the hash of the messages so far);
# - hash(m) is read(update(init, m)), and therefore exactly the digest of
#   the padded message pad(m) fed from the initial value (hash_is_padded).
# - update runs fast.go (TLS-33): from a SHA-256 block's start it takes
#   whole 64-byte blocks by one list pattern, and the law
#   update_is_bytewise proves it the same state update.go reaches byte by
#   byte, so every law above holds of the code that runs.
# A push (or blocks256's whole block) is where a block is compressed.
import Base
import ../bytes/bytes.bend as Bytes
import ./sha256.bend as S256
import ./sha512.bend as S512

# The algorithms
# --------------

type Alg is Data:
  Sha256{}
  Sha384{}
  Sha512{}

# HashLen: the digest's length in bytes
def len(a: Alg) -> Nat:
  match a:
    case Sha256{}:
      32n
    case Sha384{}:
      48n
    case Sha512{}:
      64n

# the block's length in bytes (HMAC's B)
def block(a: Alg) -> Nat:
  match a:
    case Sha256{}:
      64n
    case Sha384{}:
      128n
    case Sha512{}:
      128n

# the length field's size in bytes at the end of the padding (§5.1.1, §5.1.2)
def lenfield(a: Alg) -> Nat:
  match a:
    case Sha256{}:
      8n
    case Sha384{}:
      16n
    case Sha512{}:
      16n

# The running state
# -----------------

# a block being filled: the chaining value, the finished words of the
# block so far (the last first), the word being filled, and the bytes in
# the block so far (0 .. block - 1)
type Run32 is Data:
  R32{h: S256.Chain32, ws: List<&2, U32>, cur: U32, nb: U32}

type Run64 is Data:
  R64{h: S512.Chain64, ws: List<&2, U32>, cur: U32, nb: U32}

# the running hash: its algorithm is its constructor; n counts the bytes fed
type State is Data:
  St256{r: Run32, n: Nat}
  St384{r: Run64, n: Nat}
  St512{r: Run64, n: Nat}

def init(a: Alg) -> State:
  match a:
    case Sha256{}:
      St256{R32{S256.iv(), Nil{}, 0, 0}, 0n}
    case Sha384{}:
      St384{R64{S512.iv384(), Nil{}, 0, 0}, 0n}
    case Sha512{}:
      St512{R64{S512.iv512(), Nil{}, 0, 0}, 0n}

# the state's algorithm
def alg(s: State) -> Alg:
  match s:
    case St256{r, n}:
      Sha256{}
    case St384{r, n}:
      Sha384{}
    case St512{r, n}:
      Sha512{}

# the bytes fed so far
def count(s: State) -> Nat:
  match s:
    case St256{r, n}:
      n
    case St384{r, n}:
      n
    case St512{r, n}:
      n

# One byte
# --------

# a block is full: compress it (§6.2.2, §6.4.2)
def push32.full(full: Bool, h: S256.Chain32, ws: List<&2, U32>, nb: U32) -> Run32:
  match full:
    case True{}:
      R32{S256.block(h, ws), Nil{}, 0, 0}
    case False{}:
      R32{h, ws, 0, nb}

# a word is full: keep it (§5.2.1: a block is 16 big-endian words)
def push32.word(w: Bool, h: S256.Chain32, ws: List<&2, U32>, +c: U32, +nb: U32) -> Run32:
  match w:
    case True{}:
      push32.full(U32.is_eq(nb, 64), h, c <> ws, nb)
    case False{}:
      R32{h, ws, c, nb}

def push32(r: Run32, x: U32) -> Run32:
  match r:
    case R32{h, ws, cur, nb}:
      +m = U32.add(nb, 1)
      push32.word(U32.is_eq(U32.and(3, m), 0), h, ws, U32.or(U32.shln(cur, 8n), U32.and(255, x)), m)

def push64.full(full: Bool, h: S512.Chain64, ws: List<&2, U32>, nb: U32) -> Run64:
  match full:
    case True{}:
      R64{S512.block(h, ws), Nil{}, 0, 0}
    case False{}:
      R64{h, ws, 0, nb}

# §5.2.2: a block is 16 64-bit words, kept as 32 big-endian half-words
def push64.word(w: Bool, h: S512.Chain64, ws: List<&2, U32>, +c: U32, +nb: U32) -> Run64:
  match w:
    case True{}:
      push64.full(U32.is_eq(nb, 128), h, c <> ws, nb)
    case False{}:
      R64{h, ws, c, nb}

def push64(r: Run64, x: U32) -> Run64:
  match r:
    case R64{h, ws, cur, nb}:
      +m = U32.add(nb, 1)
      push64.word(U32.is_eq(U32.and(3, m), 0), h, ws, U32.or(U32.shln(cur, 8n), U32.and(255, x)), m)

# feed one byte (its low 8 bits)
def push(s: State, x: U32) -> State:
  match s:
    case St256{r, n}:
      St256{push32(r, x), 1n+n}
    case St384{r, n}:
      St384{push64(r, x), 1n+n}
    case St512{r, n}:
      St512{push64(r, x), 1n+n}

# Feeding and reading
# -------------------

def update.go(xs: List<&2, U32>, s: State) -> State:
  match xs:
    case Nil{}:
      s
    case h <> t:
      update.go(t, push(s, h))

# FAST: begin (written by gen/fast.py; edit there)

# a run at a block's start: no word buffered and no byte of the block in
def at32.ws(ws: List<&2, U32>, nb: U32) -> Bool:
  match ws:
    case Nil{}:
      U32.is_eq(nb, 0)
    case w <> t:
      False{}

def at32(r: Run32) -> Bool:
  match r:
    case R32{h, ws, cur, nb}:
      at32.ws(ws, nb)

# SHA-256: 64-byte blocks
# bytes one by one (push), to the end: no whole block is taken
def tail256(xs: List<&2, U32>, r: Run32, n: Nat) -> State:
  match xs:
    case Nil{}:
      St256{r, n}
    case b <> t:
      tail256(t, push32(r, b), 1n+n)

# from a block's start: whole blocks of 64 bytes while there are,
# then the rest byte by byte
def blocks256(xs: List<&2, U32>, r: Run32, n: Nat) -> State:
  match xs:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> b58 <> b59 <> b60 <> b61 <> b62 <> b63 <> t:
      match r:
        case R32{h, ws, cur, nb}:
          blocks256(t, R32{S256.block.go(h, U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(cur, 8n), U32.and(255, b0)), 8n), U32.and(255, b1)), 8n), U32.and(255, b2)), 8n), U32.and(255, b3)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b4)), 8n), U32.and(255, b5)), 8n), U32.and(255, b6)), 8n), U32.and(255, b7)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b8)), 8n), U32.and(255, b9)), 8n), U32.and(255, b10)), 8n), U32.and(255, b11)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b12)), 8n), U32.and(255, b13)), 8n), U32.and(255, b14)), 8n), U32.and(255, b15)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b16)), 8n), U32.and(255, b17)), 8n), U32.and(255, b18)), 8n), U32.and(255, b19)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b20)), 8n), U32.and(255, b21)), 8n), U32.and(255, b22)), 8n), U32.and(255, b23)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b24)), 8n), U32.and(255, b25)), 8n), U32.and(255, b26)), 8n), U32.and(255, b27)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b28)), 8n), U32.and(255, b29)), 8n), U32.and(255, b30)), 8n), U32.and(255, b31)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b32)), 8n), U32.and(255, b33)), 8n), U32.and(255, b34)), 8n), U32.and(255, b35)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b36)), 8n), U32.and(255, b37)), 8n), U32.and(255, b38)), 8n), U32.and(255, b39)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b40)), 8n), U32.and(255, b41)), 8n), U32.and(255, b42)), 8n), U32.and(255, b43)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b44)), 8n), U32.and(255, b45)), 8n), U32.and(255, b46)), 8n), U32.and(255, b47)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b48)), 8n), U32.and(255, b49)), 8n), U32.and(255, b50)), 8n), U32.and(255, b51)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b52)), 8n), U32.and(255, b53)), 8n), U32.and(255, b54)), 8n), U32.and(255, b55)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b56)), 8n), U32.and(255, b57)), 8n), U32.and(255, b58)), 8n), U32.and(255, b59)), U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(U32.or(U32.shln(0, 8n), U32.and(255, b60)), 8n), U32.and(255, b61)), 8n), U32.and(255, b62)), 8n), U32.and(255, b63))), Nil{}, 0, 0}, Nat.add(64n, n))
    case Nil{}:
      St256{r, n}
    case b0 <> Nil{}:
      St256{push32(r, b0), Nat.add(1n, n)}
    case b0 <> b1 <> Nil{}:
      St256{push32(push32(r, b0), b1), Nat.add(2n, n)}
    case b0 <> b1 <> b2 <> Nil{}:
      St256{push32(push32(push32(r, b0), b1), b2), Nat.add(3n, n)}
    case b0 <> b1 <> b2 <> b3 <> Nil{}:
      St256{push32(push32(push32(push32(r, b0), b1), b2), b3), Nat.add(4n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> Nil{}:
      St256{push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), Nat.add(5n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), Nat.add(6n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), Nat.add(7n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), Nat.add(8n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), Nat.add(9n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), Nat.add(10n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), Nat.add(11n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), Nat.add(12n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), Nat.add(13n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), Nat.add(14n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), Nat.add(15n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), Nat.add(16n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), Nat.add(17n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), Nat.add(18n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), Nat.add(19n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), Nat.add(20n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), Nat.add(21n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), Nat.add(22n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), Nat.add(23n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), Nat.add(24n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), Nat.add(25n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), Nat.add(26n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), Nat.add(27n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), Nat.add(28n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), Nat.add(29n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), Nat.add(30n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), Nat.add(31n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), Nat.add(32n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), Nat.add(33n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), Nat.add(34n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), Nat.add(35n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), Nat.add(36n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), Nat.add(37n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), Nat.add(38n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), Nat.add(39n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), Nat.add(40n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), Nat.add(41n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), Nat.add(42n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), Nat.add(43n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), Nat.add(44n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), Nat.add(45n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), Nat.add(46n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), Nat.add(47n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), Nat.add(48n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), Nat.add(49n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), Nat.add(50n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), Nat.add(51n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), Nat.add(52n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), Nat.add(53n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), Nat.add(54n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), Nat.add(55n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), Nat.add(56n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), Nat.add(57n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), b57), Nat.add(58n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> b58 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), b57), b58), Nat.add(59n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> b58 <> b59 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), b57), b58), b59), Nat.add(60n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> b58 <> b59 <> b60 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), b57), b58), b59), b60), Nat.add(61n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> b58 <> b59 <> b60 <> b61 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), b57), b58), b59), b60), b61), Nat.add(62n, n)}
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> b16 <> b17 <> b18 <> b19 <> b20 <> b21 <> b22 <> b23 <> b24 <> b25 <> b26 <> b27 <> b28 <> b29 <> b30 <> b31 <> b32 <> b33 <> b34 <> b35 <> b36 <> b37 <> b38 <> b39 <> b40 <> b41 <> b42 <> b43 <> b44 <> b45 <> b46 <> b47 <> b48 <> b49 <> b50 <> b51 <> b52 <> b53 <> b54 <> b55 <> b56 <> b57 <> b58 <> b59 <> b60 <> b61 <> b62 <> Nil{}:
      St256{push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(push32(r, b0), b1), b2), b3), b4), b5), b6), b7), b8), b9), b10), b11), b12), b13), b14), b15), b16), b17), b18), b19), b20), b21), b22), b23), b24), b25), b26), b27), b28), b29), b30), b31), b32), b33), b34), b35), b36), b37), b38), b39), b40), b41), b42), b43), b44), b45), b46), b47), b48), b49), b50), b51), b52), b53), b54), b55), b56), b57), b58), b59), b60), b61), b62), Nat.add(63n, n)}

# a run at a block's start takes whole blocks, any other byte by byte
def pick256(at: Bool, xs: List<&2, U32>, r: Run32, n: Nat) -> State:
  match at:
    case True{}:
      blocks256(xs, r, n)
    case False{}:
      tail256(xs, r, n)

# feed bytes to the running hash, whole blocks at once where they fall;
# PROOF.bend's fast_is_go: the same state as update.go, byte by byte
def fast.go(xs: List<&2, U32>, s: State) -> State:
  match s:
    case St256{+r, n}:
      pick256(at32(r), xs, r, n)
    case St384{r, n}:
      update.go(xs, St384{r, n})
    case St512{r, n}:
      update.go(xs, St512{r, n})

# FAST: end

# feed bytes to the running hash
def update(s: State, xs: List<&2, U32>) -> State:
  fast.go(xs, s)

# §5.1.1, §5.1.2: the padding of a message of n bytes.
# room(n, s, bp): a block holds 1n+bp bytes; s is the room left in the
# block being filled, less one (bp when it is empty); n more bytes later.
def room.step(s: Nat, +bp: Nat) -> Nat:
  match s:
    case 0n:
      bp
    case 1n+q:
      q

def room(n: Nat, s: Nat, +bp: Nat) -> Nat:
  match n:
    case 0n:
      s
    case 1n+p:
      room(p, room.step(s, bp), bp)

def bp(a: Alg) -> Nat:
  match a:
    case Sha256{}:
      63n
    case Sha384{}:
      127n
    case Sha512{}:
      127n

# the zero bytes between the 0x80 byte and the length field: what is left
# of the block after them, or of the next block when they do not fit
# (k in §5.1.1 is this times 8, plus 7)
def padzeros.pick(fits: Bool, +s: Nat, +b: Nat, +l: Nat) -> Nat:
  match fits:
    case True{}:
      Nat.sub(s, l)
    case False{}:
      Nat.add(s, Nat.sub(b, l))

def padzeros(+a: Alg, n: Nat) -> Nat:
  +s = room(n, bp(a), bp(a))
  padzeros.pick(Nat.is_le(lenfield(a), s), s, block(a), lenfield(a))

# the message's length in bits as the length field: 64 bits for SHA-256,
# 128 for SHA-384 and SHA-512, big-endian (n below 2^48: a Nat's range)
def bitlen64(+n: Nat) -> List<&2, U32>:
  Bytes.u64_be(U32.from_nat(Nat.div(n, 536870912n)), U32.shln(U32.from_nat(n), 3n))

def bitlen(a: Alg, +n: Nat) -> List<&2, U32>:
  match a:
    case Sha256{}:
      bitlen64(n)
    case Sha384{}:
      Bytes.append(Bytes.zeros(8n), bitlen64(n))
    case Sha512{}:
      Bytes.append(Bytes.zeros(8n), bitlen64(n))

# what follows a message of n bytes: 0x80, the zeros, the length field
def padding(+a: Alg, +n: Nat) -> List<&2, U32>:
  Bytes.append(128 <> Bytes.zeros(padzeros(a, n)), bitlen(a, n))

# §5.1: the padded message
def pad(+a: Alg, +m: List<&2, U32>) -> List<&2, U32>:
  Bytes.append(m, padding(a, Bytes.length(m)))

# the digest of the chaining value, whatever is buffered (§6.2.2, §6.4.2,
# §6.5: SHA-384 keeps the first six words)
def finish(s: State) -> List<&2, U32>:
  match s:
    case St256{R32{h, ws, cur, nb}, n}:
      S256.digest(h)
    case St384{R64{h, ws, cur, nb}, n}:
      S512.digest384(h)
    case St512{R64{h, ws, cur, nb}, n}:
      S512.digest512(h)

# the digest of everything fed so far; the state is left as it was
def read(+s: State) -> List<&2, U32>:
  finish(update(s, padding(alg(s), count(s))))

# read, for an affine caller: the digest and the state handed back
def peek(+s: State) -> (List<&2, U32> & State):
  (read(s), s)

def peek.digest(p: List<&2, U32> & State) -> List<&2, U32>:
  (d, s) = p
  d

def peek.state(p: List<&2, U32> & State) -> State:
  (d, s) = p
  s

# The one-shot hash
# -----------------

def hash(+a: Alg, m: List<&2, U32>) -> List<&2, U32>:
  read(update(init(a), m))
