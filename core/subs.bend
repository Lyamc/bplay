# Pure subtitle sibling matching and language ranking (Phase 4.1).
import Base

type Sub is Data:
  S{name: String, lang: String}

def rank_pick(i: Nat, next: Nat, eq: Bool) -> Nat:
  match eq:
    case True{}:
      i
    case False{}:
      next

def rank_go(+lang: String, +prefs: List<&2, String>, +i: Nat) -> Nat:
  match prefs:
    case Nil{}:
      1000n
    case p <> t:
      rank_pick(i, rank_go(lang, t, Nat.add(i, 1n)), String.eq(String.to_lower(lang), String.to_lower(p)))

def rank(lang: String, prefs: List<&2, String>) -> Nat:
  rank_go(lang, prefs, 0n)

def better(a: Sub, b: Sub, +prefs: List<&2, String>) -> Bool:
  match a b:
    case S{_, la} S{_, lb}:
      Nat.is_lt(rank(la, prefs), rank(lb, prefs))

def pick_better(take: Bool, take_h: Maybe<&2, Sub>, keep_cur: Maybe<&2, Sub>) -> Maybe<&2, Sub>:
  match take:
    case True{}:
      take_h
    case False{}:
      keep_cur

def pick(xs: List<&2, Sub>, +prefs: List<&2, String>, +cur: Maybe<&2, Sub>) -> Maybe<&2, Sub>:
  match xs:
    case Nil{}:
      cur
    case +h <> +t:
      match cur:
        case None{}:
          pick(t, prefs, Some{h})
        case Some{best0}:
          pick_better(better(h, best0, prefs), pick(t, prefs, Some{h}), pick(t, prefs, cur))

def best(subs: List<&2, Sub>, prefs: List<&2, String>) -> Maybe<&2, Sub>:
  pick(subs, prefs, None{})

def drop_last(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case _ <> Nil{}:
      Nil{}
    case h <> t:
      h <> drop_last(t)

def stem_has(+name: String, has: Bool) -> String:
  match has:
    case True{}:
      String.join(drop_last(String.split(name, '.')), ".")
    case False{}:
      name

# Sibling candidates are files whose stem equals the media stem.
def stem(+name: String) -> String:
  stem_has(name, String.contains(name, "."))

def sibling_has(s: String, n: String, eq: Bool) -> Bool:
  match eq:
    case True{}:
      True{}
    case False{}:
      String.starts_with(n, String.append(s, "."))

def sibling(+name: String, media: String) -> Bool:
  +s : String = stem(media)
  +n : String = stem(name)
  sibling_has(s, n, String.eq(s, n))
