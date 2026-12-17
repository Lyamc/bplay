# bytes: the one byte type every module of bend-tls speaks, and its helpers.
#
# A byte string is Base's own List<&2, U32>, one byte per element, each
# below 256: exactly what TCP.send_bytes / TCP.recv_bytes (and the File and
# UDP byte effects) take and answer, so bytes go to and from a socket with
# no conversion. Every helper here keeps a byte list a byte list (each
# element below 256) when its inputs are; none checks it, except is_bytes.
#
#   import ../bytes/bytes.bend as Bytes      (from src/<module>/x.bend)
#
# Width: TLS and its primitives need 8-, 16-, 24-, 32- and 64-bit fields;
# Bend's widest integer is U32, so a 64-bit word is two U32s, (hi, lo).
import Base

# Bytes() is the type, spelled List<&2, U32> wherever Base needs it
def Bytes() -> Data:
  List<&2, U32>

# Length, building, slicing
# -------------------------

def length(xs: List<&2, U32>) -> Nat:
  List.length(&2, U32, xs)

def append(a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match a:
    case Nil{}:
      b
    case h <> t:
      h <> append(t, b)

def concat(xss: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match xss:
    case Nil{}:
      Nil{}
    case h <> t:
      append(h, concat(t))

def take(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  List.take(&2, U32, xs, n)

def drop(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  List.drop(&2, U32, xs, n)

# n zero bytes
def zeros(n: Nat) -> List<&2, U32>:
  match n:
    case 0n:
      Nil{}
    case 1n+p:
      0 <> zeros(p)

# the low 8 bits of x (the mask comes first: see AGENTS.md, "U32 facts")
def byte(x: U32) -> U32:
  U32.and(255, x)

# the type of a proof that every element is a byte: equal to its own low
# 8 bits (what the laws take as "a byte list"; is_bytes is its Bool twin)
def IsBytes(xs: List<&2, U32>) -> Type:
  match xs:
    case Nil{}:
      Unit
    case h <> t:
      ({U32.and(255, h) == h : U32} & IsBytes(t))

# True when every element is below 256
def is_bytes(xs: List<&2, U32>) -> Bool:
  match xs:
    case Nil{}:
      True{}
    case h <> t:
      Bool.and(U32.is_lt(h, 256), is_bytes(t))

# XOR and constant-shape equality
# -------------------------------

# a XOR b, element by element, as long as the shorter of the two
def xor(a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32>:
  match a b:
    case Nil{} _:
      Nil{}
    case h <> t Nil{}:
      Nil{}
    case x <> xt y <> yt:
      U32.xor(x, y) <> xor(xt, yt)

# the OR of every x XOR y, walking both lists to their ends whatever the
# values; a length mismatch ORs in 1 (lengths are public in TLS)
def eq.go(a: List<&2, U32>, b: List<&2, U32>, acc: U32) -> U32:
  match a b:
    case Nil{} Nil{}:
      acc
    case Nil{} y <> yt:
      U32.or(acc, 1)
    case x <> xt Nil{}:
      U32.or(acc, 1)
    case x <> xt y <> yt:
      eq.go(xt, yt, U32.or(acc, U32.xor(x, y)))

# equal lengths and equal bytes. Constant shape: the work done depends on
# the lengths only, never on where the first difference is. (Shape, not
# time: nothing in Bend promises constant time; see AGENTS.md.)
def eq(a: List<&2, U32>, b: List<&2, U32>) -> Bool:
  U32.is_eq(eq.go(a, b, 0), 0)

# Big- and little-endian words
# ----------------------------

def u16_be(+x: U32) -> List<&2, U32>:
  [byte(U32.shrn(x, 8n)), byte(x)]

def u24_be(+x: U32) -> List<&2, U32>:
  [byte(U32.shrn(x, 16n)), byte(U32.shrn(x, 8n)), byte(x)]

def u32_be(+x: U32) -> List<&2, U32>:
  [byte(U32.shrn(x, 24n)), byte(U32.shrn(x, 16n)), byte(U32.shrn(x, 8n)), byte(x)]

def u32_le(+x: U32) -> List<&2, U32>:
  [byte(x), byte(U32.shrn(x, 8n)), byte(U32.shrn(x, 16n)), byte(U32.shrn(x, 24n))]

# a 64-bit word given as (hi, lo)
def u64_be(+hi: U32, +lo: U32) -> List<&2, U32>:
  append(u32_be(hi), u32_be(lo))

def u64_le(+hi: U32, +lo: U32) -> List<&2, U32>:
  append(u32_le(lo), u32_le(hi))

# the word at the head and the rest; None when fewer bytes are left
def be16(xs: List<&2, U32>) -> Maybe<&1, (U32 & List<&2, U32>)>:
  match xs:
    case a <> b <> t:
      Some{(U32.or(U32.shln(a, 8n), b), t)}
    case _:
      None{}

def be24(xs: List<&2, U32>) -> Maybe<&1, (U32 & List<&2, U32>)>:
  match xs:
    case a <> b <> c <> t:
      Some{(U32.or(U32.shln(a, 16n), U32.or(U32.shln(b, 8n), c)), t)}
    case _:
      None{}

def be32(xs: List<&2, U32>) -> Maybe<&1, (U32 & List<&2, U32>)>:
  match xs:
    case a <> b <> c <> d <> t:
      Some{(U32.or(U32.shln(a, 24n), U32.or(U32.shln(b, 16n), U32.or(U32.shln(c, 8n), d))), t)}
    case _:
      None{}

def le32(xs: List<&2, U32>) -> Maybe<&1, (U32 & List<&2, U32>)>:
  match xs:
    case a <> b <> c <> d <> t:
      Some{(U32.or(U32.shln(d, 24n), U32.or(U32.shln(c, 16n), U32.or(U32.shln(b, 8n), a))), t)}
    case _:
      None{}

# Hex
# ---

# the lowercase hex digit of a nibble (n below 16)
def hex_digit.if(c: Bool, +n: U32) -> Char:
  match c:
    case True{}:
      Chr{U32.add(n, 48)}
    case False{}:
      Chr{U32.add(n, 87)}

def hex_digit(+n: U32) -> Char:
  hex_digit.if(U32.is_lt(n, 10), n)

# lowercase hex, two digits per byte
def to_hex(xs: List<&2, U32>) -> String:
  match xs:
    case Nil{}:
      SNil{}
    case +h <> t:
      SCon{hex_digit(U32.shrn(h, 4n)), SCon{hex_digit(U32.and(15, h)), to_hex(t)}}

# the nibble a hex digit names: 0-9, a-f, A-F; None for any other char
def hex_value.pick(c: Bool, +x: U32, k: U32, other: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match c:
    case True{}:
      Some{U32.sub(x, k)}
    case False{}:
      other

def hex_value(c: Char) -> Maybe<&2, U32>:
  match c:
    case Chr{+x}:
      hex_value.pick(Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57)), x, 48,
        hex_value.pick(Bool.and(U32.is_ge(x, 97), U32.is_le(x, 102)), x, 87,
          hex_value.pick(Bool.and(U32.is_ge(x, 65), U32.is_le(x, 70)), x, 55, None{})))

# the byte two nibbles make
def hex_byte.fin(hi: Maybe<&2, U32>, lo: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match hi lo:
    case Some{h} Some{l}:
      Some{U32.or(U32.shln(h, 4n), l)}
    case _ _:
      None{}

# the byte two hex digits name
def hex_byte(a: Char, b: Char) -> Maybe<&2, U32>:
  hex_byte.fin(hex_value(a), hex_value(b))

def from_hex.con(h: Maybe<&2, U32>, t: Maybe<&2, List<&2, U32>>) -> Maybe<&2, List<&2, U32>>:
  match h t:
    case Some{x} Some{xs}:
      Some{x <> xs}
    case _ _:
      None{}

# the bytes a hex string names (either case); None on an odd length or a
# char that is not a hex digit
def from_hex(s: String) -> Maybe<&2, List<&2, U32>>:
  match s:
    case SNil{}:
      Some{Nil{}}
    case SCon{a, SNil{}}:
      None{}
    case SCon{a, SCon{b, t}}:
      from_hex.con(hex_byte(a, b), from_hex(t))

# Text
# ----

# each char's code as one element: the bytes of an ASCII string
def from_ascii(s: String) -> List<&2, U32>:
  match s:
    case SNil{}:
      Nil{}
    case SCon{Chr{x}, t}:
      x <> from_ascii(t)

def to_ascii(xs: List<&2, U32>) -> String:
  match xs:
    case Nil{}:
      SNil{}
    case h <> t:
      SCon{Chr{h}, to_ascii(t)}
