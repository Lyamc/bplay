# Runtime test for core/engine.bend.
import Base
import ./engine.bend as E

def main() -> IO(Unit):
  do IO<Unit>:
    +s0 : E.AppState = E.initial()
    +s1 : E.AppState = E.apply(s0, E.CPlay{})
    +s2 : E.AppState = E.apply(s1, E.CSeek{120n})
    +s3 : E.AppState = E.apply(s2, E.CVolume{250n})
    +s4 : E.AppState = E.apply(s3, E.CPause{})
    IO.print("playing=" ++ Bool.pick(String, E.playing(s1), "yes", "no"))
    IO.print("position=" ++ Nat.show(E.position(s2)))
    IO.print("volume_clamped=" ++ Nat.show(E.volume(s3)))
    IO.print("paused=" ++ Bool.pick(String, E.paused(s4), "yes", "no"))
    IO.print("snap=" ++ E.snapshot(s4))
