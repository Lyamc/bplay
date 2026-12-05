# Pure visualizer band-to-bar policy (Phase 4.4).
import Base

type Bands is Data:
  B{low: Nat, mid: Nat, high: Nat}

type Bar is Data:
  R{height: Nat, color: String}

def clamp(n: Nat, max: Nat) -> Nat:
  Nat.min(max, n)

def bar(level: Nat, +max: Nat, height: Nat, color: String) -> Bar:
  R{Nat.div(Nat.mul(clamp(level, max), height), Nat.max(1n, max)), color}

def lowest(b: Bands) -> Nat:
  match b: case B{l, _, _}: l

def mid(b: Bands) -> Nat:
  match b: case B{_, m, _}: m

def high(b: Bands) -> Nat:
  match b: case B{_, _, h}: h
