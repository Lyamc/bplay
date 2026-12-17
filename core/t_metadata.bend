# Runtime test for core/metadata.bend.
import Base
import ./metadata.bend as M
import ./testing.bend as T

def show(u: M.Url) -> String:
  match u:
    case M.U{scheme, host, path}:
      scheme ++ "|" ++ host ++ "|" ++ path

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("parse", show(M.parse_url("https://example.com/a/b?x=1")), "https|example.com|/a/b?x=1")
    z2 : Unit <- T.true("public", M.allowed_uri("https://example.com/a"))
    z3 : Unit <- T.true("lan denied", Bool.not(M.allowed_uri("http://10.0.0.1/a")))
    z4 : Unit <- T.true("loopback denied", Bool.not(M.allowed_uri("http://127.0.0.1/a")))
    z5 : Unit <- T.true("ftp denied", Bool.not(M.allowed_uri("ftp://example.com/a")))
    z6 : Unit <- T.true("ipv4", M.is_ipv4("10.0.0.1"))
    IO.pure(Unit, Unit{})
