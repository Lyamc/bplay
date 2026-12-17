# Hpke: HPKE (RFC 9180) in base mode, over DHKEM(X25519, HKDF-SHA256)
# (id 0x0020), HKDF-SHA256 (id 0x0001) and the bend-tls AEADs
# (AES-128-GCM 0x0001, AES-256-GCM 0x0002, ChaCha20-Poly1305 0x0003).
#
#   import ../bcrypto_hpke/Hpke.bend as Hpke
#   m          = Hpke.setup_base_s(Aead.Aes128Gcm{}, skE, pkR, info)  # Maybe{(enc, ctx)}
#   ctx        = Hpke.setup_base_r(Aead.Aes128Gcm{}, enc, skR, info)  # Maybe{Ctx}
#   (ctx, ct)  = Hpke.seal(ctx, aad, pt)
#   (ctx, pt)  = Hpke.open(ctx, aad, ct)      # Maybe: None on any mismatch
#   exported   = Hpke.export(ctx, exporter_context, 32n)
#
# Everything is deterministic: setup_base_s takes the ephemeral secret skE
# (the caller generates it; RFC 9180's GenerateKeyPair is the only random
# part of Encap), so the RFC's test vectors can be run as they are.
#
# The pieces are the ones the RFC names: LabeledExtract/LabeledExpand over
# the KEM and HPKE suite ids, ExtractAndExpand for DHKEM, the KeySchedule
# for base mode, then Seal/Open/Export on the context. X25519, the AEADs
# and HKDF are not reimplemented here: they are bend-tls's and
# bcrypto_kdf's. Byte strings are bcrypto_bytes' List<&2, U32>.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_kdf/Kdf.bend as K
import ../../../networking/bend-tls/src/x25519/x25519.bend as X
import ../../../networking/bend-tls/src/aead/aead.bend as Aead

# Identifiers (RFC 9180 section 7.1)
# ---------------------------------

def kem_id() -> U32:
  32

def kdf_id() -> U32:
  1

def aead_id(+alg: Aead.Alg) -> U32:
  match alg:
    case Aead.Aes128Gcm{}:
      1
    case Aead.Aes256Gcm{}:
      2
    case Aead.ChaCha20Poly1305{}:
      3

# KEM suite_id = concat("KEM", I2OSP(kem_id, 2)) (section 4.1)
def kem_suite_id() -> List<&2, U32>:
  B.append(B.ascii_bytes("KEM"), B.u16_be(kem_id()))

# HPKE suite_id = concat("HPKE", I2OSP(kem_id, 2), I2OSP(kdf_id, 2),
# I2OSP(aead_id, 2)) (section 5.1)
def hpke_suite_id(alg: Aead.Alg) -> List<&2, U32>:
  B.concat([B.ascii_bytes("HPKE"), B.u16_be(kem_id()), B.u16_be(kdf_id()), B.u16_be(aead_id(alg))])

# LabeledExtract / LabeledExpand (section 4)
# -----------------------------------------

def labeled_extract(suite_id: List<&2, U32>, +salt: List<&2, U32>, label: String, +ikm: List<&2, U32>) -> List<&2, U32>:
  +labeled_ikm = B.concat([B.ascii_bytes("HPKE-v1"), suite_id, B.ascii_bytes(label), ikm])
  K.hkdf_extract(K.Sha256{}, salt, labeled_ikm)

