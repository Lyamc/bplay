# Md2: MD2 (RFC 1319), one-shot over byte strings. The single MD2 of bcrypto.
# The 48-byte state and the 16-byte checksum are each walked once per round, so
# the proof terms stay shallow.
import Base
import ../bcrypto_bytes/Bytes.bend as B

def sbox() -> List<&2, U32>:
  [41, 46, 67, 201, 162, 216, 124, 1, 61, 54, 84, 161, 236, 240, 6, 19, 98, 167, 5, 243, 192, 199, 115, 140, 152, 147, 43, 217, 188, 76, 130, 202, 30, 155, 87, 60, 253, 212, 224, 22, 103, 66, 111, 24, 138, 23, 229, 18, 190, 78, 196, 214, 218, 158, 222, 73, 160, 251, 245, 142, 187, 47, 238, 122, 169, 104, 121, 145, 21, 178, 7, 63, 148, 194, 16, 137, 11, 34, 95, 33, 128, 127, 93, 154, 90, 144, 50, 39, 53, 62, 204, 231, 191, 247, 151, 3, 255, 25, 48, 179, 72, 165, 181, 209, 215, 94, 146, 42, 172, 86, 170, 198, 79, 184, 56, 210, 150, 164, 125, 182, 118, 252, 107, 226, 156, 116, 4, 241, 69, 157, 112, 89, 100, 113, 135, 32, 134, 91, 207, 101, 230, 45, 168, 2, 27, 96, 37, 173, 174, 176, 185, 246, 28, 70, 97, 105, 52, 64, 126, 15, 85, 71, 163, 35, 221, 81, 175, 58, 195, 92, 249, 206, 186, 197, 234, 38, 44, 83, 13, 110, 133, 40, 132, 9, 211, 223, 205, 244, 65, 129, 77, 82, 106, 220, 55, 200, 108, 193, 171, 250, 36, 225, 123, 8, 12, 189, 177, 74, 120, 136, 149, 139, 227, 99, 232, 109, 233, 203, 213, 254, 59, 0, 29, 57, 242, 239, 183, 14, 102, 88, 208, 228, 166, 119, 114, 248, 235, 117, 75, 10, 49, 68, 80, 180, 143, 237, 31, 26, 219, 153, 141, 51, 159, 17, 131, 20]

# Pad with k copies of k, k in 1..16.
def pad(+bs: List<&2, U32>) -> List<&2, U32>:
  +k = Nat.sub(16n, Nat.mod(B.length(bs), 16n))
  B.append(bs, List.replicate(U32, k, U32.from_nat(k)))

# Split into 16-byte blocks.
def blocks16(bs: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match bs:
    case b0 <> b1 <> b2 <> b3 <> b4 <> b5 <> b6 <> b7 <> b8 <> b9 <> b10 <> b11 <> b12 <> b13 <> b14 <> b15 <> rest:
      blocks16(rest, [b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15] <> acc)
    case _:
      List.reverse(&2, List<&2, U32>, acc)

# Checksum state: running L and the 16 check bytes.
type CL is Data:
  CL{l: U32, cs: List<&2, U32>}

def cs_of(st: CL) -> List<&2, U32>:
  match st:
    case CL{_, cs}:
      cs

def cs_block_go(blk: List<&2, U32>, +j: Nat, st: CL) -> CL:
  match blk:
    case Nil{}:
      st
    case Con{c, t}:
      match st:
        case CL{l, +cs}:
          +nv = U32.xor(B.get(cs, j), B.get(sbox(), U32.to_nat(U32.xor(c, l))))
          cs_block_go(t, Nat.add(j, 1n), CL{nv, B.set(cs, j, nv)})

def cs_blocks(fuel: Nat, xss: List<&2, List<&2, U32>>, st: CL) -> CL:
  match fuel:
    case 0n:
      st
    case 1n+f:
      match xss:
        case Nil{}:
          st
        case Con{blk, t}:
          cs_blocks(f, t, cs_block_go(blk, 0n, st))

def checksum(+xss: List<&2, List<&2, U32>>) -> List<&2, U32>:
  cs_of(cs_blocks(List.length(&2, List<&2, U32>, xss), xss, CL{0, B.zeros(16n)}))

# One 48-byte pass, returning the new state and the final t.
type RT is Data:
  RT{xs: List<&2, U32>, t: U32}

def pass(xs: List<&2, U32>, +t: U32, acc: List<&2, U32>) -> RT:
  match xs:
    case Nil{}:
      RT{List.reverse(&2, U32, acc), t}
    case Con{x, rest}:
      +x2 = U32.xor(x, B.get(sbox(), U32.to_nat(t)))
      pass(rest, x2, x2 <> acc)

def xs_of(r: RT) -> List<&2, U32>:
  match r:
    case RT{xs, _}:
      xs

# t carries into the next round, bumped by the round number.
def bump(r: RT, +j: U32) -> U32:
  match r:
    case RT{_, t}:
      U32.and(U32.add(t, j), 255)

def md_block(+x: List<&2, U32>, +blk: List<&2, U32>) -> List<&2, U32>:
  +x0 = B.take(x, 16n)
  +mid = B.xor(x0, blk)
  +s0 = B.concat([x0, blk, mid])
  +r1 = pass(s0, 0, Nil{})
  +r2 = pass(xs_of(r1), bump(r1, 0), Nil{})
  +r3 = pass(xs_of(r2), bump(r2, 1), Nil{})
  +r4 = pass(xs_of(r3), bump(r3, 2), Nil{})
  +r5 = pass(xs_of(r4), bump(r4, 3), Nil{})
  +r6 = pass(xs_of(r5), bump(r5, 4), Nil{})
  +r7 = pass(xs_of(r6), bump(r6, 5), Nil{})
  +r8 = pass(xs_of(r7), bump(r7, 6), Nil{})
  +r9 = pass(xs_of(r8), bump(r8, 7), Nil{})
  +r10 = pass(xs_of(r9), bump(r9, 8), Nil{})
  +r11 = pass(xs_of(r10), bump(r10, 9), Nil{})
  +r12 = pass(xs_of(r11), bump(r11, 10), Nil{})
  +r13 = pass(xs_of(r12), bump(r12, 11), Nil{})
  +r14 = pass(xs_of(r13), bump(r13, 12), Nil{})
  +r15 = pass(xs_of(r14), bump(r14, 13), Nil{})
  +r16 = pass(xs_of(r15), bump(r15, 14), Nil{})
  +r17 = pass(xs_of(r16), bump(r16, 15), Nil{})
  xs_of(pass(xs_of(r17), bump(r17, 16), Nil{}))

def process(fuel: Nat, xss: List<&2, List<&2, U32>>, x: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      x
    case 1n+f:
      match xss:
        case Nil{}:
          x
        case Con{blk, t}:
          process(f, t, md_block(x, blk))

def hash(msg: List<&2, U32>) -> List<&2, U32>:
  +bs = pad(msg)
  +cs = checksum(blocks16(bs, Nil{}))
  +xss = blocks16(B.append(bs, cs), Nil{})
  B.take(process(List.length(&2, List<&2, U32>, xss), xss, B.zeros(48n)), 16n)
