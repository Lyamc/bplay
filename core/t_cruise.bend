# Runtime test for core/cruise.bend.
import Base
import ./cruise.bend as C

def main() -> IO(Unit):
  do IO<Unit>:
    +s0 : C.Step = C.step(C.new(4n, 1n), 5n, 15n)
    +s1 : C.Step = C.step(C.next(s0), 2n, 15n)
    +s2 : C.Step = C.step(C.next(s1), 15n, 15n)
    IO.print("rate low buffer=" ++ Nat.show(C.rate(s0)))
    IO.print("rate lower buffer=" ++ Nat.show(C.rate(s1)))
    IO.print("rate full buffer=" ++ Nat.show(C.rate(s2)))
