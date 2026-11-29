import Base
import ../../../networking/bnet/bnet_smb/util.bend as U
import ../../../networking/bnet/bnet_smb/smb.bend as S

def main() -> IO(Unit):
  do IO<Unit>:
    +msg : List<&2, U32> = U.concat_bytes([S.header(5, 8, 3, 1, 1234, 0), S.create_body("test.bin", False{})])
    IO.print("MSG " ++ U.hex(msg))
    +key : List<&2, U32> = U.unhex("0c868a403bfd7a93a3001ef22ef02e3f")
    IO.print("MAC2 " ++ U.hex(S.mac(528, key, msg)))
    +k3 : List<&2, U32> = S.signing_key(768, key)
    IO.print("K3 " ++ U.hex(k3))
    IO.print("MAC3 " ++ U.hex(S.mac(768, k3, msg)))
    +sg : List<&2, U32> = S.signed(msg, S.mac(528, key, msg))
    IO.print("SPLICE " ++ U.hex(U.slice(sg, 48n, 16n)))
    IO.print("PREFIX " ++ Bool.pick(String, String.eq(U.hex(U.slice(sg, 0n, 48n)), U.hex(U.slice(msg, 0n, 48n))), "ok", "BAD"))
    IO.print("SUFFIX " ++ Bool.pick(String, String.eq(U.hex(U.slice(sg, 64n, 200n)), U.hex(U.slice(msg, 64n, 200n))), "ok", "BAD"))