# Pure display-name helpers (Phase 4.1).
#
# Replaces Android `DisplayNames.kt`: percent-decoded URI/file names, the media
# name hidden in a stream URL, separator cleaning, and SxxExx episode tags.
# Everything here is pure and total so `LAWS.bend` can reason about it.
import Base

# ---------------------------------------------------------------- UTF-8 state

type USt is Data:
  U{out: String, run: List<&2, U32>, need: Nat}

# ---------------------------------------------------------------- hex

def hex_ok(c: Char) -> Bool:
  +u : U32 = Char.to_u32(c)
  Bool.or(
    Bool.and(U32.is_ge(u, 48), U32.is_le(u, 57)),
    Bool.or(
      Bool.and(U32.is_ge(u, 65), U32.is_le(u, 70)),
      Bool.and(U32.is_ge(u, 97), U32.is_le(u, 102))))

def hex_nibble(+c: Char) -> U32:
  +u : U32 = Char.to_u32(c)
  Bool.pick(U32, Bool.and(U32.is_ge(u, 48), U32.is_le(u, 57)), U32.sub(u, 48),
    Bool.pick(U32, Bool.and(U32.is_ge(u, 65), U32.is_le(u, 70)), U32.sub(u, 55),
      Bool.pick(U32, Bool.and(U32.is_ge(u, 97), U32.is_le(u, 102)), U32.sub(u, 87), 0)))

def hex_byte(+a: Char, +b: Char) -> U32:
  U32.add(U32.mul(hex_nibble(a), 16), hex_nibble(b))

# ---------------------------------------------------------------- UTF-8 bytes

def cp2(b1: U32, b2: U32) -> U32:
  U32.or(U32.shln(U32.and(b1, 31), 6n), U32.and(b2, 63))

def cp3(b1: U32, b2: U32, b3: U32) -> U32:
  U32.or(
    U32.shln(U32.and(b1, 15), 12n),
    U32.or(U32.shln(U32.and(b2, 63), 6n), U32.and(b3, 63)))

def cp4(b1: U32, b2: U32, b3: U32, b4: U32) -> U32:
  U32.or(
    U32.shln(U32.and(b1, 7), 18n),
    U32.or(
      U32.shln(U32.and(b2, 63), 12n),
      U32.or(U32.shln(U32.and(b3, 63), 6n), U32.and(b4, 63))))

def replacement() -> Char:
  Char.from_u32(65533)

def run_char(bs: List<&2, U32>) -> Char:
  match bs:
    case b1 <> b2 <> b3 <> b4 <> _:
      Char.from_u32(cp4(b1, b2, b3, b4))
    case b1 <> b2 <> b3 <> _:
      Char.from_u32(cp3(b1, b2, b3))
    case b1 <> b2 <> _:
      Char.from_u32(cp2(b1, b2))
    case +b1 <> _:
      Bool.pick(Char, U32.is_lt(b1, 128), Char.from_u32(b1), replacement())
    case Nil{}:
      replacement()

def start_byte(+out: String, +b: U32) -> USt:
  Bool.pick(USt,
    U32.is_lt(b, 128),
    U{String.append(out, String.from_list([Char.from_u32(b)])), Nil{}, 0n},
    Bool.pick(USt,
      U32.is_lt(b, 224),
      U{out, [b], 1n},
      Bool.pick(USt,
        U32.is_lt(b, 240),
        U{out, [b], 2n},
        U{out, [b], 3n})))

def cont_more(+out: String, +run: List<&2, U32>, need: Nat, +b: U32, last: Bool) -> USt:
  match last:
    case True{}:
      U{
        String.append(out, String.from_list([run_char(List.append(&2, U32, run, [b]))])),
        Nil{},
        0n}
    case False{}:
      U{out, List.append(&2, U32, run, [b]), Nat.sub(need, 1n)}

def cont_check(+out: String, +run: List<&2, U32>, +need: Nat, +b: U32, ok: Bool) -> USt:
  match ok:
    case True{}:
      cont_more(out, run, need, b, Nat.is_eq(need, 1n))
    case False{}:
      start_byte(String.append(out, String.from_list([run_char(run)])), b)

def cont_byte(+out: String, +run: List<&2, U32>, +need: Nat, +b: U32) -> USt:
  cont_check(out, run, need, b, Bool.and(U32.is_ge(b, 128), U32.is_lt(b, 192)))

def step_need(+out: String, +run: List<&2, U32>, +need: Nat, +b: U32, zero: Bool) -> USt:
  match zero:
    case True{}:
      start_byte(out, b)
    case False{}:
      cont_byte(out, run, need, b)

