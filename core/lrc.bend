# Pure LRC lyrics parser (Phase 4.1). Replaces LrcParser.kt.
# Supports `[mm:ss]text` and `[mm:ss.xx]text` / `[mm:ss.xxx]text`.
import Base

type Lrc is Data:
  Lrc{ms: Nat, text: String}

def num(m: Maybe<&2, Nat>) -> Nat:
  match m:
    case Some{n}:
      n
    case None{}:
      0n

def scale(n: Nat, short: Bool) -> Nat:
  match short:
    case True{}:
      Nat.mul(n, 10n)
    case False{}:
      n

def frac_ms(+s: String) -> Nat:
  scale(num(Nat.read(s)), Nat.is_le(String.length(s), 2n))

def time_parts(mm: Nat, parts: List<&2, String>) -> Maybe<&2, Nat>:
  match parts:
    case s <> Nil{}:
      Some{Nat.add(Nat.mul(mm, 60000n), Nat.mul(num(Nat.read(s)), 1000n))}
    case s <> f <> Nil{}:
      Some{Nat.add(Nat.add(Nat.mul(mm, 60000n), Nat.mul(num(Nat.read(s)), 1000n)), frac_ms(f))}
    case _:
      None{}

def time_of(mm: Nat, sec_part: String) -> Maybe<&2, Nat>:
  time_parts(mm, String.split(sec_part, '.'))

def tag_parts(parts: List<&2, String>) -> Maybe<&2, Nat>:
  match parts:
    case mm <> rest <> Nil{}:
      time_of(num(Nat.read(mm)), rest)
    case _:
      None{}

def tag_has(+tag: String, has_colon: Bool) -> Maybe<&2, Nat>:
  match has_colon:
    case False{}:
      None{}
    case True{}:
      tag_parts(String.split(tag, ':'))

def parse_tag(+tag: String) -> Maybe<&2, Nat>:
  tag_has(tag, String.contains(tag, ":"))

def lrc_of(m: Maybe<&2, Nat>, text: String) -> Maybe<&2, Lrc>:
  match m:
    case Some{ms}:
      Some{Lrc{ms, text}}
    case None{}:
      None{}

def bracket_parts(parts: List<&2, String>) -> Maybe<&2, Lrc>:
  match parts:
    case Nil{}:
      None{}
    case tag <> rest:
      lrc_of(parse_tag(String.drop(tag, 1n)), String.join(rest, "]"))

def line_parts(line: String, has_bracket: Bool) -> Maybe<&2, Lrc>:
  match has_bracket:
    case False{}:
      None{}
    case True{}:
      bracket_parts(String.split(line, ']'))

def parse_line(+line: String) -> Maybe<&2, Lrc>:
  line_parts(line, String.starts_with(line, "["))

def line_list(m: Maybe<&2, Lrc>) -> List<&2, Lrc>:
  match m:
    case Some{e}:
      [e]
    case None{}:
      Nil{}

def parse_go(+lines: List<&2, String>, +acc: List<&2, Lrc>) -> List<&2, Lrc>:
  match lines:
    case Nil{}:
      List.reverse(&2, Lrc, acc)
    case h <> t:
      parse_go(t, List.append(&2, Lrc, line_list(parse_line(h)), acc))

def parse(text: String) -> List<&2, Lrc>:
  parse_go(String.lines(text), Nil{})

def pick(xs: List<&2, Lrc>, +pos_ms: Nat, acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case Lrc{ms, text}:
          next : String = Bool.pick(String, Nat.is_le(ms, pos_ms), text, acc)
          pick(t, pos_ms, next)

def text_at(entries: List<&2, Lrc>, pos_ms: Nat) -> String:
  pick(entries, pos_ms, "")
