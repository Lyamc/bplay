# SHA-256's compression function: FIPS 180-4 §4.1.2 (the functions),
# §4.2.2 (the constants), §5.3.3 (the initial value), §6.2.2 (one block).
#
# A block is 16 big-endian words; the message schedule is kept as a sliding
# window of 16 words passed as parameters, so a round allocates nothing:
# round t reads W_t = w0 and computes W_{t+16} = σ1(w14) + w9 + σ0(w1) + w0
# (§6.2.2 step 1), which the window shifts in. The 64 round constants are
# a list the rounds walk, which is also what bounds the recursion.
#
# Every function is written with its constant operand first where Base's
# definitions match their first argument (AGENTS.md "U32 facts").
#
# Written out by a script (TLS-5, not kept): the constants are the
# standard's fractional parts of the primes' roots, computed exactly by
# integer roots and checked against its first and last; edit by hand.
# The vectors in tests/ and LAWS.bend's abc laws hold every line.
import Base
import ../bytes/bytes.bend as Bytes

# H0..H7: the chaining value, eight 32-bit words
type Chain32 is Data:
  C32{a: U32, b: U32, c: U32, d: U32, e: U32, f: U32, g: U32, h: U32}

# §5.3.3: the initial hash value H(0)
def iv() -> Chain32:
  C32{1779033703, 3144134277, 1013904242, 2773480762, 1359893119, 2600822924, 528734635, 1541459225}

# §4.2.2: K0..K63
def k() -> List<&2, U32>:
  [
    1116352408, 1899447441, 3049323471, 3921009573, 961987163, 1508970993,
    2453635748, 2870763221, 3624381080, 310598401, 607225278, 1426881987,
    1925078388, 2162078206, 2614888103, 3248222580, 3835390401, 4022224774,
    264347078, 604807628, 770255983, 1249150122, 1555081692, 1996064986,
    2554220882, 2821834349, 2952996808, 3210313671, 3336571891, 3584528711,
    113926993, 338241895, 666307205, 773529912, 1294757372, 1396182291,
    1695183700, 1986661051, 2177026350, 2456956037, 2730485921, 2820302411,
    3259730800, 3345764771, 3516065817, 3600352804, 4094571909, 275423344,
    430227734, 506948616, 659060556, 883997877, 958139571, 1322822218,
    1537002063, 1747873779, 1955562222, 2024104815, 2227730452, 2361852424,
    2428436474, 2756734187, 3204031479, 3329325298
  ]

# §4.1.2 (4.4)–(4.7)
def bsig0(+x: U32) -> U32:
  U32.xor(U32.xor(U32.or(U32.shrn(x, 2n), U32.shln(x, 30n)), U32.or(U32.shrn(x, 13n), U32.shln(x, 19n))), U32.or(U32.shrn(x, 22n), U32.shln(x, 10n)))

def bsig1(+x: U32) -> U32:
  U32.xor(U32.xor(U32.or(U32.shrn(x, 6n), U32.shln(x, 26n)), U32.or(U32.shrn(x, 11n), U32.shln(x, 21n))), U32.or(U32.shrn(x, 25n), U32.shln(x, 7n)))

def ssig0(+x: U32) -> U32:
  U32.xor(U32.xor(U32.or(U32.shrn(x, 7n), U32.shln(x, 25n)), U32.or(U32.shrn(x, 18n), U32.shln(x, 14n))), U32.shrn(x, 3n))

def ssig1(+x: U32) -> U32:
  U32.xor(U32.xor(U32.or(U32.shrn(x, 17n), U32.shln(x, 15n)), U32.or(U32.shrn(x, 19n), U32.shln(x, 13n))), U32.shrn(x, 10n))

# §4.1.2 (4.2) Ch and (4.3) Maj
def ch(+x: U32, y: U32, z: U32) -> U32:
  U32.xor(U32.and(x, y), U32.and(U32.not(x), z))

def maj(+x: U32, +y: U32, +z: U32) -> U32:
  U32.xor(U32.xor(U32.and(x, y), U32.and(x, z)), U32.and(y, z))

