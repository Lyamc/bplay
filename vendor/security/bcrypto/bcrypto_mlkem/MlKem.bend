# MlKem: ML-KEM (FIPS 203, formerly Kyber) in pure Bend.
#
#   import ../bcrypto_mlkem/MlKem.bend as M
#
#   M.ML_KEM_512() / ML_KEM_768() / ML_KEM_1024()   the parameter sets
#   M.keygen(p, d, z)         (ek, dk) from 32-byte seeds d and z
#   M.encaps(p, ek, m)        (K, c)   from a 32-byte message m
#   M.decaps(p, dk, c)        K        (implicit rejection on a bad c)
#
# Everything is over byte strings (List<&2, U32>, big-endian bytes, the
# bcrypto Bytes convention). A polynomial is 256 coefficients mod q = 3329,
# least significant coefficient first, as in FIPS 203.
#
# The NTT is FIPS 203 Algorithms 9 and 10: zetas[i] = 17^BitRev7(i) mod q,
# with the inverse scaling by 128^-1 = 3303. No Montgomery arithmetic is
# needed: q is small enough that a product fits in a U32 exactly.
#
# The linear algebra (the full NTT, key generation, encapsulation) is far too
# large to normalise in the proof checker, so LAWS.bend proves the small
# pieces (field operations, encode/decode round trips, compress/decompress
# round trips, a full 256-coefficient NTT inverse) and Check.bend runs the
# official NIST ACVP vectors at runtime.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha3/Sha3.bend as S

# Parameters
# ----------
# k module rank, eta1/eta2 CBD widths, du/dv ciphertext compression bits.

type Params is Data:
  Params{k: Nat, eta1: Nat, eta2: Nat, du: Nat, dv: Nat}

def ML_KEM_512() -> Params:
  Params{2n, 3n, 2n, 10n, 4n}

def ML_KEM_768() -> Params:
  Params{3n, 2n, 2n, 10n, 4n}

def ML_KEM_1024() -> Params:
  Params{4n, 2n, 2n, 11n, 5n}

# Field arithmetic modulo q = 3329
# ---------------------------------

def Q() -> U32:
  3329

def fadd(a: U32, b: U32) -> U32:
  U32.mod(U32.add(a, b), Q())

# a - b + q, then reduced: inputs below q
def fsub(a: U32, b: U32) -> U32:
  U32.mod(U32.sub(U32.add(a, Q()), b), Q())

def fmul(a: U32, b: U32) -> U32:
  U32.mod(U32.mul(a, b), Q())

def fneg(a: U32) -> U32:
  fsub(0, a)

# The 7-bit reversal of a Nat (BitRev7)
# -------------------------------------

def brv7.go(fuel: Nat, +i: Nat, acc: Nat) -> Nat:
  match fuel:
    case 0n:
      acc
    case 1n+p:
      brv7.go(p, Nat.div(i, 2n), Nat.add(Nat.mul(acc, 2n), Nat.mod(i, 2n)))

def brv7(i: Nat) -> Nat:
  brv7.go(7n, i, 0n)

# base^e mod q, left to right over the top `bits` bits of e
def bit_at.go(i: Nat, +e: Nat) -> Bool:
  match i:
    case 0n:
      Nat.is_eq(Nat.mod(e, 2n), 1n)
    case 1n+p:
      bit_at.go(p, Nat.div(e, 2n))

def pow_mod.go(pos: Nat, +e: Nat, +b: U32, +acc: U32) -> U32:
  match pos:
    case 0n:
      acc
    case 1n+(+p):
      +acc2 = fmul(acc, acc)
      pow_mod.go(p, e, b, Bool.pick(U32, bit_at.go(p, e), fmul(acc2, b), acc2))

def pow_mod(b: U32, e: Nat, bits: Nat, acc: U32) -> U32:
  pow_mod.go(bits, e, b, acc)

