import Base

type Box is Data:
  Bx{x: U32, y: U32}

def mk(n: Nat) -> IO(Box):
  IO.pure(Box, Bx{U32.from_nat(n), U32.from_nat(3n)})

def cb(m: Box) -> IO(U32):
  match m:
    case Bx{x, y}:
      IO.pure(U32, U32.add(x, y))

def main() -> IO(Unit):
  do IO<Unit>:
    v : U32 <- IO.bind(Box, U32, mk(5n), cb)
    IO.print("v: " ++ U32.show(v))
