# Runtime smoke test for core/telemetry.bend.
import Base
import ./telemetry.bend as T

def build() -> T.Ring:
  r1 : T.Ring = T.push(T.new_ring(2n), T.ev("StreamOpen", [T.field("scheme", "smb"), T.field("ms", "12")]))
  r2 : T.Ring = T.push(r1, T.ev("StreamRead", [T.field("off", "0"), T.field("n", "262144")]))
  T.push(r2, T.ev("StreamSeek", [T.field("to", "99")]))

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("length=" ++ Nat.show(T.length(build())))
    IO.print(T.to_json(build()))
