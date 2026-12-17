# Pure playback queue and end-of-file policy (Phase 4.1).
import Base

type Media is Data:
  M{uri: String, title: String, dur: Nat}

type Queue is Data:
  Q{items: List<&2, Media>, index: Nat, repeat: String}

def empty() -> Queue:
  Q{Nil{}, 0n, "off"}

def items_of(q: Queue) -> List<&2, Media>:
  match q:
    case Q{items, _, _}:
      items

def at_pick(h: Media, next: Maybe<&2, Media>, zero: Bool) -> Maybe<&2, Media>:
  match zero:
    case True{}:
      Some{h}
    case False{}:
      next

def at(xs: List<&2, Media>, +i: Nat) -> Maybe<&2, Media>:
  match xs:
    case Nil{}:
      None{}
    case h <> t:
      at_pick(h, at(t, Nat.sub(i, 1n)), Nat.is_eq(i, 0n))

def current(q: Queue) -> Maybe<&2, Media>:
  match q:
    case Q{items, index, _}:
      at(items, index)

def max1(n: Nat) -> Nat:
  Nat.max(1n, n)

def pick0(zero: Bool, n: Nat) -> Nat:
  match zero:
    case True{}:
      0n
    case False{}:
      n

def next_i(items: List<&2, Media>, index: Nat) -> Nat:
  +n = List.length(&2, Media, items)
  pick0(Nat.is_eq(n, 0n), Nat.mod(Nat.add(index, 1n), max1(n)))

def prev_i(items: List<&2, Media>, index: Nat) -> Nat:
  +n = List.length(&2, Media, items)
  pick0(Nat.is_eq(n, 0n), Nat.mod(Nat.add(index, Nat.sub(n, 1n)), max1(n)))

def next(q: Queue) -> Queue:
  match q:
    case Q{+items, index, repeat}:
      Q{items, next_i(items, index), repeat}

def prev(q: Queue) -> Queue:
  match q:
    case Q{+items, index, repeat}:
      Q{items, prev_i(items, index), repeat}

def jump(q: Queue, i: Nat) -> Queue:
  match q:
    case Q{+items, index, repeat}:
      Q{items, Nat.mod(i, max1(List.length(&2, Media, items))), repeat}

# End-of-file policy: auto, loop, loop-playlist, ask, idle, return.
# Returns "next", "repeat", "stop" or "ask" for the caller to act on.
def end_last(at_last: Bool, stop: Bool) -> String:
  match at_last stop:
    case True{} _:
      "stop"
    case False{} True{}:
      "stop"
    case False{} False{}:
      "next"

def end_ask(at_last: Bool, is_ask: Bool) -> String:
  match is_ask:
    case True{}:
      "ask"
    case False{}:
      end_last(at_last, False{})

def end_pl(at_last: Bool, is_playlist: Bool, is_ask: Bool) -> String:
  match is_playlist:
    case True{}:
      "next"
    case False{}:
      end_ask(at_last, is_ask)

def end_top(at_last: Bool, is_loop: Bool, is_playlist: Bool, is_ask: Bool) -> String:
  match is_loop:
    case True{}:
      "repeat"
    case False{}:
      end_pl(at_last, is_playlist, is_ask)

def end_action(q: Queue, +mode: String, at_last: Bool) -> String:
  end_top(at_last, String.eq(mode, "loop"), String.eq(mode, "loop-playlist"), String.eq(mode, "ask"))

def title_le(a: Media, b: Media) -> Bool:
  match a b:
    case M{_, ta, _} M{_, tb, _}:
      String.is_le(String.to_lower(ta), String.to_lower(tb))

def sorted(items: List<&2, Media>) -> List<&2, Media>:
  List.sort(~Media, ~title_le, items)
