import Base

@unsafe def even(n: Nat) -> Bool:
  match n:
    case 0n:
      True{}
    case 1n+k:
      odd(k)

@unsafe def odd(n: Nat) -> Bool:
  match n:
    case 0n:
      False{}
    case 1n+k:
      even(k)

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("odd 7: " ++ Bool.show(odd(7n)))
