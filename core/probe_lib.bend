import Base

def digits() -> String:
  "0123456789abcdef"

def nibble(n: U32) -> Char:
  Maybe.default(&2, Char, String.get(digits(), U32.to_nat(U32.and(n, 15))), '?')

def map2(~A: Data, ~B: Data, ~f: A -> B, xs: List<&2, A>) -> List<&2, B>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      f(h) <> map2(~A, ~B, ~f, t)

def concat(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      String.append(h, concat(t))

def hex_byte(+b: U32) -> String:
  String.from_list([nibble(U32.shrn(b, 4n)), nibble(b)])

def hex_list(xs: List<&2, U32>) -> String:
  concat(map2(~U32, ~String, ~(b => hex_byte(b)), xs))

def lo_byte(+c: Char) -> U32:
  U32.and(Char.to_u32(c), 255)

def hi_byte(+c: Char) -> U32:
  U32.shrn(Char.to_u32(c), 8n)

def utf16le_go(cs: List<&2, Char>, acc: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case +c <> rest:
      utf16le_go(rest, hi_byte(c) <> lo_byte(c) <> acc)

def utf16le(+s: String) -> List<&2, U32>:
  utf16le_go(String.to_list(s), Nil{})

def dec16_go(rest: List<&2, U32>, acc: List<&2, Char>) -> String:
  match rest:
    case Nil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case lo <> t:
      match t:
        case Nil{}:
          String.from_list(List.reverse(&2, Char, acc))
        case hi <> t2:
          dec16_go(t2, Char.from_u32(U32.or(lo, U32.shl(hi))) <> acc)

def decode_utf16le(bs: List<&2, U32>) -> String:
  dec16_go(bs, Nil{})
