# AES-128-CCM in pure Bend (RFC 3610 / NIST SP 800-38C), built on
# crypto.aes_encrypt_block. Used by SMB 3.0 / 3.0.2 (11-byte nonce, 16-byte
# tag). The GCM path in gcm.bend covers SMB 3.1.1.

import Base
import ./util.bend as U
import ./crypto.bend as C
import ./gcm.bend as G

def cbc_mac_go(blocks: List<&2, List<&2, U32>>, +key: List<&2, U32>, x: List<&2, U32>) -> List<&2, U32>:
  match blocks:
    case Nil{}:
      x
    case b <> t:
      cbc_mac_go(t, key, C.aes_encrypt_block(key, G.xor_bytes(x, b)))

# RFC 3610 B0 for an 11-byte nonce and a 16-byte tag (L = 4):
#   flags = (((16-2)/2) << 3) | (L-1) = 0x38 | 0x03 = 0x3b
def ccm_b0(nonce11: List<&2, U32>, +msg_len: Nat) -> List<&2, U32>:
  +n : U32 = U32.from_nat(msg_len)
  U.concat_bytes([
    [59],
    nonce11,
    [U32.shrn(n, 24n), U32.shrn(n, 16n), U32.shrn(n, 8n), n]
  ])

# AAD is encoded as length(2 BE) || data, then padded to a 16-byte block.
def ccm_aad_block(+aad: List<&2, U32>) -> List<&2, U32>:
  +n : U32 = U32.from_nat(U.len_bytes(aad))
  +head : List<&2, U32> = [U32.shrn(n, 8n), n]
  G.pad_block(U.concat_bytes([head, aad]))

# RFC 3610: the B1 AAD block is omitted entirely when there is no AAD.
def aad_blocks_of(+aad: List<&2, U32>) -> List<&2, List<&2, U32>>:
  match aad:
    case Nil{}:
      Nil{}
    case h <> t:
      [ccm_aad_block(aad)]

def ccm_tag(+key: List<&2, U32>, +nonce11: List<&2, U32>, +aad: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +b0 : List<&2, U32> = ccm_b0(nonce11, U.len_bytes(msg))
  +first : List<&2, U32> = C.aes_encrypt_block(key, b0)
  +aad_blocks : List<&2, List<&2, U32>> = aad_blocks_of(aad)
  +blocks : List<&2, List<&2, U32>> = List.append(&2, List<&2, U32>, aad_blocks, G.blocks16(msg))
  +t = cbc_mac_go(blocks, key, first)
  +a0 : List<&2, U32> = U.concat_bytes([[3], nonce11, [0, 0, 0, 0]])
  G.xor_bytes(t, C.aes_encrypt_block(key, a0))

# CCM counter blocks: A_i = flags 0x07 || nonce11 || counter (i = 1, 2, ...).
@unsafe def ccm_use(b: U32, t: List<&2, U32>, +counter: U32, +nonce11: List<&2, U32>, +key: List<&2, U32>, +stream: List<&2, U32>, +pos: Nat, out: List<&2, U32>) -> List<&2, U32>:
  +kb : U32 = U.at(stream, pos)
  ccm_ctr_crypt(t, counter, nonce11, key, stream, Nat.add(pos, 1n), U32.xor(b, kb) <> out)

@unsafe def ccm_fresh(b: U32, t: List<&2, U32>, +counter: U32, +nonce11: List<&2, U32>, +key: List<&2, U32>, stream: List<&2, U32>, out: List<&2, U32>) -> List<&2, U32>:
  +ai : List<&2, U32> = U.concat_bytes([[3], nonce11, [U32.shrn(counter, 24n), U32.shrn(counter, 16n), U32.shrn(counter, 8n), counter]])
  ccm_fresh2(G.gf_drop(stream), b, t, U32.add(counter, 1), nonce11, key, C.aes_encrypt_block(key, ai), out)

def ccm_fresh2(u: Unit, b: U32, t: List<&2, U32>, counter: U32, nonce11: List<&2, U32>, key: List<&2, U32>, stream: List<&2, U32>, out: List<&2, U32>) -> List<&2, U32>:
  match u:
    case Unit{}:
      ccm_use(b, t, counter, nonce11, key, stream, 0n, out)

def ccm_branch(need: Bool, b: U32, t: List<&2, U32>, +counter: U32, +nonce11: List<&2, U32>, +key: List<&2, U32>, stream: List<&2, U32>, pos: Nat, out: List<&2, U32>) -> List<&2, U32>:
  match need:
    case True{}:
      ccm_fresh(b, t, counter, nonce11, key, stream, out)
    case False{}:
      ccm_use(b, t, counter, nonce11, key, stream, pos, out)

@unsafe def ccm_ctr_crypt(+input: List<&2, U32>, +counter: U32, +nonce11: List<&2, U32>, +key: List<&2, U32>, +stream: List<&2, U32>, +pos: Nat, out: List<&2, U32>) -> List<&2, U32>:
  match input:
    case Nil{}:
      out
    case b <> t:
      ccm_branch(U32.is_eq(U32.from_nat(pos), 16), b, t, counter, nonce11, key, stream, pos, out)

# AES-128-CCM encrypt: (ciphertext, 16-byte tag).
def ccm_encrypt(+key: List<&2, U32>, +nonce11: List<&2, U32>, +aad: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +tag = ccm_tag(key, nonce11, aad, msg)
  +ct = List.reverse(&2, U32, ccm_ctr_crypt(msg, 1, nonce11, key, Nil{}, 16n, Nil{}))
  (ct, tag)

# AES-128-CCM decrypt: (plaintext, recomputed 16-byte tag).
def ccm_decrypt(+key: List<&2, U32>, +nonce11: List<&2, U32>, +aad: List<&2, U32>, +ct: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +tag = ccm_tag(key, nonce11, aad, ct)
  +pt = List.reverse(&2, U32, ccm_ctr_crypt(ct, 1, nonce11, key, Nil{}, 16n, Nil{}))
  (pt, tag)
