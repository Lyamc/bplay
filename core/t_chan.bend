import Base
import ./testing.bend as T

def sent_ok(r: Result<&1, &1, U32, Unit>) -> Bool:
  match r:
    case Done{u}: True{}
    case Fail{e}: False{}

def main() -> IO(Unit):
  do IO<Unit>:
    chan : Chan(U32) <- Chan.new(U32, 1)
    r : Result<&1, &1, U32, Unit> <- Chan.send(U32, chan, 7)
    z : Unit <- T.true("channel send", sent_ok(r))
    IO.pure(Unit, Unit{})
