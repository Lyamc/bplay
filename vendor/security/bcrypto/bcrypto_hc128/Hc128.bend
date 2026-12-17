# HC-128: the eSTREAM portfolio stream cipher by Hongjun Wu, following his
# reference implementation (hc128_ref.h, December 15 2009) and its published
# test vectors.  A 128-bit key and 128-bit IV fill two 512-word tables P and Q
# through a 1280-word expansion; the tables are then updated 1024 times.
#
# Byte strings are bcrypto's big-endian lists of bytes; the reference casts key
# and IV bytes to 32-bit words, i.e. reads them little-endian.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# ps, qs: the two 512-word tables.  count: total steps taken.  is_p: which
# table the next step updates (it flips every 512 steps).
type HcState is Data:
  HcState{ps: List<&2, U32>, qs: List<&2, U32>, count: Nat, is_p: Bool}

type HcRun is Data:
  HcRun{st: HcState, out: List<&2, U32>}

# Nonlinear feedback and output functions
# ---------------------------------------

def f1(+x: U32) -> U32:
  U32.xor(U32.xor(B.rotr(x, 7n), B.rotr(x, 18n)), U32.shrn(x, 3n))

def f2(+x: U32) -> U32:
  U32.xor(U32.xor(B.rotr(x, 17n), B.rotr(x, 19n)), U32.shrn(x, 10n))

def g1(x: U32, y: U32, z: U32) -> U32:
  U32.add(U32.xor(B.rotr(x, 10n), B.rotr(z, 23n)), B.rotr(y, 8n))

def g2(x: U32, y: U32, z: U32) -> U32:
  U32.add(U32.xor(B.rotl(x, 10n), B.rotl(z, 23n)), B.rotl(y, 8n))

def h1(+qs: List<&2, U32>, +u: U32) -> U32:
  U32.add(B.get(qs, U32.to_nat(U32.and(u, 255))),
          B.get(qs, Nat.add(256n, U32.to_nat(U32.and(U32.shrn(u, 16n), 255)))))

def h2(+ps: List<&2, U32>, +u: U32) -> U32:
  U32.add(B.get(ps, U32.to_nat(U32.and(u, 255))),
          B.get(ps, Nat.add(256n, U32.to_nat(U32.and(U32.shrn(u, 16n), 255)))))

# Table index i-d modulo 512, for the four neighbours a step reads.
def back(+i: Nat, +d: Nat) -> Nat:
  Nat.mod(Nat.add(i, Nat.sub(512n, d)), 512n)

def flip(+is_p: Bool, +i: Nat) -> Bool:
  Bool.pick(Bool, Nat.is_eq(i, 511n), Bool.not(is_p), is_p)

# The 1280-word expansion, on a sliding window of the last 16 words.
def expand_w_go(fuel: Nat, +win: List<&2, U32>, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +w = U32.add(U32.add(U32.add(f2(B.get(win, 14n)), B.get(win, 9n)),
                           U32.add(f1(B.get(win, 1n)), B.get(win, 0n))),
                   U32.from_nat(i))
      expand_w_go(f, B.append(B.drop(win, 1n), [w]), Nat.add(i, 1n), w <> acc)

def init_w(+winit: List<&2, U32>) -> List<&2, U32>:
  B.append(winit, expand_w_go(1264n, winit, 16n, Nil{}))

def expand_w(+key: List<&2, U32>, +iv: List<&2, U32>) -> List<&2, U32>:
  +k0 = B.le32(key)
  +k1 = B.le32(B.drop(key, 4n))
  +k2 = B.le32(B.drop(key, 8n))
  +k3 = B.le32(B.drop(key, 12n))
  +v0 = B.le32(iv)
  +v1 = B.le32(B.drop(iv, 4n))
  +v2 = B.le32(B.drop(iv, 8n))
  +v3 = B.le32(B.drop(iv, 12n))
  init_w([k0, k1, k2, k3, k0, k1, k2, k3, v0, v1, v2, v3, v0, v1, v2, v3])

# One update step, appended to the output.  During initialization (init =
# True) the reference stores the output word itself back into the table; when
# generating keystream (init = False) it stores the pre-XOR value instead.
def run(fuel: Nat, +init: Bool, st: HcState, acc: List<&2, U32>) -> HcRun:
  match fuel:
    case 0n:
      HcRun{st, List.reverse(&2, U32, acc)}
    case 1n+f:
      match st:
        case HcState{+ps, +qs, +count, +is_p}:
          match is_p:
            case True{}:
              +i = Nat.mod(count, 512n)
              +x = B.get(ps, i)
              +y = g1(B.get(ps, back(i, 3n)), B.get(ps, back(i, 10n)), B.get(ps, back(i, 511n)))
              +np = U32.add(x, y)
              +h = U32.xor(h1(qs, B.get(ps, back(i, 12n))), np)
              run(f, init, HcState{B.set(ps, i, Bool.pick(U32, init, h, np)), qs,
                Nat.add(count, 1n), flip(is_p, i)}, h <> acc)
            case False{}:
              +i = Nat.mod(count, 512n)
              +x = B.get(qs, i)
              +y = g2(B.get(qs, back(i, 3n)), B.get(qs, back(i, 10n)), B.get(qs, back(i, 511n)))
              +nq = U32.add(x, y)
              +h = U32.xor(h2(ps, B.get(qs, back(i, 12n))), nq)
              run(f, init, HcState{ps, B.set(qs, i, Bool.pick(U32, init, h, nq)),
                Nat.add(count, 1n), flip(is_p, i)}, h <> acc)

def run_state(r: HcRun) -> HcState:
  match r:
    case HcRun{st, out}:
      st

def run_out(r: HcRun) -> List<&2, U32>:
  match r:
    case HcRun{st, out}:
      out

# Key/IV setup: expand, fill the tables, then update 1024 times.
def setup(+key: List<&2, U32>, +iv: List<&2, U32>) -> HcState:
  +w = expand_w(key, iv)
  run_state(run(1024n, True{},
    HcState{B.slice(w, 256n, 512n), B.slice(w, 768n, 512n), 0n, True{}},
    Nil{}))

# Keystream: n 32-bit words, little-endian bytes.
def keystream_words(+key: List<&2, U32>, +iv: List<&2, U32>, n: Nat) -> List<&2, U32>:
  run_out(run(n, False{}, setup(key, iv), Nil{}))

def keystream(+key: List<&2, U32>, +iv: List<&2, U32>, n: Nat) -> List<&2, U32>:
  B.words_to_bytes(keystream_words(key, iv, n))

# Encryption/decryption of an arbitrary byte string.
def crypt(+key: List<&2, U32>, +iv: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +ks = B.words_to_bytes(keystream_words(key, iv, Nat.div(Nat.add(B.length(msg), 3n), 4n)))
  B.xor(msg, ks)
