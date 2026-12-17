# ctr: the one keystream XOR both AEADs encrypt with — ChaCha20's (RFC 8439
# §2.4) and AES's counter mode (NIST SP 800-38D §6.5, GCTR) — one byte of
# message XOR one byte of keystream, a fresh block when the last runs out.
#
#   Ctr.chacha20(key, counter, nonce, m)   ChaCha20 encryption (§2.4)
#   Ctr.stream(m, ks, x, c)                m XOR the keystream of x from block c,
#                                          after the bytes ks left of a block
#
# The stream never looks at a keystream byte's value, only at its place, so
# encrypting twice is the identity for every key, counter and message
# (LAWS.bend: chacha20_twice, ctr_twice) by XOR alone, whatever the block
# function computes.
import Base
import ../bytes/bytes.bend as Bytes
import ./chacha20.bend as ChaCha20
import ./aes.bend as Aes

# a key, set up once: ChaCha20's words, or AES's round keys and GCM's
# 12-byte IV as three column words
type Ctx is Data:
  Cc{k: ChaCha20.Setup}
  Gcm{rk: List<&2, Aes.W4>, i0: U32, i1: U32, i2: U32}

# a 32-bit counter as the column word of its big-endian bytes (GCM's inc32
# counter is the block's last four bytes, big-endian)
def bswap(+c: U32) -> U32:
  U32.or(U32.shln(Bytes.byte(c), 24n), U32.or(U32.shln(Bytes.byte(U32.shrn(c, 8n)), 16n),
    U32.or(U32.shln(Bytes.byte(U32.shrn(c, 16n)), 8n), U32.shrn(c, 24n))))

# AES of IV || c, as words: GCM's keystream block c
def ks(+rk: List<&2, Aes.W4>, +i0: U32, +i1: U32, +i2: U32, +c: U32) -> Aes.W4:
  Aes.encrypt(rk, Aes.W4{i0, i1, i2, bswap(c)})

# keystream block c: ChaCha20's block (64 bytes), or AES of IV || c (16)
def block(+x: Ctx, +c: U32) -> List<&2, U32>:
  match x:
    case Cc{+k}:
      ChaCha20.block.key(k, c)
    case Gcm{+rk, +i0, +i1, +i2}:
      Aes.store(ks(rk, i0, i1, i2, c))

# hands the head of a fresh block, XORed with h, and the rest of the block
# to f (a fresh block that is empty passes h through: it never is)
def head(b: List<&2, U32>, h: U32, f: U32 -> List<&2, U32> -> List<&2, U32>) -> List<&2, U32>:
  match b:
    case Nil{}:
      f(h, Nil{})
    case k <> kt:
      f(U32.xor(k, h), kt)

# m XOR the keystream: ks is what is left of the current block, c the
# number of the next one
def stream(m: List<&2, U32>, ks: List<&2, U32>, +x: Ctx, +c: U32) -> List<&2, U32>:
  match m:
    case Nil{}:
      Nil{}
    case h <> t:
      match ks:
        case k <> kt:
          U32.xor(k, h) <> stream(t, kt, x, c)
        case Nil{}:
          head(block(x, c), h, y => r => y <> stream(t, r, x, U32.add(c, 1)))

# ChaCha20 encryption (RFC 8439 §2.4): m XOR the blocks from counter on
def chacha20(+key: List<&2, U32>, counter: U32, +nonce: List<&2, U32>, m: List<&2, U32>) -> List<&2, U32>:
  stream(m, Nil{}, Cc{ChaCha20.setup(key, nonce)}, counter)
