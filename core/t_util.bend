import Base
import ../../../networking/bnet/bnet_smb/util.bend as U

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("hex: " ++ U.hex([0, 15, 171, 255]))
    IO.print("unhex: " ++ U.hex(U.unhex("00ff10")))
    IO.print("utf8: " ++ U.hex(U.utf8("hÃ©â†’")))
    IO.print("str: " ++ U.str(U.utf8("hÃ©â†’ ok")))
    IO.print("enc: " ++ U.url_encode("a b/c?d=Ã©"))
    IO.print("dec: " ++ U.url_decode(U.utf8("a%20b%2Fc%3Fd%3D%C3%A9")))
    IO.print("json: " ++ U.json_str("a\"b\\c\nd"))
    IO.print("join: " ++ U.join_path("smb://x/m", "file.mkv") ++ " " ++ U.join_path("smb://x/m/", "f"))
    +xs : List<&2, U32> = [1, 2, 3, 4, 5, 6]
    IO.print("slice: " ++ U.hex(U.slice(xs, 2n, 3n)))
    IO.print("u16le: " ++ U.show_u32(U.u16le(xs, 2n)) ++ " u32le: " ++ U.show_u32(U.u32le(xs, 1n)))
    acc : List<&2, U32> = U.done(U.w_u32be(U.w_u16be(U.w_u8(Nil{}, 1), 4660), 305419896))
    IO.print("w: " ++ U.hex(acc))
    IO.print("parse: " ++ U.show_u32(U.parse_u32(" 1234 ")))


