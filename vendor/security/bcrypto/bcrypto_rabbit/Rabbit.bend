# Rabbit: the eSTREAM portfolio stream cipher by Boesgaard, Vesterager,
# Pedersen, Christiansen and Scavenius, following the official reference
# implementation (rabbit_p3source.zip, code/rabbit.c) and its published test
# vectors.  A 128-bit key and 64-bit IV drive eight 32-bit state words x[8],
# eight counter words c[8] and a carry bit.
#
# Byte strings are bcrypto's big-endian lists of bytes; words are read and
# written little-endian exactly like the reference (U8TO32_LITTLE).
import Base
import ../bcrypto_bytes/Bytes.bend as B

type RabbitState is Data:
  RabbitState{xs: List<&2, U32>, cs: List<&2, U32>, carry: U32}

# Counter constants a_j = 4D34D34D, D34D34D3, 34D34D34 (period 3).
def a_const(+j: Nat) -> U32:
  match j:
    case 0n:
      1295307597
    case 1n:
      3545052371
    case _:
      886263092

# The nonlinear g function: square x = u + v as 64 bits (via 16-bit halves),
# then return the high half xor the low half.
def g(+x: U32) -> U32:
  +a = U32.and(x, 65535)
  +b = U32.shrn(x, 16n)
  +h = U32.add(U32.shrn(U32.add(U32.shrn(U32.mul(a, a), 17n), U32.mul(a, b)), 15n),
               U32.mul(b, b))
  U32.xor(h, U32.mul(x, x))

