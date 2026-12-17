# Runtime test for core/engine.bend.
import Base
import ./engine.bend as E
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    +s0 : E.AppState = E.initial()
    +s1 : E.AppState = E.apply(s0, E.CPlay{})
    +s2 : E.AppState = E.apply(s1, E.CSeek{120n})
    +s3 : E.AppState = E.apply(s2, E.CVolume{250n})
    +s4 : E.AppState = E.apply(s3, E.CPause{})
    z1 : Unit <- T.true("playing", E.playing(s1))
    z2 : Unit <- T.eq("position", Nat.show(E.position(s2)), "120")
    z3 : Unit <- T.eq("volume clamped", Nat.show(E.volume(s3)), "200")
    z4 : Unit <- T.true("paused", E.paused(s4))
    z5 : Unit <- T.eq("snap", E.snapshot(s4), "{\"playing\":true,\"paused\":true,\"position\":120,\"duration\":0,\"volume\":200,\"queue\":0}")
    IO.pure(Unit, Unit{})
