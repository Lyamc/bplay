# Runtime test for core/metadata.bend.
import Base
import ./metadata.bend as M

def show(u: M.Url) -> String:
  match u:
    case M.U{scheme, host, path}:
      scheme ++ "|" ++ host ++ "|" ++ path

def b(v: Bool) -> String:
  Bool.pick(String, v, "true", "false")

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("parse=" ++ show(M.parse_url("https://example.com/a/b?x=1")))
    IO.print("public=" ++ b(M.allowed_uri("https://example.com/a")))
    IO.print("lan=" ++ b(M.allowed_uri("http://192.168.1.5/a")))
    IO.print("loop=" ++ b(M.allowed_uri("http://127.0.0.1/a")))
    IO.print("ftp=" ++ b(M.allowed_uri("ftp://example.com/a")))
    IO.print("ipv4=" ++ b(M.is_ipv4("10.0.0.1")))
