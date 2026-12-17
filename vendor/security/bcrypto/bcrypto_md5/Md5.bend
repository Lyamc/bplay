# Md5: MD5 (RFC 1321) and HMAC-MD5 (RFC 2104), one-shot over byte strings.
# This is the single MD5 of bcrypto. It was consolidated from the copies in
# bnet_smb/crypto.bend and bdb_pgsql/MD5.bend.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def k() -> List<&2, U32>:
  [3614090360, 3905402710, 606105819, 3250441966, 4118548399, 1200080426, 2821735955, 4249261313, 1770035416, 2336552879, 4294925233, 2304563134, 1804603682, 4254626195, 2792965006, 1236535329, 4129170786, 3225465664, 643717713, 3921069994, 3593408605, 38016083, 3634488961, 3889429448, 568446438, 3275163606, 4107603335, 1163531501, 2850285829, 4243563512, 1735328473, 2368359562, 4294588738, 2272392833, 1839030562, 4259657740, 2763975236, 1272893353, 4139469664, 3200236656, 681279174, 3936430074, 3572445317, 76029189, 3654602809, 3873151461, 530742520, 3299628645, 4096336452, 1126891415, 2878612391, 4237533241, 1700485571, 2399980690, 4293915773, 2240044497, 1873313359, 4264355552, 2734768916, 1309151649, 4149444226, 3174756917, 718787259, 3951481745]

def s() -> List<&2, U32>:
  [7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21]

def f(+b: U32, +c: U32, +d: U32) -> U32:
  U32.or(U32.and(b, c), U32.and(U32.not(b), d))

def g(+b: U32, +c: U32, +d: U32) -> U32:
  U32.or(U32.and(b, d), U32.and(c, U32.not(d)))

def h(+b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(b, c), d)

def fi(+b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(c, U32.or(b, U32.not(d)))

def fv(+i: Nat, +b: U32, +c: U32, +d: U32) -> U32:
  Bool.pick(U32, Nat.is_lt(i, 16n), f(b, c, d), Bool.pick(U32, Nat.is_lt(i, 32n), g(b, c, d), Bool.pick(U32, Nat.is_lt(i, 48n), h(b, c, d), fi(b, c, d))))

def gidx(+i: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_lt(i, 16n), i, Bool.pick(Nat, Nat.is_lt(i, 32n), Nat.mod(Nat.add(Nat.mul(i, 5n), 1n), 16n), Bool.pick(Nat, Nat.is_lt(i, 48n), Nat.mod(Nat.add(Nat.mul(i, 3n), 5n), 16n), Nat.mod(Nat.mul(i, 7n), 16n))))

def round.go(fuel: Nat, +i: Nat, a: U32, +b: U32, +c: U32, +d: U32, +ws: List<&2, U32>, +ks: List<&2, U32>, +ss: List<&2, U32>) -> U32 & U32 & U32 & U32:
  match fuel:
    case 0n:
      (a, b, c, d)
    case 1n+f2:
      +fv0 = fv(i, b, c, d)
      +sum = U32.add(U32.add(U32.add(a, fv0), B.get(ks, i)), B.get(ws, gidx(i)))
      +a2 = U32.add(b, B.rotl(sum, U32.to_nat(B.get(ss, i))))
      round.go(f2, Nat.add(1n, i), d, a2, b, c, ws, ks, ss)

def block.go(m: U32 & U32 & U32 & U32, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  (a2, b2, c2, d2) = m
  (U32.add(a, a2), U32.add(b, b2), U32.add(c, c2), U32.add(d, d2))

def block(+blk: List<&2, U32>, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  ws : List<&2, U32> = [B.u32le_at(blk, 0n), B.u32le_at(blk, 4n), B.u32le_at(blk, 8n), B.u32le_at(blk, 12n), B.u32le_at(blk, 16n), B.u32le_at(blk, 20n), B.u32le_at(blk, 24n), B.u32le_at(blk, 28n), B.u32le_at(blk, 32n), B.u32le_at(blk, 36n), B.u32le_at(blk, 40n), B.u32le_at(blk, 44n), B.u32le_at(blk, 48n), B.u32le_at(blk, 52n), B.u32le_at(blk, 56n), B.u32le_at(blk, 60n)]
  block.go(round.go(64n, 0n, a, b, c, d, ws, k(), s()), a, b, c, d)

def block.m(blk: List<&2, U32>, m: U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32:
  match m:
    case (a, b, c, d):
      block(blk, a, b, c, d)

def init() -> U32 & U32 & U32 & U32:
  (1732584193, 4023233417, 2562383102, 271733878)

def blocks(xss: List<&2, List<&2, U32>>, m: U32 & U32 & U32 & U32) -> U32 & U32 & U32 & U32:
  match xss:
    case Nil{}:
      m
    case Con{blk, t}:
      blocks(t, block.m(blk, m))

def fin(m: U32 & U32 & U32 & U32) -> List<&2, U32>:
  (a, b, c, d) = m
  B.concat([B.u32_le(a), B.u32_le(b), B.u32_le(c), B.u32_le(d)])

def md5(bs: List<&2, U32>) -> List<&2, U32>:
  fin(blocks(B.blocks(B.pad_md(bs)), init()))

def md5_hex_of(+s: String) -> String:
  B.hex(md5(B.ascii_bytes(s)))

# HMAC-MD5
# --------

def key_block(+key: List<&2, U32>) -> List<&2, U32>:
  +kb = Bool.pick(List<&2, U32>, Nat.is_lt(B.length(key), 65n), key, md5(key))
  B.append(kb, B.zeros(Nat.sub(64n, B.length(kb))))

def hmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +kb = key_block(key)
  +inner = md5(B.append(B.xor(kb, B.repeat_byte(54, 64n)), msg))
  md5(B.append(B.xor(kb, B.repeat_byte(92, 64n)), inner))