def byte_step(st: USt, b: U32) -> USt:
  match st:
    case U{out, run, +need}:
      step_need(out, run, need, b, Nat.is_eq(need, 0n))

def bytes_go(bs: List<&2, U32>, +st: USt) -> USt:
  match bs:
    case Nil{}:
      st
    case b <> t:
      bytes_go(t, byte_step(st, b))

def finish(st: USt) -> String:
  match st:
    case U{out, run, _}:
      match run:
        case Nil{}:
          out
        case _:
          String.append(out, String.from_list([run_char(run)]))

def utf8_bytes(bs: List<&2, U32>) -> String:
  finish(bytes_go(bs, U{"", Nil{}, 0n}))

# ---------------------------------------------------------------- percent

def push_chars(cs: List<&2, Char>, +out: List<&2, Char>) -> List<&2, Char>:
  match cs:
    case Nil{}:
      out
    case h <> t:
      push_chars(t, h <> out)

def push_bytes(+pend: List<&2, U32>, +out: List<&2, Char>) -> List<&2, Char>:
  match pend:
    case Nil{}:
      out
    case _:
      push_chars(String.to_list(utf8_bytes(pend)), out)

def scan_go(s: String, +out: List<&2, Char>, +pend: List<&2, U32>) -> String:
  match s:
    case SNil{}:
      String.from_list(List.reverse(&2, Char, push_bytes(pend, out)))
    case SCon{'%', SCon{+a, SCon{+b, t}}}:
      +hit : Bool = Bool.and(hex_ok(a), hex_ok(b))
      +flushed : List<&2, Char> = push_bytes(pend, out)
      +next_out : List<&2, Char> = Bool.pick(List<&2, Char>, hit, out, b <> (a <> ('%' <> flushed)))
      +next_pend : List<&2, U32> = Bool.pick(List<&2, U32>, hit, List.append(&2, U32, pend, [hex_byte(a, b)]), Nil{})
      scan_go(t, next_out, next_pend)
    case SCon{c, t}:
      scan_go(t, c <> push_bytes(pend, out), Nil{})

def percent_decode(s: String) -> String:
  scan_go(s, Nil{}, Nil{})

# Android's Uri.decode is applied up to three times, so a doubly encoded name
# ("a%2520b") becomes "a b". Running the three passes unconditionally is the
# same as stopping at the fixed point.
def decode3(+s: String) -> String:
  +once : String = percent_decode(s)
  +twice : String = percent_decode(once)
  percent_decode(twice)

# ---------------------------------------------------------------- names

