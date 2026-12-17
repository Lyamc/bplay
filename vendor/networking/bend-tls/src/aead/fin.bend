# fin: the last steps of the AEAD tags, below both aead.bend and macx.bend
# (TLS-40), so the one-pass seal ends in the same terms as the tag the laws
# read.
#
#   Fin.count(xs, n)                                n + the number of bytes
#   Fin.fix16(xs)                                   exactly 16 bytes
#   Fin.gcm_fin(rk, i0, i1, i2, h, na, nc, y)       GCM's T from the blocks absorbed
#   Fin.poly_fin(k, na, nc, h)                      Poly1305's tag from the blocks absorbed
import Base
import ../bytes/bytes.bend as Bytes
import ./aes.bend as Aes
import ./ghash.bend as Ghash
import ./poly1305.bend as Poly1305
import ./mac.bend as Mac

# the number of bytes, as a U32, after n (a record is far below 2^32 bytes)
def count(xs: List<&2, U32>, n: U32) -> U32:
  match xs:
    case Nil{}:
      n
    case _ <> t:
      count(t, U32.add(n, 1))

# byte i of xs, 0 past the end
def at(xs: List<&2, U32>, i: Nat) -> U32:
  Maybe.default(&2, U32, List.get(&2, U32, xs, i), 0)

# exactly 16 bytes, whatever xs is: its first 16, zeros past its end
def fix16(+xs: List<&2, U32>) -> List<&2, U32>:
  [at(xs, 0n), at(xs, 1n), at(xs, 2n), at(xs, 3n), at(xs, 4n), at(xs, 5n), at(xs, 6n), at(xs, 7n),
   at(xs, 8n), at(xs, 9n), at(xs, 10n), at(xs, 11n), at(xs, 12n), at(xs, 13n), at(xs, 14n), at(xs, 15n)]

# a byte count as the 64-bit bit count, (hi, lo)
def bits_hi(+n: U32) -> U32:
  U32.shrn(n, 29n)

def bits_lo(+n: U32) -> U32:
  U32.shln(n, 3n)

# NIST SP 800-38D §7.1 steps 5-6: S = GHASH_H(A pad || C pad || [len A]64 ||
# [len C]64), T = E(K, J0) ^ S — from y, the blocks of A and C absorbed
def gcm_fin(+rk: List<&2, Aes.W4>, +i0: U32, +i1: U32, +i2: U32, +h: Ghash.W4, +na: U32, +nc: U32, y: Ghash.W4) -> List<&2, U32>:
  s = Ghash.mul(Ghash.xor4(y, Ghash.W4{bits_hi(na), bits_lo(na), bits_hi(nc), bits_lo(nc)}), h)
  Bytes.xor(Aes.store(Aes.encrypt(rk, Aes.W4{i0, i1, i2, 16777216})), Ghash.store(s))

# RFC 8439 §2.8: the last block, le64(len aad) | le64(len ciphertext), then
# the tag — from h, aad and ciphertext absorbed (each zero-padded)
def poly_fin(+k: Poly1305.Pk, +na: U32, +nc: U32, h: Poly1305.L10) -> List<&2, U32>:
  Poly1305.finish(Mac.poly(Bytes.append(Bytes.u64_le(0, na), Bytes.u64_le(0, nc)), h, k), k)
