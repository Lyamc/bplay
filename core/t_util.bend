import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("hex", U.hex([0, 15, 171, 255]), "000fabff")
    z2 : Unit <- T.eq("unhex", U.hex(U.unhex("00ff10")), "00ff10")
    z3 : Unit <- T.eq("utf8", U.hex(U.utf8("hé→")), "68c3a9e28692")
    z4 : Unit <- T.eq("str", U.str(U.utf8("hé→ ok")), "hé→ ok")
    z5 : Unit <- T.eq("enc", U.url_encode("a b/c?d=é"), "a%20b%2fc%3fd%3d%c3%a9")
    z6 : Unit <- T.eq("dec", U.url_decode(U.utf8("a%20b%2Fc%3Fd%3D%C3%A9")), "a b/c?d=é")
    z7 : Unit <- T.eq("json", U.json_str("a\"b\\c\nd"), "\"a\\\"b\\\\c\\u000ad\"")
    z8 : Unit <- T.eq("join", U.join_path("smb://x/m", "file.mkv") ++ " " ++ U.join_path("smb://x/m/", "f"), "smb://x/m/file.mkv smb://x/m/f")
    +xs : List<&2, U32> = [1, 2, 3, 4, 5, 6]
    z9 : Unit <- T.eq("slice", U.hex(U.slice(xs, 2n, 3n)), "030405")
    z10 : Unit <- T.eq("u16le", U.show_u32(U.u16le(xs, 2n)) ++ " " ++ U.show_u32(U.u32le(xs, 1n)), "1027 84148994")
    acc : List<&2, U32> = U.done(U.w_u32be(U.w_u16be(U.w_u8(Nil{}, 1), 4660), 305419896))
    z11 : Unit <- T.eq("w", U.hex(acc), "01123412345678")
    z12 : Unit <- T.eq("parse", U.show_u32(U.parse_u32(" 1234 ")), "1234")
    IO.pure(Unit, Unit{})
