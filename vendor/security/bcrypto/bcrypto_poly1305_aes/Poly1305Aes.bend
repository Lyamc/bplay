# Poly1305Aes: the Poly1305-AES one-time authenticator (Bernstein, "The
# Poly1305-AES message-authentication code", 2005).
#
#   Poly1305Aes.tag(key, nonce, msg)   the 16-byte authenticator
#
# The 32-byte key is (k, r): first the 16-byte AES key k, then the 16-byte
# string r (a little-endian 128-bit integer, clamped by Poly1305). The
# 16-byte nonce n is fed to AES_k, and the tag is the 16-byte little-endian
# representation of
#
#   (Poly1305_r(msg) + AES_k(n)) mod 2^128.
#
# Neither Poly1305 nor AES is reimplemented here: they are bend-tls's
# Poly1305.mac (whose 32-byte key is r followed by the 16-byte addend s) and
# AES.encrypt_block.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../../../networking/bend-tls/src/aead/poly1305.bend as Poly1305
import ../../../networking/bend-tls/src/aead/aes.bend as AES

def aes_key(+key: List<&2, U32>) -> List<&2, U32>:
  B.take(key, 16n)

def poly_key(+key: List<&2, U32>) -> List<&2, U32>:
  B.drop(key, 16n)

def tag(+key: List<&2, U32>, +nonce: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  Poly1305.mac(B.append(poly_key(key), AES.encrypt_block(aes_key(key), nonce)), msg)
