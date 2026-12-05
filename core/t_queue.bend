# Runtime test for core/queue.bend.
import Base
import ./queue.bend as Q

def title(m: Maybe<&2, Q.Media>) -> String:
  match m:
    case Some{Q.M{_, t, _}}:
      t
    case None{}:
      "<none>"

def q() -> Q.Queue:
  Q.Q{[Q.M{"a", "Alpha", 100n}, Q.M{"b", "Beta", 200n}, Q.M{"c", "Gamma", 300n}], 1n, "off"}

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("current=" ++ title(Q.current(q())))
    IO.print("next=" ++ title(Q.current(Q.next(q()))))
    IO.print("prev=" ++ title(Q.current(Q.prev(q()))))
    IO.print("end auto last=" ++ Q.end_action(q(), "auto", True{}))
    IO.print("end auto more=" ++ Q.end_action(q(), "auto", False{}))
    IO.print("end loop=" ++ Q.end_action(q(), "loop", True{}))
    IO.print("end playlist=" ++ Q.end_action(q(), "loop-playlist", True{}))
    IO.print("end ask=" ++ Q.end_action(q(), "ask", True{}))
