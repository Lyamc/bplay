# Pure browse sorting/filtering (Phase 4.1/4.2).
#
# Mirrors BrowserScreen's policy: folders first, name ascending; size and date
# descending with a name tie-break; search is a case-insensitive substring of
# the name.
import Base

type Entry is Data:
  E{name: String, dir: Bool, size: Nat, kind: String, mtime: Nat}

def lower(+s: String) -> String:
  String.to_lower(s)

def name_le(a: String, b: String) -> Bool:
  String.is_le(lower(a), lower(b))

# Folders first; inside one group the caller-supplied key decides.
def dirs_cmp(da: Bool, db: Bool, key_le: Bool) -> Bool:
  match da:
    case True{}:
      match db:
        case True{}:
          key_le
        case False{}:
          True{}
    case False{}:
      match db:
        case True{}:
          False{}
        case False{}:
          key_le

def size_vals(+na: String, +sa: Nat, +nb: String, +sb: Nat) -> Bool:
  Bool.or(Nat.is_gt(sa, sb), Bool.and(Nat.is_eq(sa, sb), name_le(na, nb)))

def date_vals(+na: String, +ma: Nat, +nb: String, +mb: Nat) -> Bool:
  Bool.or(Nat.is_gt(ma, mb), Bool.and(Nat.is_eq(ma, mb), name_le(na, nb)))

def kind_vals(+na: String, +ka: String, +nb: String, +kb: String) -> Bool:
  Bool.or(String.is_lt(ka, kb), Bool.and(String.eq(ka, kb), name_le(na, nb)))

def name_le_full(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{na, da, _, _, _} E{nb, db, _, _, _}:
      dirs_cmp(da, db, name_le(na, nb))

def size_le(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{na, da, sa, _, _} E{nb, db, sb, _, _}:
      dirs_cmp(da, db, size_vals(na, sa, nb, sb))

def date_le(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{na, da, _, _, ma} E{nb, db, _, _, mb}:
      dirs_cmp(da, db, date_vals(na, ma, nb, mb))

def kind_le(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{na, _, _, ka, _} E{nb, _, _, kb, _}:
      kind_vals(na, ka, nb, kb)

def sort_name(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~name_le_full, xs)

def sort_size(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~size_le, xs)

def sort_date(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~date_le, xs)

def sort_kind(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~kind_le, xs)

def sort_entries(xs: List<&2, Entry>, +mode: String) -> List<&2, Entry>:
  match mode:
    case "size":
      sort_size(xs)
    case "date":
      sort_date(xs)
    case "kind":
      sort_kind(xs)
    case _:
      sort_name(xs)

def contains_ci(name: String, query: String) -> Bool:
  String.contains(String.to_lower(name), String.to_lower(query))

def filter_acc(+h: Entry, +acc: List<&2, Entry>, keep: Bool) -> List<&2, Entry>:
  match keep:
    case True{}:
      h <> acc
    case False{}:
      acc

def filter_go(+xs: List<&2, Entry>, +query: String, +acc: List<&2, Entry>) -> List<&2, Entry>:
  match xs:
    case Nil{}:
      List.reverse(&2, Entry, acc)
    case +h <> t:
      match h:
        case E{name, _, _, _, _}:
          filter_go(t, query, filter_acc(h, acc, contains_ci(name, query)))

def filter(xs: List<&2, Entry>, +query: String) -> List<&2, Entry>:
  filter_go(xs, query, Nil{})

def entry_name(e: Entry) -> String:
  match e:
    case E{name, _, _, _, _}:
      name

def first_name(xs: List<&2, Entry>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> _:
      entry_name(h)
