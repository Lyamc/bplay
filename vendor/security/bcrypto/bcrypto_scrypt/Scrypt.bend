# Scrypt: the scrypt password-based KDF (RFC 7914), built from the single
# PBKDF2 in bcrypto_kdf and the Salsa20/8 core in bcrypto_salsa20.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_kdf/Kdf.bend as KDF
import ../bcrypto_salsa20/Salsa20.bend as S

# One 64-byte block through Salsa20/8.
def words_of_block(+blk: List<&2, U32>) -> List<&2, U32>:
  [B.u32le_at(blk, 0n), B.u32le_at(blk, 4n), B.u32le_at(blk, 8n), B.u32le_at(blk, 12n),
   B.u32le_at(blk, 16n), B.u32le_at(blk, 20n), B.u32le_at(blk, 24n), B.u32le_at(blk, 28n),
   B.u32le_at(blk, 32n), B.u32le_at(blk, 36n), B.u32le_at(blk, 40n), B.u32le_at(blk, 44n),
   B.u32le_at(blk, 48n), B.u32le_at(blk, 52n), B.u32le_at(blk, 56n), B.u32le_at(blk, 60n)]

def salsa_block(+blk: List<&2, U32>) -> List<&2, U32>:
  B.words_to_bytes(S.salsa20_8(words_of_block(blk)))

# Split a byte string into 64-byte blocks.
def split(fuel: Nat, +bs: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      split(f, B.drop(bs, 64n), B.take(bs, 64n) <> acc)

def last_block_of.go(xs: List<&2, List<&2, U32>>, cur: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      cur
    case Con{h, t}:
      last_block_of.go(t, h)

def last_block_of(xs: List<&2, List<&2, U32>>) -> List<&2, U32>:
  last_block_of.go(xs, Nil{})

# Y[i] = Salsa20/8(X xor B[i]), X chained.
def blockmix_go(xs: List<&2, List<&2, U32>>, +x: List<&2, U32>, ys: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match xs:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, ys)
    case Con{blk, t}:
      +nx = salsa_block(B.xor(x, blk))
      blockmix_go(t, nx, nx <> ys)

# Even-indexed blocks, then odd-indexed ones.
def evens(xs: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match xs:
    case Nil{}:
      Nil{}
    case Con{h, Nil{}}:
      [h]
    case Con{h, Con{_, t}}:
      h <> evens(t)

def odds(xs: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match xs:
    case Nil{}:
      Nil{}
    case Con{_, Nil{}}:
      Nil{}
    case Con{_, Con{h, t}}:
      h <> odds(t)

def blockmix(+b: List<&2, U32>, +r: Nat) -> List<&2, U32>:
  +blocks2 = split(Nat.mul(2n, r), b, Nil{})
  +ys = blockmix_go(blocks2, last_block_of(blocks2), Nil{})
  B.concat(List.append(&2, List<&2, U32>, evens(ys), odds(ys)))

# V[i] = X, X = BlockMix(X). Returns the table and the final X.
def fill(fuel: Nat, +x: List<&2, U32>, +r: Nat, v: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>> & List<&2, U32>:
  match fuel:
    case 0n:
      (List.reverse(&2, List<&2, U32>, v), x)
    case 1n+f:
      fill(f, blockmix(x, r), r, x <> v)

def last64(+x: List<&2, U32>) -> List<&2, U32>:
  B.take(B.drop(x, Nat.sub(B.length(x), 64n)), 64n)

# X = BlockMix(X xor V[Integerify(X) mod N]).
def mix(fuel: Nat, +x: List<&2, U32>, +v: List<&2, List<&2, U32>>, +r: Nat, +n: Nat) -> List<&2, U32>:
  match fuel:
    case 0n:
      x
    case 1n+f:
      +j = Nat.mod(U32.to_nat(B.u32le_at(last64(x), 0n)), n)
      +vj = Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, v, j), Nil{})
      mix(f, blockmix(B.xor(x, vj), r), v, r, n)

def romix.mix(p: List<&2, List<&2, U32>> & List<&2, U32>, +n: Nat, +r: Nat) -> List<&2, U32>:
  match p:
    case (v, x):
      mix(n, x, v, r, n)

def romix(+b: List<&2, U32>, +n: Nat, +r: Nat) -> List<&2, U32>:
  romix.mix(fill(n, b, r, Nil{}), n, r)

# p independent ROMix calls over 128*r-byte slices.
def parallel(fuel: Nat, +bs: List<&2, U32>, +n: Nat, +r: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +len = Nat.mul(128n, r)
      +blk = B.take(bs, len)
      +mixed = romix(blk, n, r)
      parallel(f, B.drop(bs, len), n, r, B.append(acc, mixed))

def scrypt(+password: List<&2, U32>, +salt: List<&2, U32>, +n: Nat, +r: Nat, +p: Nat, +dklen: Nat) -> List<&2, U32>:
  +b = KDF.pbkdf2_sha256(password, salt, 1n, Nat.mul(p, Nat.mul(128n, r)))
  +mixed = parallel(p, b, n, r, Nil{})
  KDF.pbkdf2_sha256(password, mixed, 1n, dklen)
