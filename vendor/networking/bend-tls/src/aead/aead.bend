# aead: ChaCha20-Poly1305 (RFC 8439 §2.8) and AES-128-GCM, AES-256-GCM (NIST
# SP 800-38D, 96-bit IV) behind one seal and one open (RFC 5116 §2).
#
#   import ../aead/aead.bend as Aead
#   sealed = Aead.seal(Aead.ChaCha20Poly1305{}, key, nonce, aad, plaintext)  # ciphertext ++ 16-byte tag
#   opened = Aead.open(Aead.ChaCha20Poly1305{}, key, nonce, aad, sealed)     # Some{plaintext} or None{}
#   Aead.key_len(Aead.Aes256Gcm{})   # 32n
#   Aead.tag_len(alg)                # 16n, every alg
#   r = Aead.seal_buf(key, nonce, aad, buf)  # ChaCha20-Poly1305 over a record buffer, in place:
#   Aead.sealed(r)                           # the buffer's slots, then the tag: Aead.seal's answer
#
# open is written so its laws follow from the bytes contract: it refuses a
# wrong key or nonce length and a sealed shorter than a tag, recomputes
# the tag over the received ciphertext, compares it with Bytes.eq (constant
# shape), and only then XORs the keystream — no plaintext exists before the
# tag has matched. seal is total: a key or nonce of the wrong length reads
# zeros past its end, and its output no open accepts.
import Base
import ../bytes/bytes.bend as Bytes
import ./chacha20.bend as ChaCha20
import ./poly1305.bend as Poly1305
import ./aes.bend as Aes
import ./ghash.bend as Ghash
import ./ctr.bend as Ctr
import ./ctrx.bend as Ctrx
import ./mac.bend as Mac
import ./fin.bend as Fin
import ./macx.bend as Macx
import ../buf/buf.bend as Buf
import ../buf/stream.bend as Ks
import ../buf/poly.bend as Bp

type Alg is Data:
  ChaCha20Poly1305{}
  Aes128Gcm{}
  Aes256Gcm{}

# Lengths (RFC 5116 §5.1-§5.3, RFC 8439 §2.8)
# -------

def key_len(alg: Alg) -> Nat:
  match alg:
    case ChaCha20Poly1305{}:
      32n
    case Aes128Gcm{}:
      16n
    case Aes256Gcm{}:
      32n

def nonce_len(alg: Alg) -> Nat:
  12n

def tag_len(alg: Alg) -> Nat:
  16n

# the key and the nonce have the algorithm's lengths
def valid(alg: Alg, +k: List<&2, U32>, +n: List<&2, U32>) -> Bool:
  Bool.and(Nat.is_eq(Bytes.length(k), key_len(alg)), Nat.is_eq(Bytes.length(n), 12n))

# The key, set up once per call
# ----------------------------

def at(xs: List<&2, U32>, i: Nat) -> U32:
  Maybe.default(&2, U32, List.get(&2, U32, xs, i), 0)

def gcm(rk: List<&2, Aes.W4>, +n: List<&2, U32>) -> Ctr.Ctx:
  Ctr.Gcm{rk, Aes.le4(at(n, 0n), at(n, 1n), at(n, 2n), at(n, 3n)), Aes.le4(at(n, 4n), at(n, 5n), at(n, 6n), at(n, 7n)),
    Aes.le4(at(n, 8n), at(n, 9n), at(n, 10n), at(n, 11n))}

def ctx(alg: Alg, +k: List<&2, U32>, +n: List<&2, U32>) -> Ctr.Ctx:
  match alg:
    case ChaCha20Poly1305{}:
      Ctr.Cc{ChaCha20.setup(k, n)}
    case Aes128Gcm{}:
      gcm(Aes.expand128(k), n)
    case Aes256Gcm{}:
      gcm(Aes.expand256(k), n)

# Encryption: the keystream XOR, from block 1 (ChaCha20, §2.8: block 0 is
# the Poly1305 key) or from inc32(J0) = 2 (GCM, §7.1: J0 = IV || 1)
# -------------------------------------------------------------------

def first(x: Ctr.Ctx) -> U32:
  match x:
    case Ctr.Cc{_}:
      1
    case Ctr.Gcm{_, _, _, _}:
      2

# Ctr.stream(m, Nil{}, x, first(x)) a block at a time (ctrx.bend; the
# equality is STREAM.bend's gcm_eq and chacha_eq, and PROOF.bend's enc_stream)
def enc(+x: Ctr.Ctx, m: List<&2, U32>) -> List<&2, U32>:
  match x:
    case Ctr.Cc{+k}:
      Ctrx.chacha(m, k, 1, Nil{})
    case Ctr.Gcm{+rk, +i0, +i1, +i2}:
      Ctrx.gcm(m, rk, i0, i1, i2, 2, Nil{})

# The tag
# -------

# the number of bytes, as a U32 (a record is far below 2^32 bytes)
def count(xs: List<&2, U32>, n: U32) -> U32:
  Fin.count(xs, n)

