# Pure CacheCruise controller (Phase 4.1/4.2).
# A small PI controller turns the demuxer buffer depth into a read-rate target.
# The native stream pipeline applies the rate; the controller itself is pure and
# testable, replacing the 250 ms config.tsv polling loop.
import Base

type Cruise is Data:
  C{kp: Nat, ki: Nat, integral: Nat, last_err: Nat}

type Step is Data:
  St{cruise: Cruise, rate: Nat}

def new(kp: Nat, ki: Nat) -> Cruise:
  C{kp, ki, 0n, 0n}

def err_pick(target: Nat, buffer: Nat, lt: Bool) -> Nat:
  match lt:
    case True{}:
      Nat.sub(target, buffer)
    case False{}:
      0n

def err(+target: Nat, +buffer: Nat) -> Nat:
  err_pick(target, buffer, Nat.is_lt(buffer, target))

def clamp(n: Nat) -> Nat:
  Nat.min(32767n, n)

def step(c: Cruise, buffer: Nat, target: Nat) -> Step:
  match c:
    case C{+kp, +ki, integral, last_err}:
      +e : Nat = err(target, buffer)
      +integ : Nat = Nat.add(integral, e)
      +rate : Nat = clamp(Nat.add(Nat.mul(kp, e), Nat.mul(ki, integ)))
      St{C{kp, ki, integ, e}, rate}

def rate(st: Step) -> Nat:
  match st:
    case St{_, r}:
      r

def next(st: Step) -> Cruise:
  match st:
    case St{c, _}:
      c
