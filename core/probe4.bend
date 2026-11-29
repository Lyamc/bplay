import Base

type P is Data:
  Pair{a: U32, b: Maybe<U32>}

def loop(n: Nat, +acc: List<&2, U32>) -> IO(List<&2, U32>):
  match n:
    case 0n:
      IO.pure(List<&2, U32>, acc)
    case 1n+k:
      IO.bind(P, List<&2, U32>, mk(n), m => match m:
        case Pair{x, y}:
          match y:
            case Some{z}:
              loop(k, List.append(&2, U32, acc, List.cons(&2, U32, z, Nil{})))
            case None{}:
              IO.pure(List<&2, U32>, acc))

def mk(n: Nat) -> IO(P):
  IO.pure(P, Pair{U32.from_nat(n), Some{U32.from_nat(n)}})

def main() -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, U32> <- loop(5n, Nil{})
    IO.print("len: " ++ Nat.show(List.length(&2, xs)))
