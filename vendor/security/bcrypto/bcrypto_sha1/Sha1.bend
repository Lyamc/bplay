# Sha1: SHA-1 (FIPS 180-4) and HMAC-SHA1 (RFC 2104), one-shot over byte
# strings (List<&2, U32>, big-endian). This is the single SHA-1 of bcrypto:
# the Spotify handshake, TOTP and BitTorrent code import it from here.
import Base
import ../bcrypto_bytes/Bytes.bend as B

type Chain is Data:
  Chain{a: U32, b: U32, c: U32, d: U32, e: U32}

def iv() -> Chain:
  Chain{1732584193, 4023233417, 2562383102, 271733878, 3285377520}

# The first 16 big-endian words of a 64-byte block.
def words16.go(i: Nat, +bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match i:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+p:
      words16.go(p, B.drop(bs, 4n), B.be32(B.take(bs, 4n)) <> acc)

def words16(bs: List<&2, U32>) -> List<&2, U32>:
  words16.go(16n, bs, Nil{})

# Message schedule: extend 16 words to 80.
def expand.go(+fuel: Nat, +ws: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +i = Nat.sub(80n, fuel)
      +x = U32.xor(U32.xor(B.get(ws, Nat.sub(i, 3n)), B.get(ws, Nat.sub(i, 8n))),
             U32.xor(B.get(ws, Nat.sub(i, 14n)), B.get(ws, Nat.sub(i, 16n))))
      expand.go(f, B.append(ws, [B.rotl(x, 1n)]))

def f_at(+t: Nat, +b: U32, +c: U32, +d: U32) -> U32:
  Bool.pick(U32, Nat.is_lt(t, 20n), U32.or(U32.and(b, c), U32.and(U32.xor(b, 4294967295), d)),
    Bool.pick(U32, Nat.is_lt(t, 40n), U32.xor(U32.xor(b, c), d),
      Bool.pick(U32, Nat.is_lt(t, 60n), U32.or(U32.or(U32.and(b, c), U32.and(b, d)), U32.and(c, d)),
        U32.xor(U32.xor(b, c), d))))

def k_at(+t: Nat) -> U32:
  Bool.pick(U32, Nat.is_lt(t, 20n), 1518500249,
    Bool.pick(U32, Nat.is_lt(t, 40n), 1859775393,
      Bool.pick(U32, Nat.is_lt(t, 60n), 2400959708, 3395469782)))

def round.go(+fuel: Nat, +ws: List<&2, U32>, ch: Chain) -> Chain:
  match fuel:
    case 0n:
      ch
    case 1n+f:
      match ch:
        case Chain{+a, +b, +c, +d, e}:
          +t = Nat.sub(80n, fuel)
          +fv = f_at(t, b, c, d)
          +kv = k_at(t)
          +temp = U32.add(U32.add(U32.add(U32.add(B.rotl(a, 5n), fv), e), kv), B.get(ws, t))
          round.go(f, ws, Chain{temp, a, B.rotl(b, 30n), c, d})

def block.add(ch: Chain, ch2: Chain) -> Chain:
  match ch:
    case Chain{a, b, c, d, e}:
      match ch2:
        case Chain{a2, b2, c2, d2, e2}:
          Chain{U32.add(a, a2), U32.add(b, b2), U32.add(c, c2), U32.add(d, d2), U32.add(e, e2)}

def block(+ch: Chain, bs: List<&2, U32>) -> Chain:
  block.add(ch, round.go(80n, expand.go(64n, words16(bs)), ch))

def blocks(xss: List<&2, List<&2, U32>>, ch: Chain) -> Chain:
  match xss:
    case Nil{}:
      ch
    case Con{blk, t}:
      blocks(t, block(ch, blk))

def to_bytes(ch: Chain) -> List<&2, U32>:
  match ch:
    case Chain{a, b, c, d, e}:
      B.append(B.u32_be(a), B.append(B.u32_be(b), B.append(B.u32_be(c), B.append(B.u32_be(d), B.u32_be(e)))))

def hash(msg: List<&2, U32>) -> List<&2, U32>:
  to_bytes(blocks(B.blocks(B.pad_sha(msg)), iv()))

# HMAC-SHA1
# ---------

def key_block(+key: List<&2, U32>) -> List<&2, U32>:
  +k = Bool.pick(List<&2, U32>, Nat.is_lt(B.length(key), 65n), key, hash(key))
  B.append(k, B.zeros(Nat.sub(64n, B.length(k))))

def hmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +k = key_block(key)
  +ipad = B.xor(k, B.repeat_byte(54, 64n))
  +opad = B.xor(k, B.repeat_byte(92, 64n))
  +inner = hash(B.append(ipad, msg))
  hash(B.append(opad, inner))
