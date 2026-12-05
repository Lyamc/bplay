# Thumbnail sizing and cache key policy (Phase 4.3).
import Base

type Dim is Data:
  D{w: Nat, h: Nat}

def fit_pick(+w: Nat, +h: Nat, +maxw: Nat, +maxh: Nat, fits: Bool, wide: Bool) -> Dim:
  match fits:
    case True{}:
      D{w, h}
    case False{}:
      match wide:
        case True{}:
          D{maxw, Nat.max(1n, Nat.div(Nat.mul(h, maxw), Nat.max(1n, w)))}
        case False{}:
          D{Nat.max(1n, Nat.div(Nat.mul(w, maxh), Nat.max(1n, h))), maxh}

def fit(+w: Nat, +h: Nat, +maxw: Nat, +maxh: Nat) -> Dim:
  +fits : Bool = Bool.and(Nat.is_le(w, maxw), Nat.is_le(h, maxh))
  +wide : Bool = Nat.is_ge(Nat.mul(w, maxh), Nat.mul(h, maxw))
  fit_pick(w, h, maxw, maxh, fits, wide)

def dim_w(d: Dim) -> Nat:
  match d:
    case D{w, _}: w

def dim_h(d: Dim) -> Nat:
  match d:
    case D{_, h}: h

# Identity for the thumbnail index: source plus its mtime/size.
def key(uri: String, mtime: Nat, size: Nat) -> String:
  uri ++ "|" ++ Nat.show(mtime) ++ "|" ++ Nat.show(size)

def stale(old_mtime: Nat, old_size: Nat, mtime: Nat, size: Nat) -> Bool:
  +same_m : Bool = Nat.is_eq(old_mtime, mtime)
  +same_s : Bool = Nat.is_eq(old_size, size)
  Bool.not(Bool.and(same_m, same_s))
