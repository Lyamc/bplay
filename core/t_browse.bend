# Runtime test for core/browse.bend.
import Base
import ./browse.bend as B

def join(xs: List<&2, B.Entry>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case B.E{name, _, _, _}:
          join(t, String.append(acc, name ++ " "))

def names(xs: List<&2, B.Entry>) -> String:
  join(xs, "")

def entries() -> List<&2, B.Entry>:
  [B.E{"b.mkv", False{}, 200n, "video"},
   B.E{"a.mp3", False{}, 50n, "audio"},
   B.E{"Folder", True{}, 0n, "dir"}]

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("name=" ++ names(B.sort_entries(entries(), "name")))
    IO.print("size=" ++ names(B.sort_entries(entries(), "size")))
    IO.print("filter=.mkv=" ++ names(B.filter(entries(), ".mkv")))