# §6.2.2 steps 3 and the schedule, one round per constant
def rounds(ks: List<&2, U32>, +a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, +h: U32, +w0: U32, +w1: U32, +w2: U32, +w3: U32, +w4: U32, +w5: U32, +w6: U32, +w7: U32, +w8: U32, +w9: U32, +w10: U32, +w11: U32, +w12: U32, +w13: U32, +w14: U32, +w15: U32) -> Chain32:
  match ks:
    case Nil{}:
      C32{a, b, c, d, e, f, g, h}
    case kt <> ks2:
      +t1 = U32.add(U32.add(U32.add(U32.add(h, bsig1(e)), ch(e, f, g)), kt), w0)
      +t2 = U32.add(bsig0(a), maj(a, b, c))
      rounds(ks2, U32.add(t1, t2), a, b, c, U32.add(d, t1), e, f, g, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, w11, w12, w13, w14, w15, U32.add(U32.add(U32.add(ssig1(w14), w9), ssig0(w1)), w0))

# §6.2.2 steps 2 and 3 for one block, unrolled (gen/rounds.py): the same
# arithmetic as rounds(k(), …), round by round, the constants as literals
def compress(+a: U32, +b: U32, +c: U32, +d: U32, +e: U32, +f: U32, +g: U32, +h: U32, +w0: U32, +w1: U32, +w2: U32, +w3: U32, +w4: U32, +w5: U32, +w6: U32, +w7: U32, +w8: U32, +w9: U32, +w10: U32, +w11: U32, +w12: U32, +w13: U32, +w14: U32, +w15: U32) -> Chain32:
  +t1_0 = U32.add(U32.add(U32.add(U32.add(h, bsig1(e)), ch(e, f, g)), 1116352408), w0)
  +t2_0 = U32.add(bsig0(a), maj(a, b, c))
  +a1 = U32.add(t1_0, t2_0)
  +e1 = U32.add(d, t1_0)
  +t1_1 = U32.add(U32.add(U32.add(U32.add(g, bsig1(e1)), ch(e1, e, f)), 1899447441), w1)
  +t2_1 = U32.add(bsig0(a1), maj(a1, a, b))
  +a2 = U32.add(t1_1, t2_1)
  +e2 = U32.add(c, t1_1)
  +t1_2 = U32.add(U32.add(U32.add(U32.add(f, bsig1(e2)), ch(e2, e1, e)), 3049323471), w2)
  +t2_2 = U32.add(bsig0(a2), maj(a2, a1, a))
  +a3 = U32.add(t1_2, t2_2)
  +e3 = U32.add(b, t1_2)
  +t1_3 = U32.add(U32.add(U32.add(U32.add(e, bsig1(e3)), ch(e3, e2, e1)), 3921009573), w3)
  +t2_3 = U32.add(bsig0(a3), maj(a3, a2, a1))
  +a4 = U32.add(t1_3, t2_3)
  +e4 = U32.add(a, t1_3)
  +t1_4 = U32.add(U32.add(U32.add(U32.add(e1, bsig1(e4)), ch(e4, e3, e2)), 961987163), w4)
  +t2_4 = U32.add(bsig0(a4), maj(a4, a3, a2))
  +a5 = U32.add(t1_4, t2_4)
  +e5 = U32.add(a1, t1_4)
  +t1_5 = U32.add(U32.add(U32.add(U32.add(e2, bsig1(e5)), ch(e5, e4, e3)), 1508970993), w5)
  +t2_5 = U32.add(bsig0(a5), maj(a5, a4, a3))
  +a6 = U32.add(t1_5, t2_5)
  +e6 = U32.add(a2, t1_5)
  +t1_6 = U32.add(U32.add(U32.add(U32.add(e3, bsig1(e6)), ch(e6, e5, e4)), 2453635748), w6)
  +t2_6 = U32.add(bsig0(a6), maj(a6, a5, a4))
  +a7 = U32.add(t1_6, t2_6)
  +e7 = U32.add(a3, t1_6)
  +t1_7 = U32.add(U32.add(U32.add(U32.add(e4, bsig1(e7)), ch(e7, e6, e5)), 2870763221), w7)
  +t2_7 = U32.add(bsig0(a7), maj(a7, a6, a5))
  +a8 = U32.add(t1_7, t2_7)
  +e8 = U32.add(a4, t1_7)
  +t1_8 = U32.add(U32.add(U32.add(U32.add(e5, bsig1(e8)), ch(e8, e7, e6)), 3624381080), w8)
  +t2_8 = U32.add(bsig0(a8), maj(a8, a7, a6))
  +a9 = U32.add(t1_8, t2_8)
  +e9 = U32.add(a5, t1_8)
  +t1_9 = U32.add(U32.add(U32.add(U32.add(e6, bsig1(e9)), ch(e9, e8, e7)), 310598401), w9)
  +t2_9 = U32.add(bsig0(a9), maj(a9, a8, a7))
  +a10 = U32.add(t1_9, t2_9)
  +e10 = U32.add(a6, t1_9)
  +t1_10 = U32.add(U32.add(U32.add(U32.add(e7, bsig1(e10)), ch(e10, e9, e8)), 607225278), w10)
  +t2_10 = U32.add(bsig0(a10), maj(a10, a9, a8))
  +a11 = U32.add(t1_10, t2_10)
  +e11 = U32.add(a7, t1_10)
  +t1_11 = U32.add(U32.add(U32.add(U32.add(e8, bsig1(e11)), ch(e11, e10, e9)), 1426881987), w11)
  +t2_11 = U32.add(bsig0(a11), maj(a11, a10, a9))
  +a12 = U32.add(t1_11, t2_11)
  +e12 = U32.add(a8, t1_11)
  +t1_12 = U32.add(U32.add(U32.add(U32.add(e9, bsig1(e12)), ch(e12, e11, e10)), 1925078388), w12)
  +t2_12 = U32.add(bsig0(a12), maj(a12, a11, a10))
  +a13 = U32.add(t1_12, t2_12)
  +e13 = U32.add(a9, t1_12)
  +t1_13 = U32.add(U32.add(U32.add(U32.add(e10, bsig1(e13)), ch(e13, e12, e11)), 2162078206), w13)
  +t2_13 = U32.add(bsig0(a13), maj(a13, a12, a11))
  +a14 = U32.add(t1_13, t2_13)
  +e14 = U32.add(a10, t1_13)
  +t1_14 = U32.add(U32.add(U32.add(U32.add(e11, bsig1(e14)), ch(e14, e13, e12)), 2614888103), w14)
  +t2_14 = U32.add(bsig0(a14), maj(a14, a13, a12))
  +a15 = U32.add(t1_14, t2_14)
  +e15 = U32.add(a11, t1_14)
  +t1_15 = U32.add(U32.add(U32.add(U32.add(e12, bsig1(e15)), ch(e15, e14, e13)), 3248222580), w15)
  +t2_15 = U32.add(bsig0(a15), maj(a15, a14, a13))
  +a16 = U32.add(t1_15, t2_15)
  +e16 = U32.add(a12, t1_15)
  +w16 = U32.add(U32.add(U32.add(ssig1(w14), w9), ssig0(w1)), w0)
  +t1_16 = U32.add(U32.add(U32.add(U32.add(e13, bsig1(e16)), ch(e16, e15, e14)), 3835390401), w16)
  +t2_16 = U32.add(bsig0(a16), maj(a16, a15, a14))
  +a17 = U32.add(t1_16, t2_16)
  +e17 = U32.add(a13, t1_16)
  +w17 = U32.add(U32.add(U32.add(ssig1(w15), w10), ssig0(w2)), w1)
  +t1_17 = U32.add(U32.add(U32.add(U32.add(e14, bsig1(e17)), ch(e17, e16, e15)), 4022224774), w17)
  +t2_17 = U32.add(bsig0(a17), maj(a17, a16, a15))
  +a18 = U32.add(t1_17, t2_17)
  +e18 = U32.add(a14, t1_17)
  +w18 = U32.add(U32.add(U32.add(ssig1(w16), w11), ssig0(w3)), w2)
  +t1_18 = U32.add(U32.add(U32.add(U32.add(e15, bsig1(e18)), ch(e18, e17, e16)), 264347078), w18)
  +t2_18 = U32.add(bsig0(a18), maj(a18, a17, a16))
  +a19 = U32.add(t1_18, t2_18)
  +e19 = U32.add(a15, t1_18)
  +w19 = U32.add(U32.add(U32.add(ssig1(w17), w12), ssig0(w4)), w3)
  +t1_19 = U32.add(U32.add(U32.add(U32.add(e16, bsig1(e19)), ch(e19, e18, e17)), 604807628), w19)
  +t2_19 = U32.add(bsig0(a19), maj(a19, a18, a17))
  +a20 = U32.add(t1_19, t2_19)
  +e20 = U32.add(a16, t1_19)
  +w20 = U32.add(U32.add(U32.add(ssig1(w18), w13), ssig0(w5)), w4)
  +t1_20 = U32.add(U32.add(U32.add(U32.add(e17, bsig1(e20)), ch(e20, e19, e18)), 770255983), w20)
  +t2_20 = U32.add(bsig0(a20), maj(a20, a19, a18))
  +a21 = U32.add(t1_20, t2_20)
  +e21 = U32.add(a17, t1_20)
  +w21 = U32.add(U32.add(U32.add(ssig1(w19), w14), ssig0(w6)), w5)
  +t1_21 = U32.add(U32.add(U32.add(U32.add(e18, bsig1(e21)), ch(e21, e20, e19)), 1249150122), w21)
  +t2_21 = U32.add(bsig0(a21), maj(a21, a20, a19))
  +a22 = U32.add(t1_21, t2_21)
  +e22 = U32.add(a18, t1_21)
  +w22 = U32.add(U32.add(U32.add(ssig1(w20), w15), ssig0(w7)), w6)
  +t1_22 = U32.add(U32.add(U32.add(U32.add(e19, bsig1(e22)), ch(e22, e21, e20)), 1555081692), w22)
  +t2_22 = U32.add(bsig0(a22), maj(a22, a21, a20))
  +a23 = U32.add(t1_22, t2_22)
  +e23 = U32.add(a19, t1_22)
  +w23 = U32.add(U32.add(U32.add(ssig1(w21), w16), ssig0(w8)), w7)
  +t1_23 = U32.add(U32.add(U32.add(U32.add(e20, bsig1(e23)), ch(e23, e22, e21)), 1996064986), w23)
  +t2_23 = U32.add(bsig0(a23), maj(a23, a22, a21))
  +a24 = U32.add(t1_23, t2_23)
  +e24 = U32.add(a20, t1_23)
  +w24 = U32.add(U32.add(U32.add(ssig1(w22), w17), ssig0(w9)), w8)
  +t1_24 = U32.add(U32.add(U32.add(U32.add(e21, bsig1(e24)), ch(e24, e23, e22)), 2554220882), w24)
  +t2_24 = U32.add(bsig0(a24), maj(a24, a23, a22))
  +a25 = U32.add(t1_24, t2_24)
  +e25 = U32.add(a21, t1_24)
  +w25 = U32.add(U32.add(U32.add(ssig1(w23), w18), ssig0(w10)), w9)
  +t1_25 = U32.add(U32.add(U32.add(U32.add(e22, bsig1(e25)), ch(e25, e24, e23)), 2821834349), w25)
  +t2_25 = U32.add(bsig0(a25), maj(a25, a24, a23))
  +a26 = U32.add(t1_25, t2_25)
  +e26 = U32.add(a22, t1_25)
  +w26 = U32.add(U32.add(U32.add(ssig1(w24), w19), ssig0(w11)), w10)
  +t1_26 = U32.add(U32.add(U32.add(U32.add(e23, bsig1(e26)), ch(e26, e25, e24)), 2952996808), w26)
  +t2_26 = U32.add(bsig0(a26), maj(a26, a25, a24))
  +a27 = U32.add(t1_26, t2_26)
  +e27 = U32.add(a23, t1_26)
  +w27 = U32.add(U32.add(U32.add(ssig1(w25), w20), ssig0(w12)), w11)
  +t1_27 = U32.add(U32.add(U32.add(U32.add(e24, bsig1(e27)), ch(e27, e26, e25)), 3210313671), w27)
  +t2_27 = U32.add(bsig0(a27), maj(a27, a26, a25))
  +a28 = U32.add(t1_27, t2_27)
  +e28 = U32.add(a24, t1_27)
  +w28 = U32.add(U32.add(U32.add(ssig1(w26), w21), ssig0(w13)), w12)
  +t1_28 = U32.add(U32.add(U32.add(U32.add(e25, bsig1(e28)), ch(e28, e27, e26)), 3336571891), w28)
  +t2_28 = U32.add(bsig0(a28), maj(a28, a27, a26))
  +a29 = U32.add(t1_28, t2_28)
  +e29 = U32.add(a25, t1_28)
  +w29 = U32.add(U32.add(U32.add(ssig1(w27), w22), ssig0(w14)), w13)
  +t1_29 = U32.add(U32.add(U32.add(U32.add(e26, bsig1(e29)), ch(e29, e28, e27)), 3584528711), w29)
  +t2_29 = U32.add(bsig0(a29), maj(a29, a28, a27))
  +a30 = U32.add(t1_29, t2_29)
  +e30 = U32.add(a26, t1_29)
  +w30 = U32.add(U32.add(U32.add(ssig1(w28), w23), ssig0(w15)), w14)
  +t1_30 = U32.add(U32.add(U32.add(U32.add(e27, bsig1(e30)), ch(e30, e29, e28)), 113926993), w30)
  +t2_30 = U32.add(bsig0(a30), maj(a30, a29, a28))
  +a31 = U32.add(t1_30, t2_30)
  +e31 = U32.add(a27, t1_30)
  +w31 = U32.add(U32.add(U32.add(ssig1(w29), w24), ssig0(w16)), w15)
  +t1_31 = U32.add(U32.add(U32.add(U32.add(e28, bsig1(e31)), ch(e31, e30, e29)), 338241895), w31)
  +t2_31 = U32.add(bsig0(a31), maj(a31, a30, a29))
  +a32 = U32.add(t1_31, t2_31)
  +e32 = U32.add(a28, t1_31)
  +w32 = U32.add(U32.add(U32.add(ssig1(w30), w25), ssig0(w17)), w16)
  +t1_32 = U32.add(U32.add(U32.add(U32.add(e29, bsig1(e32)), ch(e32, e31, e30)), 666307205), w32)
  +t2_32 = U32.add(bsig0(a32), maj(a32, a31, a30))
  +a33 = U32.add(t1_32, t2_32)
  +e33 = U32.add(a29, t1_32)
  +w33 = U32.add(U32.add(U32.add(ssig1(w31), w26), ssig0(w18)), w17)
  +t1_33 = U32.add(U32.add(U32.add(U32.add(e30, bsig1(e33)), ch(e33, e32, e31)), 773529912), w33)
  +t2_33 = U32.add(bsig0(a33), maj(a33, a32, a31))
  +a34 = U32.add(t1_33, t2_33)
  +e34 = U32.add(a30, t1_33)
  +w34 = U32.add(U32.add(U32.add(ssig1(w32), w27), ssig0(w19)), w18)
  +t1_34 = U32.add(U32.add(U32.add(U32.add(e31, bsig1(e34)), ch(e34, e33, e32)), 1294757372), w34)
  +t2_34 = U32.add(bsig0(a34), maj(a34, a33, a32))
  +a35 = U32.add(t1_34, t2_34)
  +e35 = U32.add(a31, t1_34)
  +w35 = U32.add(U32.add(U32.add(ssig1(w33), w28), ssig0(w20)), w19)
  +t1_35 = U32.add(U32.add(U32.add(U32.add(e32, bsig1(e35)), ch(e35, e34, e33)), 1396182291), w35)
  +t2_35 = U32.add(bsig0(a35), maj(a35, a34, a33))
  +a36 = U32.add(t1_35, t2_35)
  +e36 = U32.add(a32, t1_35)
  +w36 = U32.add(U32.add(U32.add(ssig1(w34), w29), ssig0(w21)), w20)
  +t1_36 = U32.add(U32.add(U32.add(U32.add(e33, bsig1(e36)), ch(e36, e35, e34)), 1695183700), w36)
  +t2_36 = U32.add(bsig0(a36), maj(a36, a35, a34))
  +a37 = U32.add(t1_36, t2_36)
  +e37 = U32.add(a33, t1_36)
  +w37 = U32.add(U32.add(U32.add(ssig1(w35), w30), ssig0(w22)), w21)
  +t1_37 = U32.add(U32.add(U32.add(U32.add(e34, bsig1(e37)), ch(e37, e36, e35)), 1986661051), w37)
  +t2_37 = U32.add(bsig0(a37), maj(a37, a36, a35))
  +a38 = U32.add(t1_37, t2_37)
  +e38 = U32.add(a34, t1_37)
  +w38 = U32.add(U32.add(U32.add(ssig1(w36), w31), ssig0(w23)), w22)
  +t1_38 = U32.add(U32.add(U32.add(U32.add(e35, bsig1(e38)), ch(e38, e37, e36)), 2177026350), w38)
  +t2_38 = U32.add(bsig0(a38), maj(a38, a37, a36))
  +a39 = U32.add(t1_38, t2_38)
  +e39 = U32.add(a35, t1_38)
  +w39 = U32.add(U32.add(U32.add(ssig1(w37), w32), ssig0(w24)), w23)
  +t1_39 = U32.add(U32.add(U32.add(U32.add(e36, bsig1(e39)), ch(e39, e38, e37)), 2456956037), w39)
  +t2_39 = U32.add(bsig0(a39), maj(a39, a38, a37))
  +a40 = U32.add(t1_39, t2_39)
  +e40 = U32.add(a36, t1_39)
  +w40 = U32.add(U32.add(U32.add(ssig1(w38), w33), ssig0(w25)), w24)
  +t1_40 = U32.add(U32.add(U32.add(U32.add(e37, bsig1(e40)), ch(e40, e39, e38)), 2730485921), w40)
  +t2_40 = U32.add(bsig0(a40), maj(a40, a39, a38))
  +a41 = U32.add(t1_40, t2_40)
  +e41 = U32.add(a37, t1_40)
  +w41 = U32.add(U32.add(U32.add(ssig1(w39), w34), ssig0(w26)), w25)
  +t1_41 = U32.add(U32.add(U32.add(U32.add(e38, bsig1(e41)), ch(e41, e40, e39)), 2820302411), w41)
  +t2_41 = U32.add(bsig0(a41), maj(a41, a40, a39))
  +a42 = U32.add(t1_41, t2_41)
  +e42 = U32.add(a38, t1_41)
  +w42 = U32.add(U32.add(U32.add(ssig1(w40), w35), ssig0(w27)), w26)
  +t1_42 = U32.add(U32.add(U32.add(U32.add(e39, bsig1(e42)), ch(e42, e41, e40)), 3259730800), w42)
  +t2_42 = U32.add(bsig0(a42), maj(a42, a41, a40))
  +a43 = U32.add(t1_42, t2_42)
  +e43 = U32.add(a39, t1_42)
  +w43 = U32.add(U32.add(U32.add(ssig1(w41), w36), ssig0(w28)), w27)
  +t1_43 = U32.add(U32.add(U32.add(U32.add(e40, bsig1(e43)), ch(e43, e42, e41)), 3345764771), w43)
  +t2_43 = U32.add(bsig0(a43), maj(a43, a42, a41))
  +a44 = U32.add(t1_43, t2_43)
  +e44 = U32.add(a40, t1_43)
  +w44 = U32.add(U32.add(U32.add(ssig1(w42), w37), ssig0(w29)), w28)
  +t1_44 = U32.add(U32.add(U32.add(U32.add(e41, bsig1(e44)), ch(e44, e43, e42)), 3516065817), w44)
  +t2_44 = U32.add(bsig0(a44), maj(a44, a43, a42))
  +a45 = U32.add(t1_44, t2_44)
  +e45 = U32.add(a41, t1_44)
  +w45 = U32.add(U32.add(U32.add(ssig1(w43), w38), ssig0(w30)), w29)
  +t1_45 = U32.add(U32.add(U32.add(U32.add(e42, bsig1(e45)), ch(e45, e44, e43)), 3600352804), w45)
  +t2_45 = U32.add(bsig0(a45), maj(a45, a44, a43))
  +a46 = U32.add(t1_45, t2_45)
  +e46 = U32.add(a42, t1_45)
  +w46 = U32.add(U32.add(U32.add(ssig1(w44), w39), ssig0(w31)), w30)
  +t1_46 = U32.add(U32.add(U32.add(U32.add(e43, bsig1(e46)), ch(e46, e45, e44)), 4094571909), w46)
  +t2_46 = U32.add(bsig0(a46), maj(a46, a45, a44))
  +a47 = U32.add(t1_46, t2_46)
  +e47 = U32.add(a43, t1_46)
  +w47 = U32.add(U32.add(U32.add(ssig1(w45), w40), ssig0(w32)), w31)
  +t1_47 = U32.add(U32.add(U32.add(U32.add(e44, bsig1(e47)), ch(e47, e46, e45)), 275423344), w47)
  +t2_47 = U32.add(bsig0(a47), maj(a47, a46, a45))
  +a48 = U32.add(t1_47, t2_47)
  +e48 = U32.add(a44, t1_47)
  +w48 = U32.add(U32.add(U32.add(ssig1(w46), w41), ssig0(w33)), w32)
  +t1_48 = U32.add(U32.add(U32.add(U32.add(e45, bsig1(e48)), ch(e48, e47, e46)), 430227734), w48)
  +t2_48 = U32.add(bsig0(a48), maj(a48, a47, a46))
  +a49 = U32.add(t1_48, t2_48)
  +e49 = U32.add(a45, t1_48)
  +w49 = U32.add(U32.add(U32.add(ssig1(w47), w42), ssig0(w34)), w33)
  +t1_49 = U32.add(U32.add(U32.add(U32.add(e46, bsig1(e49)), ch(e49, e48, e47)), 506948616), w49)
  +t2_49 = U32.add(bsig0(a49), maj(a49, a48, a47))
  +a50 = U32.add(t1_49, t2_49)
  +e50 = U32.add(a46, t1_49)
  +w50 = U32.add(U32.add(U32.add(ssig1(w48), w43), ssig0(w35)), w34)
  +t1_50 = U32.add(U32.add(U32.add(U32.add(e47, bsig1(e50)), ch(e50, e49, e48)), 659060556), w50)
  +t2_50 = U32.add(bsig0(a50), maj(a50, a49, a48))
  +a51 = U32.add(t1_50, t2_50)
  +e51 = U32.add(a47, t1_50)
  +w51 = U32.add(U32.add(U32.add(ssig1(w49), w44), ssig0(w36)), w35)
  +t1_51 = U32.add(U32.add(U32.add(U32.add(e48, bsig1(e51)), ch(e51, e50, e49)), 883997877), w51)
  +t2_51 = U32.add(bsig0(a51), maj(a51, a50, a49))
  +a52 = U32.add(t1_51, t2_51)
  +e52 = U32.add(a48, t1_51)
  +w52 = U32.add(U32.add(U32.add(ssig1(w50), w45), ssig0(w37)), w36)
  +t1_52 = U32.add(U32.add(U32.add(U32.add(e49, bsig1(e52)), ch(e52, e51, e50)), 958139571), w52)
  +t2_52 = U32.add(bsig0(a52), maj(a52, a51, a50))
  +a53 = U32.add(t1_52, t2_52)
  +e53 = U32.add(a49, t1_52)
  +w53 = U32.add(U32.add(U32.add(ssig1(w51), w46), ssig0(w38)), w37)
  +t1_53 = U32.add(U32.add(U32.add(U32.add(e50, bsig1(e53)), ch(e53, e52, e51)), 1322822218), w53)
  +t2_53 = U32.add(bsig0(a53), maj(a53, a52, a51))
  +a54 = U32.add(t1_53, t2_53)
  +e54 = U32.add(a50, t1_53)
  +w54 = U32.add(U32.add(U32.add(ssig1(w52), w47), ssig0(w39)), w38)
  +t1_54 = U32.add(U32.add(U32.add(U32.add(e51, bsig1(e54)), ch(e54, e53, e52)), 1537002063), w54)
  +t2_54 = U32.add(bsig0(a54), maj(a54, a53, a52))
  +a55 = U32.add(t1_54, t2_54)
  +e55 = U32.add(a51, t1_54)
  +w55 = U32.add(U32.add(U32.add(ssig1(w53), w48), ssig0(w40)), w39)
  +t1_55 = U32.add(U32.add(U32.add(U32.add(e52, bsig1(e55)), ch(e55, e54, e53)), 1747873779), w55)
  +t2_55 = U32.add(bsig0(a55), maj(a55, a54, a53))
  +a56 = U32.add(t1_55, t2_55)
  +e56 = U32.add(a52, t1_55)
  +w56 = U32.add(U32.add(U32.add(ssig1(w54), w49), ssig0(w41)), w40)
  +t1_56 = U32.add(U32.add(U32.add(U32.add(e53, bsig1(e56)), ch(e56, e55, e54)), 1955562222), w56)
  +t2_56 = U32.add(bsig0(a56), maj(a56, a55, a54))
  +a57 = U32.add(t1_56, t2_56)
  +e57 = U32.add(a53, t1_56)
  +w57 = U32.add(U32.add(U32.add(ssig1(w55), w50), ssig0(w42)), w41)
  +t1_57 = U32.add(U32.add(U32.add(U32.add(e54, bsig1(e57)), ch(e57, e56, e55)), 2024104815), w57)
  +t2_57 = U32.add(bsig0(a57), maj(a57, a56, a55))
  +a58 = U32.add(t1_57, t2_57)
  +e58 = U32.add(a54, t1_57)
  +w58 = U32.add(U32.add(U32.add(ssig1(w56), w51), ssig0(w43)), w42)
  +t1_58 = U32.add(U32.add(U32.add(U32.add(e55, bsig1(e58)), ch(e58, e57, e56)), 2227730452), w58)
  +t2_58 = U32.add(bsig0(a58), maj(a58, a57, a56))
  +a59 = U32.add(t1_58, t2_58)
  +e59 = U32.add(a55, t1_58)
  +w59 = U32.add(U32.add(U32.add(ssig1(w57), w52), ssig0(w44)), w43)
  +t1_59 = U32.add(U32.add(U32.add(U32.add(e56, bsig1(e59)), ch(e59, e58, e57)), 2361852424), w59)
  +t2_59 = U32.add(bsig0(a59), maj(a59, a58, a57))
  +a60 = U32.add(t1_59, t2_59)
  +e60 = U32.add(a56, t1_59)
  +w60 = U32.add(U32.add(U32.add(ssig1(w58), w53), ssig0(w45)), w44)
  +t1_60 = U32.add(U32.add(U32.add(U32.add(e57, bsig1(e60)), ch(e60, e59, e58)), 2428436474), w60)
  +t2_60 = U32.add(bsig0(a60), maj(a60, a59, a58))
  +a61 = U32.add(t1_60, t2_60)
  +e61 = U32.add(a57, t1_60)
  +w61 = U32.add(U32.add(U32.add(ssig1(w59), w54), ssig0(w46)), w45)
  +t1_61 = U32.add(U32.add(U32.add(U32.add(e58, bsig1(e61)), ch(e61, e60, e59)), 2756734187), w61)
  +t2_61 = U32.add(bsig0(a61), maj(a61, a60, a59))
  +a62 = U32.add(t1_61, t2_61)
  +e62 = U32.add(a58, t1_61)
  +w62 = U32.add(U32.add(U32.add(ssig1(w60), w55), ssig0(w47)), w46)
  +t1_62 = U32.add(U32.add(U32.add(U32.add(e59, bsig1(e62)), ch(e62, e61, e60)), 3204031479), w62)
  +t2_62 = U32.add(bsig0(a62), maj(a62, a61, a60))
  +a63 = U32.add(t1_62, t2_62)
  +e63 = U32.add(a59, t1_62)
  +w63 = U32.add(U32.add(U32.add(ssig1(w61), w56), ssig0(w48)), w47)
  +t1_63 = U32.add(U32.add(U32.add(U32.add(e60, bsig1(e63)), ch(e63, e62, e61)), 3329325298), w63)
  +t2_63 = U32.add(bsig0(a63), maj(a63, a62, a61))
  +a64 = U32.add(t1_63, t2_63)
  +e64 = U32.add(a60, t1_63)
  C32{a64, a63, a62, a61, e64, e63, e62, e61}

