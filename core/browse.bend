# Pure browse sorting/filtering (Phase 4.1/4.2).
import Base

type Entry is Data:
  E{name: String, dir: Bool, size: Nat, kind: String}

def name_order(na: String, nb: String, da: Bool, db: Bool) -> Bool:
  match da db:
    case True{} False{}:
      True{}
    case False{} True{}:
      False{}
    case _ _:
      String.is_le(String.to_lower(na), String.to_lower(nb))

def name_le(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{na, da, _, _} E{nb, db, _, _}:
      name_order(na, nb, da, db)

def size_le(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{_, _, sa, _} E{_, _, sb, _}:
      Nat.is_le(sa, sb)

def kind_le(a: Entry, b: Entry) -> Bool:
  match a b:
    case E{_, _, _, ka} E{_, _, _, kb}:
      String.is_le(ka, kb)

def sort_name(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~name_le, xs)

def sort_size(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~size_le, xs)

def sort_kind(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~kind_le, xs)

def sort_mode(xs: List<&2, Entry>, size: Bool, kind: Bool) -> List<&2, Entry>:
  match size:
    case True{}:
      sort_size(xs)
    case False{}:
      match kind:
        case True{}:
          sort_kind(xs)
        case False{}:
          sort_name(xs)

def sort_entries(xs: List<&2, Entry>, +mode: String) -> List<&2, Entry>:
  sort_mode(xs, String.eq(mode, "size"), String.eq(mode, "kind"))

def contains_ci(name: String, query: String) -> Bool:
  String.contains(String.to_lower(name), String.to_lower(query))

def filter_acc(h: Entry, +acc: List<&2, Entry>, keep: Bool) -> List<&2, Entry>:
  match keep:
    case True{}:
      h <> acc
    case False{}:
      acc

def filter_go(+xs: List<&2, Entry>, +query: String, +acc: List<&2, Entry>) -> List<&2, Entry>:
  match xs:
    case Nil{}:
      List.reverse(&2, Entry, acc)
    case h <> t:
      match h:
        case E{name, _, _, _}:
          filter_go(t, query, filter_acc(h, acc, contains_ci(name, query)))

def filter(xs: List<&2, Entry>, +query: String) -> List<&2, Entry>:
  filter_go(xs, query, Nil{})
