import Base
import ../../../networking/bnet/bnet_smb/util.bend as U

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("of233: " ++ U.hex(U.utf8_of(233)))
    +xs : List<&2, U32> = [195, 169]
    IO.print("lit: " ++ U.hex(xs))
    IO.print("rev: " ++ U.hex(U.rev_bytes(xs)))
    IO.print("app: " ++ U.hex(List.append(&2, U32, xs, Nil{})))
    IO.print("done: " ++ U.hex(U.done(U.w_bytes(Nil{}, xs))))
    IO.print("bytes: " ++ U.hex(U.utf8_go(String.to_list(String.from_list([Char.from_u32(233)])), Nil{})))

