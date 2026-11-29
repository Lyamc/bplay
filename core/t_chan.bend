import Base

def worker(c: Chan(U32)) -> IO(Unit):
  do IO<Unit>:
    sent : Result<&1, &1, U32, Unit> <- Chan.send(U32, c, 7)
    IO.pure(Unit, Unit{})

def go(hit: Bool, j: Chan(U32)) -> IO(Unit):
  match hit:
    case True{}:
      worker(j)
    case False{}:
      IO.pure(Unit, Unit{})

def main() -> IO(Unit):
  do IO<Unit>:
    chan : Chan(U32) <- Chan.new(U32, 1)
    +j : Chan(U32) = chan
    z : Unit <- go(False{}, j)
    IO.print("ok")
