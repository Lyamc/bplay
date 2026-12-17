# Hashes and ciphers the SMB2 client needs, in pure Bend: MD4 and MD5 for
# NTLM, HMAC for NTLMv2 and SMB 2.x signing, SHA-256 for HMAC, AES-128 and
# CMAC for SMB 3.x signing, and the SP800-108 KDF that derives its key.
# Byte strings are List<&2, U32> (0..255), as everywhere in the core.
# Bool.pick evaluates both arms, so every value both arms touch is `+`.
import Base
import ./util.bend as U
import ../../../security/bcrypto/bcrypto_all/Crypto.bend as Cr

# DES single-block ECB, used only by the NTLMv1 fallback (see effs/des_encrypt.{c,js}).
def Crypto.des_encrypt_hex(key_hex: String, block_hex: String) -> IO(String):
  import "./effs/des_encrypt.c"
  import "./effs/des_encrypt.js"

# ---------------------------------------------------------------- helpers

def rotl(+x: U32, +n: Nat) -> U32:
  U32.or(U32.shln(x, n), U32.shrn(x, Nat.sub(32n, n)))

def rotr(+x: U32, +n: Nat) -> U32:
  U32.or(U32.shrn(x, n), U32.shln(x, Nat.sub(32n, n)))

def nth_w(xs: List<&2, U32>, i: Nat) -> U32:
  Maybe.default(&2, U32, List.get(&2, U32, xs, i), 0)

def zeros(n: Nat) -> List<&2, U32>:
  List.replicate(U32, n, 0)

# 2^32, past the Nat literal limit
def two32() -> Nat:
  Nat.add(4294967295n, 1n)

# 64-bit length of the message, in bits
def len64le(n: Nat) -> List<&2, U32>:
  +bits = Nat.mul(n, 8n)
  lo = U32.from_nat(Nat.mod(bits, two32()))
  hi = U32.from_nat(Nat.div(bits, two32()))
  U.done(U.w_u32le(U.w_u32le(Nil{}, lo), hi))

def len64be(n: Nat) -> List<&2, U32>:
  +bits = Nat.mul(n, 8n)
  lo = U32.from_nat(Nat.mod(bits, two32()))
  hi = U32.from_nat(Nat.div(bits, two32()))
  U.done(U.w_u32be(U.w_u32be(Nil{}, hi), lo))

# MD-style padding: 0x80, zeros to 56 mod 64, then the 8-byte bit length.
def pad_zeros(k: Nat) -> List<&2, U32>:
  List.replicate(U32, k, 0)

def pad_md(+bs: List<&2, U32>) -> List<&2, U32>:
  +n = U.len_bytes(bs)
  +k = Nat.mod(Nat.sub(119n, Nat.mod(n, 64n)), 64n)
  List.append(&2, U32, List.append(&2, U32, List.append(&2, U32, bs, [128]), pad_zeros(k)), len64le(n))

def pad_sha(+bs: List<&2, U32>) -> List<&2, U32>:
  +n = U.len_bytes(bs)
  +k = Nat.mod(Nat.sub(119n, Nat.mod(n, 64n)), 64n)
  List.append(&2, U32, List.append(&2, U32, List.append(&2, U32, bs, [128]), pad_zeros(k)), len64be(n))

# Split into 64-byte blocks in one pass (callers pad first).
def blocks_go(bs: List<&2, U32>, cur: List<&2, U32>, n: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match bs:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, acc)
    case b <> t:
      match n:
        case 63n:
          blocks_go(t, Nil{}, 0n, List.reverse(&2, U32, b <> cur) <> acc)
        case _:
          blocks_go(t, b <> cur, 1n+n, acc)

