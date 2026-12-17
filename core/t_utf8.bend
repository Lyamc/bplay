import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("of233", U.hex(U.utf8_of(233)), "c3a9")
    +xs : List<&2, U32> = [195, 169]
    z2 : Unit <- T.eq("lit", U.hex(xs), "c3a9")
    z3 : Unit <- T.eq("rev", U.hex(U.rev_bytes(xs)), "a9c3")
    z4 : Unit <- T.eq("app", U.hex(List.append(&2, U32, xs, Nil{})), "c3a9")
    z5 : Unit <- T.eq("done", U.hex(U.done(U.w_bytes(Nil{}, xs))), "c3a9")
    z6 : Unit <- T.eq("utf8", U.hex(U.utf8_go(String.to_list(String.from_list([Char.from_u32(233)])), Nil{})), "c3a9")
    IO.pure(Unit, Unit{})
