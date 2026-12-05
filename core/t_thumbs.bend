import Base
import ./thumbs.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    +d : T.Dim = T.fit(1920n, 1080n, 480n, 480n)
    IO.print("fit=" ++ Nat.show(T.dim_w(d)) ++ "x" ++ Nat.show(T.dim_h(d)))
    +p : T.Dim = T.fit(300n, 200n, 480n, 480n)
    IO.print("small=" ++ Nat.show(T.dim_w(p)) ++ "x" ++ Nat.show(T.dim_h(p)))
    IO.print("key=" ++ T.key("smb://s/a.mkv", 10n, 20n))
    IO.print("stale=" ++ Bool.pick(String, T.stale(1n, 2n, 1n, 3n), "true", "false"))