# One counter update pass: c[i] += a_i + carry, carrying on overflow.
def counter_go(cs: List<&2, U32>, +carry: U32, +i: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match cs:
    case Nil{}:
      List.reverse(&2, U32, acc)
    case Con{+c, ct}:
      +sum = U32.add(U32.add(c, a_const(Nat.mod(i, 3n))), carry)
      counter_go(ct, Bool.pick(U32, U32.is_lt(sum, c), 1, 0), Nat.add(i, 1n), sum <> acc)

def gvals_go(xs: List<&2, U32>, cs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match xs cs:
    case Con{x, xt} Con{c, ct}:
      gvals_go(xt, ct, g(U32.add(x, c)) <> acc)
    case _ _:
      List.reverse(&2, U32, acc)

def gvals(+xs: List<&2, U32>, +cs: List<&2, U32>) -> List<&2, U32>:
  gvals_go(xs, cs, Nil{})

def new_xs(+g: List<&2, U32>) -> List<&2, U32>:
  [U32.add(U32.add(B.get(g, 0n), B.rotl(B.get(g, 7n), 16n)), B.rotl(B.get(g, 6n), 16n)),
   U32.add(U32.add(B.get(g, 1n), B.rotl(B.get(g, 0n), 8n)), B.get(g, 7n)),
   U32.add(U32.add(B.get(g, 2n), B.rotl(B.get(g, 1n), 16n)), B.rotl(B.get(g, 0n), 16n)),
   U32.add(U32.add(B.get(g, 3n), B.rotl(B.get(g, 2n), 8n)), B.get(g, 1n)),
   U32.add(U32.add(B.get(g, 4n), B.rotl(B.get(g, 3n), 16n)), B.rotl(B.get(g, 2n), 16n)),
   U32.add(U32.add(B.get(g, 5n), B.rotl(B.get(g, 4n), 8n)), B.get(g, 3n)),
   U32.add(U32.add(B.get(g, 6n), B.rotl(B.get(g, 5n), 16n)), B.rotl(B.get(g, 4n), 16n)),
   U32.add(U32.add(B.get(g, 7n), B.rotl(B.get(g, 6n), 8n)), B.get(g, 5n))]

def next_state(st: RabbitState) -> RabbitState:
  match st:
    case RabbitState{xs, +cs, carry}:
      +newcs = counter_go(cs, carry, 0n, Nil{})
      +carry2 = Bool.pick(U32, U32.is_lt(B.get(newcs, 7n), B.get(cs, 7n)), 1, 0)
      RabbitState{new_xs(gvals(xs, newcs)), newcs, carry2}

def iterate(fuel: Nat, st: RabbitState) -> RabbitState:
  match fuel:
    case 0n:
      st
    case 1n+f:
      iterate(f, next_state(st))

# One 16-byte keystream block of the state.
def stream_block(+xs: List<&2, U32>) -> List<&2, U32>:
  B.words_to_bytes(
    [U32.xor(U32.xor(B.get(xs, 0n), U32.shrn(B.get(xs, 5n), 16n)),
             U32.shln(B.get(xs, 3n), 16n)),
     U32.xor(U32.xor(B.get(xs, 2n), U32.shrn(B.get(xs, 7n), 16n)),
             U32.shln(B.get(xs, 5n), 16n)),
     U32.xor(U32.xor(B.get(xs, 4n), U32.shrn(B.get(xs, 1n), 16n)),
             U32.shln(B.get(xs, 7n), 16n)),
     U32.xor(U32.xor(B.get(xs, 6n), U32.shrn(B.get(xs, 3n), 16n)),
             U32.shln(B.get(xs, 1n), 16n))])

def fold_counters(st: RabbitState) -> RabbitState:
  match st:
    case RabbitState{+xs2, +cs2, carry2}:
      RabbitState{xs2,
        [U32.xor(B.get(cs2, 0n), B.get(xs2, 4n)),
         U32.xor(B.get(cs2, 1n), B.get(xs2, 5n)),
         U32.xor(B.get(cs2, 2n), B.get(xs2, 6n)),
         U32.xor(B.get(cs2, 3n), B.get(xs2, 7n)),
         U32.xor(B.get(cs2, 4n), B.get(xs2, 0n)),
         U32.xor(B.get(cs2, 5n), B.get(xs2, 1n)),
         U32.xor(B.get(cs2, 6n), B.get(xs2, 2n)),
         U32.xor(B.get(cs2, 7n), B.get(xs2, 3n))],
        carry2}

# Key setup: expand the four subkeys into x and c, iterate four times, then
# fold the state into the counters.
def keysetup(+key: List<&2, U32>) -> RabbitState:
  +k0 = B.le32(key)
  +k1 = B.le32(B.drop(key, 4n))
  +k2 = B.le32(B.drop(key, 8n))
  +k3 = B.le32(B.drop(key, 12n))
  fold_counters(iterate(4n, RabbitState{
    [k0, U32.or(U32.shln(k3, 16n), U32.shrn(k2, 16n)),
     k1, U32.or(U32.shln(k0, 16n), U32.shrn(k3, 16n)),
     k2, U32.or(U32.shln(k1, 16n), U32.shrn(k0, 16n)),
     k3, U32.or(U32.shln(k2, 16n), U32.shrn(k1, 16n))],
    [B.rotl(k2, 16n), U32.or(U32.and(k0, 4294901760), U32.and(k1, 65535)),
     B.rotl(k3, 16n), U32.or(U32.and(k1, 4294901760), U32.and(k2, 65535)),
     B.rotl(k0, 16n), U32.or(U32.and(k2, 4294901760), U32.and(k3, 65535)),
     B.rotl(k1, 16n), U32.or(U32.and(k3, 4294901760), U32.and(k0, 65535))],
    0}))

# IV setup: xor the IV words into the counters and iterate four times.
def ivsetup(st: RabbitState, +iv: List<&2, U32>) -> RabbitState:
  match st:
    case RabbitState{xs, +cs, carry}:
      +i0 = B.le32(iv)
      +i2 = B.le32(B.drop(iv, 4n))
      +i1 = U32.or(U32.shrn(i0, 16n), U32.and(i2, 4294901760))
      +i3 = U32.or(U32.shln(i2, 16n), U32.and(i0, 65535))
      iterate(4n, RabbitState{xs,
        [U32.xor(B.get(cs, 0n), i0), U32.xor(B.get(cs, 1n), i1),
         U32.xor(B.get(cs, 2n), i2), U32.xor(B.get(cs, 3n), i3),
         U32.xor(B.get(cs, 4n), i0), U32.xor(B.get(cs, 5n), i1),
         U32.xor(B.get(cs, 6n), i2), U32.xor(B.get(cs, 7n), i3)], carry})

# Keystream
# ---------

def keystream_go(fuel: Nat, st: RabbitState, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      match st:
        case RabbitState{xs, +cs, carry}:
          +newcs = counter_go(cs, carry, 0n, Nil{})
          +carry2 = Bool.pick(U32, U32.is_lt(B.get(newcs, 7n), B.get(cs, 7n)), 1, 0)
          +newxs = new_xs(gvals(xs, newcs))
          keystream_go(f, RabbitState{newxs, newcs, carry2}, B.append(acc, stream_block(newxs)))

def keystream(+key: List<&2, U32>, +iv: List<&2, U32>, blocks: Nat) -> List<&2, U32>:
  keystream_go(blocks, ivsetup(keysetup(key), iv), Nil{})

def keystream_noiv(+key: List<&2, U32>, blocks: Nat) -> List<&2, U32>:
  keystream_go(blocks, keysetup(key), Nil{})

# Encryption/decryption of an arbitrary byte string.
def crypt_go(fuel: Nat, +msg: List<&2, U32>, st: RabbitState, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      match st:
        case RabbitState{xs, +cs, carry}:
          +newcs = counter_go(cs, carry, 0n, Nil{})
          +carry2 = Bool.pick(U32, U32.is_lt(B.get(newcs, 7n), B.get(cs, 7n)), 1, 0)
          +newxs = new_xs(gvals(xs, newcs))
          crypt_go(f, B.drop(msg, 16n), RabbitState{newxs, newcs, carry2},
            B.append(acc, B.xor(B.take(msg, 16n), stream_block(newxs))))

def crypt(+key: List<&2, U32>, +iv: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  crypt_go(Nat.div(Nat.add(B.length(msg), 15n), 16n), msg,
    ivsetup(keysetup(key), iv), Nil{})
