# Pure display-name helpers (Phase 4.1): strip the container extension and turn
# separators into readable spaces. Replaces DisplayNames.kt / filename cleaning
# in AppViewModel.
import Base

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

def last(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      h
    case _ <> t:
      last(t)

def title_of(path: String) -> String:
  humanize(last(String.split(path, '/')))