def last(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      h
    case _ <> t:
      last(t)

def head_list(xs: List<&2, String>, +fallback: String) -> String:
  match xs:
    case Nil{}:
      fallback
    case h <> _:
      h

def head_of(+s: String, sep: Char) -> String:
  head_list(String.split(s, sep), s)

# Everything after the first "uri=" (Kotlin's substringAfter), or "".
def after_marker(s: String) -> String:
  match s:
    case SCon{'u', SCon{'r', SCon{'i', SCon{'=', t}}}}:
      t
    case SCon{_, t}:
      after_marker(t)
    case SNil{}:
      ""

def path_name(path: String) -> String:
  last(String.split(last(String.split(path, '/')), '\\'))

def scheme_name3(+raw: String, +name: String, empty: Bool) -> String:
  match empty:
    case True{}:
      raw
    case False{}:
      name

def scheme_name2(+raw: String, +head0: String, url: Bool) -> String:
  match url:
    case False{}:
      raw
    case True{}:
      +path : String = decode3(head_of(head0, '#'))
      +name : String = path_name(path)
      scheme_name3(raw, name, String.is_empty(name))

def scheme_name(+raw: String) -> String:
  +head0 : String = head_of(raw, '?')
  scheme_name2(raw, head0, String.contains(head0, "://"))

def source_name2(+raw: String, +name: String, empty: Bool) -> String:
  match empty:
    case True{}:
      scheme_name(raw)
    case False{}:
      name

def source_q(+raw: String, +q: String, empty: Bool) -> String:
  match empty:
    case True{}:
      scheme_name(raw)
    case False{}:
      +path : String = decode3(head_of(head_of(q, '&'), '#'))
      +name : String = path_name(path)
      source_name2(raw, name, String.is_empty(name))

def source_name(+raw: String) -> String:
  +q : String = after_marker(raw)
  source_q(raw, q, String.is_empty(q))

def media_final(+trimmed: String, +decoded: String, empty: Bool) -> String:
  match empty:
    case True{}:
      trimmed
    case False{}:
      decoded

def media_trim(+trimmed: String, empty: Bool) -> String:
  match empty:
    case True{}:
      trimmed
    case False{}:
      +extracted : String = source_name(trimmed)
      +decoded : String = decode3(extracted)
      media_final(trimmed, decoded, String.is_empty(decoded))

def media_name(raw: String) -> String:
  +trimmed : String = String.trim(raw)
  media_trim(trimmed, String.is_empty(trimmed))

# ---------------------------------------------------------------- episodes

def tag_done(season: List<&2, Char>, ep: List<&2, Char>) -> String:
  match ep:
    case Nil{}:
      ""
    case _:
      +rev_s : List<&2, Char> = List.reverse(&2, Char, season)
      +rev_e : List<&2, Char> = List.reverse(&2, Char, ep)
      String.from_list(List.append(&2, Char, ['S'],
        List.append(&2, Char, rev_s,
          List.append(&2, Char, ['E'], rev_e))))

def tag_next_state(state: Nat, d: Bool, s: Bool, e: Bool, has_s: Bool, has_e: Bool) -> Nat:
  match state:
    case 0n:
      Bool.pick(Nat, s, 1n, 0n)
    case 1n:
      Bool.pick(Nat, d, 1n, Bool.pick(Nat, Bool.and(e, has_s), 3n, 0n))
    case 3n:
      Bool.pick(Nat, d, 3n, Bool.pick(Nat, has_e, 4n, 0n))
    case _:
      4n

# `next` is the state the current character leads to; `d` says it was a digit.
def tag_next_season(next: Nat, h: Char, +season: List<&2, Char>, d: Bool) -> List<&2, Char>:
  match next:
    case 1n:
      Bool.pick(List<&2, Char>, d, h <> season, Nil{})
    case 0n:
      Nil{}
    case _:
      season

def tag_next_ep(next: Nat, h: Char, +ep: List<&2, Char>, d: Bool) -> List<&2, Char>:
  match next:
    case 3n:
      Bool.pick(List<&2, Char>, d, h <> ep, Nil{})
    case 4n:
      ep
    case _:
      Nil{}

def tag_go(cs: List<&2, Char>, state: Nat, +season: List<&2, Char>, +ep: List<&2, Char>) -> String:
  match cs:
    case Nil{}:
      match state:
        case 3n:
          tag_done(season, ep)
        case 4n:
          tag_done(season, ep)
        case _:
          ""
    case +h <> t:
      +d : Bool = Char.is_digit(h)
      +s : Bool = Bool.or(Char.is_eq(h, 'S'), Char.is_eq(h, 's'))
      +e : Bool = Bool.or(Char.is_eq(h, 'E'), Char.is_eq(h, 'e'))
      +has_s : Bool = Bool.not(List.is_empty(&2, Char, season))
      +has_e : Bool = Bool.not(List.is_empty(&2, Char, ep))
      +next : Nat = tag_next_state(state, d, s, e, has_s, has_e)
      tag_go(t, next,
        tag_next_season(next, h, season, d),
        tag_next_ep(next, h, ep, d))

def episode_tag(name: String) -> String:
  tag_go(String.to_list(name), 0n, Nil{}, Nil{})

# ---------------------------------------------------------------- cleaning

def sep_bools(dot: Bool, under: Bool, dash: Bool) -> Bool:
  match dot:
    case True{}:
      True{}
    case False{}:
      match under:
        case True{}:
          True{}
        case False{}:
          dash

def is_sep(+c: Char) -> Bool:
  sep_bools(Char.is_eq(c, '.'), Char.is_eq(c, '_'), Char.is_eq(c, '-'))

def space() -> Char:
  Char.from_u32(32)

def clean_char(c: Char, sep: Bool) -> Char:
  match sep:
    case True{}:
      space()
    case False{}:
      c

def clean_go(+cs: List<&2, Char>, +acc: List<&2, Char>) -> List<&2, Char>:
  match cs:
    case Nil{}:
      List.reverse(&2, Char, acc)
    case h <> t:
      clean_go(t, clean_char(h, is_sep(h)) <> acc)

def clean(s: String) -> String:
  String.from_list(clean_go(String.to_list(s), Nil{}))

def init(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case _ <> Nil{}:
      Nil{}
    case h <> t:
      h <> init(t)

def strip_has(+name: String, has: Bool) -> String:
  match has:
    case True{}:
      String.join(init(String.split(name, '.')), ".")
    case False{}:
      name

def strip_ext(+name: String) -> String:
  strip_has(name, String.contains(name, "."))

def humanize(name: String) -> String:
  clean(strip_ext(name))

def title_of(path: String) -> String:
  humanize(last(String.split(path, '/')))
