# Crypto: the single import surface for bcrypto.
#
# Consumers import THIS file and get every primitive under one namespace:
#
#   import ../../security/bcrypto/bcrypto_all/Crypto.bend as Crypto
#
# The implementations live exactly once, in the bcrypto_* modules this file
# imports. The wrappers below only forward, so there is no second copy of any
# algorithm to drift out of sync.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha1/Sha1.bend as S1
import ../bcrypto_sha256/Sha256.bend as S256
import ../bcrypto_md5/Md5.bend as M5
import ../bcrypto_blake3/Blake3.bend as H3
import ../bcrypto_sha3/Sha3.bend as S3
import ../bcrypto_ripemd160/Ripemd160.bend as R160
import ../bcrypto_kdf/Kdf.bend as KDF
import ../bcrypto_blake2/Blake2.bend as H2
import ../bcrypto_sm3/Sm3.bend as SM3
import ../bcrypto_salsa20/Salsa20.bend as SAL
import ../bcrypto_sha512/Sha512.bend as S512
import ../bcrypto_scrypt/Scrypt.bend as SCR
import ../bcrypto_md2/Md2.bend as M2
import ../bcrypto_md4/Md4.bend as M4
import ../bcrypto_shamir/Shamir.bend as SH
import ../bcrypto_merkle/Merkle.bend as MK
import ../bcrypto_hpke/Hpke.bend as HP
import ../bcrypto_chacha/ChaCha.bend as CHA
import ../bcrypto_sm4/Sm4.bend as SM4X
import ../bcrypto_argon2/Argon2.bend as A2
import ../bcrypto_bcrypt/Bcrypt.bend as BC
import ../bcrypto_aesmodes/AesModes.bend as AM
import ../bcrypto_whirlpool/Whirlpool.bend as WP
import ../bcrypto_streebog/Streebog.bend as STB
import ../bcrypto_groestl/Groestl.bend as GR
import ../bcrypto_skein/Skein.bend as SK
import ../bcrypto_camellia/Camellia.bend as CAM
import ../bcrypto_aria/Aria.bend as ARIA
import ../bcrypto_twofish/Twofish.bend as TF
import ../bcrypto_serpent/Serpent.bend as SP
import ../bcrypto_cast5/Cast5.bend as C5
import ../bcrypto_idea/Idea.bend as ID
import ../bcrypto_secp256k1/Secp256k1.bend as SC
import ../bcrypto_p384/P384.bend as P384X
import ../bcrypto_p521/P521.bend as P521X
import ../bcrypto_x448/X448.bend as X448X
import ../bcrypto_ed448/Ed448.bend as E448
import ../bcrypto_mlkem/MlKem.bend as MLK
import ../bcrypto_magma/Magma.bend as MG
import ../bcrypto_kuznyechik/Kuznyechik.bend as KZ
import ../bcrypto_rc4/Rc4.bend as RC4
import ../bcrypto_present/Present.bend as PR
import ../bcrypto_gimli/Gimli.bend as GM
import ../bcrypto_xoodyak/Xoodyak.bend as XD
import ../bcrypto_3des/Des.bend as DES
import ../bcrypto_xsalsa20/Xsalsa20.bend as XS
import ../bcrypto_poly1305_aes/Poly1305Aes.bend as PA
import ../bcrypto_speck/Speck.bend as SPK
import ../bcrypto_simon/Simon.bend as SMN
import ../bcrypto_rabbit/Rabbit.bend as RB
import ../bcrypto_hc128/Hc128.bend as HC
import ../bcrypto_ascon/Ascon.bend as AS
import ../../../networking/bend-tls/src/aead/aead.bend as AEAD

# Byte strings
# ------------

def length(xs: List<&2, U32>) -> Nat:
  B.length(xs)

