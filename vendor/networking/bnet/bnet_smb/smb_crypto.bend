# SMB 3.x cryptographic keys and SMB2 TRANSFORM_HEADER framing.
#
# Key labels and contexts follow Samba's smb2_signing.c (which implements
# MS-SMB2 3.2.5.3): for 3.1.1 the label is NUL-terminated and the context is
# the 64-byte SHA-512 preauthentication hash. For 3.0/3.0.2 the legacy
# "SMB2AESCMAC"/"SmbSign" and "SMB2AESCCM"/"ServerIn " labels are used.

import Base
import ./util.bend as U
import ./crypto.bend as C
import ./gcm.bend as G
import ./ccm.bend as CC
import ./dialect.bend as D

# ---------------------------------------------------------------- key labels

def nul(s: String) -> List<&2, U32>:
  U.concat_bytes([U.utf8(s), [0]])

def key_sign_311(+key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  C.kdf_hmac_sha256(key, nul("SMBSigningKey"), preauth)

def key_encrypt_c2s_311(+key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  C.kdf_hmac_sha256(key, nul("SMBC2SCipherKey"), preauth)

def key_decrypt_s2c_311(+key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  C.kdf_hmac_sha256(key, nul("SMBS2CCipherKey"), preauth)

def key_encrypt_legacy(+key: List<&2, U32>) -> List<&2, U32>:
  C.kdf_hmac_sha256(key, nul("SMB2AESCCM"), nul("ServerIn "))

def key_decrypt_legacy(+key: List<&2, U32>) -> List<&2, U32>:
  C.kdf_hmac_sha256(key, nul("SMB2AESCCM"), nul("ServerOut"))

# Pick the right signing key for the negotiated dialect.
def signing_key_for_311(is311: Bool, is3: Bool, +key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  match is311:
    case True{}:
      key_sign_311(key, preauth)
    case False{}:
      match is3:
        case True{}:
          C.kdf_hmac_sha256(key, nul("SMB2AESCMAC"), nul("SmbSign"))
        case False{}:
          key

def signing_key_for(+dialect: U32, +key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  signing_key_for_311(D.is_smb311(dialect), D.is_smb3(dialect), key, preauth)

def encryption_key_for(is311: Bool, +key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  match is311:
    case True{}:
      key_encrypt_c2s_311(key, preauth)
    case False{}:
      key_encrypt_legacy(key)

def decryption_key_for(is311: Bool, +key: List<&2, U32>, +preauth: List<&2, U32>) -> List<&2, U32>:
  match is311:
    case True{}:
      key_decrypt_s2c_311(key, preauth)
    case False{}:
      key_decrypt_legacy(key)

# ---------------------------------------------------------------- AES-GCM wrapping

def proto_id() -> List<&2, U32>:
  [253, 83, 77, 66]

# A 12-byte GCM nonce derived from the 8-byte session id and a counter.
# The 4-byte counter is appended so every message gets a distinct nonce.
def gcm_nonce(+sid_lo: U32, +sid_hi: U32, counter: U32) -> List<&2, U32>:
  U.concat_bytes([U.done(U.w_u32le(Nil{}, sid_lo)), U.done(U.w_u32le(Nil{}, sid_hi)), U.done(U.w_u32le(Nil{}, counter))])

# Build the 64-byte TRANSFORM_HEADER. The signature is initially zeros;
# `transform` fills it with the GCM tag.
def transform_header(+nonce: List<&2, U32>, msg_size: U32, +sid_lo: U32, +sid_hi: U32, sig: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([
    proto_id(),
    sig,
    U.concat_bytes([nonce, List.replicate(U32, 4n, 0)]),
    U.done(U.w_u32le(Nil{}, msg_size)),
    [0, 0],
    [1, 0],
    U.done(U.w_u32le(Nil{}, sid_lo)),
    U.done(U.w_u32le(Nil{}, sid_hi))
  ])

# TRANSFORM_HEADER is 52 bytes; AAD is the part from the Nonce field
# through SessionId (bytes 20..51).
def tf_size() -> Nat:
  52n

def transform_aad(+hdr: List<&2, U32>) -> List<&2, U32>:
  U.slice(hdr, 20n, 32n)

def fst2(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (a, b) = p
  a

def snd2(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (a, b) = p
  b

def fst2b(p: List<&2, U32> & Bool) -> List<&2, U32>:
  (a, b) = p
  a

# One encrypt call. fst2/snd2 on two separate calls ran AES twice and
# freed the second ciphertext while the first was still the frame body.
def enc_framed(p: List<&2, U32> & List<&2, U32>, nonce: List<&2, U32>, size: U32, sid_lo: U32, sid_hi: U32) -> List<&2, U32> & List<&2, U32>:
  (ct, tag) = p
  (U.concat_bytes([transform_header(nonce, size, sid_lo, sid_hi, tag), ct]), Nil{})

def dec_checked(p: List<&2, U32> & List<&2, U32>, sig: List<&2, U32>) -> List<&2, U32> & Bool:
  (pt, tag) = p
  (pt, String.eq(U.hex(tag), U.hex(sig)))


# Encrypt a SMB2 message: returns the complete transformed frame
# (TRANSFORM_HEADER || ciphertext).
def transform_encrypt(+dialect: U32, +session_key: List<&2, U32>, +preauth: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, counter: U32, +msg: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +key : List<&2, U32> = encryption_key_for(D.is_smb311(dialect), session_key, preauth)
  +nonce : List<&2, U32> = gcm_nonce(sid_lo, sid_hi, counter)
  +size : U32 = U32.from_nat(U.len_bytes(msg))
  +hdr0 : List<&2, U32> = transform_header(nonce, size, sid_lo, sid_hi, List.replicate(U32, 16n, 0))
  +aad : List<&2, U32> = transform_aad(hdr0)
  enc_framed(G.gcm_encrypt(key, nonce, aad, msg), nonce, size, sid_lo, sid_hi)

# Decrypt: verify the tag from the header, then return the plaintext message.
# The tag is checked by comparing the recomputed tag with the header's field.
def transform_decrypt_with(+key: List<&2, U32>, +frame: List<&2, U32>) -> List<&2, U32> & Bool:
  +hdr : List<&2, U32> = U.slice(frame, 0n, 52n)
  +sig : List<&2, U32> = U.slice(hdr, 4n, 16n)
  +nonce : List<&2, U32> = U.slice(hdr, 20n, 12n)
  +ct : List<&2, U32> = U.slice(frame, 52n, Nat.sub(U.len_bytes(frame), 52n))
  +aad : List<&2, U32> = transform_aad(hdr)
  dec_checked(G.gcm_decrypt(key, nonce, aad, ct), sig)

# Encrypt with AES-128-CCM (SMB 3.0 / 3.0.2): the 11-byte nonce is the
# first 11 bytes of the 16-byte Nonce field.
def transform_encrypt_ccm(+dialect: U32, +session_key: List<&2, U32>, +preauth: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, counter: U32, +msg: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +key : List<&2, U32> = encryption_key_for(D.is_smb311(dialect), session_key, preauth)
  +nonce16 : List<&2, U32> = gcm_nonce(sid_lo, sid_hi, counter)
  +nonce11 : List<&2, U32> = U.slice(nonce16, 0n, 11n)
  +size : U32 = U32.from_nat(U.len_bytes(msg))
  +hdr0 : List<&2, U32> = transform_header(nonce16, size, sid_lo, sid_hi, List.replicate(U32, 16n, 0))
  +aad : List<&2, U32> = transform_aad(hdr0)
  enc_framed(CC.ccm_encrypt(key, nonce11, aad, msg), nonce16, size, sid_lo, sid_hi)

def transform_decrypt_ccm_with(+key: List<&2, U32>, +frame: List<&2, U32>) -> List<&2, U32> & Bool:
  +hdr : List<&2, U32> = U.slice(frame, 0n, 52n)
  +sig : List<&2, U32> = U.slice(hdr, 4n, 16n)
  +nonce16 : List<&2, U32> = U.slice(hdr, 20n, 16n)
  +nonce11 : List<&2, U32> = U.slice(nonce16, 0n, 11n)
  +ct : List<&2, U32> = U.slice(frame, 52n, Nat.sub(U.len_bytes(frame), 52n))
  +aad : List<&2, U32> = transform_aad(hdr)
  dec_checked(CC.ccm_decrypt(key, nonce11, aad, ct), sig)

# Decrypt a server->client frame with the s2c key.
def transform_decrypt(+dialect: U32, +session_key: List<&2, U32>, +preauth: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, +frame: List<&2, U32>) -> List<&2, U32> & Bool:
  +key : List<&2, U32> = decryption_key_for(D.is_smb311(dialect), session_key, preauth)
  transform_decrypt_with(key, frame)

# Select the AEAD for the negotiated dialect: 3.1.1 uses AES-GCM, 3.0/3.0.2
# use AES-CCM.
def transform_encrypt_auto(is311: Bool, +dialect: U32, +session_key: List<&2, U32>, +preauth: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, counter: U32, +msg: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match is311:
    case True{}:
      transform_encrypt(dialect, session_key, preauth, sid_lo, sid_hi, counter, msg)
    case False{}:
      transform_encrypt_ccm(dialect, session_key, preauth, sid_lo, sid_hi, counter, msg)

def transform_decrypt_auto(is311: Bool, +dialect: U32, +session_key: List<&2, U32>, +preauth: List<&2, U32>, +sid_lo: U32, +sid_hi: U32, +frame: List<&2, U32>) -> List<&2, U32> & Bool:
  match is311:
    case True{}:
      transform_decrypt(dialect, session_key, preauth, sid_lo, sid_hi, frame)
    case False{}:
      +key : List<&2, U32> = decryption_key_for(False{}, session_key, preauth)
      transform_decrypt_ccm_with(key, frame)
