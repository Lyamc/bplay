import Base
import ./discovery.bend as D
import ./testing.bend as T

def join(xs: List<&2, D.Host>, +acc: String) -> String:
  match xs:
    case Nil{}: acc
    case h <> t:
      match h:
        case D.H{name, _, _}: join(t, acc ++ name ++ " ")

def names(xs: List<&2, D.Host>) -> String:
  join(xs, "")

def hosts() -> List<&2, D.Host>:
  [D.H{"nas", "192.0.2.10", "smb"}, D.H{"nas-dup", "192.0.2.10", "smb"}, D.H{"tv", "192.0.2.20", "dlna"}]

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("merged", names(D.merge(hosts())), "nas tv ")
    z2 : Unit <- T.eq("sorted", names(D.sort(D.merge(hosts()))), "nas tv ")
    IO.pure(Unit, Unit{})
