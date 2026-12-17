# Thumbnail sizing, cache-key and eviction policy (Phase 4.3).
#
# The Android side only does file IO; the key/alias/geometry rules live here.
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

# ---------------------------------------------------------------- cache names
#
# HistoryThumbnails.kt names files by FNV-1a 32 over the UTF-8 bytes of
# "<uri>|<title>" (and a "<file name>|<title>" alias). Keep the same names so
# existing installs keep their thumbnails.

def fnv_step(h: U32, b: U32) -> U32:
  U32.mul(U32.xor(h, U32.and(b, 255)), 16777619)

def fnv_char(+h: U32, +cp: U32) -> U32:
  Bool.pick(U32,
    U32.is_lt(cp, 128), fnv_step(h, cp),
    Bool.pick(U32,
      U32.is_lt(cp, 2048),
      fnv_step(fnv_step(h, U32.or(U32.shrn(cp, 6n), 192)), U32.or(U32.and(cp, 63), 128)),
      Bool.pick(U32,
        U32.is_lt(cp, 65536),
        fnv_step(fnv_step(fnv_step(h, U32.or(U32.shrn(cp, 12n), 224)),
                           U32.or(U32.and(U32.shrn(cp, 6n), 63), 128)),
                  U32.or(U32.and(cp, 63), 128)),
        fnv_step(fnv_step(fnv_step(fnv_step(h, U32.or(U32.shrn(cp, 18n), 240)),
                                    U32.or(U32.and(U32.shrn(cp, 12n), 63), 128)),
                           U32.or(U32.and(U32.shrn(cp, 6n), 63), 128)),
                  U32.or(U32.and(cp, 63), 128)))))

def fnv_go(cs: List<&2, Char>, h: U32) -> U32:
  match cs:
    case Nil{}:
      h
    case c <> t:
      fnv_go(t, fnv_char(h, Char.to_u32(c)))

def fnv(s: String) -> U32:
  fnv_go(String.to_list(s), 2166136261)

def nib_char(+n: U32) -> Char:
  Bool.pick(Char,
    U32.is_lt(n, 10),
    Char.from_u32(U32.add(48, n)),
    Char.from_u32(U32.add(87, n)))

def hex8(+h: U32) -> String:
  String.from_list([
    nib_char(U32.and(U32.shrn(h, 28n), 15)),
    nib_char(U32.and(U32.shrn(h, 24n), 15)),
    nib_char(U32.and(U32.shrn(h, 20n), 15)),
    nib_char(U32.and(U32.shrn(h, 16n), 15)),
    nib_char(U32.and(U32.shrn(h, 12n), 15)),
    nib_char(U32.and(U32.shrn(h, 8n), 15)),
    nib_char(U32.and(U32.shrn(h, 4n), 15)),
    nib_char(U32.and(h, 15))])

def hash_key(raw: String) -> String:
  hex8(fnv(raw))

def last(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      h
    case _ <> t:
      last(t)

def file_name(uri: String) -> String:
  last(String.split(uri, '/'))

def primary_name(uri: String, title: String) -> String:
  hash_key(uri ++ "|" ++ title) ++ ".jpg"

def alias_pick(name: String) -> Bool:
  String.is_empty(name)

def alias_name(uri: String, title: String) -> String:
  +name : String = file_name(uri)
  Bool.pick(String, alias_pick(name), "",
    hash_key(name ++ "|" ++ title) ++ ".jpg")

def keep(known: Bool) -> Bool:
  known
