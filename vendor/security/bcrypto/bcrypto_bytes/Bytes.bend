# Bytes: the one byte-string contract for every bcrypto project.
#
# A byte string is Base's List<&2, U32> with every limb below 256, most
# significant byte FIRST (big-endian), the same convention as bend-tls.
# Algorithm modules import THIS file and never carry their own copy of these
# helpers. Everything here is pure and total (there is no foreign code).
import Base

def Bytes() -> Data:
  List<&2, U32>

# Length and slicing
# ------------------

def length(xs: List<&2, U32>) -> Nat:
  List.length(&2, U32, xs)

def append(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  List.append(&2, U32, xs, ys)

def take(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  List.take(&2, U32, xs, n)

def drop(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  List.drop(&2, U32, xs, n)

def slice(xs: List<&2, U32>, off: Nat, n: Nat) -> List<&2, U32>:
  take(drop(xs, off), n)

def split_at(+xs: List<&2, U32>, +n: Nat) -> List<&2, U32> & List<&2, U32>:
  (take(xs, n), drop(xs, n))

def get(xs: List<&2, U32>, i: Nat) -> U32:
  Maybe.default(&2, U32, List.get(&2, U32, xs, i), 0)

# Replace the element at index i (no-op if i is past the end).
def set.go(xs: List<&2, U32>, i: Nat, v: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      match i:
        case 0n:
          append(List.reverse(&2, U32, acc), v <> t)
        case 1n+p:
          set.go(t, p, v, h <> acc)

def set(xs: List<&2, U32>, i: Nat, v: U32) -> List<&2, U32>:
  set.go(xs, i, v, Nil{})

def eq.go(xs: List<&2, U32>, ys: List<&2, U32>, same: Bool) -> Bool:
  match xs ys:
    case Nil{} Nil{}:
      same
    case Nil{} Con{_, _}:
      False{}
    case Con{_, _} Nil{}:
      False{}
    case Con{h, t} Con{h2, t2}:
      eq.go(t, t2, Bool.and(same, U32.is_eq(h, h2)))

def eq(xs: List<&2, U32>, ys: List<&2, U32>) -> Bool:
  eq.go(xs, ys, True{})

def is_empty(xs: List<&2, U32>) -> Bool:
  List.is_empty(&2, U32, xs)

def concat(xss: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match xss:
    case Nil{}:
      Nil{}
    case Con{h, t}:
      append(h, concat(t))

# Big-endian readers (read from the front; missing bytes read as zero)
# ------------------------------------------------------------------

def be16(+xs: List<&2, U32>) -> U32:
  U32.or(U32.shln(get(xs, 0n), 8n), get(xs, 1n))

def be32(+xs: List<&2, U32>) -> U32:
  U32.or(U32.shln(get(xs, 0n), 24n),
    U32.or(U32.shln(get(xs, 1n), 16n),
      U32.or(U32.shln(get(xs, 2n), 8n), get(xs, 3n))))

def be64.fold(xs: List<&2, U32>, acc: Nat) -> Nat:
  match xs:
    case Nil{}:
      acc
    case Con{h, t}:
      be64.fold(t, Nat.add(Nat.mul(acc, 256n), U32.to_nat(h)))

def be64(xs: List<&2, U32>) -> Nat:
  be64.fold(take(xs, 8n), 0n)

def u32be_at(xs: List<&2, U32>, i: Nat) -> U32:
  be32(drop(xs, i))

# Big-endian writers
# ------------------

def u16_be(+n: U32) -> List<&2, U32>:
  [U32.and(U32.shrn(n, 8n), 255), U32.and(n, 255)]

def u32_be(+n: U32) -> List<&2, U32>:
  [U32.and(U32.shrn(n, 24n), 255), U32.and(U32.shrn(n, 16n), 255),
   U32.and(U32.shrn(n, 8n), 255), U32.and(n, 255)]

def u64_be.go(i: Nat, +n: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match i:
    case 0n:
      acc
    case 1n+p:
      u64_be.go(p, Nat.div(n, 256n), U32.from_nat(Nat.mod(n, 256n)) <> acc)

def u64_be(n: Nat) -> List<&2, U32>:
  u64_be.go(8n, n, Nil{})

# Little-endian readers/writers
# ----------------------------

def le32(+xs: List<&2, U32>) -> U32:
  U32.or(get(xs, 0n),
    U32.or(U32.shln(get(xs, 1n), 8n),
      U32.or(U32.shln(get(xs, 2n), 16n), U32.shln(get(xs, 3n), 24n))))

def u32le_at(+xs: List<&2, U32>, +i: Nat) -> U32:
  le32(drop(xs, i))

def u32_le(+n: U32) -> List<&2, U32>:
  [U32.and(n, 255), U32.and(U32.shrn(n, 8n), 255),
   U32.and(U32.shrn(n, 16n), 255), U32.and(U32.shrn(n, 24n), 255)]

# Serialize 32-bit words little-endian.
def words_to_bytes.go(ws: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match ws:
    case Nil{}:
      acc
    case Con{w, t}:
      words_to_bytes.go(t, append(acc, u32_le(w)))

def words_to_bytes(ws: List<&2, U32>) -> List<&2, U32>:
  words_to_bytes.go(ws, Nil{})

# Constant builders
# -----------------

def zeros(n: Nat) -> List<&2, U32>:
  List.replicate(U32, n, 0)

def repeat_byte(b: U32, n: Nat) -> List<&2, U32>:
  List.replicate(U32, n, b)

# 32-bit rotations (shared by SHA-1, SHA-256 and MD5)
# ---------------------------------------------------

def rotl(+x: U32, +n: Nat) -> U32:
  U32.or(U32.shln(x, n), U32.shrn(x, Nat.sub(32n, n)))

def rotr(+x: U32, +n: Nat) -> U32:
  U32.or(U32.shrn(x, n), U32.shln(x, Nat.sub(32n, n)))

# Merkle-Damgard framing for 64-byte blocks
# -----------------------------------------
# pad_md writes the bit length little-endian (MD5); pad_sha writes it
# big-endian (SHA-1, SHA-256). blocks splits a padded message into 64-byte
# blocks, each in order.

def u64_le.go(i: Nat, +n: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match i:
    case 0n:
      acc
    case 1n+p:
      u64_le.go(p, Nat.div(n, 256n), U32.from_nat(Nat.mod(n, 256n)) <> acc)

def u64_le(n: Nat) -> List<&2, U32>:
  List.reverse(&2, U32, u64_le.go(8n, n, Nil{}))

def pad_md(+bs: List<&2, U32>) -> List<&2, U32>:
  +n = length(bs)
  +k = Nat.mod(Nat.sub(119n, Nat.mod(n, 64n)), 64n)
  +bits = Nat.mul(n, 8n)
  append(append(append(bs, [128]), zeros(k)), u64_le(bits))

def pad_sha(+bs: List<&2, U32>) -> List<&2, U32>:
  +n = length(bs)
  +k = Nat.mod(Nat.sub(119n, Nat.mod(n, 64n)), 64n)
  append(append(append(bs, [128]), zeros(k)), u64_be(Nat.mul(n, 8n)))

def blocks_go(bs: List<&2, U32>, cur: List<&2, U32>, n: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match bs:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, acc)
    case b <> t:
      match n:
        case 63n:
          blocks_go(t, Nil{}, 0n, List.reverse(&2, U32, b <> cur) <> acc)
        case _:
          blocks_go(t, b <> cur, Nat.add(1n, n), acc)

def blocks(bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  blocks_go(bs, Nil{}, 0n, Nil{})

# Pointwise XOR (length of the shorter input)
# -------------------------------------------

def xor.go(xs: List<&2, U32>, ys: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs ys:
    case Nil{} _:
      List.reverse(&2, U32, acc)
    case _ Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t} Con{h2, t2}:
      xor.go(t, t2, U32.xor(h, h2) <> acc)

def xor(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  xor.go(xs, ys, Nil{})

# Hex (lowercase)
# ---------------

def hex_digit(+n: U32) -> Char:
  Bool.pick(Char, U32.is_lt(n, 10), Char.from_u32(U32.add(n, 48)), Char.from_u32(U32.add(n, 87)))

def hex.go(+xs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match xs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case Con{h, t}:
      hex.go(t, hex_digit(U32.and(h, 15)) <> hex_digit(U32.shrn(h, 4n)) <> acc)

def hex(xs: List<&2, U32>) -> String:
  hex.go(xs, Nil{})

def unhex_char(c: Char) -> Maybe<&2, U32>:
  +x = Char.to_u32(c)
  Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57)), Some{U32.sub(x, 48)},
    Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(x, 97), U32.is_le(x, 102)), Some{U32.sub(x, 87)},
      Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(x, 65), U32.is_le(x, 70)), Some{U32.sub(x, 55)}, None{})))

def unhex.go(s: String, acc: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match s:
    case SNil{}:
      Some{List.reverse(&2, U32, acc)}
    case SCon{h, t}:
      match t:
        case SNil{}:
          None{}
        case SCon{h2, t2}:
          do Maybe<&2, List<&2, U32>>:
            a : U32 <- unhex_char(h)
            b : U32 <- unhex_char(h2)
            r : List<&2, U32> <- unhex.go(t2, U32.or(U32.shln(a, 4n), b) <> acc)
            return r

def unhex(s: String) -> Maybe<&2, List<&2, U32>>:
  unhex.go(s, Nil{})

# Text <-> bytes
# --------------
# ascii_bytes keeps the low byte of each Char (the historical behaviour of the
# bnet/bdb helpers); utf8_bytes is the correct encoding for general text.

def ascii.go(cs: List<&2, Char>, acc: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      ascii.go(t, U32.and(Char.to_u32(h), 255) <> acc)

def ascii_bytes(+s: String) -> List<&2, U32>:
  ascii.go(String.to_list(s), Nil{})

def text.go(bs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match bs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case Con{h, t}:
      text.go(t, Char.from_u32(U32.and(h, 255)) <> acc)

def text_of_bytes(bs: List<&2, U32>) -> String:
  text.go(bs, Nil{})

def utf8_encode_char(+x: U32) -> List<&2, U32>:
  Bool.pick(List<&2, U32>, U32.is_lt(x, 128), [x],
    Bool.pick(List<&2, U32>, U32.is_lt(x, 2048),
      [U32.or(192, U32.shrn(x, 6n)), U32.or(128, U32.and(x, 63))],
      Bool.pick(List<&2, U32>, U32.is_lt(x, 65536),
        [U32.or(224, U32.shrn(x, 12n)), U32.or(128, U32.and(U32.shrn(x, 6n), 63)), U32.or(128, U32.and(x, 63))],
        [U32.or(240, U32.shrn(x, 18n)), U32.or(128, U32.and(U32.shrn(x, 12n), 63)),
         U32.or(128, U32.and(U32.shrn(x, 6n), 63)), U32.or(128, U32.and(x, 63))])))

def utf8.go(cs: List<&2, Char>, acc: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{h, t}:
      utf8.go(t, List.append(&2, U32, List.reverse(&2, U32, utf8_encode_char(Char.to_u32(h))), acc))

def utf8_bytes(s: String) -> List<&2, U32>:
  utf8.go(String.to_list(s), Nil{})

# Base64 (standard alphabet, RFC 4648)
# ------------------------------------

def b64_char(+n: U32) -> Char:
  Bool.pick(Char, U32.is_lt(n, 26), Char.from_u32(U32.add(n, 65)),
    Bool.pick(Char, U32.is_lt(n, 52), Char.from_u32(U32.add(n, 71)),
      Bool.pick(Char, U32.is_lt(n, 62), Char.from_u32(U32.sub(n, 4)),
        Bool.pick(Char, U32.is_eq(n, 62), '+', '/'))))

def b64.go(+xs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match xs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case Con{a, t}:
      match t:
        case Nil{}:
          String.from_list(List.reverse(&2, Char,
            '=' <> '=' <> b64_char(U32.shln(U32.and(a, 3), 4n)) <> b64_char(U32.shrn(a, 2n)) <> acc))
        case Con{b, t2}:
          match t2:
            case Nil{}:
              String.from_list(List.reverse(&2, Char,
                '=' <> b64_char(U32.shln(U32.and(b, 15), 2n))
                <> b64_char(U32.or(U32.shln(U32.and(a, 3), 4n), U32.shrn(b, 4n)))
                <> b64_char(U32.shrn(a, 2n)) <> acc))
            case Con{c, t3}:
              b64.go(t3,
                b64_char(U32.and(c, 63))
                <> b64_char(U32.or(U32.shln(U32.and(b, 15), 2n), U32.shrn(c, 6n)))
                <> b64_char(U32.or(U32.shln(U32.and(a, 3), 4n), U32.shrn(b, 4n)))
                <> b64_char(U32.shrn(a, 2n)) <> acc)

def b64_encode(xs: List<&2, U32>) -> String:
  b64.go(xs, Nil{})

# Base64url (RFC 4648 §5, no padding).
def b64url_char(+n: U32) -> Char:
  Bool.pick(Char, U32.is_lt(n, 26), Char.from_u32(U32.add(n, 65)),
    Bool.pick(Char, U32.is_lt(n, 52), Char.from_u32(U32.add(n, 71)),
      Bool.pick(Char, U32.is_lt(n, 62), Char.from_u32(U32.sub(n, 4)),
        Bool.pick(Char, U32.is_eq(n, 62), '-', '_'))))

def b64url.go(+xs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match xs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case Con{a, t}:
      match t:
        case Nil{}:
          String.from_list(List.reverse(&2, Char,
            b64url_char(U32.shln(U32.and(a, 3), 4n)) <> b64url_char(U32.shrn(a, 2n)) <> acc))
        case Con{b, t2}:
          match t2:
            case Nil{}:
              String.from_list(List.reverse(&2, Char,
                b64url_char(U32.shln(U32.and(b, 15), 2n))
                <> b64url_char(U32.or(U32.shln(U32.and(a, 3), 4n), U32.shrn(b, 4n)))
                <> b64url_char(U32.shrn(a, 2n)) <> acc))
            case Con{c, t3}:
              b64url.go(t3,
                b64url_char(U32.and(c, 63))
                <> b64url_char(U32.or(U32.shln(U32.and(b, 15), 2n), U32.shrn(c, 6n)))
                <> b64url_char(U32.or(U32.shln(U32.and(a, 3), 4n), U32.shrn(b, 4n)))
                <> b64url_char(U32.shrn(a, 2n)) <> acc)

def b64url_encode(xs: List<&2, U32>) -> String:
  b64url.go(xs, Nil{})

def b64_val(c: Char) -> Maybe<&2, U32>:
  +x = Char.to_u32(c)
  Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(x, 65), U32.is_le(x, 90)), Some{U32.sub(x, 65)},
    Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(x, 97), U32.is_le(x, 122)), Some{U32.sub(x, 71)},
      Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57)), Some{U32.add(x, 4)},
        Bool.pick(Maybe<&2, U32>, U32.is_eq(x, 43), Some{62},
          Bool.pick(Maybe<&2, U32>, U32.is_eq(x, 47), Some{63}, None{})))))

def b64_decode.go(s: String, acc: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match s:
    case SNil{}:
      Some{List.reverse(&2, U32, acc)}
    case SCon{a, t}:
      match t:
        case SNil{}:
          None{}
        case SCon{b, t2}:
          match t2:
            case SNil{}:
              None{}
            case SCon{c, t3}:
              match c:
                case '=':
                  match t3:
                    case SCon{'=' SNil{}}:
                      do Maybe<&2, List<&2, U32>>:
                        +va : U32 <- b64_val(a)
                        +vb : U32 <- b64_val(b)
                        return List.reverse(&2, U32, U32.or(U32.shln(va, 2n), U32.shrn(vb, 4n)) <> acc)
                    case _:
                      None{}
                case _:
                  match t3:
                    case SNil{}:
                      None{}
                    case SCon{d, t4}:
                      match d:
                        case '=':
                          match t4:
                            case SNil{}:
                              do Maybe<&2, List<&2, U32>>:
                                +va : U32 <- b64_val(a)
                                +vb : U32 <- b64_val(b)
                                +vc : U32 <- b64_val(c)
                                return List.reverse(&2, U32,
                                  U32.or(U32.shln(U32.and(vb, 15), 4n), U32.shrn(vc, 2n))
                                  <> U32.or(U32.shln(va, 2n), U32.shrn(vb, 4n)) <> acc)
                            case _:
                              None{}
                        case _:
                          do Maybe<&2, List<&2, U32>>:
                            +va : U32 <- b64_val(a)
                            +vb : U32 <- b64_val(b)
                            +vc : U32 <- b64_val(c)
                            +vd : U32 <- b64_val(d)
                            r : List<&2, U32> <- b64_decode.go(t4,
                              U32.or(U32.shln(U32.and(vc, 3), 6n), vd)
                              <> U32.or(U32.shln(U32.and(vb, 15), 4n), U32.shrn(vc, 2n))
                              <> U32.or(U32.shln(va, 2n), U32.shrn(vb, 4n)) <> acc)
                            return r

def b64_decode(s: String) -> Maybe<&2, List<&2, U32>>:
  b64_decode.go(s, Nil{})