# The NTT tables: zetas[i] = 17^BitRev7(i), gammas[i] = 17^(2*BitRev7(i)+1).
def zetas.go(fuel: Nat, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      zetas.go(f, Nat.add(i, 1n), pow_mod(17, brv7(i), 8n, 1) <> acc)

def zetas() -> List<&2, U32>:
  zetas.go(128n, 0n, Nil{})

def gammas.go(fuel: Nat, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      gammas.go(f, Nat.add(i, 1n),
        pow_mod(17, Nat.add(Nat.mul(2n, brv7(i)), 1n), 8n, 1) <> acc)

def gammas() -> List<&2, U32>:
  gammas.go(128n, 0n, Nil{})

# NTT (FIPS 203 Algorithms 9, 10, 11, 12)
# --------------------------------------
# The breadth-first loop of the specification is run as seven layers. A
# layer walks the list in blocks of 2*len: the butterfly pairs a[j] with
# a[j + len] for j below len, exactly as in the FIPS pseudocode.

# forward butterfly of one block; the result is the a-half then the b-half
def bfblk.go(a: List<&2, U32>, b: List<&2, U32>, +z: U32, acca: List<&2, U32>, accb: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} Nil{}:
      B.append(List.reverse(&2, U32, acca), List.reverse(&2, U32, accb))
    case +ha <> ta +hb <> tb:
      +t = fmul(z, hb)
      bfblk.go(ta, tb, z, fadd(ha, t) <> acca, fsub(ha, t) <> accb)
    case _ _:
      B.append(List.reverse(&2, U32, acca), List.reverse(&2, U32, accb))

# inverse butterfly of one block: (a + b, z (b - a))
def bfiblk.go(a: List<&2, U32>, b: List<&2, U32>, +z: U32, acca: List<&2, U32>, accb: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} Nil{}:
      B.append(List.reverse(&2, U32, acca), List.reverse(&2, U32, accb))
    case +ha <> ta +hb <> tb:
      bfiblk.go(ta, tb, z, fadd(ha, hb) <> acca, fmul(z, fsub(hb, ha)) <> accb)
    case _ _:
      B.append(List.reverse(&2, U32, acca), List.reverse(&2, U32, accb))

def flayer.go(fuel: Nat, +xs: List<&2, U32>, +len: Nat, +zs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +blk = B.take(xs, Nat.mul(2n, len))
      +rest = B.drop(xs, Nat.mul(2n, len))
      +out = bfblk.go(B.take(blk, len), B.drop(blk, len), B.get(zs, 0n), Nil{}, Nil{})
      flayer.go(f, rest, len, B.drop(zs, 1n), B.append(acc, out))

def ntt.go(fuel: Nat, +xs: List<&2, U32>, +len: Nat, +zs: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      xs
    case 1n+p:
      +blocks = Nat.div(128n, len)
      +out = flayer.go(blocks, xs, len, zs, Nil{})
      ntt.go(p, out, Nat.div(len, 2n), B.drop(zs, blocks))

def ntt(xs: List<&2, U32>) -> List<&2, U32>:
  ntt.go(7n, xs, 128n, B.drop(zetas(), 1n))

def ilayer.go(fuel: Nat, +xs: List<&2, U32>, +len: Nat, +zs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +blk = B.take(xs, Nat.mul(2n, len))
      +rest = B.drop(xs, Nat.mul(2n, len))
      +out = bfiblk.go(B.take(blk, len), B.drop(blk, len), B.get(zs, 0n), Nil{}, Nil{})
      ilayer.go(f, rest, len, B.drop(zs, 1n), B.append(acc, out))

def intt.go(fuel: Nat, +xs: List<&2, U32>, +len: Nat, +zs: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      xs
    case 1n+p:
      +blocks = Nat.div(128n, len)
      +out = ilayer.go(blocks, xs, len, zs, Nil{})
      intt.go(p, out, Nat.mul(len, 2n), B.drop(zs, blocks))

def scale.go(xs: List<&2, U32>, +m: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case h <> t:
      scale.go(t, m, fmul(h, m) <> acc)

# the inverse NTT's 128^-1 = 3303 (128 * 3303 = 1 mod q)
def intt(xs: List<&2, U32>) -> List<&2, U32>:
  scale.go(intt.go(7n, xs, 2n, List.reverse(&2, U32, zetas())), 3303, Nil{})

# BaseCaseMultiply in pairs: for a = a0 + a1 X, b = b0 + b1 X and gamma,
# c0 = a0 b0 + a1 b1 gamma, c1 = a0 b1 + a1 b0.
def bcmul.go(a: List<&2, U32>, b: List<&2, U32>, +gs: List<&2, U32>, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match a:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case +a0 <> +a1 <> ta:
      match b:
        case +b0 <> +b1 <> tb:
          +g = B.get(gs, i)
          +c0 = fadd(fmul(a0, b0), fmul(fmul(a1, b1), g))
          +c1 = fadd(fmul(a0, b1), fmul(a1, b0))
          bcmul.go(ta, tb, gs, Nat.add(i, 1n), c1 <> c0 <> acc)
        case _:
          List.reverse(&2, U32, acc)
    case _:
      List.reverse(&2, U32, acc)

def poly_mul_ntt(a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  bcmul.go(a, b, gammas(), 0n, Nil{})

# Bit packing (FIPS 203 ByteEncode_d / ByteDecode_d, d in {1, 4, 10, 11, 12})
# -------------------------------------------------------------------------
# Encoding carries a bit accumulator (acc holds nb < 8 bits); after each
# coefficient d more bits arrive and whole bytes are flushed.
# Decoding first expands the bytes to a bit list, least significant bit first,
# and then regroups d bits per coefficient.

def flush.go(fuel: Nat, nb: Nat, +acc: U32, out: List<&2, U32>) -> U32 & Nat & List<&2, U32>:
  match fuel:
    case 0n:
      (acc, nb, out)
    case 1n+f:
      match nb:
        case 8n+p:
          flush.go(f, p, U32.shrn(acc, 8n), U32.and(acc, 255) <> out)
        case _:
          (acc, nb, out)

def enc.go(cs: List<&2, U32>, +d: Nat, st: U32 & Nat & List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      match st:
        case (acc, nb, out):
          match nb:
            case 0n:
              List.reverse(&2, U32, out)
            case _:
              List.reverse(&2, U32, U32.and(acc, 255) <> out)
    case c <> t:
      match st:
        case (acc, +nb, out):
          enc.go(t, d, flush.go(2n, Nat.add(nb, d), U32.or(acc, U32.shln(c, nb)), out))

def encode(d: Nat, cs: List<&2, U32>) -> List<&2, U32>:
  enc.go(cs, d, (0, 0n, Nil{}))

def byte_bits.go(fuel: Nat, +b: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+p:
      byte_bits.go(p, U32.shrn(b, 1n), U32.and(b, 1) <> acc)

def bits_of_bytes.go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case h <> t:
      bits_of_bytes.go(t, byte_bits.go(8n, h, acc))

def bits_of_bytes(bs: List<&2, U32>) -> List<&2, U32>:
  bits_of_bytes.go(bs, Nil{})

def coeffs_of_bits.go(bits: List<&2, U32>, +d: Nat, +w: U32, left: Nat, acc: U32, out: List<&2, U32>) -> List<&2, U32>:
  match bits:
    case Nil{}:
      List.reverse(&2, U32, out)
    case h <> t:
      match left:
        case 1n+p:
          match p:
            case 0n:
              coeffs_of_bits.go(t, d, 1, d, 0, U32.add(acc, U32.mul(h, w)) <> out)
            case _:
              coeffs_of_bits.go(t, d, U32.mul(w, 2), p, U32.add(acc, U32.mul(h, w)), out)
        case 0n:
          coeffs_of_bits.go(t, d, 1, d, 0, acc <> out)

def decode(+d: Nat, bs: List<&2, U32>) -> List<&2, U32>:
  coeffs_of_bits.go(bits_of_bytes(bs), d, 1, d, 0, Nil{})

# Compression (FIPS 203 Compress_d / Decompress_d)
# ------------------------------------------------

def compress(+d: Nat, x: U32) -> U32:
  +t = U32.add(U32.shln(x, d), 1664)
  U32.mod(U32.div(t, Q()), U32.shln(1, d))

def decompress(+d: Nat, y: U32) -> U32:
  U32.shrn(U32.add(U32.mul(Q(), y), U32.shln(1, Nat.sub(d, 1n))), d)

def poly_compress.go(xs: List<&2, U32>, +d: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case h <> t:
      poly_compress.go(t, d, compress(d, h) <> acc)

def poly_compress(d: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  poly_compress.go(xs, d, Nil{})

def poly_decompress.go(xs: List<&2, U32>, +d: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case h <> t:
      poly_decompress.go(t, d, decompress(d, h) <> acc)

def poly_decompress(d: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  poly_decompress.go(xs, d, Nil{})

def poly_encode(d: Nat, xs: List<&2, U32>) -> List<&2, U32>:
  encode(d, xs)

def poly_decode(d: Nat, bs: List<&2, U32>) -> List<&2, U32>:
  decode(d, bs)

# Centered binomial distribution (FIPS 203 Algorithm 8)
# -----------------------------------------------------
# eta = 2: each byte is two coefficients (two 2-bit halves).
# eta = 3: each three bytes are four coefficients (six bits each).

def pop2(+x: U32) -> U32:
  U32.add(U32.and(x, 1), U32.and(U32.shrn(x, 1n), 1))

def pop3(+x: U32) -> U32:
  U32.add(U32.add(U32.and(x, 1), U32.and(U32.shrn(x, 1n), 1)), U32.and(U32.shrn(x, 2n), 1))

def cbd2.go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case +h <> t:
      +a0 = pop2(U32.and(h, 3))
      +b0 = pop2(U32.and(U32.shrn(h, 2n), 3))
      +a1 = pop2(U32.and(U32.shrn(h, 4n), 3))
      +b1 = pop2(U32.shrn(h, 6n))
      cbd2.go(t, fsub(a1, b1) <> fsub(a0, b0) <> acc)

def cbd3.go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case x <> y <> z <> rest:
      +v = U32.add(U32.add(x, U32.mul(256, y)), U32.mul(65536, z))
      +c0 = U32.and(v, 63)
      +c1 = U32.and(U32.shrn(v, 6n), 63)
      +c2 = U32.and(U32.shrn(v, 12n), 63)
      +c3 = U32.and(U32.shrn(v, 18n), 63)
      +k0 = fsub(pop3(U32.and(c0, 7)), pop3(U32.and(U32.shrn(c0, 3n), 7)))
      +k1 = fsub(pop3(U32.and(c1, 7)), pop3(U32.and(U32.shrn(c1, 3n), 7)))
      +k2 = fsub(pop3(U32.and(c2, 7)), pop3(U32.and(U32.shrn(c2, 3n), 7)))
      +k3 = fsub(pop3(U32.and(c3, 7)), pop3(U32.and(U32.shrn(c3, 3n), 7)))
      cbd3.go(rest, k3 <> k2 <> k1 <> k0 <> acc)
    case _:
      List.reverse(&2, U32, acc)

def cbd(eta: Nat, bs: List<&2, U32>) -> List<&2, U32>:
  match eta:
    case 2n:
      cbd2.go(bs, Nil{})
    case 3n:
      cbd3.go(bs, Nil{})
    case _:
      Nil{}

# PRF_eta(s, b) = SHAKE256(s || b, 64 eta)
def prf(eta: Nat, s: List<&2, U32>, b: U32) -> List<&2, U32>:
  S.shake256(B.append(s, [b]), Nat.mul(64n, eta))

# Sampling the matrix (FIPS 203 Algorithm 7 SampleNTT)
# ---------------------------------------------------
# SHAKE128(rho || j || i) as a stream of 12-bit candidates; keep those below q.
# 1344 bytes are 448 candidates, far more than the 256 needed.

def candidates.go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case b0 <> +b1 <> b2 <> rest:
      candidates.go(rest,
        U32.add(U32.div(b1, 16), U32.mul(16, b2))
        <> U32.add(b0, U32.mul(256, U32.mod(b1, 16))) <> acc)
    case _:
      List.reverse(&2, U32, acc)

def sample_ntt(seed: List<&2, U32>) -> List<&2, U32>:
  B.take(List.filter(U32, x => U32.is_lt(x, Q()), candidates.go(S.shake128(seed, 1344n), Nil{})), 256n)

def gen_row(k: Nat, +rho: List<&2, U32>, +transposed: Bool, +i: Nat, +j: Nat) -> List<&2, List<&2, U32>>:
  match k:
    case 0n:
      Nil{}
    case 1n+f:
      +h = Bool.pick(U32, transposed, U32.from_nat(i), U32.from_nat(j))
      +l = Bool.pick(U32, transposed, U32.from_nat(j), U32.from_nat(i))
      sample_ntt(B.append(rho, [h, l])) <> gen_row(f, rho, transposed, i, Nat.add(j, 1n))

def gen_matrix.go(fuel: Nat, +kfull: Nat, +rho: List<&2, U32>, +transposed: Bool, +i: Nat) -> List<&2, List<&2, List<&2, U32>>>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+(+f):
      gen_row(kfull, rho, transposed, i, 0n) <> gen_matrix.go(f, kfull, rho, transposed, Nat.add(i, 1n))

def gen_matrix(+k: Nat, rho: List<&2, U32>, transposed: Bool) -> List<&2, List<&2, List<&2, U32>>>:
  gen_matrix.go(k, k, rho, transposed, 0n)

# Polynomial and vector arithmetic
# --------------------------------

def poly_zero() -> List<&2, U32>:
  List.replicate(U32, 256n, 0)

def poly_add.go(a: List<&2, U32>, b: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} _:
      List.reverse(&2, U32, acc)
    case _ Nil{}:
      List.reverse(&2, U32, acc)
    case ha <> ta hb <> tb:
      poly_add.go(ta, tb, fadd(ha, hb) <> acc)

def poly_add(a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  poly_add.go(a, b, Nil{})

def poly_sub.go(a: List<&2, U32>, b: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} _:
      List.reverse(&2, U32, acc)
    case _ Nil{}:
      List.reverse(&2, U32, acc)
    case ha <> ta hb <> tb:
      poly_sub.go(ta, tb, fsub(ha, hb) <> acc)

def poly_sub(a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  poly_sub.go(a, b, Nil{})

def vec_add(a: List<&2, List<&2, U32>>, b: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match a b:
    case Nil{} _:
      Nil{}
    case _ Nil{}:
      Nil{}
    case ha <> ta hb <> tb:
      poly_add(ha, hb) <> vec_add(ta, tb)

def vec_ntt(xs: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      ntt(h) <> vec_ntt(t)

def vec_intt(xs: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      intt(h) <> vec_intt(t)

def dot(a: List<&2, List<&2, U32>>, b: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match a b:
    case Nil{} _:
      poly_zero()
    case _ Nil{}:
      poly_zero()
    case ha <> ta hb <> tb:
      poly_add(poly_mul_ntt(ha, hb), dot(ta, tb))

def mat_vec(m: List<&2, List<&2, List<&2, U32>>>, +v: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match m:
    case Nil{}:
      Nil{}
    case row <> rest:
      dot(row, v) <> mat_vec(rest, v)

def vec_encode.go(vs: List<&2, List<&2, U32>>, +d: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match vs:
    case Nil{}:
      acc
    case h <> t:
      vec_encode.go(t, d, B.append(acc, encode(d, h)))

def vec_encode(d: Nat, vs: List<&2, List<&2, U32>>) -> List<&2, U32>:
  vec_encode.go(vs, d, Nil{})

def vec_decode.go(fuel: Nat, +d: Nat, +count: Nat, +sz: Nat, +bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      decode(d, B.take(bs, sz)) <> vec_decode.go(f, d, count, sz, B.drop(bs, sz))

def vec_decode(+d: Nat, k: Nat, bs: List<&2, U32>, +count: Nat) -> List<&2, List<&2, U32>>:
  vec_decode.go(k, d, count, Nat.div(Nat.mul(count, d), 8n), bs)

def vec_compress.go(vs: List<&2, List<&2, U32>>, +d: Nat) -> List<&2, List<&2, U32>>:
  match vs:
    case Nil{}:
      Nil{}
    case h <> t:
      poly_compress(d, h) <> vec_compress.go(t, d)

def vec_compress(d: Nat, vs: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  vec_compress.go(vs, d)

def vec_decompress.go(vs: List<&2, List<&2, U32>>, +d: Nat) -> List<&2, List<&2, U32>>:
  match vs:
    case Nil{}:
      Nil{}
    case h <> t:
      poly_decompress(d, h) <> vec_decompress.go(t, d)

def vec_decompress(d: Nat, vs: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  vec_decompress.go(vs, d)

# Error vectors: PRF(sigma, N), N counting up from n.
def gen_err_vec(fuel: Nat, +sigma: List<&2, U32>, +eta: Nat, +n: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      gen_err_vec(f, sigma, eta, Nat.add(n, 1n),
        cbd(eta, prf(eta, sigma, U32.from_nat(n))) <> acc)

def gen_err_poly(sigma: List<&2, U32>, +eta: Nat, n: Nat) -> List<&2, U32>:
  cbd(eta, prf(eta, sigma, U32.from_nat(n)))

# K-PKE (FIPS 203 Algorithms 13, 14, 15)
# -------------------------------------

def kpke_keygen(p: Params, d: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match p:
    case Params{+k, +eta1, eta2, du, dv}:
      +g = S.sha3_512(B.append(d, [U32.from_nat(k)]))
      +rho = B.take(g, 32n)
      +sigma = B.drop(g, 32n)
      +a = gen_matrix(k, rho, False{})
      +s = gen_err_vec(k, sigma, eta1, 0n, Nil{})
      +e = gen_err_vec(k, sigma, eta1, k, Nil{})
      +sh = vec_ntt(s)
      +eh = vec_ntt(e)
      +th = vec_add(mat_vec(a, sh), eh)
      (B.append(vec_encode(12n, th), rho), vec_encode(12n, sh))

def kpke_encrypt(p: Params, +ek: List<&2, U32>, m: List<&2, U32>, +r: List<&2, U32>) -> List<&2, U32>:
  match p:
    case Params{+k, +eta1, +eta2, +du, +dv}:
      +n = Nat.mul(384n, k)
      +t_hat = vec_decode(12n, k, B.take(ek, n), 256n)
      +rho = B.take(B.drop(ek, n), 32n)
      +at = gen_matrix(k, rho, True{})
      +y = gen_err_vec(k, r, eta1, 0n, Nil{})
      +e1 = gen_err_vec(k, r, eta2, k, Nil{})
      +e2 = gen_err_poly(r, eta2, Nat.add(k, k))
      +yh = vec_ntt(y)
      +u = vec_add(vec_intt(mat_vec(at, yh)), e1)
      +v = poly_add(poly_add(intt(dot(t_hat, yh)), e2), poly_decompress(1n, decode(1n, m)))
      B.append(vec_encode(du, vec_compress(du, u)), poly_encode(dv, poly_compress(dv, v)))

def kpke_decrypt(p: Params, dk_pke: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  match p:
    case Params{+k, eta1, eta2, +du, +dv}:
      +n1 = Nat.mul(Nat.mul(k, du), 32n)
      +c1 = B.take(c, n1)
      +c2 = B.drop(c, n1)
      +u = vec_decompress(du, vec_decode(du, k, c1, 256n))
      +v = poly_decompress(dv, poly_decode(dv, c2))
      +s_hat = vec_decode(12n, k, dk_pke, 256n)
      +uh = vec_ntt(u)
      +w = poly_sub(v, intt(dot(s_hat, uh)))
      poly_encode(1n, poly_compress(1n, w))

# ML-KEM (FIPS 203 Algorithms 16, 17, 18)
# --------------------------------------

def keygen.fin(p: Params, pair: List<&2, U32> & List<&2, U32>, z: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match pair:
    case (+ek, dk_pke):
      +h = S.sha3_256(ek)
      (ek, B.append(B.append(dk_pke, ek), B.append(h, z)))

def keygen(+p: Params, d: List<&2, U32>, z: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  keygen.fin(p, kpke_keygen(p, d), z)

def encaps(p: Params, +ek: List<&2, U32>, +m: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +h = S.sha3_256(ek)
  +g = S.sha3_512(B.append(m, h))
  +K = B.take(g, 32n)
  r = B.drop(g, 32n)
  (K, kpke_encrypt(p, ek, m, r))

def decaps(+p: Params, +dk: List<&2, U32>, +c: List<&2, U32>) -> List<&2, U32>:
  match p:
    case Params{+k, _, _, _, _}:
      +n = Nat.mul(384n, k)
      +dk_pke = B.take(dk, n)
      +ek = B.take(B.drop(dk, n), Nat.add(n, 32n))
      +h = B.take(B.drop(dk, Nat.add(Nat.mul(2n, n), 32n)), 32n)
      +z = B.drop(dk, Nat.add(Nat.mul(2n, n), 64n))
      +m = kpke_decrypt(p, dk_pke, c)
      +g = S.sha3_512(B.append(m, h))
      +K = B.take(g, 32n)
      +r = B.drop(g, 32n)
      +kbar = S.shake256(B.append(z, c), 32n)
      +c2 = kpke_encrypt(p, ek, m, r)
      Bool.pick(List<&2, U32>, B.eq(c, c2), K, kbar)
