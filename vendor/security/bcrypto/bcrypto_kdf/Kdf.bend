# Kdf: HKDF (RFC 5869) and PBKDF2 (RFC 2898) over the bcrypto hashes, with
# one dispatching loop per KDF instead of one copy per hash. The single KDF
# implementation of bcrypto.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha1/Sha1.bend as S1
import ../bcrypto_sha256/Sha256.bend as S256
import ../bcrypto_sha512/Sha512.bend as S512

type Hash is Data:
  Sha1{}
  Sha256{}
  Sha512{}

def mac_len(h: Hash) -> Nat:
  match h:
    case Sha1{}:
      20n
    case Sha256{}:
      32n
    case Sha512{}:
      64n

def mac(+h: Hash, +key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  match h:
    case Sha1{}:
      S1.hmac(key, msg)
    case Sha256{}:
      S256.hmac(key, msg)
    case Sha512{}:
      S512.hmac(key, msg)

# HKDF
# ----

def hkdf_extract(+h: Hash, +salt: List<&2, U32>, +ikm: List<&2, U32>) -> List<&2, U32>:
  mac(h, salt, ikm)

def hkdf_expand_go(fuel: Nat, +h: Hash, +prk: List<&2, U32>, +info: List<&2, U32>, +t: List<&2, U32>, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +blk = mac(h, prk, B.append(B.append(t, info), [U32.from_nat(i)]))
      hkdf_expand_go(f, h, prk, info, blk, Nat.add(i, 1n), B.append(acc, blk))

def hkdf_expand(+h: Hash, +prk: List<&2, U32>, +info: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  +hl = mac_len(h)
  +nb = Nat.div(Nat.add(l, Nat.sub(hl, 1n)), hl)
  B.take(hkdf_expand_go(nb, h, prk, info, Nil{}, 1n, Nil{}), l)

def hkdf(+h: Hash, +salt: List<&2, U32>, +ikm: List<&2, U32>, +info: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  +prk = hkdf_extract(h, salt, ikm)
  hkdf_expand(h, prk, info, l)

def hkdf_sha1(+salt: List<&2, U32>, +ikm: List<&2, U32>, +info: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  hkdf(Sha1{}, salt, ikm, info, l)

def hkdf_sha256(+salt: List<&2, U32>, +ikm: List<&2, U32>, +info: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  hkdf(Sha256{}, salt, ikm, info, l)

def hkdf_sha512(+salt: List<&2, U32>, +ikm: List<&2, U32>, +info: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  hkdf(Sha512{}, salt, ikm, info, l)

def hkdf_empty_sha256() -> List<&2, U32>:
  hkdf_sha256(Nil{}, Nil{}, Nil{}, 32n)

# PBKDF2
# ------

def pbkdf2_block_go(fuel: Nat, +h: Hash, +password: List<&2, U32>, u: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +next = mac(h, password, u)
      pbkdf2_block_go(f, h, password, next, B.xor(acc, next))

def pbkdf2_block(+h: Hash, +password: List<&2, U32>, +salt: List<&2, U32>, +i: U32, +count: Nat) -> List<&2, U32>:
  +u1 = mac(h, password, B.append(salt, B.u32_be(i)))
  pbkdf2_block_go(Nat.sub(count, 1n), h, password, u1, u1)

def pbkdf2_blocks(fuel: Nat, +h: Hash, +password: List<&2, U32>, +salt: List<&2, U32>, +count: Nat, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +blk = pbkdf2_block(h, password, salt, U32.from_nat(i), count)
      pbkdf2_blocks(f, h, password, salt, count, Nat.add(i, 1n), B.append(acc, blk))

def pbkdf2(+h: Hash, +password: List<&2, U32>, +salt: List<&2, U32>, +count: Nat, +dklen: Nat) -> List<&2, U32>:
  +hl = mac_len(h)
  +nb = Nat.div(Nat.add(dklen, Nat.sub(hl, 1n)), hl)
  B.take(pbkdf2_blocks(nb, h, password, salt, count, 1n, Nil{}), dklen)

def pbkdf2_sha1(+password: List<&2, U32>, +salt: List<&2, U32>, +count: Nat, +dklen: Nat) -> List<&2, U32>:
  pbkdf2(Sha1{}, password, salt, count, dklen)

def pbkdf2_sha256(+password: List<&2, U32>, +salt: List<&2, U32>, +count: Nat, +dklen: Nat) -> List<&2, U32>:
  pbkdf2(Sha256{}, password, salt, count, dklen)

def pbkdf2_sha512(+password: List<&2, U32>, +salt: List<&2, U32>, +count: Nat, +dklen: Nat) -> List<&2, U32>:
  pbkdf2(Sha512{}, password, salt, count, dklen)

# The classic RFC 6070 iteration count.
def pbkdf2_sha1_4096() -> List<&2, U32>:
  pbkdf2_sha1(B.ascii_bytes("password"), B.ascii_bytes("salt"), 4096n, 20n)