def blocks(bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  blocks_go(bs, Nil{}, 0n, Nil{})

# 16-byte blocks for AES/CMAC (callers pad to a multiple of 16).
def blocks16_go(bs: List<&2, U32>, cur: List<&2, U32>, n: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match bs:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, acc)
    case b <> t:
      match n:
        case 15n:
          blocks16_go(t, Nil{}, 0n, List.reverse(&2, U32, b <> cur) <> acc)
        case _:
          blocks16_go(t, b <> cur, 1n+n, acc)

def blocks16(bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  blocks16_go(bs, Nil{}, 0n, Nil{})

# ---------------------------------------------------------------- MD4

def md4_f(+b: U32, +c: U32, +d: U32) -> U32:
  U32.or(U32.and(b, c), U32.and(U32.not(b), d))

def md4_g(+b: U32, +c: U32, +d: U32) -> U32:
  U32.or(U32.or(U32.and(b, c), U32.and(b, d)), U32.and(c, d))

def md4_h(+b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(b, c), d)

def md4_k(+i: Nat) -> U32:
  Bool.pick(U32, Nat.is_lt(i, 16n), 0, Bool.pick(U32, Nat.is_lt(i, 32n), 1518500249, 1859775393))

def md4_s(+i: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_lt(i, 16n), U32.to_nat(nth_w([3, 7, 11, 19], Nat.mod(i, 4n))), Bool.pick(Nat, Nat.is_lt(i, 32n), U32.to_nat(nth_w([3, 5, 9, 13], Nat.mod(i, 4n))), U32.to_nat(nth_w([3, 9, 11, 15], Nat.mod(i, 4n)))))

def md4_gidx(+i: Nat) -> Nat:
  Bool.pick(Nat, Nat.is_lt(i, 16n), i, Bool.pick(Nat, Nat.is_lt(i, 32n), Nat.add(Nat.mul(Nat.mod(i, 4n), 4n), Nat.sub(Nat.div(i, 4n), 4n)), U32.to_nat(nth_w([0, 8, 4, 12, 2, 10, 6, 14, 1, 9, 5, 13, 3, 11, 7, 15], Nat.sub(i, 32n)))))

def md4_fv(+i: Nat, +b: U32, +c: U32, +d: U32) -> U32:
  Bool.pick(U32, Nat.is_lt(i, 16n), md4_f(b, c, d), Bool.pick(U32, Nat.is_lt(i, 32n), md4_g(b, c, d), md4_h(b, c, d)))

def md4_round(fuel: Nat, +i: Nat, a: U32, +b: U32, +c: U32, +d: U32, +ws: List<&2, U32>) -> U32 & U32 & U32 & U32:
  match fuel:
    case 0n:
      (a, b, c, d)
    case 1n+f:
      +fv = md4_fv(i, b, c, d)
      +sum = U32.add(U32.add(U32.add(a, fv), md4_k(i)), nth_w(ws, md4_gidx(i)))
      +a2 = rotl(sum, md4_s(i))
      md4_round(f, 1n+i, d, a2, b, c, ws)

def md4_block_go(m: U32 & U32 & U32 & U32, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  (a2, b2, c2, d2) = m
  (U32.add(a, a2), U32.add(b, b2), U32.add(c, c2), U32.add(d, d2))

def md4_block(+blk: List<&2, U32>, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  ws : List<&2, U32> = [U.u32le(blk, 0n), U.u32le(blk, 4n), U.u32le(blk, 8n), U.u32le(blk, 12n), U.u32le(blk, 16n), U.u32le(blk, 20n), U.u32le(blk, 24n), U.u32le(blk, 28n), U.u32le(blk, 32n), U.u32le(blk, 36n), U.u32le(blk, 40n), U.u32le(blk, 44n), U.u32le(blk, 48n), U.u32le(blk, 52n), U.u32le(blk, 56n), U.u32le(blk, 60n)]
  md4_block_go(md4_round(48n, 0n, a, b, c, d, ws), a, b, c, d)

@unsafe def md4_step(m: U32 & U32 & U32 & U32, t: List<&2, List<&2, U32>>, a: U32, b: U32, c: U32, d: U32) -> U32 & U32 & U32 & U32:
  (a2, b2, c2, d2) = m
  md4_blocks(t, a2, b2, c2, d2)

@unsafe def md4_blocks(xss: List<&2, List<&2, U32>>, +a: U32, +b: U32, +c: U32, +d: U32) -> U32 & U32 & U32 & U32:
  match xss:
    case Nil{}:
      (a, b, c, d)
    case blk <> t:
      md4_step(md4_block(blk, a, b, c, d), t, a, b, c, d)

def md4_fin(m: U32 & U32 & U32 & U32) -> List<&2, U32>:
  (a, b, c, d) = m
  U.done(U.w_u32le(U.w_u32le(U.w_u32le(U.w_u32le(Nil{}, a), b), c), d))

def md4(bs: List<&2, U32>) -> List<&2, U32>:
  md4_fin(md4_blocks(blocks(pad_md(bs)), 1732584193, 4023233417, 2562383102, 271733878))

# ---------------------------------------------------------------- MD5

# MD5 / HMAC-MD5: the one implementation lives in bcrypto_md5.
def md5(bs: List<&2, U32>) -> List<&2, U32>:
  Cr.md5(bs)

def hmac_md5(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  Cr.hmac_md5(key, msg)

def lm_key(+k: List<&2, U32>) -> List<&2, U32>:
  +b0 : U32 = U.at(k, 0n)
  +b1 : U32 = U.at(k, 1n)
  +b2 : U32 = U.at(k, 2n)
  +b3 : U32 = U.at(k, 3n)
  +b4 : U32 = U.at(k, 4n)
  +b5 : U32 = U.at(k, 5n)
  +b6 : U32 = U.at(k, 6n)
  +p0 : U32 = U32.shrn(b0, 1n)
  +p1 : U32 = U32.or(U32.shln(U32.and(b0, 1), 6n), U32.shrn(b1, 2n))
  +p2 : U32 = U32.or(U32.shln(U32.and(b1, 3), 5n), U32.shrn(b2, 3n))
  +p3 : U32 = U32.or(U32.shln(U32.and(b2, 7), 4n), U32.shrn(b3, 4n))
  +p4 : U32 = U32.or(U32.shln(U32.and(b3, 15), 3n), U32.shrn(b4, 5n))
  +p5 : U32 = U32.or(U32.shln(U32.and(b4, 31), 2n), U32.shrn(b5, 6n))
  +p6 : U32 = U32.or(U32.shln(U32.and(b5, 63), 1n), U32.shrn(b6, 7n))
  +p7 : U32 = U32.and(b6, 127)
  # DES reads the top 7 bits of each byte and ignores the low parity bit;
  # NTLM's 7-bit keys must be shifted left by one to land there.
  [U32.and(U32.shln(p0, 1n), 255), U32.and(U32.shln(p1, 1n), 255),
   U32.and(U32.shln(p2, 1n), 255), U32.and(U32.shln(p3, 1n), 255),
   U32.and(U32.shln(p4, 1n), 255), U32.and(U32.shln(p5, 1n), 255),
   U32.and(U32.shln(p6, 1n), 255), U32.and(U32.shln(p7, 1n), 255)]

def des_block(+key7: List<&2, U32>, +block: List<&2, U32>) -> IO(List<&2, U32>):
  do IO<List<&2, U32>>:
    +kh : String = U.hex(lm_key(key7))
    +bh : String = U.hex(block)
    +out : String <- Crypto.des_encrypt_hex(kh, bh)
    return U.unhex(out)

# NTLMv1: NT response = DESL(NTHash[0:7]) || DESL(NTHash[7:14]) ||
# DESL(NTHash[14:16] || zeros), each over the 8-byte server challenge.
@unsafe def ntlm_v1_keys(+pass: String, +challenge: List<&2, U32>) -> IO(List<&2, U32> & List<&2, U32>):
  do IO<List<&2, U32> & List<&2, U32>>:
    +nthash : List<&2, U32> = md4(U.utf16le(pass))
    r1 : List<&2, U32> <- des_block(U.slice(nthash, 0n, 7n), challenge)
    r2 : List<&2, U32> <- des_block(U.slice(nthash, 7n, 7n), challenge)
    +tail : List<&2, U32> = [U.at(nthash, 14n), U.at(nthash, 15n), 0, 0, 0, 0, 0]
    r3 : List<&2, U32> <- des_block(tail, challenge)
    return (U.concat_bytes([r1, r2, r3]), nthash)

# ---------------------------------------------------------------- SHA-256

# SHA-256 / HMAC-SHA256: the one implementation lives in bcrypto_sha256.
def sha256(bs: List<&2, U32>) -> List<&2, U32>:
  Cr.sha256(bs)

def hmac_sha256(key: List<&2, U32>, msg: List<&2, U32>) -> List<&2, U32>:
  Cr.hmac_sha256(key, msg)

def aes_sbox() -> List<&2, U32>:
  [99, 124, 119, 123, 242, 107, 111, 197, 48, 1, 103, 43, 254, 215, 171, 118, 202, 130, 201, 125, 250, 89, 71, 240, 173, 212, 162, 175, 156, 164, 114, 192, 183, 253, 147, 38, 54, 63, 247, 204, 52, 165, 229, 241, 113, 216, 49, 21, 4, 199, 35, 195, 24, 150, 5, 154, 7, 18, 128, 226, 235, 39, 178, 117, 9, 131, 44, 26, 27, 110, 90, 160, 82, 59, 214, 179, 41, 227, 47, 132, 83, 209, 0, 237, 32, 252, 177, 91, 106, 203, 190, 57, 74, 76, 88, 207, 208, 239, 170, 251, 67, 77, 51, 133, 69, 249, 2, 127, 80, 60, 159, 168, 81, 163, 64, 143, 146, 157, 56, 245, 188, 182, 218, 33, 16, 255, 243, 210, 205, 12, 19, 236, 95, 151, 68, 23, 196, 167, 126, 61, 100, 93, 25, 115, 96, 129, 79, 220, 34, 42, 144, 136, 70, 238, 184, 20, 222, 94, 11, 219, 224, 50, 58, 10, 73, 6, 36, 92, 194, 211, 172, 98, 145, 149, 228, 121, 231, 200, 55, 109, 141, 213, 78, 169, 108, 86, 244, 234, 101, 122, 174, 8, 186, 120, 37, 46, 28, 166, 180, 198, 232, 221, 116, 31, 75, 189, 139, 138, 112, 62, 181, 102, 72, 3, 246, 14, 97, 53, 87, 185, 134, 193, 29, 158, 225, 248, 152, 17, 105, 217, 142, 148, 155, 30, 135, 233, 206, 85, 40, 223, 140, 161, 137, 13, 191, 230, 66, 104, 65, 153, 45, 15, 176, 84, 187, 22]

def aes_rcon() -> List<&2, U32>:
  [1, 2, 4, 8, 16, 32, 64, 128, 27, 54]

def sub_byte(b: U32) -> U32:
  nth_w(aes_sbox(), U32.to_nat(b))

def sub_word_go(+sb: List<&2, U32>, w: List<&2, U32>) -> List<&2, U32>:
  match w:
    case Nil{}:
      Nil{}
    case h <> t:
      nth_w(sb, U32.to_nat(h)) <> sub_word_go(sb, t)

def sub_word(w: List<&2, U32>) -> List<&2, U32>:
  sub_word_go(aes_sbox(), w)

def rot_word(w: List<&2, U32>) -> List<&2, U32>:
  match w:
    case a <> b <> c <> d <> Nil{}:
      [b, c, d, a]
    case _:
      w

def xor_bytes(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  match xs:
    case Nil{}:
      Nil{}
    case a <> t:
      match ys:
        case Nil{}:
          Nil{}
        case b <> u:
          U32.xor(a, b) <> xor_bytes(t, u)

def nth_w2(xs: List<&2, List<&2, U32>>, i: Nat) -> List<&2, U32>:
  Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, xs, i), Nil{})

def aes_rot_rcon(r: List<&2, U32>, i: Nat) -> List<&2, U32>:
  match r:
    case a <> t:
      U32.xor(a, nth_w(aes_rcon(), Nat.sub(Nat.div(i, 4n), 1n))) <> t
    case Nil{}:
      Nil{}

def aes_expand_temp(hit: Bool, prev: List<&2, U32>, i: Nat) -> List<&2, U32>:
  match hit:
    case True{}:
      aes_rot_rcon(sub_word(rot_word(prev)), i)
    case False{}:
      prev

# 4-byte words of the key schedule, 44 words for AES-128
def aes_expand(fuel: Nat, +i: Nat, +ws: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +prev = nth_w2(ws, Nat.sub(i, 1n))
      +temp = aes_expand_temp(Nat.is_eq(Nat.mod(i, 4n), 0n), prev, i)
      +w = xor_bytes(nth_w2(ws, Nat.sub(i, 4n)), temp)
      aes_expand(f, 1n+i, List.append(&2, List<&2, U32>, ws, [w]))

def aes_key_schedule(+key: List<&2, U32>) -> List<&2, List<&2, U32>>:
  ws : List<&2, List<&2, U32>> = [U.slice(key, 0n, 4n), U.slice(key, 4n, 4n), U.slice(key, 8n, 4n), U.slice(key, 12n, 4n)]
  +raw : List<&2, List<&2, U32>> = aes_expand(40n, 4n, ws)
  List.reverse(&2, List<&2, U32>, List.reverse(&2, List<&2, U32>, raw))

# state is 16 bytes, column-major as AES defines it
def aes_add_key(st: List<&2, U32>, +ws: List<&2, List<&2, U32>>, +round: Nat) -> List<&2, U32>:
  +k = U.concat_bytes([nth_w2(ws, Nat.mul(round, 4n)), nth_w2(ws, Nat.add(Nat.mul(round, 4n), 1n)), nth_w2(ws, Nat.add(Nat.mul(round, 4n), 2n)), nth_w2(ws, Nat.add(Nat.mul(round, 4n), 3n))])
  xor_bytes(st, k)

def aes_sub_shift_go(+sb: List<&2, U32>, st: List<&2, U32>) -> List<&2, U32>:
  match st:
    case s0 <> s1 <> s2 <> s3 <> s4 <> s5 <> s6 <> s7 <> s8 <> s9 <> s10 <> s11 <> s12 <> s13 <> s14 <> s15 <> Nil{}:
      [nth_w(sb, U32.to_nat(s0)), nth_w(sb, U32.to_nat(s5)), nth_w(sb, U32.to_nat(s10)), nth_w(sb, U32.to_nat(s15)), nth_w(sb, U32.to_nat(s4)), nth_w(sb, U32.to_nat(s9)), nth_w(sb, U32.to_nat(s14)), nth_w(sb, U32.to_nat(s3)), nth_w(sb, U32.to_nat(s8)), nth_w(sb, U32.to_nat(s13)), nth_w(sb, U32.to_nat(s2)), nth_w(sb, U32.to_nat(s7)), nth_w(sb, U32.to_nat(s12)), nth_w(sb, U32.to_nat(s1)), nth_w(sb, U32.to_nat(s6)), nth_w(sb, U32.to_nat(s11))]
    case _:
      st

# The hex round-trip forces every byte to a plain word: the runtime leaves
# computed list elements lazy, and the 16-way pattern below reads some of
# them as garbage unless they are fully evaluated first.
def aes_sub_shift(st: List<&2, U32>) -> List<&2, U32>:
  aes_sub_shift_go(aes_sbox(), U.unhex(U.hex(st)))

def xtime(+b: U32) -> U32:
  +s = U32.shln(b, 1n)
  Bool.pick(U32, U32.is_lt(b, 128), s, U32.xor(s, 27))

def mx0(+a: U32, +b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(U32.xor(xtime(a), U32.xor(xtime(b), b)), c), d)

def mx1(+a: U32, +b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(U32.xor(a, xtime(b)), U32.xor(xtime(c), c)), d)

def mx2(+a: U32, +b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(U32.xor(a, b), xtime(c)), U32.xor(xtime(d), d))

def mx3(+a: U32, +b: U32, +c: U32, +d: U32) -> U32:
  U32.xor(U32.xor(U32.xor(U32.xor(xtime(a), a), b), c), xtime(d))

def aes_mix_cols(st: List<&2, U32>) -> List<&2, U32>:
  match st:
    case +a0 <> +a1 <> +a2 <> +a3 <> +b0 <> +b1 <> +b2 <> +b3 <> +c0 <> +c1 <> +c2 <> +c3 <> +d0 <> +d1 <> +d2 <> +d3 <> Nil{}:
      [mx0(a0, a1, a2, a3), mx1(a0, a1, a2, a3), mx2(a0, a1, a2, a3), mx3(a0, a1, a2, a3), mx0(b0, b1, b2, b3), mx1(b0, b1, b2, b3), mx2(b0, b1, b2, b3), mx3(b0, b1, b2, b3), mx0(c0, c1, c2, c3), mx1(c0, c1, c2, c3), mx2(c0, c1, c2, c3), mx3(c0, c1, c2, c3), mx0(d0, d1, d2, d3), mx1(d0, d1, d2, d3), mx2(d0, d1, d2, d3), mx3(d0, d1, d2, d3)]
    case _:
      st

def aes_rounds(fuel: Nat, +round: Nat, st: List<&2, U32>, +ws: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match fuel:
    case 0n:
      aes_add_key(aes_sub_shift(st), ws, 10n)
    case 1n+f:
      +st2 = aes_add_key(aes_mix_cols(aes_sub_shift(st)), ws, round)
      aes_rounds(f, 1n+round, st2, ws)

def aes_encrypt_block(key: List<&2, U32>, blk: List<&2, U32>) -> List<&2, U32>:
  +ws = aes_key_schedule(key)
  aes_rounds(9n, 1n, aes_add_key(blk, ws, 0n), ws)

# ---------------------------------------------------------------- CMAC

# GF(2^128) doubling: shift left one bit, and if the block's top bit was
# set, XOR the low byte with 0x87. msb is that top bit (byte 0, bit 7).
def cmac_double_go(bs: List<&2, U32>, +acc: List<&2, U32>, carry: U32, msb: U32) -> List<&2, U32>:
  match bs:
    case Nil{}:
      Bool.pick(List<&2, U32>, U32.is_eq(msb, 0), acc, xor_bytes(acc, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 135]))
    case +b <> t:
      +bit : U32 = U32.shrn(b, 7n)
      cmac_double_go(t, U32.and(U32.or(U32.shln(b, 1n), carry), 255) <> acc, bit, msb)

def cmac_double_msb(orig: List<&2, U32>, rev: List<&2, U32>) -> List<&2, U32>:
  match orig:
    case Nil{}:
      zeros(16n)
    case h <> _:
      match rev:
        case +r0 <> rt:
          cmac_double_go(rt, [U32.and(U32.shln(r0, 1n), 255)], U32.shrn(r0, 7n), U32.shrn(h, 7n))
        case Nil{}:
          zeros(16n)

# big-endian left shift: byte i takes byte i+1's top bit, so walk the
# reversed block; the reduction bit is the original byte 0's top bit.
def cmac_double(+b: List<&2, U32>) -> List<&2, U32>:
  cmac_double_msb(b, List.reverse(&2, U32, b))

def cmac_subkeys(key: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +l = aes_encrypt_block(key, zeros(16n))
  +k1 = cmac_double(l)
  (k1, cmac_double(k1))

def cmac_pad_last(+blk: List<&2, U32>) -> List<&2, U32>:
  +n = U.len_bytes(blk)
  List.append(&2, U32, List.append(&2, U32, blk, [128]), zeros(Nat.sub(16n, 1n+n)))

def cmac_blocks(xss: List<&2, List<&2, U32>>, +key: List<&2, U32>, x: List<&2, U32>, +k1: List<&2, U32>, +k2: List<&2, U32>, complete: Bool) -> List<&2, U32>:
  match xss:
    case Nil{}:
      aes_encrypt_block(key, xor_bytes(cmac_pad_last(Nil{}), k2))
    case blk <> Nil{}:
      aes_encrypt_block(key, xor_bytes(xor_bytes(blk, x), Bool.pick(List<&2, U32>, complete, k1, k2)))
    case blk <> t:
      cmac_blocks(t, key, aes_encrypt_block(key, xor_bytes(blk, x)), k1, k2, complete)

def cmac_finish(xss: List<&2, List<&2, U32>>, key: List<&2, U32>, x: List<&2, U32>, subkeys: List<&2, U32> & List<&2, U32>, complete: Bool) -> List<&2, U32>:
  (k1, k2) = subkeys
  cmac_blocks(xss, key, x, k1, k2, complete)

def cmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +n = U.len_bytes(msg)
  +rem = Nat.mod(n, 16n)
  +complete = Bool.and(Nat.is_eq(rem, 0n), Nat.is_gt(n, 0n))
  +padded = Bool.pick(List<&2, U32>, Nat.is_eq(rem, 0n), msg, List.append(&2, U32, msg, List.append(&2, U32, [128], zeros(Nat.sub(15n, rem)))))
  cmac_finish(blocks16(padded), key, zeros(16n), cmac_subkeys(key), complete)

# SP800-108 counter-mode KDF, one 128-bit block: PRF(K, i || label || 0 || ctx || L)
def kdf_hmac_sha256(key: List<&2, U32>, label: List<&2, U32>, ctx: List<&2, U32>) -> List<&2, U32>:
  +body = U.concat_bytes([[0, 0, 0, 1], label, [0], ctx, [0, 0, 0, 128]])
  U.slice(hmac_sha256(key, body), 0n, 16n)