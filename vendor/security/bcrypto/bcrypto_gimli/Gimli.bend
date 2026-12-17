# Gimli: the Gimli permutation and the gimli24v1 hash and AEAD, as in the
# NIST LWC submission. The 384-bit state is 12 32-bit words; bytes sit in the
# words little-endian (byte i is word i/4, bits 8*(i%4)..), the convention of
# the reference implementation on a little-endian machine.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def zeros12() -> List<&2, U32>:
  List.replicate(U32, 12n, 0)

# Byte access into the 12-word state
# ----------------------------------

def xor_byte(+st: List<&2, U32>, +i: Nat, +b: U32) -> List<&2, U32>:
  +w = Nat.div(i, 4n)
  +sh = Nat.mul(Nat.mod(i, 4n), 8n)
  B.set(st, w, U32.xor(B.get(st, w), U32.shln(b, sh)))

def byte_at(+st: List<&2, U32>, +i: Nat) -> U32:
  U32.and(U32.shrn(B.get(st, Nat.div(i, 4n)), Nat.mul(Nat.mod(i, 4n), 8n)), 255)

def bytes_go(fuel: Nat, +i: Nat, +st: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      bytes_go(f, Nat.add(i, 1n), st, byte_at(st, i) <> acc)

def bytes(st: List<&2, U32>, +off: Nat, n: Nat) -> List<&2, U32>:
  bytes_go(n, off, st, Nil{})

# XOR a byte string into the state starting at byte i.
def absorb_go(bs: List<&2, U32>, +st: List<&2, U32>, +i: Nat) -> List<&2, U32>:
  match bs:
    case Nil{}:
      st
    case Con{h, t}:
      absorb_go(t, xor_byte(st, i, h), Nat.add(i, 1n))

# The permutation
# ---------------

# One SP-box column: words c, c+4, c+8.
def sp_col(+st: List<&2, U32>, +c: Nat) -> List<&2, U32>:
  +x = B.rotl(B.get(st, c), 24n)
  +y = B.rotl(B.get(st, Nat.add(4n, c)), 9n)
  +z = B.get(st, Nat.add(8n, c))
  +s1 = B.set(st, Nat.add(8n, c),
    U32.xor(U32.xor(x, U32.shln(z, 1n)), U32.shln(U32.and(y, z), 2n)))
  +s2 = B.set(s1, Nat.add(4n, c),
    U32.xor(U32.xor(y, x), U32.shln(U32.or(x, z), 1n)))
  B.set(s2, c,
    U32.xor(U32.xor(z, y), U32.shln(U32.and(x, y), 3n)))

def sp_go(fuel: Nat, +c: Nat, +st: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      sp_go(f, Nat.add(c, 1n), sp_col(st, c))

def swap(+st: List<&2, U32>, +i: Nat, +j: Nat) -> List<&2, U32>:
  +a = B.get(st, i)
  +b = B.get(st, j)
  B.set(B.set(st, i, b), j, a)

def small_swap(+st: List<&2, U32>) -> List<&2, U32>:
  swap(swap(st, 0n, 1n), 2n, 3n)

def big_swap(+st: List<&2, U32>) -> List<&2, U32>:
  swap(swap(st, 0n, 2n), 1n, 3n)

def add_const(+st: List<&2, U32>, +r: Nat) -> List<&2, U32>:
  B.set(st, 0n, U32.xor(B.get(st, 0n), U32.or(2654435584, U32.from_nat(r))))

def round_go(fuel: Nat, +st: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      +g = f
      +r : Nat = 1n+g
      +s1 = sp_go(4n, 0n, st)
      +s2 = Bool.pick(List<&2, U32>, Nat.is_eq(Nat.mod(r, 4n), 0n), small_swap(s1), s1)
      +s3 = Bool.pick(List<&2, U32>, Nat.is_eq(Nat.mod(r, 4n), 2n), big_swap(s2), s2)
      +s4 = Bool.pick(List<&2, U32>, Nat.is_eq(Nat.mod(r, 4n), 0n), add_const(s3, r), s3)
      round_go(g, s4)

def gimli(+st: List<&2, U32>) -> List<&2, U32>:
  round_go(24n, st)

# Hash (rate 16 bytes, capacity 32)
# --------------------------------

def absorb_blocks(fuel: Nat, +msg: List<&2, U32>, +st: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      absorb_blocks(f, B.drop(msg, 16n), gimli(absorb_go(B.take(msg, 16n), st, 0n)))

# Squeeze whole 16-byte blocks, permuting between them.
def squeeze_go(fuel: Nat, +st: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      squeeze_go(f, gimli(st), B.append(acc, bytes(st, 0n, 16n)))

# The state after n more permutations, for a trailing partial block.
def squeeze_tail(fuel: Nat, +st: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      squeeze_tail(f, gimli(st))

def hash_out(+msg: List<&2, U32>, +outlen: Nat) -> List<&2, U32>:
  +n = B.length(msg)
  +st0 = absorb_blocks(Nat.div(n, 16n), msg, zeros12())
  +rest = B.drop(msg, Nat.mul(Nat.div(n, 16n), 16n))
  +st0b = absorb_go(rest, st0, 0n)
  +st1 = xor_byte(st0b, B.length(rest), 1)
  +st2 = xor_byte(st1, 47n, 1)
  +st3 = gimli(st2)
  +full = Nat.div(outlen, 16n)
  +rem = Nat.mod(outlen, 16n)
  +whole = squeeze_go(full, st3, Nil{})
  B.append(whole, bytes(squeeze_tail(full, st3), 0n, rem))

def hash(+msg: List<&2, U32>) -> List<&2, U32>:
  hash_out(msg, 32n)

# AEAD (gimli24v1: 32-byte key, 16-byte nonce, 16-byte tag)
# ---------------------------------------------------------

type Sealed is Data:
  Sealed{ct: List<&2, U32>, tag: List<&2, U32>}

type Opened is Data:
  Opened{pt: List<&2, U32>, st: List<&2, U32>}

def words_go(fuel: Nat, +i: Nat, +bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      words_go(f, Nat.add(i, 1n), bs, B.le32(B.drop(bs, Nat.mul(i, 4n))) <> acc)

def words_of(+bs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  words_go(n, 0n, bs, Nil{})

def init_state(+nonce: List<&2, U32>, +key: List<&2, U32>) -> List<&2, U32>:
  gimli(words_of(B.append(nonce, key), 12n))

def absorb_ad(+ad: List<&2, U32>, +st: List<&2, U32>) -> List<&2, U32>:
  +n = B.length(ad)
  +st1 = absorb_blocks(Nat.div(n, 16n), ad, st)
  +rest = B.drop(ad, Nat.mul(Nat.div(n, 16n), 16n))
  +st2 = absorb_go(rest, st1, 0n)
  +st3 = xor_byte(st2, B.length(rest), 1)
  +st4 = xor_byte(st3, 47n, 1)
  gimli(st4)

def enc_blocks(fuel: Nat, +msg: List<&2, U32>, +st: List<&2, U32>, +out: List<&2, U32>) -> Sealed:
  match fuel:
    case 0n:
      +k = B.length(msg)
      +st1 = absorb_go(msg, st, 0n)
      +ct = bytes(st1, 0n, k)
      +st2 = xor_byte(st1, k, 1)
      +st3 = xor_byte(st2, 47n, 1)
      +st4 = gimli(st3)
      Sealed{B.append(out, ct), bytes(st4, 0n, 16n)}
    case 1n+f:
      +st1 = absorb_go(B.take(msg, 16n), st, 0n)
      +ct = bytes(st1, 0n, 16n)
      enc_blocks(f, B.drop(msg, 16n), gimli(st1), B.append(out, ct))

def aead_encrypt(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>,
                 +msg: List<&2, U32>) -> Sealed:
  +st = absorb_ad(ad, init_state(nonce, key))
  enc_blocks(Nat.div(B.length(msg), 16n), msg, st, Nil{})

def dec_blocks(fuel: Nat, +ct: List<&2, U32>, +st: List<&2, U32>, +out: List<&2, U32>) -> Opened:
  match fuel:
    case 0n:
      +k = B.length(ct)
      +pt = B.xor(bytes(st, 0n, k), ct)
      +st1 = absorb_go(pt, st, 0n)
      +st2 = xor_byte(st1, k, 1)
      +st3 = xor_byte(st2, 47n, 1)
      Opened{B.append(out, pt), gimli(st3)}
    case 1n+f:
      +pt = B.xor(bytes(st, 0n, 16n), B.take(ct, 16n))
      +st1 = absorb_go(pt, st, 0n)
      dec_blocks(f, B.drop(ct, 16n), gimli(st1), B.append(out, pt))

def verify(+tag: List<&2, U32>, op: Opened) -> Maybe<&2, List<&2, U32>>:
  match op:
    case Opened{pt, st}:
      Bool.pick(Maybe<&2, List<&2, U32>>, B.eq(tag, bytes(st, 0n, 16n)), Some{pt}, None{})

def aead_decrypt(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>,
                 +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  +n = B.length(ct)
  +body = B.take(ct, Nat.sub(n, 16n))
  +tag = B.drop(ct, Nat.sub(n, 16n))
  +st = absorb_ad(ad, init_state(nonce, key))
  verify(tag, dec_blocks(Nat.div(B.length(body), 16n), body, st, Nil{}))
