import Base
import ./viz.bend as V
import ./testing.bend as T

def show(b: V.Bar) -> String:
  match b:
    case V.R{h, c}:
      Nat.show(h) ++ "|" ++ c

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("bar", show(V.bar(128n, 255n, 100n, "FF00FF")), "50|FF00FF")
    IO.pure(Unit, Unit{})
