# Sha256: SHA-256 (FIPS 180-4) and HMAC-SHA256 (RFC 2104), one-shot over byte
# strings. This is the single SHA-256 of bcrypto: everything imports it from
# here instead of carrying its own round function.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def k() -> List<&2, U32>:
  [1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993, 2453635748, 2870763221, 3624381080, 310598401, 607225278, 1426881987, 1925078388, 2162078206, 2614888103, 3248222580, 3835390401, 4022224774, 264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986, 2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711, 113926993, 338241895, 666307205, 773529912, 1294757372, 1396182291, 1695183700, 1986661051, 2177026350, 2456956037, 2730485921, 2820302411, 3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344, 430227734, 506948616, 659060556, 883997877, 958139571, 1322822218, 1537002063, 1747873779, 1955562222, 2024104815, 2227730452, 2361852424, 2428436474, 2756734187, 3204031479, 3329325298]

def bsig0(+x: U32) -> U32:
  U32.xor(U32.xor(B.rotr(x, 2n), B.rotr(x, 13n)), B.rotr(x, 22n))

def bsig1(+x: U32) -> U32:
  U32.xor(U32.xor(B.rotr(x, 6n), B.rotr(x, 11n)), B.rotr(x, 25n))

def ssig0(+x: U32) -> U32:
  U32.xor(U32.xor(B.rotr(x, 7n), B.rotr(x, 18n)), U32.shrn(x, 3n))

def ssig1(+x: U32) -> U32:
  U32.xor(U32.xor(B.rotr(x, 17n), B.rotr(x, 19n)), U32.shrn(x, 10n))

def ch(+e: U32, +f: U32, +g: U32) -> U32:
  U32.xor(U32.and(e, f), U32.and(U32.not(e), g))

def maj(+a: U32, +b: U32, +c: U32) -> U32:
  U32.xor(U32.xor(U32.and(a, b), U32.and(a, c)), U32.and(b, c))

# Message schedule: 16 block words, then 48 expansions.
def sched(fuel: Nat, +i: Nat, +ws: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +w2 = B.get(ws, Nat.sub(i, 2n))
      +w7 = B.get(ws, Nat.sub(i, 7n))
      +w15 = B.get(ws, Nat.sub(i, 15n))
      +w16 = B.get(ws, Nat.sub(i, 16n))
      +w = U32.add(U32.add(U32.add(ssig1(w2), w7), ssig0(w15)), w16)
      sched(f, 1n+i, B.append(ws, [w]))

def words(+blk: List<&2, U32>) -> List<&2, U32>:
  ws : List<&2, U32> = [B.u32be_at(blk, 0n), B.u32be_at(blk, 4n), B.u32be_at(blk, 8n), B.u32be_at(blk, 12n), B.u32be_at(blk, 16n), B.u32be_at(blk, 20n), B.u32be_at(blk, 24n), B.u32be_at(blk, 28n), B.u32be_at(blk, 32n), B.u32be_at(blk, 36n), B.u32be_at(blk, 40n), B.u32be_at(blk, 44n), B.u32be_at(blk, 48n), B.u32be_at(blk, 52n), B.u32be_at(blk, 56n), B.u32be_at(blk, 60n)]
  sched(48n, 16n, ws)

def round.go(fuel: Nat, +i: Nat, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, h: U32, +ws: List<&2, U32>, +ks: List<&2, U32>) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  match fuel:
    case 0n:
      (a, b, c, d, e, f, g, h)
    case 1n+f2:
      +t1 = U32.add(U32.add(U32.add(U32.add(h, bsig1(e)), ch(e, f, g)), B.get(ks, i)), B.get(ws, i))
      +t2 = U32.add(bsig0(a), maj(a, b, c))
      round.go(f2, 1n+i, U32.add(t1, t2), a, b, c, U32.add(d, t1), e, f, g, ws, ks)

def block.go(m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, +h: U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  (a2, b2, c2, d2, e2, f2, g2, h2) = m
  (U32.add(a, a2), U32.add(b, b2), U32.add(c, c2), U32.add(d, d2), U32.add(e, e2), U32.add(f, f2), U32.add(g, g2), U32.add(h, h2))

def block(+blk: List<&2, U32>, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, +h: U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  block.go(round.go(64n, 0n, a, b, c, d, e, f, g, h, words(blk), k()), a, b, c, d, e, f, g, h)

def block.m(blk: List<&2, U32>, m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  match m:
    case (a, b, c, d, e, f, g, h):
      block(blk, a, b, c, d, e, f, g, h)

def init() -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  (1779033703, 3144134277, 1013904242, 2773480762, 1359893119, 2600822924, 528734635, 1541459225)

def blocks(xss: List<&2, List<&2, U32>>, m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  match xss:
    case Nil{}:
      m
    case Con{blk, t}:
      blocks(t, block.m(blk, m))

def fin(m: U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32) -> List<&2, U32>:
  (a, b, c, d, e, f, g, h) = m
  B.concat([B.u32_be(a), B.u32_be(b), B.u32_be(c), B.u32_be(d), B.u32_be(e), B.u32_be(f), B.u32_be(g), B.u32_be(h)])

def hash(bs: List<&2, U32>) -> List<&2, U32>:
  fin(blocks(B.blocks(B.pad_sha(bs)), init()))

# SHA-224: SHA-256 with a different IV, truncated to 28 bytes.
def init224() -> U32 & U32 & U32 & U32 & U32 & U32 & U32 & U32:
  (3238371032, 914150663, 812702999, 4144912697, 4290775857, 1750603025, 1694076839, 3204075428)

def sha224(bs: List<&2, U32>) -> List<&2, U32>:
  B.take(fin(blocks(B.blocks(B.pad_sha(bs)), init224())), 28n)

# HMAC-SHA256
# -----------

def key_block(+key: List<&2, U32>) -> List<&2, U32>:
  +k = Bool.pick(List<&2, U32>, Nat.is_lt(B.length(key), 65n), key, hash(key))
  B.append(k, B.zeros(Nat.sub(64n, B.length(k))))

def hmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +k = key_block(key)
  +inner = hash(B.append(B.xor(k, B.repeat_byte(54, 64n)), msg))
  hash(B.append(B.xor(k, B.repeat_byte(92, 64n)), inner))
