# Runtime test for core/cruise.bend.
import Base
import ./cruise.bend as C
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    +s0 : C.Step = C.step(C.new(4n, 1n), 5n, 15n)
    +s1 : C.Step = C.step(C.next(s0), 2n, 15n)
    +s2 : C.Step = C.step(C.next(s1), 15n, 15n)
    z1 : Unit <- T.eq("rate low", Nat.show(C.rate(s0)), "50")
    z2 : Unit <- T.eq("rate lower", Nat.show(C.rate(s1)), "75")
    z3 : Unit <- T.eq("rate full", Nat.show(C.rate(s2)), "23")
    IO.pure(Unit, Unit{})
