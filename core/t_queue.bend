# Runtime test for core/queue.bend.
import Base
import ./queue.bend as Q
import ./testing.bend as T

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
    z1 : Unit <- T.eq("current", title(Q.current(q())), "Beta")
    z2 : Unit <- T.eq("next", title(Q.current(Q.next(q()))), "Gamma")
    z3 : Unit <- T.eq("prev", title(Q.current(Q.prev(q()))), "Alpha")
    z4 : Unit <- T.eq("auto last", Q.end_action(q(), "auto", True{}), "stop")
    z5 : Unit <- T.eq("auto more", Q.end_action(q(), "auto", False{}), "next")
    z6 : Unit <- T.eq("loop", Q.end_action(q(), "loop", True{}), "repeat")
    z7 : Unit <- T.eq("loop-playlist", Q.end_action(q(), "loop-playlist", True{}), "next")
    z8 : Unit <- T.eq("ask", Q.end_action(q(), "ask", True{}), "ask")
    IO.pure(Unit, Unit{})
