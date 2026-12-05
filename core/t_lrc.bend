# Runtime smoke test for core/lrc.bend.
import Base
import ./lrc.bend as L

def show(xs: List<&2, L.Lrc>) -> IO(Unit):
  match xs:
    case Nil{}:
      IO.print("(end)")
    case h <> t:
      match h:
        case L.Lrc{ms, text}:
          do IO<Unit>:
            IO.print(Nat.show(ms) ++ " -> " ++ text)
            show(t)

def sample() -> String:
  "[00:01.50]first line\n[00:12]second line\nplain\n[01:02.250]third"

def main() -> IO(Unit):
  do IO<Unit>:
    show(L.parse(sample()))
    IO.print("at 1300ms: " ++ L.text_at(L.parse(sample()), 1300n))