# §6.2.2 step 4: H(i) = the rounds' result added to H(i-1)
def add(a0: U32, b0: U32, c0: U32, d0: U32, e0: U32, f0: U32, g0: U32, h0: U32, r: Chain32) -> Chain32:
  match r:
    case C32{a, b, c, d, e, f, g, h}:
      C32{U32.add(a0, a), U32.add(b0, b), U32.add(c0, c), U32.add(d0, d), U32.add(e0, e), U32.add(f0, f), U32.add(g0, g), U32.add(h0, h)}

def block.go(c: Chain32, w0: U32, w1: U32, w2: U32, w3: U32, w4: U32, w5: U32, w6: U32, w7: U32, w8: U32, w9: U32, w10: U32, w11: U32, w12: U32, w13: U32, w14: U32, w15: U32) -> Chain32:
  match c:
    case C32{+a, +b, +c, +d, +e, +f, +g, +h}:
      add(a, b, c, d, e, f, g, h, compress(a, b, c, d, e, f, g, h, w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, w11, w12, w13, w14, w15))

# one 64-byte block, given as its 16 words in reverse order (the last word
# first, as the running hash collects them); any other list leaves the
# chaining value as it is (the running hash never makes one)
def block(c: Chain32, ws: List<&2, U32>) -> Chain32:
  match ws:
    case w15 <> w14 <> w13 <> w12 <> w11 <> w10 <> w9 <> w8 <> w7 <> w6 <> w5 <> w4 <> w3 <> w2 <> w1 <> w0 <> Nil{}:
      block.go(c, w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, w11, w12, w13, w14, w15)
    case _:
      c

# the digest: H0..H7 big-endian, 32 bytes
def digest(c: Chain32) -> List<&2, U32>:
  match c:
    case C32{a, b, c, d, e, f, g, h}:
      Bytes.append(Bytes.u32_be(a), Bytes.append(Bytes.u32_be(b), Bytes.append(Bytes.u32_be(c), Bytes.append(Bytes.u32_be(d),
        Bytes.append(Bytes.u32_be(e), Bytes.append(Bytes.u32_be(f), Bytes.append(Bytes.u32_be(g), Bytes.u32_be(h))))))))
