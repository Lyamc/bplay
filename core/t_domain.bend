# Runtime test for the pure domain helpers (LAWS.bend covers the proofs).
import Base
import ./domain.bend as D
import ./testing.bend as T

def show(n: Nat) -> String:
  Nat.show(n)

def table() -> List<&2, D.KV>:
  [D.KV{1n, 10n}, D.KV{2n, 20n}]

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("lookup 1", show(D.lookup(1n, table())), "10")
    z2 : Unit <- T.eq("lookup 2", show(D.lookup(2n, table())), "20")
    z3 : Unit <- T.eq("lookup 3", show(D.lookup(3n, table())), "0")
    z4 : Unit <- T.eq("put rows", show(D.rows(D.put(1n, 99n, table()))), "2")
    z5 : Unit <- T.eq("put value", show(D.lookup(1n, D.put(1n, 99n, table()))), "99")
    z6 : Unit <- T.true("put/lookup law", Nat.is_eq(D.lookup(7n, D.put(7n, 70n, table())), 70n))
    z7 : Unit <- T.eq("keys", Nat.show(List.length(&2, Nat, D.keys(D.put(1n, 99n, table())))), "2")
    z8 : Unit <- T.eq("offset halves", U32.show(D.offset_lo(D.offset_of(123, 4))) ++ "/" ++ U32.show(D.offset_hi(D.offset_of(123, 4))), "123/4")
    IO.pure(Unit, Unit{})
