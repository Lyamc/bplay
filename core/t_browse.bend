# Runtime test for core/browse.bend.
import Base
import ./browse.bend as B
import ./testing.bend as T

def join(xs: List<&2, B.Entry>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case B.E{name, _, _, _, _}:
          join(t, String.append(acc, name ++ " "))

def names(xs: List<&2, B.Entry>) -> String:
  join(xs, "")

def entries() -> List<&2, B.Entry>:
  [B.E{"b.mkv", False{}, 200n, "video", 30n},
   B.E{"a.mp3", False{}, 50n, "audio", 10n},
   B.E{"Folder", True{}, 0n, "dir", 20n},
   B.E{"c.mkv", False{}, 500n, "video", 1n}]

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("name", names(B.sort_entries(entries(), "name")), "Folder a.mp3 b.mkv c.mkv ")
    z2 : Unit <- T.eq("size", names(B.sort_entries(entries(), "size")), "Folder c.mkv b.mkv a.mp3 ")
    z3 : Unit <- T.eq("date", names(B.sort_entries(entries(), "date")), "Folder b.mkv a.mp3 c.mkv ")
    z4 : Unit <- T.eq("filter", names(B.filter(entries(), ".MKV")), "b.mkv c.mkv ")
    z5 : Unit <- T.eq("empty", names(B.filter(entries(), "zzz")), "")
    IO.pure(Unit, Unit{})
