# Pure-Bend ChaCha20-Poly1305 AEAD & SHA-256 encryption helpers for bdb_engine.
# Uses the formally verified bend-tls AEAD and SHA-256 implementations.
import Base
import ../../../networking/bend-tls/src/aead/aead.bend as Aead
import ../../../networking/bend-tls/src/hash/hash.bend as Hash
import ../../../networking/bend-tls/src/bytes/bytes.bend as Bytes

def str_to_bytes_go(s: String, acc: List<&2, U32>) -> List<&2, U32>:
  match s:
    case SNil{}:
      List.reverse(&2, U32, acc)
    case SCon{c, t}:
      str_to_bytes_go(t, U32.and(Char.to_u32(c), 255) <> acc)

def str_to_bytes(s: String) -> List<&2, U32>:
  str_to_bytes_go(s, Nil{})

def bytes_to_str_go(xs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match xs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case b <> t:
      bytes_to_str_go(t, Char.from_u32(U32.and(b, 255)) <> acc)

def bytes_to_str(xs: List<&2, U32>) -> String:
  bytes_to_str_go(xs, Nil{})

def nibble_char(+n: U32) -> Char:
  Bool.pick(Char, U32.is_lt(n, 10), Char.from_u32(U32.add(48, n)), Char.from_u32(U32.add(87, n)))

def bytes_to_hex_go(xs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match xs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case +b <> t:
      +hi = nibble_char(U32.and(U32.div(b, 16), 15))
      +lo = nibble_char(U32.and(b, 15))
      bytes_to_hex_go(t, lo <> (hi <> acc))

def bytes_to_hex(xs: List<&2, U32>) -> String:
  bytes_to_hex_go(xs, Nil{})

def hex_nibble(+c: Char) -> Maybe<&2, U32>:
  +x = Char.to_u32(c)
  +is_dig = Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57))
  +is_lo = Bool.and(U32.is_ge(x, 97), U32.is_le(x, 102))
  +is_hi = Bool.and(U32.is_ge(x, 65), U32.is_le(x, 70))
  Bool.pick(Maybe<&2, U32>, is_dig, Some{U32.sub(x, 48)},
    Bool.pick(Maybe<&2, U32>, is_lo, Some{U32.sub(x, 87)},
      Bool.pick(Maybe<&2, U32>, is_hi, Some{U32.sub(x, 55)}, None{})))

def hex_pair(a: Maybe<&2, U32>, b: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match a b:
    case Some{ha} Some{hb}:
      Some{U32.or(U32.mul(ha, 16), hb)}
    case _ _:
      None{}

def hex_to_bytes_go(fuel: Nat, mode: Nat, s: String, m: Maybe<&2, U32>, acc: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      None{}
    case 1n+f:
      match mode:
        case 0n:
          match s:
            case SNil{}:
              Some{List.reverse(&2, U32, acc)}
            case SCon{a, SCon{b, rest}}:
              hex_to_bytes_go(f, 1n, rest, hex_pair(hex_nibble(a), hex_nibble(b)), acc)
            case _:
              None{}
        case _:
          match m:
            case None{}:
              None{}
            case Some{byte}:
              hex_to_bytes_go(f, 0n, s, None{}, byte <> acc)

def hex_to_bytes(+s: String) -> Maybe<&2, List<&2, U32>>:
  +fuel = Nat.add(Nat.mul(String.length(s), 2n), 4n)
  hex_to_bytes_go(fuel, 0n, s, None{}, Nil{})

def sha256_bytes(m: List<&2, U32>) -> List<&2, U32>:
  Hash.hash(Hash.Sha256{}, m)

def sha256_str(s: String) -> List<&2, U32>:
  sha256_bytes(str_to_bytes(s))

def sha256_hex(s: String) -> String:
  bytes_to_hex(sha256_str(s))

# Derive 32-byte ChaCha20-Poly1305 key via SHA-256("bdb-aead-key:" || key).
def derive_key(+key: String) -> List<&2, U32>:
  sha256_str("bdb-aead-key:" ++ key)

# Derive deterministic 12-byte AEAD nonce via SHA-256("bdb-aead-nonce:" || key || ":" || plain)[0..12].
def derive_nonce(+key: String, +plain: String) -> List<&2, U32>:
  Bytes.take(sha256_str("bdb-aead-nonce:" ++ key ++ ":" ++ plain), 12n)

def bdb_aad() -> List<&2, U32>:
  str_to_bytes("bdb-aead-v1")

# Authenticated encryption: returns hex(nonce[12] || ciphertext || poly1305_tag[16]).
def enc_text(+plain: String, +key: String) -> String:
  +k = derive_key(key)
  +n = derive_nonce(key, plain)
  +sealed = Aead.seal(Aead.ChaCha20Poly1305{}, k, n, bdb_aad(), str_to_bytes(plain))
  bytes_to_hex(Bytes.append(n, sealed))

def open_to_str(m: Maybe<&2, List<&2, U32>>) -> Maybe<&2, String>:
  match m:
    case None{}:
      None{}
    case Some{bs}:
      Some{bytes_to_str(bs)}

def dec_bytes_ok(enough: Bool, +k: List<&2, U32>, +raw: List<&2, U32>) -> Maybe<&2, String>:
  match enough:
    case False{}:
      None{}
    case True{}:
      +nonce = Bytes.take(raw, 12n)
      +sealed = Bytes.drop(raw, 12n)
      open_to_str(Aead.open(Aead.ChaCha20Poly1305{}, k, nonce, bdb_aad(), sealed))

def dec_from_hex(m: Maybe<&2, List<&2, U32>>, +key: String) -> Maybe<&2, String>:
  match m:
    case None{}:
      None{}
    case Some{+raw}:
      +enough = Nat.is_ge(Bytes.length(raw), 28n)
      dec_bytes_ok(enough, derive_key(key), raw)

# Authenticated decryption: returns Some{plaintext} iff key and Poly1305 tag match, else None{}.
def dec_text_maybe(+cipher: String, +key: String) -> Maybe<&2, String>:
  dec_from_hex(hex_to_bytes(String.trim(cipher)), key)

def dec_text(+cipher: String, +key: String) -> String:
  Maybe.default(&2, String, dec_text_maybe(cipher, key), "")
