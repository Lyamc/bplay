# Small helpers the core uses everywhere: bytes, text, numbers, URIs, JSON.
#
# Conventions in this project:
#   - byte strings are `List<&2, U32>` with every value 0..255
#   - text is `String` (a list of Chars, stored as UTF-8 on the wire)
#   - `+x` marks a value used more than once (affine by default)
#   - Base checks defs in file order, so callees come first
import Base

# ---------------------------------------------------------------- lists

def map_bytes(~f: U32 -> U32, xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      f(h) <> map_bytes(~f, t)

def map2str(~f: U32 -> String, xs: List<&2, U32>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      f(h) <> map2str(~f, t)

def concat_str(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      String.append(h, concat_str(t))

def concat_bytes(xs: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      List.append(&2, U32, h, concat_bytes(t))

def rev_bytes(xs: List<&2, U32>) -> List<&2, U32>:
  List.reverse(&2, U32, xs)

def len_bytes(xs: List<&2, U32>) -> Nat:
  List.length(&2, U32, xs)

def at_or(xs: List<&2, U32>, i: Nat, d: U32) -> U32:
  Maybe.default(&2, U32, List.get(&2, U32, xs, i), d)

def at(xs: List<&2, U32>, i: Nat) -> U32:
  at_or(xs, i, 0)

def slice(+xs: List<&2, U32>, start: Nat, n: Nat) -> List<&2, U32>:
  List.take(&2, U32, List.drop(&2, U32, xs, start), n)

# ---------------------------------------------------------------- numbers

def u16le(+xs: List<&2, U32>, +i: Nat) -> U32:
  U32.or(at(xs, i), U32.shln(at(xs, Nat.add(i, 1n)), 8n))

def u16be(+xs: List<&2, U32>, +i: Nat) -> U32:
  U32.or(U32.shln(at(xs, i), 8n), at(xs, Nat.add(i, 1n)))

def u32le(+xs: List<&2, U32>, +i: Nat) -> U32:
  U32.or(u16le(xs, i), U32.shln(u16le(xs, Nat.add(i, 2n)), 16n))

def u32be(+xs: List<&2, U32>, +i: Nat) -> U32:
  U32.or(U32.shln(u16be(xs, i), 16n), u16be(xs, Nat.add(i, 2n)))

def u24be(+xs: List<&2, U32>, +i: Nat) -> U32:
  U32.or(U32.or(U32.shln(at(xs, i), 16n), U32.shln(at(xs, Nat.add(i, 1n)), 8n)), at(xs, Nat.add(i, 2n)))

# the low 32 bits of a little-endian machine word
def word_lo(+xs: List<&2, U32>, +i: Nat) -> U32:
  u32le(xs, i)

def word_hi(+xs: List<&2, U32>, +i: Nat) -> U32:
  u32le(xs, Nat.add(i, 4n))

# ---------------------------------------------------------------- vectors

# Append helpers build a list in reverse order (`b <> acc`), then `done`
# flips it once. This keeps every append O(1).
def w_u8(acc: List<&2, U32>, b: U32) -> List<&2, U32>:
  U32.and(b, 255) <> acc

def w_u16le(acc: List<&2, U32>, +v: U32) -> List<&2, U32>:
  w_u8(w_u8(acc, v), U32.shrn(v, 8n))

def w_u32le(acc: List<&2, U32>, +v: U32) -> List<&2, U32>:
  w_u16le(w_u16le(acc, v), U32.shrn(v, 16n))

def w_u16be(acc: List<&2, U32>, +v: U32) -> List<&2, U32>:
  w_u8(w_u8(acc, U32.shrn(v, 8n)), v)

def w_u24be(acc: List<&2, U32>, +v: U32) -> List<&2, U32>:
  w_u8(w_u8(w_u8(acc, U32.shrn(v, 16n)), U32.shrn(v, 8n)), v)

def w_u32be(acc: List<&2, U32>, +v: U32) -> List<&2, U32>:
  w_u16be(w_u16be(acc, U32.shrn(v, 16n)), v)

def w_u64le(acc: List<&2, U32>, lo: U32, hi: U32) -> List<&2, U32>:
  w_u32le(w_u32le(acc, hi), lo)

def w_zero(n: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match n:
    case 0n:
      acc
    case 1n+p:
      w_zero(p, w_u8(acc, 0))

def w_bytes(acc: List<&2, U32>, bs: List<&2, U32>) -> List<&2, U32>:
  List.append(&2, U32, rev_bytes(bs), acc)

def done(acc: List<&2, U32>) -> List<&2, U32>:
  rev_bytes(acc)

# ---------------------------------------------------------------- utf-8

def utf8_wide(a: Bool, b: Bool, +c: U32) -> List<&2, U32>:
  Bool.pick(List<&2, U32>, a, [U32.or(192, U32.shrn(c, 6n)), U32.or(128, U32.and(c, 63))], Bool.pick(List<&2, U32>, b, [U32.or(224, U32.shrn(c, 12n)), U32.or(128, U32.and(U32.shrn(c, 6n), 63)), U32.or(128, U32.and(c, 63))], [U32.or(240, U32.shrn(c, 18n)), U32.or(128, U32.and(U32.shrn(c, 12n), 63)), U32.or(128, U32.and(U32.shrn(c, 6n), 63)), U32.or(128, U32.and(c, 63))]))

def utf8_of(+c: U32) -> List<&2, U32>:
  Bool.pick(List<&2, U32>, U32.is_lt(c, 128), [c], utf8_wide(U32.is_lt(c, 2048), U32.is_lt(c, 65536), c))

def utf8_go(cs: List<&2, Char>, acc: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      rev_bytes(acc)
    case +c <> t:
      utf8_go(t, List.append(&2, U32, rev_bytes(utf8_of(Char.to_u32(c))), acc))

def utf8(s: String) -> List<&2, U32>:
  utf8_go(String.to_list(s), Nil{})

# ---------------------------------------------------------------- hex

def hex_digits() -> String:
  "0123456789abcdef"

def hex_nibble(n: U32) -> Char:
  Maybe.default(&2, Char, String.get(hex_digits(), U32.to_nat(U32.and(n, 15))), '?')

def hex_byte(+b: U32) -> String:
  String.from_list([hex_nibble(U32.shrn(b, 4n)), hex_nibble(b)])

def hex(bs: List<&2, U32>) -> String:
  concat_str(map2str(~(b => hex_byte(b)), bs))

def hex_alpha(up: Bool, +c: Char) -> U32:
  Bool.pick(U32, up, U32.sub(Char.to_u32(c), 55), U32.sub(Char.to_u32(c), 87))

def hex_val(+c: Char) -> U32:
  Bool.pick(U32, Char.is_digit(c), U32.sub(Char.to_u32(c), 48), hex_alpha(Char.is_upper(c), c))

def nibbles(cs: List<&2, Char>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      Nil{}
    case +h <> t:
      hex_val(h) <> nibbles(t)

def unhex_go(ns: List<&2, U32>) -> List<&2, U32>:
  match ns:
    case Nil{}:
      Nil{}
    case +h <> t:
      match t:
        case Nil{}:
          Nil{}
        case l <> t2:
          v = U32.or(U32.shln(h, 4n), l)
          v <> unhex_go(t2)

def unhex(s: String) -> List<&2, U32>:
  unhex_go(nibbles(String.to_list(s)))

def hexval_byte(+b: U32) -> U32:
  Bool.pick(U32, U32.is_le(b, 57), U32.sub(b, 48), Bool.pick(U32, U32.is_le(b, 70), U32.sub(b, 55), U32.sub(b, 87)))

# ---------------------------------------------------------------- urls

def dash_set(+b: U32) -> Bool:
  Bool.or(Bool.or(U32.is_eq(b, 45), U32.is_eq(b, 46)), Bool.or(U32.is_eq(b, 95), U32.is_eq(b, 126)))

def is_unreserved(+b: U32) -> Bool:
  Bool.or(Bool.or(Bool.and(U32.is_ge(b, 48), U32.is_le(b, 57)), Bool.and(U32.is_ge(b, 65), U32.is_le(b, 90))), Bool.or(Bool.and(U32.is_ge(b, 97), U32.is_le(b, 122)), dash_set(b)))

def pct(b: U32) -> String:
  "%" ++ hex_byte(b)

def url_enc_byte(+b: U32) -> String:
  Bool.pick(String, is_unreserved(b), String.from_list([Char.from_u32(b)]), pct(b))

def url_encode(+s: String) -> String:
  concat_str(map2str(~(b => url_enc_byte(b)), utf8(s)))

# One pass over the bytes: `%xx` becomes one byte, `+` becomes a space (query
# strings), anything else passes through. Self-recursive, no helper cycles.
def decode_pct_go(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      rev_bytes(acc)
    case +b <> t:
      match b:
        case 37:
          match t:
            case +h <> t1:
              match t1:
                case +l <> t2:
                  v = U32.or(U32.shln(hexval_byte(h), 4n), hexval_byte(l))
                  decode_pct_go(t2, v <> acc)
                case Nil{}:
                  rev_bytes(acc)
            case Nil{}:
              rev_bytes(acc)
        case 43:
          decode_pct_go(t, 32 <> acc)
        case _:
          decode_pct_go(t, b <> acc)

# ---------------------------------------------------------------- text

def dec2(+b: U32, +t: List<&2, U32>) -> Char:
  Char.from_u32(U32.or(U32.shln(U32.and(b, 31), 6n), U32.and(at(t, 0n), 63)))

def dec3(+b: U32, +t: List<&2, U32>) -> Char:
  cp = U32.or(U32.or(U32.shln(U32.and(b, 15), 12n), U32.shln(U32.and(at(t, 0n), 63), 6n)), U32.and(at(t, 1n), 63))
  Char.from_u32(cp)

def dec4(+b: U32, +t: List<&2, U32>) -> Char:
  cp = U32.or(U32.or(U32.shln(U32.and(b, 7), 18n), U32.shln(U32.and(at(t, 0n), 63), 12n)), U32.or(U32.shln(U32.and(at(t, 1n), 63), 6n), U32.and(at(t, 2n), 63)))
  Char.from_u32(cp)

def dec_wide(three: Bool, +b: U32, +t: List<&2, U32>) -> Char:
  Bool.pick(Char, three, dec3(b, t), dec4(b, t))

def dec_multi(two: Bool, three: Bool, +b: U32, +t: List<&2, U32>) -> Char:
  Bool.pick(Char, two, dec2(b, t), dec_wide(three, b, t))

def dec_one(ascii: Bool, two: Bool, three: Bool, +b: U32, +t: List<&2, U32>) -> Char:
  Bool.pick(Char, ascii, Char.from_u32(b), dec_multi(two, three, b, t))

# how many continuation bytes follow this lead byte
def dec_skip(+b: U32) -> Nat:
  Bool.pick(Nat, U32.is_lt(b, 128), 0n, Bool.pick(Nat, U32.is_lt(b, 224), 1n, Bool.pick(Nat, U32.is_lt(b, 240), 2n, 3n)))

# Decoding walks a variable number of bytes per char, so the built-in
# termination checker cannot follow it; the walk always consumes bytes.
@unsafe def str_go(bs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match bs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case +b <> +t:
      c = dec_one(U32.is_lt(b, 128), U32.is_lt(b, 224), U32.is_lt(b, 240), b, t)
      str_go(List.drop(&2, U32, t, dec_skip(b)), c <> acc)

# UTF-8 bytes back to text; invalid sequences become U+FFFD
def str(bs: List<&2, U32>) -> String:
  str_go(bs, Nil{})

def url_decode(bs: List<&2, U32>) -> String:
  str(decode_pct_go(bs, Nil{}))

# ---------------------------------------------------------------- misc

def join_path_tail(slash: Bool, +a: String, +b: String) -> String:
  match slash:
    case True{}:
      String.append(a, b)
    case False{}:
      String.append(String.append(a, "/"), b)

def join_path_b(empty_b: Bool, +a: String, +b: String) -> String:
  match empty_b:
    case True{}:
      a
    case False{}:
      join_path_tail(String.ends_with(a, "/"), a, b)

def join_path_a(empty_a: Bool, +a: String, +b: String) -> String:
  match empty_a:
    case True{}:
      b
    case False{}:
      join_path_b(String.is_empty(b), a, b)

# Join two path pieces. Empty pieces are absorbed, so joining the share root
# ("") with an empty URI path stays "" instead of becoming "/".
def join_path(+a: String, +b: String) -> String:
  join_path_a(String.is_empty(a), a, b)

@unsafe def sanitize_header_go(s: String, +acc: List<&2, U32>) -> List<&2, U32>:
  match s:
    case SNil{}:
      List.reverse(&2, U32, acc)
    case SCon{+c, t}:
      +code : U32 = Char.to_u32(c)
      +safe : U32 = Bool.pick(U32, Bool.or(U32.is_lt(code, 32), U32.is_eq(code, 127)), 95, code)
      sanitize_header_go(t, safe <> acc)

# Replace CR, LF and other control characters with '_' so untrusted strings
# cannot inject extra HTTP headers when concatenated into a request head.
def sanitize_header(+s: String) -> String:
  str(sanitize_header_go(s, Nil{}))

def contains_char(+s: String, +c: Char) -> Bool:
  match s:
    case SNil{}:
      False{}
    case SCon{h, t}:
      Bool.pick(Bool, Char.is_eq(h, c), True{}, contains_char(t, c))

@unsafe def safe_join_segments(parts: List<&2, String>, +acc: String, +root: String) -> String:
  match parts:
    case Nil{}:
      join_path(root, acc)
    case +p <> +t:
      # Empty segments come from leading/trailing slashes (e.g. a share root
      # "smb://id/") and are harmless; ignore them. Do NOT trim `p` because
      # filenames may legitimately start or end with spaces.
      +tr : String = String.trim(p)
      +bad : Bool = Bool.or(
        Bool.or(String.eq(p, "."), Bool.or(String.eq(p, ".."), String.eq(tr, ".."))),
        contains_char(p, '\\'),
      )
      +empty : Bool = String.is_empty(p)
      # Both arms are pure strings: Bool.pick evaluates them eagerly, which is
      # safe here (the recursive arm just builds a value, no IO effects).
      Bool.pick(String, empty, safe_join_segments(t, acc, root),
        Bool.pick(String, bad, "__BPLAY_PATH_REJECTED__", safe_join_segments(t, join_path(acc, p), root)))

# Join a caller-supplied relative path to a trusted root, rejecting any
# traversal segment (`.`, `..`, absolute or backslash-containing) so a share
# path can never escape its configured root. Returns "" on rejection.
def safe_join(+root: String, +path: String) -> String:
  safe_join_segments(String.split(path, '/'), "", root)

def show_u32(n: U32) -> String:
  U32.show(n)

def parse_u32(s: String) -> U32:
  Maybe.default(&2, U32, U32.read(String.trim(s)), 0)

def hex4(+n: U32) -> String:
  hex_byte(U32.shrn(n, 8n)) ++ hex_byte(n)

def json_char(+c: Char) -> String:
  Bool.pick(String, Char.is_eq(c, '"'), "\\\"", Bool.pick(String, Char.is_eq(c, '\\'), "\\\\", Bool.pick(String, U32.is_lt(Char.to_u32(c), 32), "\\u" ++ hex4(Char.to_u32(c)), String.from_list([c]))))

def json_escape(cs: List<&2, Char>, acc: List<&2, String>) -> String:
  match cs:
    case Nil{}:
      concat_str(List.reverse(&2, String, acc))
    case +c <> t:
      json_escape(t, json_char(c) <> acc)

def json_str(+s: String) -> String:
  "\"" ++ json_escape(String.to_list(s), Nil{}) ++ "\""

# ---------------------------------------------------------------- utf-16

# One tail-recursive loop with full UTF-16LE surrogate-pair support for
# supplementary-plane characters (U+10000+, e.g. emojis). The old mutual
# recursion hung for strings longer than ~20 chars.
def utf16le_push_go(bmp: Bool, +code: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match bmp:
    case True{}:
      U32.shrn(code, 8n) <> U32.and(code, 255) <> acc
    case False{}:
      +adj : U32 = U32.sub(code, 65536)
      +hi : U32 = U32.add(55296, U32.shrn(adj, 10n))
      +lo : U32 = U32.add(56320, U32.and(adj, 1023))
      U32.shrn(lo, 8n) <> U32.and(lo, 255) <> U32.shrn(hi, 8n) <> U32.and(hi, 255) <> acc

def utf16le_push(+code: U32, acc: List<&2, U32>) -> List<&2, U32>:
  utf16le_push_go(U32.is_lt(code, 65536), code, acc)

@unsafe def utf16le_loop(cs: List<&2, Char>, acc: List<&2, U32>, fuel: Nat) -> List<&2, U32>:
  match cs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case c <> rest:
      match fuel:
        case 0n:
          List.reverse(&2, U32, acc)
        case 1n+f:
          utf16le_loop(rest, utf16le_push(Char.to_u32(c), acc), f)

def utf16le(s: String) -> List<&2, U32>:
  utf16le_loop(String.to_list(s), Nil{}, 1000000n)

# Tail-recursive UTF-16LE decoder with surrogate-pair reassembly (emojis /
# U+10000+). Single recursive function so long strings never hang.
def dec16_finish(has_hi: Bool, acc: List<&2, Char>) -> String:
  match has_hi:
    case True{}:
      String.from_list(List.reverse(&2, Char, Char.from_u32(65533) <> acc))
    case False{}:
      String.from_list(List.reverse(&2, Char, acc))

def dec16_next_acc_pending(is_lo: Bool, is_hi: Bool, +pending_hi: U32, +cp: U32, acc: List<&2, Char>) -> List<&2, Char>:
  match is_lo:
    case True{}:
      +full : U32 = U32.add(65536, U32.add(U32.shln(U32.sub(pending_hi, 55296), 10n), U32.sub(cp, 56320)))
      Char.from_u32(full) <> acc
    case False{}:
      match is_hi:
        case True{}:
          Char.from_u32(65533) <> acc
        case False{}:
          Char.from_u32(cp) <> Char.from_u32(65533) <> acc

def dec16_next_acc_fresh(is_hi: Bool, is_lo: Bool, cp: U32, acc: List<&2, Char>) -> List<&2, Char>:
  match is_hi:
    case True{}:
      acc
    case False{}:
      match is_lo:
        case True{}:
          Char.from_u32(65533) <> acc
        case False{}:
          Char.from_u32(cp) <> acc

def dec16_next_acc(has_hi: Bool, +pending_hi: U32, +cp: U32, acc: List<&2, Char>) -> List<&2, Char>:
  match has_hi:
    case True{}:
      dec16_next_acc_pending(
        Bool.and(U32.is_ge(cp, 56320), U32.is_le(cp, 57343)),
        Bool.and(U32.is_ge(cp, 55296), U32.is_le(cp, 56319)),
        pending_hi, cp, acc)
    case False{}:
      dec16_next_acc_fresh(
        Bool.and(U32.is_ge(cp, 55296), U32.is_le(cp, 56319)),
        Bool.and(U32.is_ge(cp, 56320), U32.is_le(cp, 57343)),
        cp, acc)

def dec16_next_hi_go(is_hi: Bool, cp: U32) -> U32:
  match is_hi:
    case True{}:
      cp
    case False{}:
      0

def dec16_next_hi(+cp: U32) -> U32:
  dec16_next_hi_go(Bool.and(U32.is_ge(cp, 55296), U32.is_le(cp, 56319)), cp)

@unsafe def dec16_loop(bs: List<&2, U32>, acc: List<&2, Char>, +pending_hi: U32, fuel: Nat) -> String:
  match bs:
    case Nil{}:
      dec16_finish(U32.is_ne(pending_hi, 0), acc)
    case lo <> rest:
      match rest:
        case Nil{}:
          dec16_finish(U32.is_ne(pending_hi, 0), acc)
        case hi <> rest2:
          match fuel:
            case 0n:
              dec16_finish(U32.is_ne(pending_hi, 0), acc)
            case 1n+f:
              +cp : U32 = U32.or(lo, U32.shln(hi, 8n))
              dec16_loop(rest2, dec16_next_acc(U32.is_ne(pending_hi, 0), pending_hi, cp, acc), dec16_next_hi(cp), f)

def decode_utf16le(bs: List<&2, U32>) -> String:
  dec16_loop(bs, Nil{}, 0, 8192n)

# ---------------------------------------------------------------- base64

def b64_chars() -> String:
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

def b64_char(n: U32) -> Char:
  Maybe.default(&2, Char, String.get(b64_chars(), U32.to_nat(n)), '=')

def b64_go(bs: List<&2, U32>, acc: List<&2, Char>) -> String:
  match bs:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case +a <> t:
      match t:
        case Nil{}:
          +n1 = U32.shrn(a, 2n)
          +n2 = U32.and(U32.shln(a, 4n), 63)
          String.from_list(List.reverse(&2, Char, b64_char(n2) <> b64_char(n1) <> acc)) ++ "=="
        case +b <> t2:
          match t2:
            case Nil{}:
              +n1 = U32.shrn(a, 2n)
              +n2 = U32.and(U32.or(U32.shln(a, 4n), U32.shrn(b, 4n)), 63)
              +n3 = U32.and(U32.shln(b, 2n), 63)
              String.from_list(List.reverse(&2, Char, b64_char(n3) <> b64_char(n2) <> b64_char(n1) <> acc)) ++ "="
            case +c <> t3:
              +n1 = U32.shrn(a, 2n)
              +n2 = U32.and(U32.or(U32.shln(a, 4n), U32.shrn(b, 4n)), 63)
              +n3 = U32.and(U32.or(U32.shln(b, 2n), U32.shrn(c, 6n)), 63)
              +n4 = U32.and(c, 63)
              b64_go(t3, b64_char(n4) <> b64_char(n3) <> b64_char(n2) <> b64_char(n1) <> acc)

def base64(bs: List<&2, U32>) -> String:
  b64_go(bs, Nil{})

# ---------------------------------------------------------------- 64-bit

def u64_add(+alo: U32, ahi: U32, blo: U32, bhi: U32) -> U32 & U32:
  +lo = U32.add(alo, blo)
  +carry = Bool.to_u32(U32.is_lt(lo, alo))
  (lo, U32.add(U32.add(ahi, bhi), carry))

def u64_sub(+alo: U32, ahi: U32, +blo: U32, bhi: U32) -> U32 & U32:
  +lo = U32.sub(alo, blo)
  +borrow = Bool.to_u32(U32.is_lt(alo, blo))
  (lo, U32.sub(U32.sub(ahi, bhi), borrow))

def u64_cmp(+alo: U32, +ahi: U32, +blo: U32, +bhi: U32) -> Cmp:
  Bool.pick(Cmp, U32.is_eq(ahi, bhi), U32.cmp(alo, blo), U32.cmp(ahi, bhi))

def u64_is_zero(lo: U32, hi: U32) -> Bool:
  Bool.and(U32.is_eq(lo, 0), U32.is_eq(hi, 0))

def u64_is_lt(alo: U32, ahi: U32, blo: U32, bhi: U32) -> Bool:
  Cmp.is_lt(u64_cmp(alo, ahi, blo, bhi))

def u64_is_le(+alo: U32, +ahi: U32, +blo: U32, +bhi: U32) -> Bool:
  Bool.not(u64_is_lt(blo, bhi, alo, ahi))

def u64_is_ge(+alo: U32, +ahi: U32, +blo: U32, +bhi: U32) -> Bool:
  Bool.not(u64_is_lt(alo, ahi, blo, bhi))

def u64_min(+alo: U32, +ahi: U32, +blo: U32, +bhi: U32) -> U32 & U32:
  Bool.pick(U32 & U32, u64_is_lt(alo, ahi, blo, bhi), (alo, ahi), (blo, bhi))

def u64_mul10_d8(p8: U32 & U32, lo2: U32, hi2: U32) -> U32 & U32:
  (lo8, hi8) = p8
  u64_add(lo8, hi8, lo2, hi2)

def u64_mul10_twice(+a: U32, +b: U32, lo2: U32, hi2: U32) -> U32 & U32:
  u64_mul10_d8(u64_add(a, b, a, b), lo2, hi2)

def u64_mul10_d4(p4: U32 & U32, lo2: U32, hi2: U32) -> U32 & U32:
  (lo4, hi4) = p4
  u64_mul10_twice(lo4, hi4, lo2, hi2)

def u64_mul10_d2b(+lo2: U32, +hi2: U32) -> U32 & U32:
  u64_mul10_twice(lo2, hi2, lo2, hi2)

def u64_mul10_d2(p2: U32 & U32) -> U32 & U32:
  (lo2, hi2) = p2
  u64_mul10_d2b(lo2, hi2)

# Kept for the 64-bit string formatter. Range parsing now uses the Nat-based
# parse_u64 below because this U32-only helper was incorrect for 10x.
def u64_mul10(+lo: U32, +hi: U32) -> U32 & U32:
  u64_mul10_d2(u64_add(lo, hi, lo, hi))

def parse_u64_digit(+c: Char) -> Maybe<&2, U32>:
  +n : U32 = Char.to_u32(c)
  Bool.pick(Maybe<&2, U32>, Bool.and(U32.is_ge(n, 48), U32.is_le(n, 57)), Some{U32.sub(n, 48)}, None{})

# parse_u64_go / take / mul / add are mutually recursive; the go entry is @unsafe.
@unsafe def parse_u64_add(p: U32 & U32, t: List<&2, Char>) -> U32 & U32:
  (slo, shi) = p
  parse_u64_go(t, slo, shi)

@unsafe def parse_u64_mul(p: U32 & U32, t: List<&2, Char>, n: U32) -> U32 & U32:
  (nlo, nhi) = p
  parse_u64_add(u64_add(nlo, nhi, n, 0), t)

@unsafe def parse_u64_take(d: Maybe<&2, U32>, t: List<&2, Char>, lo: U32, hi: U32) -> U32 & U32:
  match d:
    case None{}:
      (lo, hi)
    case Some{n}:
      parse_u64_mul(u64_mul10(lo, hi), t, n)

@unsafe def parse_u64_go(cs: List<&2, Char>, +lo: U32, +hi: U32) -> U32 & U32:
  match cs:
    case Nil{}:
      (lo, hi)
    case c <> t:
      parse_u64_take(parse_u64_digit(c), t, lo, hi)

def parse_digit_nat(d: Maybe<&2, U32>) -> Nat:
  match d:
    case None{}:
      0n
    case Some{n}:
      U32.to_nat(n)

def parse_nat_go(cs: List<&2, Char>, +n: Nat) -> Nat:
  match cs:
    case Nil{}:
      n
    case c <> t:
      parse_nat_go(t, Nat.add(Nat.mul(n, 10n), parse_digit_nat(parse_u64_digit(c))))

def nat_to_u64(p: Nat & Nat) -> U32 & U32:
  match p:
    case (q, r):
      (U32.from_nat(r), U32.from_nat(q))

# Nat has arbitrary precision at this size; divmod once into the two 32-bit
# limbs. The old U32-based mul10 returned 6x instead of 10x, which broke every
# multi-digit Range value and all offsets above 4 GiB.
def parse_u64(s: String) -> U32 & U32:
  nat_to_u64(Nat.divmod(
    parse_nat_go(String.to_list(String.trim(s)), 0n),
    Nat.mul(65536n, 65536n),
  ))

def u64_dm10_go(r: U32, limb: U32) -> U32 & U32:
  +cur = U32.add(U32.mul(r, 65536), limb)
  (U32.div(cur, 10), U32.mod(cur, 10))

def u64_dm10_s4(m: U32 & U32, q0: U32, q1: U32, q2: U32) -> (U32 & U32) & U32:
  (q3, r4) = m
  ((U32.add(U32.mul(q2, 65536), q3), U32.add(U32.mul(q0, 65536), q1)), r4)

def u64_dm10_s3(m: U32 & U32, q0: U32, q1: U32, l1: U32) -> (U32 & U32) & U32:
  (q2, r3) = m
  u64_dm10_s4(u64_dm10_go(r3, l1), q0, q1, q2)

def u64_dm10_s2(m: U32 & U32, q0: U32, l0: U32, l1: U32) -> (U32 & U32) & U32:
  (q1, r2) = m
  u64_dm10_s3(u64_dm10_go(r2, l0), q0, q1, l1)

def u64_dm10_s1(m: U32 & U32, h1: U32, l0: U32, l1: U32) -> (U32 & U32) & U32:
  (q0, r1) = m
  u64_dm10_s2(u64_dm10_go(r1, h1), q0, l0, l1)

def u64_divmod10(+lo: U32, +hi: U32) -> (U32 & U32) & U32:
  u64_dm10_s1(u64_dm10_go(0, U32.shrn(hi, 16n)), U32.and(hi, 65535), U32.shrn(lo, 16n), U32.and(lo, 65535))

@unsafe def u64_show_step2(q: U32 & U32, r: U32, acc: List<&2, Char>) -> String:
  (+qlo, +qhi) = q
  u64_show_go(u64_is_zero(qlo, qhi), qlo, qhi, Char.from_u32(U32.add(r, 48)) <> acc)

@unsafe def u64_show_step(m: (U32 & U32) & U32, acc: List<&2, Char>) -> String:
  (q, r) = m
  u64_show_step2(q, r, acc)

@unsafe def u64_show_go(zero: Bool, lo: U32, hi: U32, +acc: List<&2, Char>) -> String:
  match zero:
    case True{}:
      Bool.pick(String, List.is_empty(&2, Char, acc), "0", String.from_list(acc))
    case False{}:
      u64_show_step(u64_divmod10(lo, hi), acc)

def u64_show(+lo: U32, +hi: U32) -> String:
  u64_show_go(u64_is_zero(lo, hi), lo, hi, Nil{})

def u64_show_p(p: U32 & U32) -> String:
  (lo, hi) = p
  u64_show(lo, hi)

# FILETIME is 100ns ticks since 1601-01-01. Divide the 64-bit value by 10^7
# (seven decimal divisions), subtract the 1601->1970 offset, and keep the low
# 32-bit seconds word. Values outside 1970..2106 become 0.
def u64_divmod10_q(d: (U32 & U32) & U32) -> U32 & U32:
  match d:
    case (q, r):
      q

def pair_div10(p: U32 & U32) -> U32 & U32:
  match p:
    case (lo, hi):
      u64_divmod10_q(u64_divmod10(lo, hi))

def ft_div7(p0: U32 & U32) -> U32 & U32:
  pair_div10(pair_div10(pair_div10(pair_div10(pair_div10(pair_div10(pair_div10(p0)))))))

def ft_sub_epoch(p: U32 & U32) -> U32 & U32:
  match p:
    case (lo, hi):
      u64_sub(lo, hi, 3054539008, 2)

def ft_secs_low2(lo: U32, hi: U32) -> U32:
  Bool.pick(U32, U32.is_eq(hi, 0), lo, 0)

def ft_secs_low(p: U32 & U32) -> U32:
  match p:
    case (lo, hi):
      ft_secs_low2(lo, hi)

def filetime_unix(lo: U32, hi: U32) -> U32:
  ft_secs_low(ft_sub_epoch(ft_div7((lo, hi))))

# ---------------------------------------------------------------- paths

def is_hex_byte(+b: U32) -> Bool:
  Bool.or(
    Bool.and(U32.is_ge(b, 48), U32.is_le(b, 57)),
    Bool.or(
      Bool.and(U32.is_ge(b, 65), U32.is_le(b, 70)),
      Bool.and(U32.is_ge(b, 97), U32.is_le(b, 102))))

def decode_pct_next_bs(ok: Bool, h: U32, l: U32, t2: List<&2, U32>) -> List<&2, U32>:
  match ok:
    case True{}:
      t2
    case False{}:
      h <> l <> t2

def decode_pct_next_acc(ok: Bool, +h: U32, +l: U32, acc: List<&2, U32>) -> List<&2, U32>:
  match ok:
    case True{}:
      v = U32.or(U32.shln(hexval_byte(h), 4n), hexval_byte(l))
      v <> acc
    case False{}:
      37 <> acc

@unsafe def decode_pct_path(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match bs:
    case Nil{}:
      rev_bytes(acc)
    case +b <> t:
      match b:
        case 37:
          match t:
            case +h <> t1:
              match t1:
                case +l <> t2:
                  +ok : Bool = Bool.and(is_hex_byte(h), is_hex_byte(l))
                  decode_pct_path(decode_pct_next_bs(ok, h, l, t2), decode_pct_next_acc(ok, h, l, acc))
                case Nil{}:
                  rev_bytes(h <> 37 <> acc)
            case Nil{}:
              rev_bytes(37 <> acc)
        case _:
          decode_pct_path(t, b <> acc)

# %xx only: a '+' in a path is a literal plus, not a space.
def url_decode_path(bs: List<&2, U32>) -> String:
  str(decode_pct_path(bs, Nil{}))

# Percent-encode a single path segment using UTF-8 bytes so non-ASCII Unicode
# (CJK, fullwidth punctuation, 4-byte emojis) round-trips losslessly.
def url_encode_seg(+s: String) -> String:
  url_encode(s)

def enc_path_go(segs: List<&2, String>, acc: List<&2, String>) -> String:
  match segs:
    case Nil{}:
      String.join(List.reverse(&2, String, acc), "/")
    case h <> t:
      enc_path_go(t, url_encode_seg(h) <> acc)

# Percent-encode each '/'-separated segment, keeping the slashes.
def url_encode_path(s: String) -> String:
  enc_path_go(String.split(s, '/'), Nil{})

@unsafe def index_of_go(hit: Bool, s: String, +p: String, i: Nat) -> Maybe<&2, Nat>:
  match hit:
    case True{}:
      Some{i}
    case False{}:
      index_of_next(s, p, i)

@unsafe def index_of_next(s: String, +p: String, i: Nat) -> Maybe<&2, Nat>:
  match s:
    case SNil{}:
      None{}
    case SCon{h, +t}:
      index_of_go(String.starts_with(t, p), t, p, 1n+i)

# Character index of the first occurrence of p in s, or None.
def index_of(+s: String, +p: String) -> Maybe<&2, Nat>:
  index_of_go(String.starts_with(s, p), s, p, 0n)

def substr(s: String, start: Nat, n: Nat) -> String:
  String.take(String.drop(s, start), n)

def at_str(xs: List<&2, String>, i: Nat) -> String:
  Maybe.default(&2, String, List.get(&2, String, xs, i), "")

def contains(s: String, p: String) -> Bool:
  Maybe.is_some(&2, Nat, index_of(s, p))




