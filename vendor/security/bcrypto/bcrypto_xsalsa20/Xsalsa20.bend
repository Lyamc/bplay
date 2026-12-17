# Xsalsa20: HSalsa20 and XSalsa20, the NaCl stream cipher (Bernstein,
# "Extending the Salsa20 nonce"). The Salsa20 core is not reimplemented here:
# this project reuses bcrypto_salsa20's rounds on its 4x4 state.
#
#   Xsalsa20.hsalsa20(key, in16)              the HSalsa20 core: 32-byte key,
#                                            16-byte input, 32-byte subkey
#   Xsalsa20.subkey(key, nonce24)             HSalsa20(key, nonce[0..16])
#   Xsalsa20.xsalsa20_keystream(key, nonce24, nblocks)
#   Xsalsa20.xsalsa20(key, nonce24, msg)      encrypt or decrypt (the same XOR)
#
# XSalsa20(key, nonce24) is Salsa20 with key HSalsa20(key, nonce[0..16]) and
# 8-byte nonce nonce[16..24]. HSalsa20 is the Salsa20 permutation without the
# final feed-forward addition, keeping words 0, 5, 10, 15, 6, 7, 8, 9.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_salsa20/Salsa20.bend as S

def hsalsa20_state(+key: List<&2, U32>, +in16: List<&2, U32>) -> List<&2, U32>:
  [1634760805,
   B.u32le_at(key, 0n), B.u32le_at(key, 4n), B.u32le_at(key, 8n), B.u32le_at(key, 12n),
   857760878,
   B.u32le_at(in16, 0n), B.u32le_at(in16, 4n), B.u32le_at(in16, 8n), B.u32le_at(in16, 12n),
   2036477234,
   B.u32le_at(key, 16n), B.u32le_at(key, 20n), B.u32le_at(key, 24n), B.u32le_at(key, 28n),
   1797285236]

def hsalsa20(+key: List<&2, U32>, +in16: List<&2, U32>) -> List<&2, U32>:
  +ws = S.to_words(S.rounds(10n, S.from_words(hsalsa20_state(key, in16))))
  B.words_to_bytes([B.get(ws, 0n), B.get(ws, 5n), B.get(ws, 10n), B.get(ws, 15n),
                    B.get(ws, 6n), B.get(ws, 7n), B.get(ws, 8n), B.get(ws, 9n)])

def subkey(+key: List<&2, U32>, +nonce: List<&2, U32>) -> List<&2, U32>:
  hsalsa20(key, B.take(nonce, 16n))

def xsalsa20_keystream(+key: List<&2, U32>, +nonce: List<&2, U32>, +nblocks: Nat) -> List<&2, U32>:
  B.words_to_bytes(S.keystream(subkey(key, nonce), B.drop(nonce, 16n), 0n, nblocks))

def xsalsa20(+key: List<&2, U32>, +nonce: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  S.salsa20(subkey(key, nonce), B.drop(nonce, 16n), msg)
