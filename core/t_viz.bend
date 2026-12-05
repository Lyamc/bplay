import Base
import ./viz.bend as V

def show(b: V.Bar) -> IO(Unit):
  match b:
    case V.R{h, c}:
      do IO<Unit>:
        IO.print("height=" ++ Nat.show(h))
        IO.print("color=" ++ c)

def main() -> IO(Unit):
  do IO<Unit>:
    show(V.bar(128n, 255n, 100n, "FF00FF"))
