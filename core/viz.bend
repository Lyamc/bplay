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

# A deterministic triangle wave in 0..255; the synthetic fallback level used
# while no PCM/FFT tap is available.
def tri_up(+p: Nat, +half: Nat) -> Nat:
  Nat.div(Nat.mul(p, 255n), Nat.max(1n, half))

def tri_branch(+p: Nat, +period: Nat, +half: Nat, first: Bool) -> Nat:
  match first:
    case True{}:
      tri_up(p, half)
    case False{}:
      tri_up(Nat.sub(period, p), half)

def tri(+tick: Nat, +period: Nat, +half: Nat) -> Nat:
  +p : Nat = Nat.mod(tick, period)
  tri_branch(p, period, half, Nat.is_lt(p, half))

def pulse(tick: Nat) -> Nat:
  tri(tick, 52n, 26n)

# 0.4..1.0 scaled to 0..255, matching the old synthetic u_level.
def level255(tick: Nat) -> Nat:
  Nat.add(102n, Nat.div(Nat.mul(pulse(tick), 153n), 255n))
