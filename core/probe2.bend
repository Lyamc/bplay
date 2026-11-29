import Base

def inc(+x: U32) -> U32:
  (x + 1 : U32)

def via_map_explicit(xs: List<U32>) -> List<U32>:
  List.map(~U32, ~U32, ~(x => inc(x)), xs)

def via_map_new(xs: List<U32>) -> List<U32>:
  List.map(~(x => inc(x)), xs)

def via_map_reuse(xs: List<&2, U32>) -> List<&2, U32>:
  List.map(~(x => inc(x)), xs)

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("ok")
