import Base

def nibble(n: U32) -> Char:
  Maybe.default(&2, Char, String.get("0123456789abcdef", U32.to_nat(U32.and(n, 15))), '?')

def hex_byte(+b: U32) -> String:
  String.from_list([nibble(U32.shrn(b, 4n)), nibble(b)])

def hex_list(xs: List<&2, U32>) -> String:
  String.concat(List.map(~(b => hex_byte(b)), xs))

def sum_list(xs: List<&2, U32>) -> U32:
  List.foldl(~(acc => x => (acc + x : U32)), xs, 0)

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("hello " ++ "SMB" ++ " len=" ++ Nat.show(String.length("SMB")))
    IO.print("hex=" ++ hex_byte(171) ++ "," ++ hex_byte(10))
    xs : List<U32> = [0, 15, 255, 16]
    IO.print("bytes=" ++ hex_list(xs))
    parts : List<String> = String.split("a/b//c", '/')
    IO.print("parts=" ++ Nat.show(List.length(parts)) ++ " -> " ++ String.join(parts, "|"))
    IO.print("sum=" ++ U32.show(sum_list(xs)))
    IO.print(String.to_upper("mixed Case 42"))
    IO.print("quote=" ++ String.quote("a\"b"))
    b : List<Char> = String.to_list("abc")
    IO.print("chars=" ++ Nat.show(List.length(b)))
    IO.print("trim=" ++ String.trim("  x  ") ++ "|")
    IO.print("drop=" ++ String.drop("abcdef", 2) ++ " take=" ++ String.take("abcdef", 3))





