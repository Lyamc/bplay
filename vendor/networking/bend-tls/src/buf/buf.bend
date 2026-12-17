# buf: an index theory for Base's arrays (TLS-84).
#
# Base's Array<T> is, to the checker, a binary tree (ALeaf | ANode) whose
# reads and writes descend by a U32 index: Array.get / Array.set mask the
# index to the array's size, U32.and(i, size - 1), then at each node compare
# it with half the node's size (U32.is_lt) and subtract that half going
# right (U32.sub). At runtime the same array is one flat block and get/set
# are one masked load or store.
#
# This file states what those U32 descents compute, on the naturals:
#
#   Full(d, a)          a is the balanced tree of depth d (2^d slots), the
#                       only shape the runtime builds
#   half(d)             half the size of a node of depth d (0 at a leaf)
#   tget(a, d, m, c)    the slot m of a, descending as Base does, with the
#                       comparison c = Nat.is_lt(m, half(d)) passed down
#   tset(a, d, m, v, c) a with slot m written v
#
# PROOF.bend proves Base's Array.get / Array.set equal to these for every
# depth below 32, every full array and every U32 index, through src/arith's
# faces of U32.and / sub / shr / is_lt; then the read-after-write laws are
# facts about tget / tset alone.
import Base

# a is the full tree of depth d (2^d slots, the only shape the runtime
# builds). A witness, not a test: it names the tree's parts as erased
# fields with the equation that a is made of them, so a proof takes the
# array itself erased (an Array is linear, even in a proof) and descends
# on the witness, which is Data and may be used again.
type Full.Leaf<-T: Type, -a: Array<T>> is Data:
  FLeaf{-x: T, e: {a == ALeaf{x} : Array<T>}}

type Full.Node<-T: Type, -p: Nat, -a: Array<T>> is Data:
  FNode{-xs: Array<T>, -ys: Array<T>, e: {a == ANode{xs, ys} : Array<T>}, fx: Full(T, p, xs), fy: Full(T, p, ys)}

def Full(-T: Type, d: Nat, -a: Array<T>) -> Data:
  match d:
    case 0n:
      Full.Leaf<T, a>
    case 1n+p:
      Full.Node<T, p, a>

# half a node's size: 2^(d-1), and 0 at a leaf (what U32.shr makes of 1)
def half(d: Nat) -> Nat:
  match d:
    case 0n:
      0n
    case 1n+p:
      Nat.pow(2n, p)

def pred(d: Nat) -> Nat:
  match d:
    case 0n:
      0n
    case 1n+p:
      p

# the slot m: Array.get.go on the naturals
def tget(-T: Data, a: Array<T>, +d: Nat, +m: Nat, c: Bool) -> T:
  match a c:
    case ALeaf{x} _:
      x
    case ANode{xs, ys} True{}:
      tget(T, xs, pred(d), m, Nat.is_lt(m, half(pred(d))))
    case ANode{xs, ys} False{}:
      +k = Nat.sub(m, half(d))
      tget(T, ys, pred(d), k, Nat.is_lt(k, half(pred(d))))

# the slot m written v: Array.swap.go on the naturals
def tset(-T: Type, a: Array<T>, +d: Nat, +m: Nat, v: T, c: Bool) -> Array<T>:
  match a c:
    case ALeaf{x} _:
      ALeaf{v}
    case ANode{xs, ys} True{}:
      ANode{tset(T, xs, pred(d), m, v, Nat.is_lt(m, half(pred(d)))), ys}
    case ANode{xs, ys} False{}:
      +k = Nat.sub(m, half(d))
      ANode{xs, tset(T, ys, pred(d), k, v, Nat.is_lt(k, half(pred(d))))}

# the slot m, and the slot m written, with the comparison made here
def at(-T: Data, a: Array<T>, +d: Nat, +m: Nat) -> T:
  tget(T, a, d, m, Nat.is_lt(m, half(d)))

def put(-T: Type, a: Array<T>, +d: Nat, +m: Nat, v: T) -> Array<T>:
  tset(T, a, d, m, v, Nat.is_lt(m, half(d)))

