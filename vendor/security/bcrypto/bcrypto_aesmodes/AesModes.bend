# AesModes: AES-based modes of operation, built on bcrypto's byte contract
# and on the one AES block cipher of bend-tls.
#
#   Kw.aes_kw(key, plaintext)              AES Key Wrap (RFC 3394)
#   Kw.aes_kw_unwrap(key, ciphertext)      its inverse, Maybe
#   Kw.aes_kwp(key, plaintext)             AES Key Wrap with Padding (RFC 5649)
#   Kw.aes_kwp_unwrap(key, ciphertext)     its inverse, Maybe
#   Xts.aes_xts_encrypt(key, tweak, data)   XTS (IEEE 1619), data a whole
#   Xts.aes_xts_decrypt(key, tweak, data)   number of 16-byte blocks
#   GcmSiv.aes_gcm_siv_seal(key, nonce, ad, pt)   AES-GCM-SIV (RFC 8452)
#   GcmSiv.aes_gcm_siv_open(key, nonce, ad, ct)   Maybe
#   Ocb.aes_ocb_seal(key, nonce, ad, pt)    AES-OCB, 128-bit tag (RFC 7253)
#   Ocb.aes_ocb_open(key, nonce, ad, ct)    Maybe
#   Siv.aes_siv_seal(key, adss, pt)         AES-SIV (RFC 5297), a vector of
#   Siv.aes_siv_open(key, adss, z)          associated-data strings; Maybe
#
# AES itself is never reimplemented here: encryption is bend-tls's
# encrypt_block. This project adds only (a) the inverse cipher, needed by
# KW unwrap and XTS decrypt, built from the forward S-box's inverse and the
# standard InvShiftRows -> InvSubBytes -> AddRoundKey -> InvMixColumns, and
# (b) the AES-192 key schedule, because bend-tls's AES covers 128- and
# 256-bit keys while RFC 3394/5649's 192-bit-KEK vectors need it; its
# rounds are still the imported AES.round / AES.lround.
#
# Preconditions, as the RFCs state them: KW takes a plaintext of at least two
# 8-byte blocks; XTS takes a 32- or 64-byte key, a 16-byte tweak and a data
# unit that is a positive multiple of 16 bytes; GCM-SIV takes a 12-byte
# nonce; OCB takes a nonce of 1 to 15 bytes; SIV takes an even key of two
# equal AES keys and at most 126 associated-data strings.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../../../networking/bend-tls/src/aead/aes.bend as AES

# ===========================================================================
# AES helpers: the inverse cipher and the 192-bit key schedule
# ===========================================================================

# The inverse S-box: the forward S-box's table inverted (inv_sbox[sbox[x]] = x).
def inv_sbox(x: U32) -> U32:
  match x:
    case 0:
      82
    case 1:
      9
    case 2:
      106
    case 3:
      213
    case 4:
      48
    case 5:
      54
    case 6:
      165
    case 7:
      56
    case 8:
      191
    case 9:
      64
    case 10:
      163
    case 11:
      158
    case 12:
      129
    case 13:
      243
    case 14:
      215
    case 15:
      251
    case 16:
      124
    case 17:
      227
    case 18:
      57
    case 19:
      130
    case 20:
      155
    case 21:
      47
    case 22:
      255
    case 23:
      135
    case 24:
      52
    case 25:
      142
    case 26:
      67
    case 27:
      68
    case 28:
      196
    case 29:
      222
    case 30:
      233
    case 31:
      203
    case 32:
      84
    case 33:
      123
    case 34:
      148
    case 35:
      50
    case 36:
      166
    case 37:
      194
    case 38:
      35
    case 39:
      61
    case 40:
      238
    case 41:
      76
    case 42:
      149
    case 43:
      11
    case 44:
      66
    case 45:
      250
    case 46:
      195
    case 47:
      78
    case 48:
      8
    case 49:
      46
    case 50:
      161
    case 51:
      102
    case 52:
      40
    case 53:
      217
    case 54:
      36
    case 55:
      178
    case 56:
      118
    case 57:
      91
    case 58:
      162
    case 59:
      73
    case 60:
      109
    case 61:
      139
    case 62:
      209
    case 63:
      37
    case 64:
      114
    case 65:
      248
    case 66:
      246
    case 67:
      100
    case 68:
      134
    case 69:
      104
    case 70:
      152
    case 71:
      22
    case 72:
      212
    case 73:
      164
    case 74:
      92
    case 75:
      204
    case 76:
      93
    case 77:
      101
    case 78:
      182
    case 79:
      146
    case 80:
      108
    case 81:
      112
    case 82:
      72
    case 83:
      80
    case 84:
      253
    case 85:
      237
    case 86:
      185
    case 87:
      218
    case 88:
      94
    case 89:
      21
    case 90:
      70
    case 91:
      87
    case 92:
      167
    case 93:
      141
    case 94:
      157
    case 95:
      132
    case 96:
      144
    case 97:
      216
    case 98:
      171
    case 99:
      0
    case 100:
      140
    case 101:
      188
    case 102:
      211
    case 103:
      10
    case 104:
      247
    case 105:
      228
    case 106:
      88
    case 107:
      5
    case 108:
      184
    case 109:
      179
    case 110:
      69
    case 111:
      6
    case 112:
      208
    case 113:
      44
    case 114:
      30
    case 115:
      143
    case 116:
      202
    case 117:
      63
    case 118:
      15
    case 119:
      2
    case 120:
      193
    case 121:
      175
    case 122:
      189
    case 123:
      3
    case 124:
      1
    case 125:
      19
    case 126:
      138
    case 127:
      107
    case 128:
      58
    case 129:
      145
    case 130:
      17
    case 131:
      65
    case 132:
      79
    case 133:
      103
    case 134:
      220
    case 135:
      234
    case 136:
      151
    case 137:
      242
    case 138:
      207
    case 139:
      206
    case 140:
      240
    case 141:
      180
    case 142:
      230
    case 143:
      115
    case 144:
      150
    case 145:
      172
    case 146:
      116
    case 147:
      34
    case 148:
      231
    case 149:
      173
    case 150:
      53
    case 151:
      133
    case 152:
      226
    case 153:
      249
    case 154:
      55
    case 155:
      232
    case 156:
      28
    case 157:
      117
    case 158:
      223
    case 159:
      110
    case 160:
      71
    case 161:
      241
    case 162:
      26
    case 163:
      113
    case 164:
      29
    case 165:
      41
    case 166:
      197
    case 167:
      137
    case 168:
      111
    case 169:
      183
    case 170:
      98
    case 171:
      14
    case 172:
      170
    case 173:
      24
    case 174:
      190
    case 175:
      27
    case 176:
      252
    case 177:
      86
    case 178:
      62
    case 179:
      75
    case 180:
      198
    case 181:
      210
    case 182:
      121
    case 183:
      32
    case 184:
      154
    case 185:
      219
    case 186:
      192
    case 187:
      254
    case 188:
      120
    case 189:
      205
    case 190:
      90
    case 191:
      244
    case 192:
      31
    case 193:
      221
    case 194:
      168
    case 195:
      51
    case 196:
      136
    case 197:
      7
    case 198:
      199
    case 199:
      49
    case 200:
      177
    case 201:
      18
    case 202:
      16
    case 203:
      89
    case 204:
      39
    case 205:
      128
    case 206:
      236
    case 207:
      95
    case 208:
      96
    case 209:
      81
    case 210:
      127
    case 211:
      169
    case 212:
      25
    case 213:
      181
    case 214:
      74
    case 215:
      13
    case 216:
      45
    case 217:
      229
    case 218:
      122
    case 219:
      159
    case 220:
      147
    case 221:
      201
    case 222:
      156
    case 223:
      239
    case 224:
      160
    case 225:
      224
    case 226:
      59
    case 227:
      77
    case 228:
      174
    case 229:
      42
    case 230:
      245
    case 231:
      176
    case 232:
      200
    case 233:
      235
    case 234:
      187
    case 235:
      60
    case 236:
      131
    case 237:
      83
    case 238:
      153
    case 239:
      97
    case 240:
      23
    case 241:
      43
    case 242:
      4
    case 243:
      126
    case 244:
      186
    case 245:
      119
    case 246:
      214
    case 247:
      38
    case 248:
      225
    case 249:
      105
    case 250:
      20
    case 251:
      99
    case 252:
      85
    case 253:
      33
    case 254:
      12
    case 255:
      125
    case _:
      0

