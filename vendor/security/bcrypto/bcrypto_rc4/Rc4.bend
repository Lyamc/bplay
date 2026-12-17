# RC4: the classic stream cipher (KSA + PRGA) of bcrypto.
#
# The state is the 256-byte permutation as one list; every index is a U32 and
# is masked with 255 (the state size is a power of two), so no modulus on Nat
# is needed. Keys longer than zero bytes are expected; an empty key uses 0.
import Base
import ../bcrypto_bytes/Bytes.bend as B

# [0, 1, ..., 255]
def iota_go(+fuel: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      iota_go(f, U32.from_nat(f) <> acc)

def iota() -> List<&2, U32>:
  iota_go(256n, Nil{})

def key_byte(+key: List<&2, U32>, i: Nat) -> U32:
  match key:
    case Nil{}:
      0
    case _:
      B.get(key, Nat.mod(i, B.length(key)))

# Key-scheduling algorithm: 256 swaps driven by the key.
def ksa_go(fuel: Nat, +i: U32, j: U32, +s: List<&2, U32>, +key: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      s
    case 1n+f:
      +si = B.get(s, U32.to_nat(i))
      +j2 = U32.and(U32.add(U32.add(j, si), key_byte(key, U32.to_nat(i))), 255)
      +sj = B.get(s, U32.to_nat(j2))
      +s2 = B.set(B.set(s, U32.to_nat(i), sj), U32.to_nat(j2), si)
      ksa_go(f, U32.add(i, 1), j2, s2, key)

def ksa(+key: List<&2, U32>) -> List<&2, U32>:
  ksa_go(256n, 0, 0, iota(), key)

type Rc4State is Data:
  Rc4State{i: U32, j: U32, s: List<&2, U32>}

# Pseudo-random generation: one swap and one output byte per step.
def prga_go(fuel: Nat, st: Rc4State, out: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, out)
    case 1n+f:
      match st:
        case Rc4State{+i, +j, +s}:
          +i2 = U32.and(U32.add(i, 1), 255)
          +si = B.get(s, U32.to_nat(i2))
          +j2 = U32.and(U32.add(j, si), 255)
          +sj = B.get(s, U32.to_nat(j2))
          +s2 = B.set(B.set(s, U32.to_nat(i2), sj), U32.to_nat(j2), si)
          +k = B.get(s2, U32.to_nat(U32.and(U32.add(si, sj), 255)))
          prga_go(f, Rc4State{i2, j2, s2}, k <> out)

def keystream(+key: List<&2, U32>, n: Nat) -> List<&2, U32>:
  prga_go(n, Rc4State{0, 0, ksa(key)}, Nil{})

# Encryption and decryption are the same xor with the keystream.
def crypt(+key: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  B.xor(data, keystream(key, B.length(data)))