# the hash subkey H = E(K, 0^128) (NIST SP 800-38D §6.4)
def gcm_h(+rk: List<&2, Aes.W4>) -> Ghash.W4:
  Ghash.load(Aes.store(Aes.encrypt(rk, Aes.W4{0, 0, 0, 0})))

# SP 800-38D §7.1 steps 5-6: S = GHASH_H(A pad || C pad || [len A]64 || [len C]64),
# T = E(K, J0) ^ S (Fin.gcm_fin)
def gcm_tag(+rk: List<&2, Aes.W4>, +i0: U32, +i1: U32, +i2: U32, +a: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  +h = gcm_h(rk)
  Fin.gcm_fin(rk, i0, i1, i2, h, count(a, 0), count(c, 0), Mac.ghash(c, Mac.ghash(a, Ghash.W4{0, 0, 0, 0}, h), h))

# the one-time key: block 0's first 32 bytes (RFC 8439 §2.6)
def poly_key(+k: ChaCha20.Setup) -> Poly1305.Pk:
  Poly1305.setup(Bytes.take(ChaCha20.block.key(k, 0), 32n))

# RFC 8439 §2.8: Poly1305 over aad | pad16 | ciphertext | pad16 | le64(len
# aad) | le64(len ciphertext), each piece absorbed where it lies (Mac.poly
# pads a piece's last block; Fin.poly_fin the lengths), never concatenated
def poly_tag(+k: Poly1305.Pk, +a: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  Fin.poly_fin(k, count(a, 0), count(c, 0), Mac.poly(c, Mac.poly(a, Poly1305.L10{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, k), k))

# the tag over aad a and ciphertext c, before its length is fixed
def tag.raw(+x: Ctr.Ctx, +a: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  match x:
    case Ctr.Cc{+k}:
      poly_tag(poly_key(k), a, c)
    case Ctr.Gcm{+rk, +i0, +i1, +i2}:
      gcm_tag(rk, i0, i1, i2, a, c)

# exactly 16 bytes, whatever xs is: its first 16, zeros past its end
def fix16(+xs: List<&2, U32>) -> List<&2, U32>:
  Fin.fix16(xs)

# the 16-byte tag (RFC 5116 §5.1, §5.2; RFC 8439 §2.8)
def tag(+x: Ctr.Ctx, +a: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  fix16(tag.raw(x, a, c))

# Seal
# ----

def seal.ct(+x: Ctr.Ctx, +a: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  Bytes.append(c, tag(x, a, c))

def seal.c(+x: Ctr.Ctx, +a: List<&2, U32>, p: List<&2, U32>) -> List<&2, U32>:
  seal.ct(x, a, enc(x, p))

# p encrypted, followed by t: enc(x, p) ++ t made at once (PROOF.bend's onto_eq)
def enc_onto(+x: Ctr.Ctx, p: List<&2, U32>, t: List<&2, U32>) -> List<&2, U32>:
  match x:
    case Ctr.Cc{+k}:
      Ctrx.chacha(p, k, 1, t)
    case Ctr.Gcm{+rk, +i0, +i1, +i2}:
      Ctrx.gcm(p, rk, i0, i1, i2, 2, t)

# seal.c in one pass (macx.bend): each keystream block computed once, XORed
# into the output and its ciphertext block hashed as it goes by, its bytes
# counted on the way, the tag the output's last 16 bytes — no ciphertext list kept, no copy (PROOF.bend's
# seal_fc: seal.f is seal.c)
def seal.f(+x: Ctr.Ctx, +a: List<&2, U32>, +p: List<&2, U32>) -> List<&2, U32>:
  match x:
    case Ctr.Cc{+k}:
      +K = poly_key(k)
      Macx.chacha(p, k, 1, Mac.poly(a, Poly1305.L10{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, K), K, count(a, 0), 0)
    case Ctr.Gcm{+rk, +i0, +i1, +i2}:
      +h = gcm_h(rk)
      Macx.gseal(p, rk, i0, i1, i2, 2, h, count(a, 0), 0, Mac.ghash(a, Ghash.W4{0, 0, 0, 0}, h))

# the ciphertext followed by its 16-byte tag (RFC 5116 §2.1)
def seal(alg: Alg, +k: List<&2, U32>, +n: List<&2, U32>, a: List<&2, U32>, p: List<&2, U32>) -> List<&2, U32>:
  seal.f(ctx(alg, k, n), a, p)

# Open
# ----

# the tags matched: only now is the keystream XORed
def open.t(e: Bool, +x: Ctr.Ctx, c: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match e:
    case True{}:
      Some{enc(x, c)}
    case False{}:
      None{}

# the ciphertext is the first k bytes, the received tag the rest
def open.s(+x: Ctr.Ctx, +a: List<&2, U32>, +k: Nat, +s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  open.t(Bytes.eq(tag(x, a, Bytes.take(s, k)), Bytes.drop(s, k)), x, Bytes.take(s, k))

def open.l(b: Bool, +x: Ctr.Ctx, +a: List<&2, U32>, +s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match b:
    case True{}:
      None{}
    case False{}:
      open.s(x, a, Nat.sub(Bytes.length(s), 16n), s)

def open.c(+x: Ctr.Ctx, +a: List<&2, U32>, +s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  open.l(Nat.is_lt(Bytes.length(s), 16n), x, a, s)

def open.v(v: Bool, +x: Ctr.Ctx, +a: List<&2, U32>, +s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match v:
    case False{}:
      None{}
    case True{}:
      open.c(x, a, s)

# Some{plaintext} when the tag over aad and ciphertext matches; None{} for a
# wrong key or nonce length, a sealed shorter than a tag, or any mismatch
# (RFC 5116 §2.2)
def open(+alg: Alg, +k: List<&2, U32>, +n: List<&2, U32>, a: List<&2, U32>, s: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  open.v(valid(alg, k, n), ctx(alg, k, n), a, s)

# Over a record buffer (TLS-137)
# ------------------------------
# ChaCha20-Poly1305 (RFC 8439 2.8) with the record in a buffer (src/buf:
# 2^d slots, one byte each, its length beside them): the keystream XORed
# in place (Buf's stream, from block 1), then Poly1305 over the slots where
# they lie (Buf's poly), no list made. The answer is the buffer, now the
# ciphertext, and the 16-byte tag; LAWS.bend's seal_buf proves its bytes
# followed by the tag are Aead.seal's, for every length up to 2^d.

def seal_buf.fin(+K: Poly1305.Pk, +na: U32, +n: Nat, r: Array<U32> & Poly1305.L10) -> Buf.Buf & List<&2, U32>:
  (b, h) = r
  (Buf.Buf{b, n}, fix16(Fin.poly_fin(K, na, U32.from_nat(n), h)))

def seal_buf.k(+k: ChaCha20.Setup, +a: List<&2, U32>, b: Buf.Buf) -> Buf.Buf & List<&2, U32>:
  match b:
    case Buf.Buf{arr, +n}:
      +K = poly_key(k)
      seal_buf.fin(K, count(a, 0), n, Bp.poly(n, 0, K, (Ks.stream(n, arr, 0, k, 1), Mac.poly(a, Poly1305.L10{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, K))))

# the record in b sealed in place under a 32-byte key and a 12-byte nonce
# (shorter ones read zeros past their end, as seal's do), aad beside it
def seal_buf(+k: List<&2, U32>, +n: List<&2, U32>, +a: List<&2, U32>, b: Buf.Buf) -> Buf.Buf & List<&2, U32>:
  seal_buf.k(ChaCha20.setup(k, n), a, b)

# a sealed buffer as one list: its slots, then the tag
def sealed(r: Buf.Buf & List<&2, U32>) -> List<&2, U32>:
  (b, t) = r
  match b:
    case Buf.Buf{arr, +n}:
      Bp.readt(n, arr, 0, t)

# the tags matched: only now is the keystream XORed, in place
def open_buf.t(e: Bool, +k: ChaCha20.Setup, +n: Nat, arr: Array<U32>) -> Maybe<&1, Buf.Buf>:
  match e:
    case True{}:
      Some{Buf.Buf{Ks.stream(n, arr, 0, k, 1), n}}
    case False{}:
      None{}

def open_buf.f(+k: ChaCha20.Setup, +K: Poly1305.Pk, +na: U32, +n: Nat, +t: List<&2, U32>, r: Array<U32> & Poly1305.L10) -> Maybe<&1, Buf.Buf>:
  (arr, h) = r
  open_buf.t(Bytes.eq(fix16(Fin.poly_fin(K, na, U32.from_nat(n), h)), t), k, n, arr)

def open_buf.k(+k: ChaCha20.Setup, +a: List<&2, U32>, b: Buf.Buf, +t: List<&2, U32>) -> Maybe<&1, Buf.Buf>:
  match b:
    case Buf.Buf{arr, +n}:
      +K = poly_key(k)
      open_buf.f(k, K, count(a, 0), n, t, Bp.poly(n, 0, K, (arr, Mac.poly(a, Poly1305.L10{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}, K))))

def open_buf.v(v: Bool, +k: ChaCha20.Setup, +a: List<&2, U32>, b: Buf.Buf, +t: List<&2, U32>) -> Maybe<&1, Buf.Buf>:
  match v:
    case False{}:
      None{}
    case True{}:
      open_buf.k(k, a, b, t)

# the ciphertext in b, its tag t beside it: Some{b decrypted in place} when
# the tag over aad and the slots matches (Bytes.eq: constant shape, and a
# t of any length but 16 never matches); None{} for a key or nonce of the
# wrong length or any mismatch -- no plaintext exists before the match
def open_buf(+k: List<&2, U32>, +n: List<&2, U32>, +a: List<&2, U32>, b: Buf.Buf, +t: List<&2, U32>) -> Maybe<&1, Buf.Buf>:
  open_buf.v(valid(ChaCha20Poly1305{}, k, n), ChaCha20.setup(k, n), a, b, t)

# an opened buffer as Aead.open answers: its bytes, or None
def opened(m: Maybe<&1, Buf.Buf>) -> Maybe<&2, List<&2, U32>>:
  match m:
    case None{}:
      None{}
    case Some{b}:
      Some{Buf.bytes(b)}