def inv_sub_word(+x: U32) -> U32:
  U32.or(inv_sbox(AES.b0(x)),
    U32.or(U32.shln(inv_sbox(AES.b1(x)), 8n),
      U32.or(U32.shln(inv_sbox(AES.b2(x)), 16n), U32.shln(inv_sbox(AES.b3(x)), 24n))))

# InvShiftRows: row r moves right by r (columns c, c-1, c-2, c-3 for rows 0..3)
def inv_shift_rows(s: AES.W4) -> AES.W4:
  match s:
    case AES.W4{+a, +b, +c, +d}:
      AES.W4{
        U32.or(AES.b0(a), U32.or(U32.shln(AES.b1(d), 8n), U32.or(U32.shln(AES.b2(c), 16n), U32.shln(AES.b3(b), 24n)))),
        U32.or(AES.b0(b), U32.or(U32.shln(AES.b1(a), 8n), U32.or(U32.shln(AES.b2(d), 16n), U32.shln(AES.b3(c), 24n)))),
        U32.or(AES.b0(c), U32.or(U32.shln(AES.b1(b), 8n), U32.or(U32.shln(AES.b2(a), 16n), U32.shln(AES.b3(d), 24n)))),
        U32.or(AES.b0(d), U32.or(U32.shln(AES.b1(c), 8n), U32.or(U32.shln(AES.b2(b), 16n), U32.shln(AES.b3(a), 24n))))}

def inv_sub_bytes(s: AES.W4) -> AES.W4:
  match s:
    case AES.W4{+a, +b, +c, +d}:
      AES.W4{inv_sub_word(a), inv_sub_word(b), inv_sub_word(c), inv_sub_word(d)}

# multiplication in GF(2^8) mod x^8 + x^4 + x^3 + x + 1 (FIPS 197, 0x11b)
def xtime(+x: U32) -> U32:
  Bool.pick(U32, U32.is_ge(x, 128), U32.xor(U32.and(U32.shln(x, 1n), 255), 27), U32.and(U32.shln(x, 1n), 255))

def mul2(+x: U32) -> U32:
  xtime(x)

def mul4(+x: U32) -> U32:
  xtime(xtime(x))

def mul8(+x: U32) -> U32:
  xtime(xtime(xtime(x)))

def mul9(+x: U32) -> U32:
  U32.xor(mul8(x), x)

def mul11(+x: U32) -> U32:
  U32.xor(U32.xor(mul8(x), mul2(x)), x)

def mul13(+x: U32) -> U32:
  U32.xor(U32.xor(mul8(x), mul4(x)), x)

def mul14(+x: U32) -> U32:
  U32.xor(U32.xor(mul8(x), mul4(x)), mul2(x))

# one column times the inverse MixColumns matrix
#   [14 11 13  9; 9 14 11 13; 13 9 14 11; 11 13 9 14]
def inv_mix_col(+w: U32) -> U32:
  +a0 = AES.b0(w)
  +a1 = AES.b1(w)
  +a2 = AES.b2(w)
  +a3 = AES.b3(w)
  +o0 = U32.xor(U32.xor(mul14(a0), mul11(a1)), U32.xor(mul13(a2), mul9(a3)))
  +o1 = U32.xor(U32.xor(mul9(a0), mul14(a1)), U32.xor(mul11(a2), mul13(a3)))
  +o2 = U32.xor(U32.xor(mul13(a0), mul9(a1)), U32.xor(mul14(a2), mul11(a3)))
  +o3 = U32.xor(U32.xor(mul11(a0), mul13(a1)), U32.xor(mul9(a2), mul14(a3)))
  U32.or(o0, U32.or(U32.shln(o1, 8n), U32.or(U32.shln(o2, 16n), U32.shln(o3, 24n))))

def inv_mix_columns(s: AES.W4) -> AES.W4:
  match s:
    case AES.W4{a, b, c, d}:
      AES.W4{inv_mix_col(a), inv_mix_col(b), inv_mix_col(c), inv_mix_col(d)}

# The inverse rounds after the first AddRoundKey (with the last round key):
# every key but the last is followed by InvMixColumns, the last is not.
def inv_rounds(rks: List<&2, AES.W4>, s: AES.W4) -> AES.W4:
  match rks:
    case Nil{}:
      s
    case k <> Nil{}:
      AES.xor4(inv_sub_bytes(inv_shift_rows(s)), k)
    case k <> rest:
      inv_rounds(rest, inv_mix_columns(AES.xor4(inv_sub_bytes(inv_shift_rows(s)), k)))

def inv_top(rks: List<&2, AES.W4>, +block: List<&2, U32>) -> List<&2, U32>:
  match rks:
    case Nil{}:
      block
    case k <> rest:
      AES.store(inv_rounds(rest, AES.xor4(AES.load(block), k)))

# one block under round keys already expanded
def decrypt_rks(rks: List<&2, AES.W4>, +block: List<&2, U32>) -> List<&2, U32>:
  inv_top(List.reverse(&2, AES.W4, rks), block)

def decrypt_block(+key: List<&2, U32>, +block: List<&2, U32>) -> List<&2, U32>:
  decrypt_rks(AES.expand(key), block)

