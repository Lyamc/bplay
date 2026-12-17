# LAN host discovery merge/rank policy (Phase 4.2).
import Base

type Host is Data:
  H{name: String, addr: String, kind: String}

def eq_pick(eq: Bool, next: Bool) -> Bool:
  match eq:
    case True{}: True{}
    case False{}: next

def has_addr(+addr: String, xs: List<&2, Host>) -> Bool:
  match xs:
    case Nil{}: False{}
    case h <> t:
      match h:
        case H{_, a, _}:
          eq_pick(String.eq(a, addr), has_addr(addr, t))

def add_pick(+h: Host, +acc: List<&2, Host>, dup: Bool) -> List<&2, Host>:
  match dup:
    case True{}: acc
    case False{}: h <> acc

def merge_go(+xs: List<&2, Host>, +acc: List<&2, Host>) -> List<&2, Host>:
  match xs:
    case Nil{}: List.reverse(&2, Host, acc)
    case h <> t:
      match h:
        case H{_, addr, _}:
          merge_go(t, add_pick(h, acc, has_addr(addr, acc)))

def merge(xs: List<&2, Host>) -> List<&2, Host>:
  merge_go(xs, Nil{})

def name_le(a: Host, b: Host) -> Bool:
  match a b:
    case H{na, _, _} H{nb, _, _}:
      String.is_le(String.to_lower(na), String.to_lower(nb))

def sort(xs: List<&2, Host>) -> List<&2, Host>:
  List.sort(~Host, ~name_le, xs)
