# Runtime test for core/thumbs.bend.
import Base
import ./thumbs.bend as T
import ./testing.bend as Tst

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- Tst.eq("fit", Nat.show(T.dim_w(T.fit(1920n, 1080n, 480n, 480n))) ++ "x" ++ Nat.show(T.dim_h(T.fit(1920n, 1080n, 480n, 480n))), "480x270")
    z2 : Unit <- Tst.eq("hash empty", T.hash_key(""), "811c9dc5")
    z3 : Unit <- Tst.eq("hash uri", T.hash_key("smb://s1/a.mkv|A"), "81823088")
    z4 : Unit <- Tst.eq("hash utf8", T.hash_key("smb://h/share/Café.mkv|Café"), "7152f1f6")
    z5 : Unit <- Tst.eq("primary", T.primary_name("smb://s1/a.mkv", "A"), "81823088.jpg")
    z6 : Unit <- Tst.eq("alias", T.alias_name("smb://s1/a.mkv", "A"), "8d17bd87.jpg")
    z7 : Unit <- Tst.eq("alias empty", T.alias_name("", "A"), "")
    IO.pure(Unit, Unit{})