# --- the AES-192 key schedule (bend-tls's AES is 128/256 only) -------------
# Round constants 1, 2, 4, ... of the key schedule (FIPS 197, 5.2).
def rcon192(i: Nat) -> U32:
  match i:
    case 1n:
      1
    case 2n:
      2
    case 3n:
      4
    case 4n:
      8
    case 5n:
      16
    case 6n:
      32
    case 7n:
      64
    case 8n:
      128
    case _:
      0

# 52 key words: w[j] = w[j-6] xor (j mod 6 == 0 ? rsub(w[j-1], rcon) : subw(w[j-1]))
def nwords192.go(fuel: Nat, +j: Nat, +ws: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ws
    case 1n+f:
      +prev = B.get(ws, Nat.sub(j, 1n))
      +temp = Bool.pick(U32, Nat.is_eq(Nat.mod(j, 6n), 0n),
        AES.rsub(prev, rcon192(Nat.div(j, 6n))), prev)
      nwords192.go(f, Nat.add(1n, j), B.append(ws, [U32.xor(B.get(ws, Nat.sub(j, 6n)), temp)]))

def w4_of(+xs: List<&2, U32>) -> AES.W4:
  AES.W4{B.get(xs, 0n), B.get(xs, 1n), B.get(xs, 2n), B.get(xs, 3n)}

# group a word list into 4-word round keys
def w4s.go(fuel: Nat, +ws: List<&2, U32>, acc: List<&2, AES.W4>) -> List<&2, AES.W4>:
  match fuel:
    case 0n:
      List.reverse(&2, AES.W4, acc)
    case 1n+f:
      w4s.go(f, B.drop(ws, 4n), w4_of(B.take(ws, 4n)) <> acc)

def w4s(+ws: List<&2, U32>) -> List<&2, AES.W4>:
  w4s.go(Nat.div(B.length(ws), 4n), ws, Nil{})

def expand192(+key: List<&2, U32>) -> List<&2, AES.W4>:
  +ws0 : List<&2, U32> = [B.le32(B.slice(key, 0n, 4n)), B.le32(B.slice(key, 4n, 4n)),
          B.le32(B.slice(key, 8n, 4n)), B.le32(B.slice(key, 12n, 4n)),
          B.le32(B.slice(key, 16n, 4n)), B.le32(B.slice(key, 20n, 4n))]
  +ws = nwords192.go(46n, 6n, ws0)
  w4s(ws)

def enc192_rounds(rks: List<&2, AES.W4>, s: AES.W4) -> AES.W4:
  match rks:
    case Nil{}:
      s
    case k <> Nil{}:
      AES.lround(s, k)
    case k <> rest:
      enc192_rounds(rest, AES.round(s, k))

def enc192_top(rks: List<&2, AES.W4>, +block: List<&2, U32>) -> List<&2, U32>:
  match rks:
    case Nil{}:
      block
    case k <> rest:
      AES.store(enc192_rounds(rest, AES.xor4(AES.load(block), k)))

def encrypt192(+key: List<&2, U32>, +block: List<&2, U32>) -> List<&2, U32>:
  enc192_top(expand192(key), block)

# --- the block cipher entry points used by every mode below ----------------
# 24-byte keys take the 192-bit schedule above; 16- and 32-byte keys are
# bend-tls's own AES.

def aes_enc_by(is192: Bool, +key: List<&2, U32>, +block: List<&2, U32>) -> List<&2, U32>:
  match is192:
    case True{}:
      encrypt192(key, block)
    case False{}:
      AES.encrypt_block(key, block)

def aes_enc(+key: List<&2, U32>, +block: List<&2, U32>) -> List<&2, U32>:
  aes_enc_by(Nat.is_eq(B.length(key), 24n), key, block)

def aes_dec_by(is192: Bool, +key: List<&2, U32>, +block: List<&2, U32>) -> List<&2, U32>:
  match is192:
    case True{}:
      decrypt_rks(expand192(key), block)
    case False{}:
      decrypt_block(key, block)

def aes_dec(+key: List<&2, U32>, +block: List<&2, U32>) -> List<&2, U32>:
  aes_dec_by(Nat.is_eq(B.length(key), 24n), key, block)

# ===========================================================================
# Small shared helpers
# ===========================================================================

# n-byte groups of a byte string
def chunks.go(fuel: Nat, +n: Nat, +bs: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      chunks.go(f, n, B.drop(bs, n), B.take(bs, n) <> acc)

def chunks(+n: Nat, +bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  chunks.go(Nat.div(B.length(bs), n), n, bs, Nil{})

def all_zero(xs: List<&2, U32>) -> Bool:
  match xs:
    case Nil{}:
      True{}
    case h <> t:
      Bool.and(U32.is_eq(h, 0), all_zero(t))

# KW threads (A, R1..Rn) through recursion. A Data record keeps the state
# reusable (a bare pair is affine, and an update needs both halves twice).
type KwState is Data:
  KwState{a: List<&2, U32>, rs: List<&2, List<&2, U32>>}

def kw_a(s: KwState) -> List<&2, U32>:
  match s:
    case KwState{a, _}:
      a

def kw_rs(s: KwState) -> List<&2, List<&2, U32>>:
  match s:
    case KwState{_, rs}:
      rs

# ===========================================================================
# AES Key Wrap (RFC 3394) and Key Wrap with Padding (RFC 5649)
# ===========================================================================

def kw_iv() -> List<&2, U32>:
  [166, 166, 166, 166, 166, 166, 166, 166]

# one wrap step: B = AES(K, A | R), A' = MSB(B) xor t, R' = LSB(B)
def kw_step(+key: List<&2, U32>, +a: List<&2, U32>, +r: List<&2, U32>, t: Nat) -> KwState:
  +b = aes_enc(key, B.append(a, r))
  KwState{B.xor(B.take(b, 8n), B.u64_be(t)), [B.drop(b, 8n)]}

def kw_inner(+key: List<&2, U32>, rs: List<&2, List<&2, U32>>, +j: Nat, +i: Nat, +n: Nat, a: List<&2, U32>) -> KwState:
  match rs:
    case Nil{}:
      KwState{a, Nil{}}
    case r <> rest:
      +p = kw_step(key, a, r, Nat.add(Nat.mul(n, j), i))
      +p2 = kw_inner(key, rest, j, Nat.add(1n, i), n, kw_a(p))
      KwState{kw_a(p2), List.append(&2, List<&2, U32>, kw_rs(p), kw_rs(p2))}

def kw_outer.go(fuel: Nat, +key: List<&2, U32>, +j: Nat, +n: Nat, a: List<&2, U32>, rs: List<&2, List<&2, U32>>) -> KwState:
  match fuel:
    case 0n:
      KwState{a, rs}
    case 1n+f:
      +p = kw_inner(key, rs, j, 1n, n, a)
      kw_outer.go(f, key, Nat.add(1n, j), n, kw_a(p), kw_rs(p))

def kw_wrap(+key: List<&2, U32>, +a: List<&2, U32>, +rs: List<&2, List<&2, U32>>, n: Nat) -> List<&2, U32>:
  +p = kw_outer.go(6n, key, 0n, n, a, rs)
  B.concat(kw_a(p) <> kw_rs(p))

def aes_kw(+key: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  kw_wrap(key, kw_iv(), chunks(8n, pt), Nat.div(B.length(pt), 8n))

# one unwrap step: B = AES^-1(K, (A xor t) | R), A' = MSB(B), R' = LSB(B)
def kwu_step(+key: List<&2, U32>, +a: List<&2, U32>, +r: List<&2, U32>, t: Nat) -> KwState:
  +b = aes_dec(key, B.append(B.xor(a, B.u64_be(t)), r))
  KwState{B.take(b, 8n), [B.drop(b, 8n)]}

def kwu_inner(+key: List<&2, U32>, rs: List<&2, List<&2, U32>>, +j: Nat, +i: Nat, +n: Nat, a: List<&2, U32>) -> KwState:
  match rs:
    case Nil{}:
      KwState{a, Nil{}}
    case r <> rest:
      +p = kwu_step(key, a, r, Nat.add(Nat.mul(n, j), i))
      +p2 = kwu_inner(key, rest, j, Nat.sub(i, 1n), n, kw_a(p))
      KwState{kw_a(p2), List.append(&2, List<&2, U32>, kw_rs(p), kw_rs(p2))}

def kwu_outer.go(fuel: Nat, +key: List<&2, U32>, +j: Nat, +n: Nat, a: List<&2, U32>, rs: List<&2, List<&2, U32>>) -> KwState:
  match fuel:
    case 0n:
      KwState{a, rs}
    case 1n+f:
      +p = kwu_inner(key, rs, j, n, n, a)
      kwu_outer.go(f, key, Nat.sub(j, 1n), n, kw_a(p), kw_rs(p))

def kwu_result(+a: List<&2, U32>, rs: List<&2, List<&2, U32>>) -> Maybe<&2, List<&2, U32>>:
  Bool.pick(Maybe<&2, List<&2, U32>>, B.eq(a, kw_iv()),
    Some{B.concat(List.reverse(&2, List<&2, U32>, rs))}, None{})

def kw_unwrap_checked(+key: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  +n = Nat.sub(Nat.div(B.length(ct), 8n), 1n)
  +p = kwu_outer.go(6n, key, 5n, n, B.take(ct, 8n), List.reverse(&2, List<&2, U32>, chunks(8n, B.drop(ct, 8n))))
  kwu_result(kw_a(p), kw_rs(p))

def kwu_guard(ok: Bool, +key: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      kw_unwrap_checked(key, ct)
    case False{}:
      None{}

def aes_kw_unwrap(+key: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  kwu_guard(Bool.and(Nat.is_ge(B.length(ct), 24n), Nat.is_eq(Nat.mod(B.length(ct), 8n), 0n)), key, ct)

# --- RFC 5649 ---------------------------------------------------------------

def kwp_aiv(m: Nat) -> List<&2, U32>:
  B.append([166, 89, 89, 166], B.u32_be(U32.from_nat(m)))

def kwp_pad8(+pt: List<&2, U32>) -> List<&2, U32>:
  B.append(pt, B.zeros(Nat.mod(Nat.sub(8n, Nat.mod(B.length(pt), 8n)), 8n)))

def kwp_wrap_choose(one: Bool, +key: List<&2, U32>, +aiv: List<&2, U32>, +q: List<&2, U32>) -> List<&2, U32>:
  match one:
    case True{}:
      aes_enc(key, B.append(aiv, q))
    case False{}:
      kw_wrap(key, aiv, chunks(8n, q), Nat.div(B.length(q), 8n))

def aes_kwp(+key: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  +q = kwp_pad8(pt)
  kwp_wrap_choose(Nat.is_eq(Nat.div(B.length(q), 8n), 1n), key, kwp_aiv(B.length(pt)), q)

# A | P = AES^-1(K, C) for the one-block case; otherwise the KW unwrap loop.
def kwp_unwrap_blocks(+key: List<&2, U32>, +ct: List<&2, U32>, n: Nat) -> KwState:
  match n:
    case 1n:
      +b = aes_dec(key, ct)
      KwState{B.take(b, 8n), [B.drop(b, 8n)]}
    case _:
      +p = kwu_outer.go(6n, key, 5n, n, B.take(ct, 8n), List.reverse(&2, List<&2, U32>, chunks(8n, B.drop(ct, 8n))))
      KwState{kw_a(p), List.reverse(&2, List<&2, U32>, kw_rs(p))}

def kwp_check(ok: Bool, +a: List<&2, U32>, +p: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      +mli = U32.to_nat(B.be32(B.drop(a, 4n)))
      Some{B.take(p, mli)}
    case False{}:
      None{}

def kwp_verify(+a: List<&2, U32>, +p: List<&2, U32>, +n: Nat) -> Maybe<&2, List<&2, U32>>:
  +mli = U32.to_nat(B.be32(B.drop(a, 4n)))
  +ok = Bool.and(B.eq(B.take(a, 4n), [166, 89, 89, 166]),
    Bool.and(Bool.and(Nat.is_lt(Nat.mul(8n, Nat.sub(n, 1n)), mli), Nat.is_le(mli, Nat.mul(8n, n))),
      all_zero(B.drop(p, mli))))
  kwp_check(ok, a, p)

def kwp_unwrap_guard(ok: Bool, +key: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      +n = Nat.sub(Nat.div(B.length(ct), 8n), 1n)
      +p = kwp_unwrap_blocks(key, ct, n)
      kwp_verify(kw_a(p), B.concat(kw_rs(p)), n)
    case False{}:
      None{}

def aes_kwp_unwrap(+key: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  kwp_unwrap_guard(Bool.and(Nat.is_ge(B.length(ct), 16n), Nat.is_eq(Nat.mod(B.length(ct), 8n), 0n)), key, ct)

# ===========================================================================
# XTS (IEEE 1619)
# ===========================================================================

# multiply by x in GF(2^128), little-endian byte order (IEEE 1619, 5.2)
def xts_shift.go(fuel: Nat, +i: Nat, +t: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +prev_hi = Bool.pick(U32, Nat.is_eq(i, 0n), 0, U32.shrn(B.get(t, Nat.sub(i, 1n)), 7n))
      +v = U32.and(255, U32.or(U32.shln(B.get(t, i), 1n), prev_hi))
      xts_shift.go(f, Nat.add(1n, i), t, v <> acc)

def xts_mul_alpha(+t: List<&2, U32>) -> List<&2, U32>:
  +s = xts_shift.go(16n, 0n, t, Nil{})
  Bool.pick(List<&2, U32>, U32.is_eq(U32.shrn(B.get(t, 15n), 7n), 1),
    B.set(s, 0n, U32.xor(B.get(s, 0n), 135)), s)

def enc_tweak(+k1: List<&2, U32>, +p: List<&2, U32>, +t: List<&2, U32>) -> List<&2, U32>:
  aes_enc(k1, B.xor(p, t))

def dec_tweak(+k1: List<&2, U32>, +c: List<&2, U32>, +t: List<&2, U32>) -> List<&2, U32>:
  aes_dec(k1, B.xor(c, t))

# one 16-byte block: C = AES(K1, P xor T) xor T, then T = alpha*T
def xts_enc.go(fuel: Nat, +k1: List<&2, U32>, +t: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      +c = B.xor(enc_tweak(k1, B.take(data, 16n), t), t)
      B.append(c, xts_enc.go(f, k1, xts_mul_alpha(t), B.drop(data, 16n)))

def xts_dec.go(fuel: Nat, +k1: List<&2, U32>, +t: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      +c = B.xor(dec_tweak(k1, B.take(data, 16n), t), t)
      B.append(c, xts_dec.go(f, k1, xts_mul_alpha(t), B.drop(data, 16n)))

def xts_tweak(+k2: List<&2, U32>, +tweak: List<&2, U32>) -> List<&2, U32>:
  aes_enc(k2, tweak)

def aes_xts_encrypt(+key: List<&2, U32>, +tweak: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  +h = Nat.div(B.length(key), 2n)
  xts_enc.go(Nat.div(B.length(data), 16n), B.take(key, h), xts_tweak(B.drop(key, h), tweak), data)

def aes_xts_decrypt(+key: List<&2, U32>, +tweak: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  +h = Nat.div(B.length(key), 2n)
  xts_dec.go(Nat.div(B.length(data), 16n), B.take(key, h), xts_tweak(B.drop(key, h), tweak), data)

# ===========================================================================
# AES-GCM-SIV (RFC 8452)
# ===========================================================================

# --- POLYVAL: the field of RFC 8452 section 3 ------------------------------
# A field element is four U32 words, word j holding bytes 4j..4j+3 read
# little-endian, so polynomial bit k is bit (k mod 32) of word (k / 32).

def p_load(+b: List<&2, U32>) -> List<&2, U32>:
  [B.le32(B.drop(b, 0n)), B.le32(B.drop(b, 4n)), B.le32(B.drop(b, 8n)), B.le32(B.drop(b, 12n))]

def p_store(+p: List<&2, U32>) -> List<&2, U32>:
  B.words_to_bytes(p)

# multiply by x: shift the 128-bit value left one bit, reduce with
# x^128 = x^127 + x^126 + x^121 + 1
def p_mul_x(+p: List<&2, U32>) -> List<&2, U32>:
  +c = U32.shrn(B.get(p, 3n), 31n)
  +hi = Bool.pick(U32, U32.is_eq(c, 1), 3254779904, 0)
  +lo = Bool.pick(U32, U32.is_eq(c, 1), 1, 0)
  [U32.xor(U32.shln(B.get(p, 0n), 1n), lo),
   U32.or(U32.shln(B.get(p, 1n), 1n), U32.shrn(B.get(p, 0n), 31n)),
   U32.or(U32.shln(B.get(p, 2n), 1n), U32.shrn(B.get(p, 1n), 31n)),
   U32.xor(U32.or(U32.shln(B.get(p, 3n), 1n), U32.shrn(B.get(p, 2n), 31n)), hi)]

def p_mul.go(fuel: Nat, +i: Nat, +a: List<&2, U32>, +b: List<&2, U32>, +acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      +bit = U32.and(1, U32.shrn(B.get(b, Nat.div(i, 32n)), Nat.mod(i, 32n)))
      +acc2 = Bool.pick(List<&2, U32>, U32.is_eq(bit, 1), B.xor(acc, a), acc)
      p_mul.go(f, Nat.add(1n, i), p_mul_x(a), b, acc2)

def p_mul(+a: List<&2, U32>, +b: List<&2, U32>) -> List<&2, U32>:
  p_mul.go(128n, 0n, a, b, [0, 0, 0, 0])

# x^-128 = x^127 + x^124 + x^121 + x^114 + 1 (RFC 8452 section 3)
def p_xinv128() -> List<&2, U32>:
  [1, 0, 0, 2449735680]

def p_polyval.go(+hp: List<&2, U32>, blocks: List<&2, List<&2, U32>>, s: List<&2, U32>) -> List<&2, U32>:
  match blocks:
    case Nil{}:
      s
    case x <> rest:
      p_polyval.go(hp, rest, p_mul(B.xor(s, p_load(x)), hp))

# POLYVAL(H, X_1, ...) = S where S_0 = 0, S_j = dot(S_{j-1} + X_j, H)
def polyval(+h: List<&2, U32>, blocks: List<&2, List<&2, U32>>) -> List<&2, U32>:
  p_store(p_polyval.go(p_mul(p_load(h), p_xinv128()), blocks, [0, 0, 0, 0]))

# --- the mode --------------------------------------------------------------

type GcmSivKeys is Data:
  GcmSivKeys{mac: List<&2, U32>, mek: List<&2, U32>}

def gcm_siv_mac(s: GcmSivKeys) -> List<&2, U32>:
  match s:
    case GcmSivKeys{mac, _}:
      mac

def gcm_siv_mek(s: GcmSivKeys) -> List<&2, U32>:
  match s:
    case GcmSivKeys{_, mek}:
      mek

# one counter block: little_endian_uint32(i) || nonce
def gcm_siv_kb(i: Nat, +key: List<&2, U32>, +nonce: List<&2, U32>) -> List<&2, U32>:
  aes_enc(key, B.append(B.u32_le(U32.from_nat(i)), nonce))

# message-authentication key from counters 0, 1 and message-encryption key
# from 2, 3 (and 4, 5 for a 32-byte key)
def gcm_siv_keys(+key: List<&2, U32>, +nonce: List<&2, U32>) -> GcmSivKeys:
  +e0 = gcm_siv_kb(0n, key, nonce)
  +e1 = gcm_siv_kb(1n, key, nonce)
  +e2 = gcm_siv_kb(2n, key, nonce)
  +e3 = gcm_siv_kb(3n, key, nonce)
  +e4 = gcm_siv_kb(4n, key, nonce)
  +e5 = gcm_siv_kb(5n, key, nonce)
  +mac = B.append(B.take(e0, 8n), B.take(e1, 8n))
  +m128 = B.append(B.take(e2, 8n), B.take(e3, 8n))
  +m256 = B.append(m128, B.append(B.take(e4, 8n), B.take(e5, 8n)))
  GcmSivKeys{mac, Bool.pick(List<&2, U32>, Nat.is_eq(B.length(key), 32n), m256, m128)}

def pad16(+x: List<&2, U32>) -> List<&2, U32>:
  B.append(x, B.zeros(Nat.mod(Nat.sub(16n, Nat.mod(B.length(x), 16n)), 16n)))

def gcm_siv_lenblock(+ad: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  B.append(B.u64_le(Nat.mul(B.length(ad), 8n)), B.u64_le(Nat.mul(B.length(pt), 8n)))

def gcm_siv_tag(+ks: GcmSivKeys, +nonce: List<&2, U32>, +ad: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  +blocks : List<&2, List<&2, U32>> = [pad16(ad), pad16(pt), gcm_siv_lenblock(ad, pt)]
  +s = polyval(gcm_siv_mac(ks), blocks)
  +s2 = B.set(B.append(B.xor(B.take(s, 12n), nonce), B.drop(s, 12n)),
    15n, U32.and(B.get(s, 15n), 127))
  aes_enc(gcm_siv_mek(ks), s2)

def gcm_siv_tag0(+tag: List<&2, U32>) -> List<&2, U32>:
  B.set(tag, 15n, U32.or(B.get(tag, 15n), 128))

def gcm_siv_ctr.go(fuel: Nat, +i: Nat, +mek: List<&2, U32>, +tag0: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      +ctr = B.append(B.u32_le(U32.add(B.le32(tag0), U32.from_nat(i))), B.drop(tag0, 4n))
      +ks = aes_enc(mek, ctr)
      B.append(B.xor(B.take(pt, 16n), ks), gcm_siv_ctr.go(f, Nat.add(1n, i), mek, tag0, B.drop(pt, 16n)))

def gcm_siv_ctr(+mek: List<&2, U32>, +tag: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  gcm_siv_ctr.go(Nat.div(Nat.add(B.length(pt), 15n), 16n), 0n, mek, gcm_siv_tag0(tag), pt)

def aes_gcm_siv_seal(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32>:
  +ks = gcm_siv_keys(key, nonce)
  +tag = gcm_siv_tag(ks, nonce, ad, pt)
  B.append(gcm_siv_ctr(gcm_siv_mek(ks), tag, pt), tag)

def gcm_siv_open_ok(ok: Bool, +key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      +n = B.length(ct)
      +body = B.take(ct, Nat.sub(n, 16n))
      +tag = B.drop(ct, Nat.sub(n, 16n))
      +ks = gcm_siv_keys(key, nonce)
      +pt = gcm_siv_ctr(gcm_siv_mek(ks), tag, body)
      +exp = gcm_siv_tag(ks, nonce, ad, pt)
      Bool.pick(Maybe<&2, List<&2, U32>>, B.eq(exp, tag), Some{pt}, None{})
    case False{}:
      None{}

def aes_gcm_siv_open(+key: List<&2, U32>, +nonce: List<&2, U32>, +ad: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  gcm_siv_open_ok(Nat.is_ge(B.length(ct), 16n), key, nonce, ad, ct)

# ===========================================================================
# AES-OCB, 128-bit tag (RFC 7253)
# ===========================================================================

# multiply a 16-byte big-endian bit string by x in the CMAC field
# (x^128 + x^7 + x^2 + x + 1): left shift, xor 0x87 on overflow
def dbl_shift.go(fuel: Nat, +i: Nat, +xs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +v = U32.and(255, U32.or(U32.shln(B.get(xs, i), 1n), U32.shrn(B.get(xs, Nat.add(i, 1n)), 7n)))
      dbl_shift.go(f, Nat.add(1n, i), xs, v <> acc)

def dbl_bytes(+xs: List<&2, U32>) -> List<&2, U32>:
  +s = dbl_shift.go(16n, 0n, xs, Nil{})
  Bool.pick(List<&2, U32>, U32.is_eq(U32.and(B.get(xs, 0n), 128), 128),
    B.set(s, 15n, U32.xor(B.get(s, 15n), 135)), s)

# L_i of OCB: L_* = E(0), L_$ = dbl(L_*), L_0 = dbl(L_$), L_i = dbl(L_{i-1})
def l_table.go(fuel: Nat, +prev: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      l_table.go(f, dbl_bytes(prev), prev <> acc)

def l_table(+ld: List<&2, U32>) -> List<&2, List<&2, U32>>:
  l_table.go(32n, dbl_bytes(ld), Nil{})

def lget(+l: List<&2, List<&2, U32>>, i: Nat) -> List<&2, U32>:
  Maybe.default(&2, List<&2, U32>, List.get(&2, List<&2, U32>, l, i), B.zeros(16n))

# number of trailing zero bits of n (fuel bounds the loop)
def ntz.go(fuel: Nat, +n: Nat, +c: Nat) -> Nat:
  match fuel:
    case 0n:
      c
    case 1n+f:
      Bool.pick(Nat, Nat.is_eq(Nat.mod(n, 2n), 0n), ntz.go(f, Nat.div(n, 2n), Nat.add(1n, c)), c)

def ntz(n: Nat) -> Nat:
  ntz.go(32n, n, 0n)

# 128 bits of xs starting at bit off (MSB-first bit numbering)
def bit_slice.go(fuel: Nat, +j: Nat, +xs: List<&2, U32>, +off: Nat, acc: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      List.reverse(&2, U32, acc)
    case 1n+f:
      +q = Nat.div(Nat.add(off, Nat.mul(8n, j)), 8n)
      +sh = Nat.mod(off, 8n)
      +v = U32.and(255, U32.or(U32.shln(B.get(xs, q), sh), U32.shrn(B.get(xs, Nat.add(q, 1n)), Nat.sub(8n, sh))))
      bit_slice.go(f, Nat.add(1n, j), xs, off, v <> acc)

# Nonce = num2str(TAGLEN mod 128, 7) || zeros(120-bitlen(N)) || 1 || N
def ocb_nonce(+n: List<&2, U32>) -> List<&2, U32>:
  B.append(B.append(B.zeros(Nat.sub(15n, B.length(n))), [1]), n)

# Offset_0 = Stretch[1+bottom .. 128+bottom]
def ocb_offset0(+k: List<&2, U32>, +n: List<&2, U32>) -> List<&2, U32>:
  +nonce = ocb_nonce(n)
  +bottom = U32.and(B.get(nonce, 15n), 63)
  +ktop = aes_enc(k, B.set(nonce, 15n, U32.and(B.get(nonce, 15n), 192)))
  +stretch = B.append(ktop, B.xor(B.take(ktop, 8n), B.slice(ktop, 1n, 8n)))
  bit_slice.go(16n, 0n, stretch, U32.to_nat(bottom), Nil{})

def ocb_hash_tail(+k: List<&2, U32>, +a: List<&2, U32>, +off: List<&2, U32>, +sum: List<&2, U32>, +ls: List<&2, U32>) -> List<&2, U32>:
  match a:
    case Nil{}:
      sum
    case _:
      +offs = B.xor(off, ls)
      +padded = B.append(a, B.append([128], B.zeros(Nat.sub(15n, B.length(a)))))
      B.xor(sum, aes_enc(k, B.xor(padded, offs)))

def ocb_hash.go(fuel: Nat, +i: Nat, +k: List<&2, U32>, +a: List<&2, U32>, +off: List<&2, U32>, +sum: List<&2, U32>, +lt: List<&2, List<&2, U32>>, +ls: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      ocb_hash_tail(k, a, off, sum, ls)
    case 1n+f:
      +off2 = B.xor(off, lget(lt, ntz(i)))
      +sum2 = B.xor(sum, aes_enc(k, B.xor(B.take(a, 16n), off2)))
      ocb_hash.go(f, Nat.add(1n, i), k, B.drop(a, 16n), off2, sum2, lt, ls)

def ocb_hash(+k: List<&2, U32>, +a: List<&2, U32>, +ls: List<&2, U32>, +lt: List<&2, List<&2, U32>>) -> List<&2, U32>:
  ocb_hash.go(Nat.div(B.length(a), 16n), 1n, k, a, B.zeros(16n), B.zeros(16n), lt, ls)

# raw tag = E(Checksum xor Offset xor L_$) xor HASH(K, A)
def ocb_tag(+k: List<&2, U32>, +chk: List<&2, U32>, +off: List<&2, U32>, +ls: List<&2, U32>, +ld: List<&2, U32>, +lt: List<&2, List<&2, U32>>, +a: List<&2, U32>) -> List<&2, U32>:
  B.xor(aes_enc(k, B.xor(B.xor(chk, off), ld)), ocb_hash(k, a, ls, lt))

# the running (ciphertext, checksum, offset) of the whole plaintext blocks
type OcbState is Data:
  OcbState{out: List<&2, U32>, chk: List<&2, U32>, off: List<&2, U32>}

def ocb_out(s: OcbState) -> List<&2, U32>:
  match s:
    case OcbState{out, _, _}:
      out

def ocb_chk(s: OcbState) -> List<&2, U32>:
  match s:
    case OcbState{_, chk, _}:
      chk

def ocb_off(s: OcbState) -> List<&2, U32>:
  match s:
    case OcbState{_, _, off}:
      off

def ocb_enc.go(fuel: Nat, +i: Nat, +k: List<&2, U32>, +p: List<&2, U32>, +off: List<&2, U32>, +chk: List<&2, U32>, +lt: List<&2, List<&2, U32>>, out: List<&2, U32>) -> OcbState:
  match fuel:
    case 0n:
      OcbState{out, chk, off}
    case 1n+f:
      +off2 = B.xor(off, lget(lt, ntz(i)))
      +pi = B.take(p, 16n)
      +ci = B.xor(off2, aes_enc(k, B.xor(pi, off2)))
      ocb_enc.go(f, Nat.add(1n, i), k, B.drop(p, 16n), off2, B.xor(chk, pi), lt, B.append(out, ci))

def ocb_dec.go(fuel: Nat, +i: Nat, +k: List<&2, U32>, +c: List<&2, U32>, +off: List<&2, U32>, +chk: List<&2, U32>, +lt: List<&2, List<&2, U32>>, out: List<&2, U32>) -> OcbState:
  match fuel:
    case 0n:
      OcbState{out, chk, off}
    case 1n+f:
      +off2 = B.xor(off, lget(lt, ntz(i)))
      +ci = B.take(c, 16n)
      +pi = B.xor(off2, aes_dec(k, B.xor(ci, off2)))
      ocb_dec.go(f, Nat.add(1n, i), k, B.drop(c, 16n), off2, B.xor(chk, pi), lt, B.append(out, pi))

# the final partial block and the tag, encryption
def ocb_seal_final(+rest: List<&2, U32>, +k: List<&2, U32>, +off: List<&2, U32>, +chk: List<&2, U32>, +lt: List<&2, List<&2, U32>>, +ls: List<&2, U32>, +ld: List<&2, U32>, +a: List<&2, U32>, +out: List<&2, U32>) -> List<&2, U32>:
  match rest:
    case Nil{}:
      B.append(out, ocb_tag(k, chk, off, ls, ld, lt, a))
    case _:
      +offs = B.xor(off, ls)
      +pad = aes_enc(k, offs)
      +ct = B.xor(rest, pad)
      +chk2 = B.xor(chk, B.append(rest, B.append([128], B.zeros(Nat.sub(15n, B.length(rest))))))
      B.append(B.append(out, ct), ocb_tag(k, chk2, offs, ls, ld, lt, a))

# the final partial block and the tag, decryption: Maybe
def ocb_open_final(+rest: List<&2, U32>, +k: List<&2, U32>, +off: List<&2, U32>, +chk: List<&2, U32>, +lt: List<&2, List<&2, U32>>, +ls: List<&2, U32>, +ld: List<&2, U32>, +a: List<&2, U32>, +out: List<&2, U32>, +tag: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match rest:
    case Nil{}:
      Bool.pick(Maybe<&2, List<&2, U32>>, B.eq(ocb_tag(k, chk, off, ls, ld, lt, a), tag), Some{out}, None{})
    case _:
      +offs = B.xor(off, ls)
      +pad = aes_enc(k, offs)
      +pt = B.xor(rest, pad)
      +chk2 = B.xor(chk, B.append(pt, B.append([128], B.zeros(Nat.sub(15n, B.length(pt))))))
      Bool.pick(Maybe<&2, List<&2, U32>>, B.eq(ocb_tag(k, chk2, offs, ls, ld, lt, a), tag), Some{B.append(out, pt)}, None{})

def aes_ocb_seal(+key: List<&2, U32>, +nonce: List<&2, U32>, +a: List<&2, U32>, +p: List<&2, U32>) -> List<&2, U32>:
  +ls = aes_enc(key, B.zeros(16n))
  +ld = dbl_bytes(ls)
  +lt = l_table(ld)
  +off0 = ocb_offset0(key, nonce)
  +st = ocb_enc.go(Nat.div(B.length(p), 16n), 1n, key, p, off0, B.zeros(16n), lt, Nil{})
  ocb_seal_final(B.drop(p, Nat.mul(16n, Nat.div(B.length(p), 16n))),
    key, ocb_off(st), ocb_chk(st), lt, ls, ld, a, ocb_out(st))

def ocb_open_ok(ok: Bool, +key: List<&2, U32>, +nonce: List<&2, U32>, +a: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      +n = B.length(ct)
      +body = B.take(ct, Nat.sub(n, 16n))
      +tag = B.drop(ct, Nat.sub(n, 16n))
      +ls = aes_enc(key, B.zeros(16n))
      +ld = dbl_bytes(ls)
      +lt = l_table(ld)
      +off0 = ocb_offset0(key, nonce)
      +st = ocb_dec.go(Nat.div(B.length(body), 16n), 1n, key, body, off0, B.zeros(16n), lt, Nil{})
      ocb_open_final(B.drop(body, Nat.mul(16n, Nat.div(B.length(body), 16n))),
        key, ocb_off(st), ocb_chk(st), lt, ls, ld, a, ocb_out(st), tag)
    case False{}:
      None{}

def aes_ocb_open(+key: List<&2, U32>, +nonce: List<&2, U32>, +a: List<&2, U32>, +ct: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  ocb_open_ok(Nat.is_ge(B.length(ct), 16n), key, nonce, a, ct)

# ===========================================================================
# AES-SIV (RFC 5297)
# ===========================================================================

# CMAC (NIST SP 800-38B) with the AES block cipher
def cbc.go(fuel: Nat, +key: List<&2, U32>, +state: List<&2, U32>, +x: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      state
    case 1n+f:
      cbc.go(f, key, aes_enc(key, B.xor(state, B.take(x, 16n))), B.drop(x, 16n))

def cmac_pick(z: Bool, +n: Nat, +key: List<&2, U32>, +msg: List<&2, U32>, +k1: List<&2, U32>, +k2: List<&2, U32>) -> List<&2, U32>:
  match z:
    case True{}:
      +body = B.take(msg, Nat.sub(n, 16n))
      +last = B.drop(msg, Nat.sub(n, 16n))
      +x = cbc.go(Nat.sub(Nat.div(n, 16n), 1n), key, B.zeros(16n), body)
      aes_enc(key, B.xor(B.xor(x, last), k1))
    case False{}:
      +body = B.take(msg, Nat.mul(16n, Nat.div(n, 16n)))
      +tail = B.drop(msg, Nat.mul(16n, Nat.div(n, 16n)))
      +last = B.append(tail, B.append([128], B.zeros(Nat.sub(15n, B.length(tail)))))
      +x = cbc.go(Nat.div(n, 16n), key, B.zeros(16n), body)
      aes_enc(key, B.xor(B.xor(x, last), k2))

def cmac_nonempty(+n: Nat, +key: List<&2, U32>, +msg: List<&2, U32>, +k1: List<&2, U32>, +k2: List<&2, U32>) -> List<&2, U32>:
  cmac_pick(Nat.is_eq(Nat.mod(n, 16n), 0n), n, key, msg, k1, k2)

def cmac_tail(n: Nat, +key: List<&2, U32>, +msg: List<&2, U32>, +k1: List<&2, U32>, +k2: List<&2, U32>) -> List<&2, U32>:
  match n:
    case 0n:
      aes_enc(key, B.xor(B.append([128], B.zeros(15n)), k2))
    case _:
      cmac_nonempty(n, key, msg, k1, k2)

def cmac(+key: List<&2, U32>, +msg: List<&2, U32>) -> List<&2, U32>:
  +l = aes_enc(key, B.zeros(16n))
  +k1 = dbl_bytes(l)
  +k2 = dbl_bytes(k1)
  cmac_tail(B.length(msg), key, msg, k1, k2)

# S2V: the last string gets the special final treatment
def s2v_final(long: Bool, +key: List<&2, U32>, +sn: List<&2, U32>, +d: List<&2, U32>) -> List<&2, U32>:
  match long:
    case True{}:
      +n = B.length(sn)
      cmac(key, B.append(B.take(sn, Nat.sub(n, 16n)), B.xor(B.drop(sn, Nat.sub(n, 16n)), d)))
    case False{}:
      cmac(key, B.xor(dbl_bytes(d), B.append(sn, B.append([128], B.zeros(Nat.sub(15n, B.length(sn)))))))

def s2v_go(+key: List<&2, U32>, +x: List<&2, List<&2, U32>>, +d: List<&2, U32>) -> List<&2, U32>:
  match x:
    case Nil{}:
      d
    case sn <> Nil{}:
      s2v_final(Nat.is_ge(B.length(sn), 16n), key, sn, d)
    case s <> rest:
      s2v_go(key, rest, B.xor(dbl_bytes(d), cmac(key, s)))

def s2v(+key: List<&2, U32>, +strings: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match strings:
    case Nil{}:
      cmac(key, B.append(B.zeros(15n), [1]))
    case _:
      s2v_go(key, strings, cmac(key, B.zeros(16n)))

# CTR over the masked synthetic IV; the low 32 bits count, big-endian
def siv_ctr.go(fuel: Nat, +i: Nat, +k: List<&2, U32>, +q: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      Nil{}
    case 1n+f:
      +ctr = B.append(B.take(q, 12n), B.u32_be(U32.add(B.u32be_at(q, 12n), U32.from_nat(i))))
      +ks = aes_enc(k, ctr)
      B.append(B.xor(B.take(data, 16n), ks), siv_ctr.go(f, Nat.add(1n, i), k, q, B.drop(data, 16n)))

def siv_ctr(+k: List<&2, U32>, +q: List<&2, U32>, +data: List<&2, U32>) -> List<&2, U32>:
  siv_ctr.go(Nat.div(Nat.add(B.length(data), 15n), 16n), 0n, k, q, data)

# V with the 31st and 63rd bits (from the right) cleared
def siv_mask(+v: List<&2, U32>) -> List<&2, U32>:
  +b8 = B.set(v, 8n, U32.and(B.get(v, 8n), 127))
  B.set(b8, 12n, U32.and(B.get(b8, 12n), 127))

def aes_siv_seal(+key: List<&2, U32>, ads: List<&2, List<&2, U32>>, +pt: List<&2, U32>) -> List<&2, U32>:
  +h = Nat.div(B.length(key), 2n)
  +k1 = B.take(key, h)
  +k2 = B.drop(key, h)
  +v = s2v(k1, List.append(&2, List<&2, U32>, ads, [pt]))
  B.append(v, siv_ctr(k2, siv_mask(v), pt))

def siv_open_ok(ok: Bool, +key: List<&2, U32>, ads: List<&2, List<&2, U32>>, +z: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  match ok:
    case True{}:
      +v = B.take(z, 16n)
      +c = B.drop(z, 16n)
      +h = Nat.div(B.length(key), 2n)
      +k1 = B.take(key, h)
      +k2 = B.drop(key, h)
      +p = siv_ctr(k2, siv_mask(v), c)
      Bool.pick(Maybe<&2, List<&2, U32>>,
        B.eq(s2v(k1, List.append(&2, List<&2, U32>, ads, [p])), v), Some{p}, None{})
    case False{}:
      None{}

def aes_siv_open(+key: List<&2, U32>, ads: List<&2, List<&2, U32>>, +z: List<&2, U32>) -> Maybe<&2, List<&2, U32>>:
  siv_open_ok(Nat.is_ge(B.length(z), 16n), key, ads, z)