def labeled_expand(suite_id: List<&2, U32>, +prk: List<&2, U32>, label: String, info: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  +len = U32.from_nat(l)
  +labeled_info = B.concat([B.u16_be(len), B.ascii_bytes("HPKE-v1"), suite_id, B.ascii_bytes(label), info])
  K.hkdf_expand(K.Sha256{}, prk, labeled_info, l)

# DHKEM(X25519, HKDF-SHA256) (section 4.1)
# ---------------------------------------
# Nsecret = Nenc = Npk = Nsk = 32.

def extract_and_expand(+dh: List<&2, U32>, +kem_context: List<&2, U32>) -> List<&2, U32>:
  +eae_prk = labeled_extract(kem_suite_id(), Nil{}, "eae_prk", dh)
  labeled_expand(kem_suite_id(), eae_prk, "shared_secret", kem_context, 32n)

# Encap's DH and Enc: Some{(enc, shared_secret)}, or None when the X25519
# secret is all zero.
def encap.dh(dh: Maybe<&2, List<&2, U32>>, +enc: List<&2, U32>, +pkR: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & List<&2, U32>)>:
  match dh:
    case None{}:
      None{}
    case Some{+d}:
      Some{(enc, extract_and_expand(d, B.append(enc, pkR)))}

def encap(+skE: List<&2, U32>, +pkR: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & List<&2, U32>)>:
  encap.dh(X.shared(skE, pkR), X.public(skE), pkR)

def decap.dh(dh: Maybe<&2, List<&2, U32>>, +enc: List<&2, U32>, +pkR: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match dh:
    case None{}:
      None{}
    case Some{+d}:
      Some{extract_and_expand(d, B.append(enc, pkR))}

def decap(+enc: List<&2, U32>, +skR: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  decap.dh(X.shared(skR, enc), enc, X.public(skR))

# DeriveKeyPair(ikm) (section 7.1.3): the deterministic key generation of
# the KEM. For X25519 there is no "candidate" loop (that is the Weierstrass
# KEMs' rejection sampling); the private key is LabeledExpand(dkp_prk, "sk").
def derive_key_pair(+ikm: List<&2, U32>) -> List<&2, U32>:
  +dkp_prk = labeled_extract(kem_suite_id(), Nil{}, "dkp_prk", ikm)
  labeled_expand(kem_suite_id(), dkp_prk, "sk", Nil{}, 32n)

# The context: what KeySchedule returns, and what Seal/Open update
# ----------------------------------------------------------------

type Ctx is Data:
  Ctx{
    alg: Aead.Alg,
    key: List<&2, U32>,
    base_nonce: List<&2, U32>,
    seq: Nat,
    exporter_secret: List<&2, U32>
  }

# Key schedule (section 5.1), base mode
# -------------------------------------
# mode = 0; psk = psk_id = the empty string.

def mode_base() -> List<&2, U32>:
  [0]

def key_schedule(+alg: Aead.Alg, +shared_secret: List<&2, U32>, +info: List<&2, U32>, +psk: List<&2, U32>, +psk_id: List<&2, U32>) -> Ctx:
  +suite_id = hpke_suite_id(alg)
  +psk_id_hash = labeled_extract(suite_id, Nil{}, "psk_id_hash", psk_id)
  +info_hash = labeled_extract(suite_id, Nil{}, "info_hash", info)
  +key_schedule_context = B.concat([mode_base(), psk_id_hash, info_hash])
  +secret = labeled_extract(suite_id, shared_secret, "secret", psk)
  +nk = Aead.key_len(alg)
  +nn = Aead.nonce_len(alg)
  Ctx{
    alg,
    labeled_expand(suite_id, secret, "key", key_schedule_context, nk),
    labeled_expand(suite_id, secret, "base_nonce", key_schedule_context, nn),
    0n,
    labeled_expand(suite_id, secret, "exp", key_schedule_context, 32n)
  }

# Setup (section 5.1.1)
# ---------------------

def base_s.enc(m: Maybe<&1, (List<&2, U32> & List<&2, U32>)>, +alg: Aead.Alg, +info: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & Ctx)>:
  match m:
    case None{}:
      None{}
    case Some{(enc, ss)}:
      Some{(enc, key_schedule(alg, ss, info, Nil{}, Nil{}))}

# Sender: Some{(enc, context)}; skE is the ephemeral secret.
def setup_base_s(alg: Aead.Alg, +skE: List<&2, U32>, +pkR: List<&2, U32>, +info: List<&2, U32>) -> Maybe<&1, (List<&2, U32> & Ctx)>:
  base_s.enc(encap(skE, pkR), alg, info)

def base_r.dec(m: Maybe<&2, List<&2, U32>>, +alg: Aead.Alg, +info: List<&2, U32>) -> Maybe<&2, Ctx>:
  match m:
    case None{}:
      None{}
    case Some{ss}:
      Some{key_schedule(alg, ss, info, Nil{}, Nil{})}

# Receiver: Some{context}, or None when enc is not a valid X25519 point.
def setup_base_r(alg: Aead.Alg, +enc: List<&2, U32>, +skR: List<&2, U32>, +info: List<&2, U32>) -> Maybe<&2, Ctx>:
  base_r.dec(decap(enc, skR), alg, info)

# Seal / Open / Export (section 5.2)
# ----------------------------------

# nonce = base_nonce XOR I2OSP(seq, Nn)
def nonce_of(alg: Aead.Alg, base_nonce: List<&2, U32>, seq: Nat) -> List<&2, U32>:
  +nn = Aead.nonce_len(alg)
  B.xor(base_nonce, B.append(B.zeros(Nat.sub(nn, 8n)), B.u64_be(seq)))

# ct = Seal(key, nonce, aad, pt); the context's sequence number advances.
def seal(+ctx: Ctx, aad: List<&2, U32>, pt: List<&2, U32>) -> (Ctx & List<&2, U32>):
  match ctx:
    case Ctx{+alg, +key, +base_nonce, +seq, +exporter_secret}:
      +nonce = nonce_of(alg, base_nonce, seq)
      +ct = Aead.seal(alg, key, nonce, aad, pt)
      (Ctx{alg, key, base_nonce, Nat.add(seq, 1n), exporter_secret}, ct)

def opened(m: Maybe<&2, List<&2, U32>>, +alg: Aead.Alg, +key: List<&2, U32>, +base_nonce: List<&2, U32>, +seq: Nat, +exporter_secret: List<&2, U32>) -> Maybe<&1, (Ctx & List<&2, U32>)>:
  match m:
    case None{}:
      None{}
    case Some{pt}:
      Some{(Ctx{alg, key, base_nonce, Nat.add(seq, 1n), exporter_secret}, pt)}

# Some{(context, pt)} when the tag matches; None otherwise.
def open(+ctx: Ctx, aad: List<&2, U32>, ct: List<&2, U32>) -> Maybe<&1, (Ctx & List<&2, U32>)>:
  match ctx:
    case Ctx{+alg, +key, +base_nonce, +seq, +exporter_secret}:
      +nonce = nonce_of(alg, base_nonce, seq)
      opened(Aead.open(alg, key, nonce, aad, ct), alg, key, base_nonce, seq, exporter_secret)

# Export(exporter_context, L) = LabeledExpand(exporter_secret, "sec",
# exporter_context, L)
def export(+ctx: Ctx, exporter_context: List<&2, U32>, +l: Nat) -> List<&2, U32>:
  match ctx:
    case Ctx{+alg, _, _, _, +exporter_secret}:
      labeled_expand(hpke_suite_id(alg), exporter_secret, "sec", exporter_context, l)
