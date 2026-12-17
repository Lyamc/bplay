# Magma: GOST 28147-89 / Magma (GOST R 34.12-2015), 64-bit block, 256-bit key.
# The single Magma of bcrypto.
#
# The block is the pair (a1, a0): the first four bytes and the last four,
# each big-endian. A round replaces (a1, a0) by (a0, g(a0, k) xor a1), and
# the last round keeps a0 in place. The 32 round keys are K1..K8 three
# times, then K8..K1; decryption is the same walk over the reversed keys.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# Substitution Pi, as 8 rows of 16 (row = nibble position from the least
# significant byte, low nibble first). GOST R 34.12-2015, section 4.1.
def pi_rows() -> List<&2, List<&2, U32>>:
  [[12, 4, 6, 2, 10, 5, 11, 9, 14, 8, 13, 7, 0, 3, 15, 1],
   [6, 8, 2, 3, 9, 10, 5, 12, 1, 14, 4, 7, 11, 13, 0, 15],
   [11, 3, 5, 8, 2, 15, 10, 13, 14, 1, 7, 4, 12, 9, 6, 0],
   [12, 8, 2, 1, 13, 4, 15, 6, 7, 0, 10, 5, 3, 14, 9, 11],
   [7, 15, 5, 10, 8, 1, 6, 13, 0, 9, 3, 14, 11, 4, 2, 12],
   [5, 13, 15, 6, 9, 2, 12, 10, 11, 7, 8, 1, 4, 3, 14, 0],
   [8, 14, 2, 5, 6, 9, 1, 12, 15, 4, 11, 0, 13, 10, 3, 7],
   [1, 7, 14, 13, 0, 5, 8, 3, 4, 15, 10, 6, 9, 12, 11, 2]]

def pi_row(i: Nat) -> List<&2, U32>:
  Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, pi_rows(), i), Nil{})

def s_nibble(+row: Nat, +n: U32) -> U32:
  B.get(pi_row(row), U32.to_nat(n))

# Byte j from the least significant: low nibble through row 2j, high through 2j+1.
def t_byte(+j: Nat, +x: U32) -> U32:
  U32.or(U32.shln(s_nibble(Nat.add(Nat.mul(j, 2n), 1n), U32.and(U32.shrn(x, 4n), 15)), 4n),
         s_nibble(Nat.mul(j, 2n), U32.and(x, 15)))

# The nonlinear substitution T on all four bytes.
def t(+x: U32) -> U32:
  U32.or(U32.or(t_byte(0n, x), U32.shln(t_byte(1n, U32.shrn(x, 8n)), 8n)),
    U32.or(U32.shln(t_byte(2n, U32.shrn(x, 16n)), 16n),
      U32.shln(t_byte(3n, U32.shrn(x, 24n)), 24n)))

# The round function g(k, a) = rotl11(T(a + k mod 2^32)).
def g(+k: U32, +a: U32) -> U32:
  B.rotl(t(U32.add(a, k)), 11n)

type MagmaState is Data:
  MagmaState{a1: U32, a0: U32}

# A round with the swap: (a1, a0) -> (a0, g(a0) xor a1).
def g_prev(+k: U32, x: MagmaState) -> MagmaState:
  match x:
    case MagmaState{a1, +a0}:
      MagmaState{a0, U32.xor(g(k, a0), a1)}

# The final round, without the swap: (a1, a0) -> (g(a0) xor a1, a0).
def g_fin(+k: U32, x: MagmaState) -> MagmaState:
  match x:
    case MagmaState{a1, +a0}:
      MagmaState{U32.xor(g(k, a0), a1), a0}

# 256-bit key as eight 32-bit words, K1..K8, each read big-endian.
def key_words(+key: List<&2, U32>) -> List<&2, U32>:
  [B.u32be_at(key, 0n), B.u32be_at(key, 4n), B.u32be_at(key, 8n), B.u32be_at(key, 12n),
   B.u32be_at(key, 16n), B.u32be_at(key, 20n), B.u32be_at(key, 24n), B.u32be_at(key, 28n)]

# K1..K8, K1..K8, K1..K8, K8..K1.
def round_keys(+key: List<&2, U32>) -> List<&2, U32>:
  +ks = key_words(key)
  +k24 = B.concat([ks, B.concat([ks, ks])])
  B.concat([k24, List.reverse(&2, U32, ks)])

def crypt_go(fuel: Nat, x: MagmaState, +rks: List<&2, U32>, +i: Nat) -> MagmaState:
  match fuel:
    case 0n:
      g_fin(B.get(rks, i), x)
    case 1n+f:
      crypt_go(f, g_prev(B.get(rks, i), x), rks, Nat.add(i, 1n))

def pair_of(+blk: List<&2, U32>) -> MagmaState:
  MagmaState{B.u32be_at(blk, 0n), B.u32be_at(blk, 4n)}

def pair_bytes(x: MagmaState) -> List<&2, U32>:
  match x:
    case MagmaState{a1, a0}:
      B.concat([B.u32_be(a1), B.u32_be(a0)])

def encrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  pair_bytes(crypt_go(31n, pair_of(blk), round_keys(key), 0n))

def decrypt_block(+key: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  pair_bytes(crypt_go(31n, pair_of(blk), List.reverse(&2, U32, round_keys(key)), 0n))
