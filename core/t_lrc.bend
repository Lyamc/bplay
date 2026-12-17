# Runtime test for core/lrc.bend.
import Base
import ./lrc.bend as L
import ./testing.bend as T

def sample() -> String:
  "[00:01.50]first line\n[00:12]second line\nplain\n[01:02.250]third"

def show(xs: List<&2, L.Lrc>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      match h:
        case L.Lrc{ms, text}:
          show(t, acc ++ Nat.show(ms) ++ "->" ++ text ++ ";")

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("parse", show(L.parse(sample()), ""), "1500->first line;12000->second line;62250->third;")
    z2 : Unit <- T.eq("at 1300", L.text_at(L.parse(sample()), 1300n), "")
    z3 : Unit <- T.eq("at 1500", L.text_at(L.parse(sample()), 1500n), "first line")
    z4 : Unit <- T.eq("at 13000", L.text_at(L.parse(sample()), 13000n), "second line")
    IO.pure(Unit, Unit{})
