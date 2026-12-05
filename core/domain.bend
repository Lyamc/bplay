# Pure, total domain helpers shared by the engine, storage and UI layers.
# Everything here must stay `@unsafe`-free so LAWS.bend / PROOF.bend can reason
# about it with the proven kernel. Phase 4 grows this module into uri/display/
# lrc/queue/quality/cruise/subs; the storage helpers below are the first slice
# (a deterministic key/value table, the shape bdb uses for settings).

import Base

# A settings row: a numeric key and its value. The production store uses the
# same put/lookup shape with string keys; the Nat version is the proof model.
type KV is Data:
  KV{k: Nat, v: Nat}

# Proof-carrying equality decision. The `Or` keeps the branch witness so a
# match on `eq_or` refines both the computation and its proof.
def EqSame(a: Nat, b: Nat) -> Type:
  match a b:
    case 0n 0n:
      Unit
    case 0n 1n+_:
      Empty
    case 1n+_ 0n:
      Empty
    case 1n+a1 1n+b1:
      EqSame(a1, b1)

def EqDiff(a: Nat, b: Nat) -> Type:
  match a b:
    case 0n 0n:
      Empty
    case 0n 1n+_:
      Unit
    case 1n+_ 0n:
      Unit
    case 1n+a1 1n+b1:
      EqDiff(a1, b1)

def eq_or(a: Nat, b: Nat) -> Or(EqSame(a, b), EqDiff(a, b)):
  match a b:
    case 0n 0n:
      Inl{Unit{}}
    case 0n 1n+_:
      Inr{Unit{}}
    case 1n+_ 0n:
      Inr{Unit{}}
    case 1n+a1 1n+b1:
      eq_or(a1, b1)

def put_at(k: Nat, v: Nat, hk: Nat, hv: Nat, t: List<&2, KV>, r: List<&2, KV>, c: Or(EqSame(k, hk), EqDiff(k, hk))) -> List<&2, KV>:
  match c:
    case Inl{_}:
      KV{k, v} <> t
    case Inr{_}:
      KV{hk, hv} <> r

# Replace the first row with key k, or append one when absent. Later rows with
# the same key are shadowed, never touched: an update never rewrites the table.
def put(+k: Nat, +v: Nat, +xs: List<&2, KV>) -> List<&2, KV>:
  match xs:
    case Nil{}:
      [KV{k, v}]
    case h <> t:
      match h:
        case KV{hk, hv}:
          put_at(k, v, hk, hv, t, put(k, v, t), eq_or(k, hk))

def lookup_at(k: Nat, hk: Nat, hv: Nat, r: Nat, c: Or(EqSame(k, hk), EqDiff(k, hk))) -> Nat:
  match c:
    case Inl{_}:
      hv
    case Inr{_}:
      r

# First value for key k, or 0 when absent.
def lookup(+k: Nat, +xs: List<&2, KV>) -> Nat:
  match xs:
    case Nil{}:
      0n
    case h <> t:
      match h:
        case KV{hk, hv}:
          lookup_at(k, hk, hv, lookup(k, t), eq_or(k, hk))

# Every key in the table, in order.
def keys(+xs: List<&2, KV>) -> List<&2, Nat>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      match h:
        case KV{hk, hv}:
          hk <> keys(t)

# Number of rows in a table.
def rows(xs: List<&2, KV>) -> Nat:
  match xs:
    case Nil{}:
      0n
    case _ <> t:
      1n+rows(t)

# 64-bit offset model: (lo, hi) U32 halves. The production C effects use the
# same carry: value = lo + hi * 2^32.
type Offset is Data:
  O{lo: U32, hi: U32}

def offset_of(lo: U32, hi: U32) -> Offset:
  O{lo, hi}

def offset_lo(o: Offset) -> U32:
  match o:
    case O{lo, hi}:
      lo

def offset_hi(o: Offset) -> U32:
  match o:
    case O{lo, hi}:
      hi