# Loops over a buffer: the code that runs, one byte per slot, in place
# ---------------------------------------------------------------------
# Each walks U32 indexes up from i through Base's Array.get / Array.set,
# so natively it is a masked load or store per byte (TLS-81: 0.2-0.3 ns).
# Shape: a read's pair goes to the next step as a parameter, never into a
# closure (a closure per byte costs ~25 ns: 390 us per 16 KiB, measured).
# The count comes first: Bend reads termination left to right.

def read.cons(+x: U32, r: Array<U32> & List<&2, U32>) -> Array<U32> & List<&2, U32>:
  (a, xs) = r
  (a, x <> xs)

# r is the read of slot i (the array and the value); n slots follow it
def read.go(n: Nat, +i: U32, r: Array<U32> & U32) -> Array<U32> & List<&2, U32>:
  match n:
    case 0n:
      (a, x) = r
      (a, x <> Nil{})
    case 1n+p:
      (a, +x) = r
      read.cons(x, read.go(p, U32.add(i, 1), Array.get(U32, a, U32.add(i, 1))))

# the n slots from i, as a list; the array handed back
def read(n: Nat, a: Array<U32>, +i: U32) -> Array<U32> & List<&2, U32>:
  match n:
    case 0n:
      (a, Nil{})
    case 1n+p:
      read.go(p, i, Array.get(U32, a, i))

# xs written from slot i on
def fill(xs: List<&2, U32>, a: Array<U32>, +i: U32) -> Array<U32>:
  match xs:
    case Nil{}:
      a
    case x <> t:
      fill(t, Array.set(U32, a, i, x), U32.add(i, 1))

# a map with a state, in place: slot i + k becomes g(s_k, x) and the state
# steps, s_(k+1) = st(s_k). A plain map has no state; the keystream's state
# is where it stands in its block (buf/stream.bend).
def smap.go(~S: Data, ~g: S -> U32 -> U32, ~st: S -> S, n: Nat, +i: U32, +s: S, r: Array<U32> & U32) -> Array<U32>:
  match n:
    case 0n:
      (a, x) = r
      Array.set(U32, a, i, g(s, x))
    case 1n+p:
      (a, x) = r
      smap.go(~S, ~g, ~st, p, U32.add(i, 1), st(s), Array.get(U32, Array.set(U32, a, i, g(s, x)), U32.add(i, 1)))

def smap(~S: Data, ~g: S -> U32 -> U32, ~st: S -> S, n: Nat, a: Array<U32>, +i: U32, +s: S) -> Array<U32>:
  match n:
    case 0n:
      a
    case 1n+p:
      smap.go(~S, ~g, ~st, p, i, s, Array.get(U32, a, i))

# the same on a list
def lsmap(~S: Data, ~g: S -> U32 -> U32, ~st: S -> S, xs: List<&2, U32>, +s: S) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case x <> t:
      g(s, x) <> lsmap(~S, ~g, ~st, t, st(s))

# f applied in place to the n slots from i: smap with no state (measured as
# fast as a hand loop: 4-5 ms for 1,024 passes over 16 KiB)
def map(~f: U32 -> U32, n: Nat, a: Array<U32>, +i: U32) -> Array<U32>:
  smap(~Unit, ~(u => x => f(x)), ~(u => u), n, a, i, Unit{})

# List.map, at the bytes' kind: Base's List.map is typed over List<&1, A>,
# the bytes contract is List<&2, U32>; the body is Base's, letter for letter
def lmap(~f: U32 -> U32, xs: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      f(h) <> lmap(~f, t)

# A record buffer: an array of 2^d slots, one byte per slot, and beside it
# the length that counts, n <= 2^d. Slots past n are never read.
type Buf is Type:
  Buf{arr: Array<U32>, len: Nat}

# xs in a fresh buffer of 2^d slots (zeros past its length)
def of(+d: Nat, +xs: List<&2, U32>) -> Buf:
  Buf{fill(xs, Array.new(U32, d, 0), 0), List.length(&2, U32, xs)}

# the buffer's bytes: its first len slots (the buffer is consumed)
def bytes(b: Buf) -> List<&2, U32>:
  match b:
    case Buf{a, +n}:
      Pair.snd(Array<U32>, List<&2, U32>, read(n, a, 0))
