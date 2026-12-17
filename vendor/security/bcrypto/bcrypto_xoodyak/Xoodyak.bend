# Xoodyak: the Xoodoo[12] permutation with the Cyclist duplex mode, giving
# Xoodyak-Hash and Xoodyak-AEAD (128-bit key, 128-bit nonce, 128-bit tag).
# The 384-bit state is 12 32-bit words; bytes are little-endian within the
# words, as in the reference implementation (XKCP / NIST LWC package).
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

# Xoodoo[12]
# ----------

# Round constants rc12, rc11, ..., rc1 of Xoodoo.h.
def rcs() -> List<&2, U32>:
  [88, 56, 960, 208, 288, 20, 96, 44, 896, 240, 416, 18]

def theta_p(+st: List<&2, U32>, +x: Nat) -> U32:
  U32.xor(U32.xor(B.get(st, x), B.get(st, Nat.add(x, 4n))), B.get(st, Nat.add(x, 8n)))

def theta_e(+ps: List<&2, U32>, +x: Nat) -> U32:
  +q = B.get(ps, Nat.mod(Nat.add(x, 3n), 4n))
  U32.xor(B.rotl(q, 5n), B.rotl(q, 14n))

def theta_go(fuel: Nat, +i: Nat, +e: List<&2, U32>, +st: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      +v = U32.xor(B.get(st, i), B.get(e, Nat.mod(i, 4n)))
      theta_go(f, Nat.add(i, 1n), e, B.set(st, i, v))

def rho_west(+st: List<&2, U32>) -> List<&2, U32>:
  B.append(B.take(st, 4n),
    B.append([B.get(st, 7n), B.get(st, 4n), B.get(st, 5n), B.get(st, 6n)],
      [B.rotl(B.get(st, 8n), 11n), B.rotl(B.get(st, 9n), 11n),
       B.rotl(B.get(st, 10n), 11n), B.rotl(B.get(st, 11n), 11n)]))

def chi_go(fuel: Nat, +i: Nat, +a: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +y = Nat.div(i, 4n)
      +b1 = Bool.pick(U32, Nat.is_eq(y, 2n), B.get(a, Nat.sub(i, 8n)), B.get(a, Nat.add(i, 4n)))
      +b2 = Bool.pick(U32, Nat.is_eq(y, 0n), B.get(a, Nat.add(i, 8n)), B.get(a, Nat.sub(i, 4n)))
      +v = U32.xor(B.get(a, i), U32.and(U32.not(b1), b2))
      chi_go(f, Nat.add(i, 1n), a, v <> acc)

def rho_east(+st: List<&2, U32>) -> List<&2, U32>:
  B.append(B.take(st, 4n),
    B.append([B.rotl(B.get(st, 4n), 1n), B.rotl(B.get(st, 5n), 1n),
              B.rotl(B.get(st, 6n), 1n), B.rotl(B.get(st, 7n), 1n)],
      [B.rotl(B.get(st, 10n), 8n), B.rotl(B.get(st, 11n), 8n),
       B.rotl(B.get(st, 8n), 8n), B.rotl(B.get(st, 9n), 8n)]))

def xround(+st: List<&2, U32>, +rc: U32) -> List<&2, U32>:
  +ps : List<&2, U32> = [theta_p(st, 0n), theta_p(st, 1n), theta_p(st, 2n), theta_p(st, 3n)]
  +es : List<&2, U32> = [theta_e(ps, 0n), theta_e(ps, 1n), theta_e(ps, 2n), theta_e(ps, 3n)]
  +t1 = theta_go(12n, 0n, es, st)
  +t2 = rho_west(t1)
  +t3 = B.set(t2, 0n, U32.xor(B.get(t2, 0n), rc))
  +t4 = chi_go(12n, 0n, t3, Nil{})
  rho_east(t4)

def xoodoo_go(cs: List<&2, U32>, +st: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      st
    case Con{h, t}:
      xoodoo_go(t, xround(st, h))

def xoodoo(+st: List<&2, U32>) -> List<&2, U32>:
  xoodoo_go(rcs(), st)

# Cyclist duplex operations
# -------------------------
# Down: absorb a chunk, then domain-separate at the chunk end and at byte 47.
# Up: inject the upward flag at byte 47 (keyed mode only), permute, extract.

def down(+st: List<&2, U32>, +chunk: List<&2, U32>, +cd: U32) -> List<&2, U32>:
  +st1 = absorb_go(chunk, st, 0n)
  +st2 = xor_byte(st1, B.length(chunk), 1)
  xor_byte(st2, 47n, cd)

def up(+st: List<&2, U32>, +cu: U32) -> List<&2, U32>:
  xoodoo(xor_byte(st, 47n, cu))

# Xoodyak-Hash: rate 16, absorb with Cd = 0x03 (0x01 in hash mode), squeeze 32.
def absorb_hash_rest(fuel: Nat, +xs: List<&2, U32>, +st: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      +st1 = down(xoodoo(st), B.take(xs, 16n), 0)
      absorb_hash_rest(f, B.drop(xs, 16n), st1)

def hash(+msg: List<&2, U32>) -> List<&2, U32>:
  +n = B.length(msg)
  +st1 = down(zeros12(), B.take(msg, 16n), 1)
  +st2 = absorb_hash_rest(Nat.div(Nat.sub(n, 1n), 16n), B.drop(msg, 16n), st1)
  +st3 = xoodoo(st2)
  +st4 = xoodoo(xor_byte(st3, 0n, 1))
  B.append(bytes(st3, 0n, 16n), bytes(st4, 0n, 16n))

# Xoodyak-AEAD
# ------------

type Sealed is Data:
  Sealed{ct: List<&2, U32>, tag: List<&2, U32>}

type Crypt is Data:
  Crypt{st: List<&2, U32>, out: List<&2, U32>}

# KID = key || nonce || [16], absorbed at rate 44 with Cd = 0x02.
def init_aead(+key: List<&2, U32>, +nonce: List<&2, U32>) -> List<&2, U32>:
  down(zeros12(), B.append(key, B.append(nonce, [16])), 2)

# Absorb AD in chunks of 44, each preceded by Up, Cd = 0x03 then 0.
def absorb_ad_chunks(fuel: Nat, +ad: List<&2, U32>, +st: List<&2, U32>, +cd: U32) -> List<&2, U32>:
  match fuel:
    case 0n:
      st
    case 1n+f:
      +st1 = down(xoodoo(st), B.take(ad, 44n), cd)
      absorb_ad_chunks(f, B.drop(ad, 44n), st1, 0)

def absorb_ad(+ad: List<&2, U32>, +st: List<&2, U32>) -> List<&2, U32>:
  absorb_ad_chunks(Nat.add(1n, Nat.div(Nat.sub(B.length(ad), 1n), 44n)), ad, st, 3)

# Encrypt/decrypt in chunks of 24: Up (Cu = 0x80 first, then 0), output the
# state XOR the input, then absorb the plaintext (the input when encrypting,
# the output when decrypting).
def crypt_chunks(fuel: Nat, +xs: List<&2, U32>, +st: List<&2, U32>, +cu: U32,
                 +dec: Bool, acc: List<&2, U32>) -> Crypt:
  match fuel:
    case 0n:
      Crypt{st, acc}
    case 1n+f:
      +chunk = B.take(xs, 24n)
      +st1 = xoodoo(xor_byte(st, 47n, cu))
      +out = B.xor(bytes(st1, 0n, B.length(chunk)), chunk)
      crypt_chunks(f, B.drop(xs, 24n), down(st1, Bool.pick(List<&2, U32>, dec, out, chunk), 0),
                   0, dec, B.append(acc, out))

def sealed_of(cr: Crypt) -> Sealed:
  match cr:
    case Crypt{st, out}:
      Sealed{out, bytes(xoodoo(xor_byte(st, 47n, 64)), 0n, 16n)}

def aead_encrypt(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>,
                 +msg: List<&2, U32>) -> Sealed:
  +st = absorb_ad(ad, init_aead(key, nonce))
  sealed_of(crypt_chunks(Nat.add(1n, Nat.div(Nat.sub(B.length(msg), 1n), 24n)),
                         msg, st, 128, False{}, Nil{}))

def opened_of(tag: List<&2, U32>, cr: Crypt) -> Maybe<&2, List<&2, U32>>:
  match cr:
    case Crypt{st, out}:
      Bool.pick(Maybe<&2, List<&2, U32>>,
        B.eq(tag, bytes(xoodoo(xor_byte(st, 47n, 64)), 0n, 16n)), Some{out}, None{})

def aead_decrypt(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>,
                 +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  +n = B.length(ct)
  +body = B.take(ct, Nat.sub(n, 16n))
  +tag = B.drop(ct, Nat.sub(n, 16n))
  +st = absorb_ad(ad, init_aead(key, nonce))
  opened_of(tag, crypt_chunks(Nat.add(1n, Nat.div(Nat.sub(B.length(body), 1n), 24n)),
                              body, st, 128, True{}, Nil{}))