def append(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  B.append(xs, ys)

def take(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  B.take(xs, n)

def drop(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  B.drop(xs, n)

def slice(xs: List<&2, U32>, off: Nat, n: Nat) -> List<&2, U32>:
  B.slice(xs, off, n)

def get(xs: List<&2, U32>, i: Nat) -> U32:
  B.get(xs, i)

def eq(xs: List<&2, U32>, ys: List<&2, U32>) -> Bool:
  B.eq(xs, ys)

def xor(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  B.xor(xs, ys)

def zeros(n: Nat) -> List<&2, U32>:
  B.zeros(n)

def repeat_byte(b: U32, n: Nat) -> List<&2, U32>:
  B.repeat_byte(b, n)

def u32_be(+n: U32) -> List<&2, U32>:
  B.u32_be(n)

def be32(+xs: List<&2, U32>) -> U32:
  B.be32(xs)

def u32_le(+n: U32) -> List<&2, U32>:
  B.u32_le(n)

def le32(+xs: List<&2, U32>) -> U32:
  B.le32(xs)

# Text and encodings
# ------------------

def ascii_bytes(+s: String) -> List<&2, U32>:
  B.ascii_bytes(s)

def utf8_bytes(s: String) -> List<&2, U32>:
  B.utf8_bytes(s)

def text_of_bytes(bs: List<&2, U32>) -> String:
  B.text_of_bytes(bs)

def hex(xs: List<&2, U32>) -> String:
  B.hex(xs)

def unhex(s: String) -> Maybe<&2, List<&2, U32>>:
  B.unhex(s)

def b64_encode(xs: List<&2, U32>) -> String:
  B.b64_encode(xs)

def b64url_encode(xs: List<&2, U32>) -> String:
  B.b64url_encode(xs)

def b64_decode(s: String) -> Maybe<&2, List<&2, U32>>:
  B.b64_decode(s)

# Hashes and MACs
# ---------------

def sha1(bs: List<&2, U32>) -> List<&2, U32>:
  S1.hash(bs)

def hmac_sha1(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  S1.hmac(key, msg)

def sha256(bs: List<&2, U32>) -> List<&2, U32>:
  S256.hash(bs)

def sha224(bs: List<&2, U32>) -> List<&2, U32>:
  S256.sha224(bs)

def sha512(bs: List<&2, U32>) -> List<&2, U32>:
  S512.sha512(bs)

def sha384(bs: List<&2, U32>) -> List<&2, U32>:
  S512.sha384(bs)

def sha512_224(bs: List<&2, U32>) -> List<&2, U32>:
  S512.sha512_224(bs)

def sha512_256(bs: List<&2, U32>) -> List<&2, U32>:
  S512.sha512_256(bs)

def hmac_sha512(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  S512.hmac(key, msg)

def hkdf_sha256(salt: List<&2, U32>, ikm: List<&2, U32>, info: List<&2, U32>, l: Nat) -> List<&2, U32>:
  KDF.hkdf_sha256(salt, ikm, info, l)

def hkdf_sha1(salt: List<&2, U32>, ikm: List<&2, U32>, info: List<&2, U32>, l: Nat) -> List<&2, U32>:
  KDF.hkdf_sha1(salt, ikm, info, l)

def pbkdf2_sha256(password: List<&2, U32>, salt: List<&2, U32>, count: Nat, dklen: Nat) -> List<&2, U32>:
  KDF.pbkdf2_sha256(password, salt, count, dklen)

def pbkdf2_sha1(password: List<&2, U32>, salt: List<&2, U32>, count: Nat, dklen: Nat) -> List<&2, U32>:
  KDF.pbkdf2_sha1(password, salt, count, dklen)

def hkdf_sha512(salt: List<&2, U32>, ikm: List<&2, U32>, info: List<&2, U32>, l: Nat) -> List<&2, U32>:
  KDF.hkdf_sha512(salt, ikm, info, l)

def pbkdf2_sha512(password: List<&2, U32>, salt: List<&2, U32>, count: Nat, dklen: Nat) -> List<&2, U32>:
  KDF.pbkdf2_sha512(password, salt, count, dklen)

def hmac_sha256(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  S256.hmac(key, msg)

def md5(bs: List<&2, U32>) -> List<&2, U32>:
  M5.md5(bs)

def md2(bs: List<&2, U32>) -> List<&2, U32>:
  M2.hash(bs)

def md4(bs: List<&2, U32>) -> List<&2, U32>:
  M4.hash(bs)

def hmac_md4(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  M4.hmac(key, msg)

def shamir_split(secret: U32, coeffs: List<&2, U32>, n: Nat) -> List<&2, SH.Share>:
  SH.split(secret, coeffs, n)

def shamir_combine(shares: List<&2, SH.Share>) -> U32:
  SH.combine(shares)

def merkle_leaf_hash(data: List<&2, U32>) -> List<&2, U32>:
  MK.leaf_hash(data)

def merkle_node_hash(l: List<&2, U32>, r: List<&2, U32>) -> List<&2, U32>:
  MK.node_hash(l, r)

def merkle_root(leaves: List<&2, List<&2, U32>>) -> List<&2, U32>:
  MK.root(leaves)

def merkle_verify(index: Nat, leaf: List<&2, U32>, path: List<&2, List<&2, U32>>, root: List<&2, U32>) -> Bool:
  MK.verify(index, leaf, path, root)

def hpke_setup_base_s(alg: AEAD.Alg, skE: List<&2, U32>, pkR: List<&2, U32>, info: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & HP.Ctx)>:
  HP.setup_base_s(alg, skE, pkR, info)

def hpke_setup_base_r(alg: AEAD.Alg, enc: List<&2, U32>, skR: List<&2, U32>, info: List<&2, U32>) -> Maybe<&2, HP.Ctx>:
  HP.setup_base_r(alg, enc, skR, info)

def hpke_seal(ctx: HP.Ctx, aad: List<&2, U32>, pt: List<&2, U32>) -> HP.Ctx & List<&2, U32>:
  HP.seal(ctx, aad, pt)

def hpke_open(ctx: HP.Ctx, aad: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&1, (HP.Ctx & List<&2, U32>)>:
  HP.open(ctx, aad, ct)

def hpke_export(ctx: HP.Ctx, exporter_context: List<&2, U32>, l: Nat) -> List<&2, U32>:
  HP.export(ctx, exporter_context, l)

def chacha20_block(key: List<&2, U32>, counter: U32, nonce: List<&2, U32>) -> List<&2, U32>:
  CHA.chacha20_block(key, counter, nonce)

def chacha12_block(key: List<&2, U32>, counter: U32, nonce: List<&2, U32>) -> List<&2, U32>:
  CHA.chacha12_block(key, counter, nonce)

def chacha8_block(key: List<&2, U32>, counter: U32, nonce: List<&2, U32>) -> List<&2, U32>:
  CHA.chacha8_block(key, counter, nonce)

def hchacha20(key: List<&2, U32>, nonce16: List<&2, U32>) -> List<&2, U32>:
  CHA.hchacha20(key, nonce16)

def xchacha20_block(key: List<&2, U32>, counter: Nat, nonce24: List<&2, U32>) -> List<&2, U32>:
  CHA.xchacha20_block(key, counter, nonce24)

def sm4_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SM4X.encrypt_block(key, block)

def sm4_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SM4X.decrypt_block(key, block)

def argon2d(password: List<&2, U32>, salt: List<&2, U32>, secret: List<&2, U32>, ad: List<&2, U32>, t: Nat, m: Nat, p: Nat, taglen: Nat) -> List<&2, U32>:
  A2.argon2d(password, salt, secret, ad, t, m, p, taglen)

def argon2i(password: List<&2, U32>, salt: List<&2, U32>, secret: List<&2, U32>, ad: List<&2, U32>, t: Nat, m: Nat, p: Nat, taglen: Nat) -> List<&2, U32>:
  A2.argon2i(password, salt, secret, ad, t, m, p, taglen)

def argon2id(password: List<&2, U32>, salt: List<&2, U32>, secret: List<&2, U32>, ad: List<&2, U32>, t: Nat, m: Nat, p: Nat, taglen: Nat) -> List<&2, U32>:
  A2.argon2id(password, salt, secret, ad, t, m, p, taglen)

def bcrypt_hash(password: List<&2, U32>, salt: List<&2, U32>, cost: Nat) -> List<&2, U32> & String:
  BC.bcrypt_hash(password, salt, cost)

def bcrypt_string(password: List<&2, U32>, salt: List<&2, U32>, cost: Nat) -> String:
  BC.bcrypt_string(password, salt, cost)

def bcrypt_pbkdf(password: List<&2, U32>, salt: List<&2, U32>, rounds: Nat, dklen: Nat) -> List<&2, U32>:
  BC.bcrypt_pbkdf(password, salt, rounds, dklen)

def aes_kw(key: List<&2, U32>, pt: List<&2, U32>) -> List<&2, U32>:
  AM.aes_kw(key, pt)

def aes_kw_unwrap(key: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  AM.aes_kw_unwrap(key, ct)

def aes_kwp(key: List<&2, U32>, pt: List<&2, U32>) -> List<&2, U32>:
  AM.aes_kwp(key, pt)

def aes_kwp_unwrap(key: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  AM.aes_kwp_unwrap(key, ct)

def aes_xts_encrypt(key: List<&2, U32>, tweak: List<&2, U32>, data: List<&2, U32>) -> List<&2, U32>:
  AM.aes_xts_encrypt(key, tweak, data)

def aes_xts_decrypt(key: List<&2, U32>, tweak: List<&2, U32>, data: List<&2, U32>) -> List<&2, U32>:
  AM.aes_xts_decrypt(key, tweak, data)

def aes_gcm_siv_seal(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, pt: List<&2, U32>) -> List<&2, U32>:
  AM.aes_gcm_siv_seal(key, nonce, ad, pt)

def aes_gcm_siv_open(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  AM.aes_gcm_siv_open(key, nonce, ad, ct)

def aes_ocb_seal(key: List<&2, U32>, nonce: List<&2, U32>, a: List<&2, U32>, p: List<&2, U32>) -> List<&2, U32>:
  AM.aes_ocb_seal(key, nonce, a, p)

def aes_ocb_open(key: List<&2, U32>, nonce: List<&2, U32>, a: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  AM.aes_ocb_open(key, nonce, a, ct)

def aes_siv_seal(key: List<&2, U32>, ads: List<&2, List<&2, U32>>, pt: List<&2, U32>) -> List<&2, U32>:
  AM.aes_siv_seal(key, ads, pt)

def aes_siv_open(key: List<&2, U32>, ads: List<&2, List<&2, U32>>, z: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  AM.aes_siv_open(key, ads, z)

def whirlpool(bs: List<&2, U32>) -> List<&2, U32>:
  WP.hash(bs)

def streebog256(bs: List<&2, U32>) -> List<&2, U32>:
  STB.streebog256(bs)

def streebog512(bs: List<&2, U32>) -> List<&2, U32>:
  STB.streebog512(bs)

def groestl256(bs: List<&2, U32>) -> List<&2, U32>:
  GR.hash256(bs)

def groestl512(bs: List<&2, U32>) -> List<&2, U32>:
  GR.hash512(bs)

def skein256(bs: List<&2, U32>) -> List<&2, U32>:
  SK.skein256(bs)

def skein512(bs: List<&2, U32>) -> List<&2, U32>:
  SK.skein512(bs)

def camellia_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  CAM.encrypt_block(key, block)

def camellia_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  CAM.decrypt_block(key, block)

def aria_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  ARIA.encrypt_block(key, block)

def aria_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  ARIA.decrypt_block(key, block)

def twofish_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  TF.encrypt_block(key, block)

def twofish_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  TF.decrypt_block(key, block)

def serpent_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SP.encrypt_block(key, block)

def serpent_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SP.decrypt_block(key, block)

def cast5_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  C5.encrypt_block(key, block)

def cast5_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  C5.decrypt_block(key, block)

def idea_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  ID.encrypt_block(key, block)

def idea_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  ID.decrypt_block(key, block)

def secp256k1_ecdsa_sign(d: List<&2, U32>, msg: List<&2, U32>) -> Maybe<&2, SC.Sig>:
  SC.ecdsa_sign(d, msg)

def secp256k1_ecdsa_verify(q: List<&2, U32>, msg: List<&2, U32>, r: List<&2, U32>, s: List<&2, U32>) -> Bool:
  SC.ecdsa_verify(q, msg, r, s)

def secp256k1_schnorr_sign(d: List<&2, U32>, msg: List<&2, U32>, aux: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  SC.schnorr_sign(d, msg, aux)

def secp256k1_schnorr_verify(px: List<&2, U32>, msg: List<&2, U32>, sig: List<&2, U32>) -> Bool:
  SC.schnorr_verify(px, msg, sig)

def secp256k1_lift_x(px: List<&2, U32>) -> Maybe<&2, SC.Aff>:
  SC.lift_x(px)

def secp256k1_encode(p: SC.Aff) -> List<&2, U32>:
  SC.encode(p)

def p384_public_key(d: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  P384X.public_key(d)

def p384_ecdh(d: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  P384X.ecdh(d, peer)

def p384_sign(d: List<&2, U32>, msg: List<&2, U32>, k: List<&2, U32>) -> Maybe<&2, P384X.Sig>:
  P384X.sign(d, msg, k)

def p384_verify(q: List<&2, U32>, msg: List<&2, U32>, r: List<&2, U32>, s: List<&2, U32>) -> Bool:
  P384X.verify(q, msg, r, s)

def p521_public_key(d: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  P521X.public_key(d)

def p521_ecdh(d: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  P521X.ecdh(d, peer)

def p521_sign(d: List<&2, U32>, msg: List<&2, U32>, k: List<&2, U32>) -> Maybe<&2, P521X.Sig>:
  P521X.sign(d, msg, k)

def p521_verify(q: List<&2, U32>, msg: List<&2, U32>, r: List<&2, U32>, s: List<&2, U32>) -> Bool:
  P521X.verify(q, msg, r, s)

def x448_public(k: List<&2, U32>) -> List<&2, U32>:
  X448X.public(k)

def x448_shared(k: List<&2, U32>, peer: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  X448X.shared(k, peer)

def ed448_public(seed: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  E448.public(seed)

def ed448_sign(seed: List<&2, U32>, msg: List<&2, U32>, ctx: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  E448.sign(seed, msg, ctx)

def ed448_verify(pub: List<&2, U32>, msg: List<&2, U32>, sig: List<&2, U32>, ctx: List<&2, U32>) -> Bool:
  E448.verify(pub, msg, sig, ctx)

def mlkem512() -> MLK.Params:
  MLK.ML_KEM_512()

def mlkem768() -> MLK.Params:
  MLK.ML_KEM_768()

def mlkem1024() -> MLK.Params:
  MLK.ML_KEM_1024()

def mlkem_keygen(p: MLK.Params, d: List<&2, U32>, z: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  MLK.keygen(p, d, z)

def mlkem_encaps(p: MLK.Params, ek: List<&2, U32>, m: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  MLK.encaps(p, ek, m)

def mlkem_decaps(p: MLK.Params, dk: List<&2, U32>, c: List<&2, U32>) -> List<&2, U32>:
  MLK.decaps(p, dk, c)

def magma_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  MG.encrypt_block(key, block)

def magma_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  MG.decrypt_block(key, block)

def kuznyechik_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  KZ.encrypt_block(key, block)

def kuznyechik_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  KZ.decrypt_block(key, block)

def rc4(key: List<&2, U32>, data: List<&2, U32>) -> List<&2, U32>:
  RC4.crypt(key, data)

def rc4_keystream(key: List<&2, U32>, n: Nat) -> List<&2, U32>:
  RC4.keystream(key, n)

def present_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  PR.encrypt_block(key, block)

def present_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  PR.decrypt_block(key, block)

def gimli_permute(st: List<&2, U32>) -> List<&2, U32>:
  GM.gimli(st)

def gimli_hash(msg: List<&2, U32>) -> List<&2, U32>:
  GM.hash(msg)

def gimli_aead_encrypt(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, msg: List<&2, U32>) -> GM.Sealed:
  GM.aead_encrypt(key, nonce, ad, msg)

def gimli_aead_decrypt(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  GM.aead_decrypt(key, nonce, ad, ct)

def xoodyak_permute(st: List<&2, U32>) -> List<&2, U32>:
  XD.xoodoo(st)

def xoodyak_hash(msg: List<&2, U32>) -> List<&2, U32>:
  XD.hash(msg)

def xoodyak_aead_encrypt(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, msg: List<&2, U32>) -> XD.Sealed:
  XD.aead_encrypt(key, nonce, ad, msg)

def xoodyak_aead_decrypt(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  XD.aead_decrypt(key, nonce, ad, ct)

def des_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  DES.encrypt_block(key, block)

def des_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  DES.decrypt_block(key, block)

def triple_des_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  DES.triple_encrypt_block(key, block)

def triple_des_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  DES.triple_decrypt_block(key, block)

def hsalsa20(key: List<&2, U32>, in16: List<&2, U32>) -> List<&2, U32>:
  XS.hsalsa20(key, in16)

def xsalsa20(key: List<&2, U32>, nonce24: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  XS.xsalsa20(key, nonce24, msg)

def xsalsa20_keystream(key: List<&2, U32>, nonce24: List<&2, U32>, nblocks: Nat) -> List<&2, U32>:
  XS.xsalsa20_keystream(key, nonce24, nblocks)

def poly1305_aes(key: List<&2, U32>, nonce: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  PA.tag(key, nonce, msg)

def speck64_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SPK.encrypt64_128(key, block)

def speck64_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SPK.decrypt64_128(key, block)

def speck128_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SPK.encrypt128_128(key, block)

def speck128_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SPK.decrypt128_128(key, block)

def simon64_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SMN.encrypt64_128(key, block)

def simon64_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SMN.decrypt64_128(key, block)

def simon128_encrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SMN.encrypt128_128(key, block)

def simon128_decrypt(key: List<&2, U32>, block: List<&2, U32>) -> List<&2, U32>:
  SMN.decrypt128_128(key, block)

def rabbit_crypt(key: List<&2, U32>, iv: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  RB.crypt(key, iv, msg)

def rabbit_keystream(key: List<&2, U32>, iv: List<&2, U32>, blocks: Nat) -> List<&2, U32>:
  RB.keystream(key, iv, blocks)

def hc128_crypt(key: List<&2, U32>, iv: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  HC.crypt(key, iv, msg)

def hc128_keystream(key: List<&2, U32>, iv: List<&2, U32>, n: Nat) -> List<&2, U32>:
  HC.keystream(key, iv, n)

def ascon_hash256(msg: List<&2, U32>) -> List<&2, U32>:
  AS.hash256(msg)

def ascon_aead_encrypt(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  AS.aead_encrypt(key, nonce, ad, msg)

def ascon_aead_decrypt(key: List<&2, U32>, nonce: List<&2, U32>, ad: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  AS.aead_decrypt(key, nonce, ad, ct)

def hmac_md5(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  M5.hmac(key, msg)

def blake3(bs: List<&2, U32>) -> List<&2, U32>:
  H3.hash(bs)

def blake2s(bs: List<&2, U32>) -> List<&2, U32>:
  H2.blake2s_256(bs)

def blake2b(bs: List<&2, U32>) -> List<&2, U32>:
  H2.blake2b_512(bs)

def blake2s_keyed(key: List<&2, U32>, msg: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  H2.blake2s_keyed(key, msg, out_len)

def blake2b_keyed(key: List<&2, U32>, msg: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  H2.blake2b_keyed(key, msg, out_len)

def sm3(bs: List<&2, U32>) -> List<&2, U32>:
  SM3.hash(bs)

def salsa20_8(block: List<&2, U32>) -> List<&2, U32>:
  SAL.salsa20_8(block)

def salsa20_20(block: List<&2, U32>) -> List<&2, U32>:
  SAL.salsa20_20(block)

def salsa20(key: List<&2, U32>, nonce: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  SAL.salsa20(key, nonce, msg)

def scrypt(password: List<&2, U32>, salt: List<&2, U32>, n: Nat, r: Nat, p: Nat, dklen: Nat) -> List<&2, U32>:
  SCR.scrypt(password, salt, n, r, p, dklen)

def blake3_xof(bs: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  H3.hash_xof(bs, out_len)

def blake3_keyed(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  H3.keyed_hash(key, msg)

def blake3_derive_key(context: String, material: String) -> List<&2, U32>:
  H3.derive_key(context, material)

def sha3_224(bs: List<&2, U32>) -> List<&2, U32>:
  S3.sha3_224(bs)

def sha3_256(bs: List<&2, U32>) -> List<&2, U32>:
  S3.sha3_256(bs)

def sha3_384(bs: List<&2, U32>) -> List<&2, U32>:
  S3.sha3_384(bs)

def sha3_512(bs: List<&2, U32>) -> List<&2, U32>:
  S3.sha3_512(bs)

def shake128(bs: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  S3.shake128(bs, out_len)

def shake256(bs: List<&2, U32>, out_len: Nat) -> List<&2, U32>:
  S3.shake256(bs, out_len)

def keccak256(bs: List<&2, U32>) -> List<&2, U32>:
  S3.keccak256(bs)

def cshake128(msg: List<&2, U32>, out_len: Nat, n_name: String, s_custom: String) -> List<&2, U32>:
  S3.cshake128(msg, out_len, n_name, s_custom)

def cshake256(msg: List<&2, U32>, out_len: Nat, n_name: String, s_custom: String) -> List<&2, U32>:
  S3.cshake256(msg, out_len, n_name, s_custom)

def kmac128(key: List<&2, U32>, msg: List<&2, U32>, l_bits: Nat, s_custom: String) -> List<&2, U32>:
  S3.kmac128(key, msg, l_bits, s_custom)

def kmac256(key: List<&2, U32>, msg: List<&2, U32>, l_bits: Nat, s_custom: String) -> List<&2, U32>:
  S3.kmac256(key, msg, l_bits, s_custom)

def ripemd160(bs: List<&2, U32>) -> List<&2, U32>:
  R160.hash(bs)
