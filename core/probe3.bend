import Base
import ./probe_lib.bend as L

type Entry is Data:
  File{name: String, size: U32}
  Dir{name: String}

def describe(e: Entry) -> String:
  match e:
    case File{name, size}:
      "f:" ++ name ++ ":" ++ U32.show(size)
    case Dir{name}:
      "d:" ++ name

def loop(n: Nat, acc: U32) -> U32:
  match n:
    case 0n:
      acc
    case 1n+p:
      loop(p, (acc + 2 : U32))

@unsafe def countdown(+n: U32) -> U32:
  countdown_if(n, U32.is_zero(n))

def countdown_if(n: U32, z: Bool) -> U32:
  match z:
    case True{}:
      0
    case False{}:
      countdown(U32.sub(n, 1))

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print(L.hex_byte(255) ++ " " ++ L.hex_list([1, 2, 171]))
    IO.print(describe(File{"movie.mkv", 1234}))
    IO.print(describe(Dir{"subs"}))
    IO.print("loop=" ++ U32.show(loop(10n, 0)))
    IO.print("count=" ++ U32.show(countdown(5)))
    IO.print("cmp=" ++ Bool.show(String.is_lt("a", "b")))
    xs : List<&2, U32> = [3, 1, 2]
    sorted : List<&2, U32> = List.sort(~U32, ~(a => b => U32.is_lt(a, b)), xs)
    IO.print("sorted=" ++ String.join(L.map2(~U32, ~String, ~(x => U32.show(x)), sorted), ","))
    IO.print("utf16=" ++ L.hex_list(L.utf16le("Hi?")))
    IO.print("decoded=" ++ L.decode_utf16le(L.utf16le("Hi?!")))
    m : List<&2, U32> = [7]
    IO.print("maybe=" ++ U32.show(U32.from_nat(List.length(&2, U32, m))))







