# Runtime smoke test for the pure domain helpers (LAWS.bend covers the proofs).
#   bend core/t_domain.bend
import Base
import ./domain.bend as D

def show(n: Nat) -> String:
  Nat.show(n)

def table() -> List<&2, D.KV>:
  [D.KV{1n, 10n}, D.KV{2n, 20n}]

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("lookup 1 = " ++ show(D.lookup(1n, table())))
    IO.print("lookup 2 = " ++ show(D.lookup(2n, table())))
    IO.print("lookup 3 = " ++ show(D.lookup(3n, table())))
    IO.print("after put 1: rows = " ++ show(D.rows(D.put(1n, 99n, table()))) ++ " value = " ++ show(D.lookup(1n, D.put(1n, 99n, table()))))
    IO.print("put/lookup law sample = " ++ Bool.pick(String, Nat.is_eq(D.lookup(7n, D.put(7n, 70n, table())), 70n), "ok", "FAIL"))
    IO.print("keys = " ++ Nat.show(List.length(&2, Nat, D.keys(D.put(1n, 99n, table())))))
    IO.print("offset halves = " ++ U32.show(D.offset_lo(D.offset_of(123, 4))) ++ "/" ++ U32.show(D.offset_hi(D.offset_of(123, 4))))
