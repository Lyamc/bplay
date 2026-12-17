# Runtime test for core/telemetry.bend.
import Base
import ./telemetry.bend as T
import ./testing.bend as Tst

def build() -> T.Ring:
  r1 : T.Ring = T.push(T.new_ring(2n), T.ev("StreamOpen", [T.field("scheme", "smb"), T.field("ms", "12")]))
  r2 : T.Ring = T.push(r1, T.ev("StreamRead", [T.field("off", "0"), T.field("n", "262144")]))
  T.push(r2, T.ev("StreamSeek", [T.field("to", "99")]))

def fill(+n: Nat, xs: List<&2, T.Samp>) -> List<&2, T.Samp>:
  match n:
    case 0n:
      xs
    case 1n++f:
      fill(f, T.push_sample(xs, T.sample(n, n, n, n)))

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- Tst.eq("length", Nat.show(T.length(build())), "2")
    z2 : Unit <- Tst.contains("json", T.to_json(build()), "\"StreamRead\"")
    z3 : Unit <- Tst.eq("samples", Nat.show(List.length(&2, T.Samp, fill(61n, Nil{}))), "60")
    z4 : Unit <- Tst.eq("ring", T.ring_text(fill(3n, Nil{})), "3,3,3,3;2,2,2,2;1,1,1,1")
    z5 : Unit <- Tst.eq("parsed", Nat.show(List.length(&2, T.Samp, T.parse_ring(T.ring_text(fill(3n, Nil{}))))), "3")
    IO.pure(Unit, Unit{})
