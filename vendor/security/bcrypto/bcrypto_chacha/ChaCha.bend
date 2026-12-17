# ChaCha: the ChaCha8/12/20 block functions and XChaCha20, on top of the
# canonical ChaCha core in bend-tls (which is parameterized by rounds).
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../../../networking/bend-tls/src/aead/chacha20.bend as CH

def two32() -> Nat:
  Nat.add(4294967295n, 1n)

# `pairs` is the number of double rounds: 4 = ChaCha8, 6 = ChaCha12, 10 = ChaCha20.
def block_pairs(+pairs: Nat, +key: List<&2, U32>, counter: U32, +nonce: List<&2, U32>) -> List<&2, U32>:
  +s = CH.init(CH.setup(key, nonce), counter)
  CH.ser(CH.add(CH.rounds(pairs, s), s))

def chacha20_block(+key: List<&2, U32>, counter: U32, +nonce: List<&2, U32>) -> List<&2, U32>:
  block_pairs(10n, key, counter, nonce)

def chacha12_block(+key: List<&2, U32>, counter: U32, +nonce: List<&2, U32>) -> List<&2, U32>:
  block_pairs(6n, key, counter, nonce)

def chacha8_block(+key: List<&2, U32>, counter: U32, +nonce: List<&2, U32>) -> List<&2, U32>:
  block_pairs(4n, key, counter, nonce)

# HChaCha20: 20 rounds without the feed-forward, returning the first and last
# rows as 8 words.
def rows_of(r: CH.St) -> List<&2, U32>:
  match r:
    case CH.St{x0, x1, x2, x3, x4, x5, x6, x7, x8, x9, x10, x11, x12, x13, x14, x15}:
      [x0, x1, x2, x3, x12, x13, x14, x15]

def hchacha_words(+key: List<&2, U32>, +nonce16: List<&2, U32>) -> List<&2, U32>:
  rows_of(CH.rounds(10n, CH.init(CH.setup(key, B.drop(nonce16, 4n)), B.u32le_at(nonce16, 0n))))

def hchacha20(+key: List<&2, U32>, +nonce16: List<&2, U32>) -> List<&2, U32>:
  B.words_to_bytes(hchacha_words(key, nonce16))

# XChaCha20 block: HChaCha20 derives the subkey from the first 16 nonce bytes,
# then ChaCha20 runs with the remaining 8-byte nonce and a 64-bit counter.
def xchacha20_block(+key: List<&2, U32>, +counter: Nat, +nonce24: List<&2, U32>) -> List<&2, U32>:
  +sub = hchacha_words(key, B.take(nonce24, 16n))
  +n8 = B.drop(nonce24, 16n)
  +hi = U32.from_nat(Nat.div(counter, two32()))
  +lo = U32.from_nat(Nat.mod(counter, two32()))
  block_pairs(10n, B.words_to_bytes(sub), lo, B.append(B.u32_le(hi), n8))
