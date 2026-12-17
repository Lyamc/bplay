# AES-128-GCM in pure Bend, built on crypto.aes_encrypt_block.
#
# GCM arithmetic uses the GF(2^128) "reflected" bit convention of NIST
# SP 800-38D: byte 0 first, MSB first, reduced by x^128+x^7+x^2+x+1.

import Base
import ./util.bend as U
import ./crypto.bend as C

# ---------------------------------------------------------------- byte helpers

def xor_bytes(xs: List<&2, U32>, ys: List<&2, U32>) -> List<&2, U32>:
  match xs ys:
    case Nil{} Nil{}:
      Nil{}
    case x <> xt y <> yt:
      U32.xor(x, y) <> xor_bytes(xt, yt)
    case x <> xt Nil{}:
      xs
    case Nil{} y <> yt:
      ys

def take16(bs: List<&2, U32>, fuel: Nat, acc: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match bs fuel:
    case Nil{} n:
      (List.reverse(&2, U32, acc), Nil{})
    case (b <> t) 0n:
      (List.reverse(&2, U32, acc), b <> t)
    case (b <> t) 1n+f:
      take16(t, f, b <> acc)

def fst16(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (a, b) = p
  a

def snd16(p: List<&2, U32> & List<&2, U32>) -> List<&2, U32>:
  (a, b) = p
  b

# ---------------------------------------------------------------- GF multiply

# Multiply two 16-byte field elements in GCM's reflected representation.

def gf_shift_right_go(x: List<&2, U32>, acc: List<&2, U32>, carry: U32) -> List<&2, U32>:
  match x:
    case Nil{}:
      acc
    case +b <> t:
      +nb : U32 = U32.or(U32.shrn(b, 1n), U32.shln(carry, 7n))
      gf_shift_right_go(t, nb <> acc, U32.and(b, 1))

# ---------------------------------------------------------------- GHASH

def gf_shift_right(x: List<&2, U32>) -> List<&2, U32>:
  List.reverse(&2, U32, gf_shift_right_go(x, Nil{}, 0))

def gf_shift_left_go(x: List<&2, U32>, acc: List<&2, U32>, carry: U32) -> List<&2, U32>:
  match x:
    case Nil{}:
      acc
    case +b <> t:
      +nb : U32 = U32.or(U32.shln(b, 1n), carry)
      gf_shift_left_go(t, nb <> acc, U32.shrn(b, 7n))

def gf_shift_left(x: List<&2, U32>) -> List<&2, U32>:
  gf_shift_left_go(List.reverse(&2, U32, x), Nil{}, 0)

# `Bool.pick` would run the xor even when the bit is clear, then drop that
# list. On a 64 KiB frame that is hundreds of thousands of dead blocks.
@unsafe def gf_drop(v: List<&2, U32>) -> Unit:
  match v:
    case Nil{}:
      Unit{}
    case h <> t:
      gf_drop_b(U32.is_eq(h, 0), t)

def gf_drop_b(z: Bool, t: List<&2, U32>) -> Unit:
  match z:
    case True{}:
      gf_drop(t)
    case False{}:
      gf_drop(t)

def gf_z_keep(u: Unit, z: List<&2, U32>) -> List<&2, U32>:
  match u:
    case Unit{}:
      z

def gf_z_or(bit: Bool, z: List<&2, U32>, v: List<&2, U32>) -> List<&2, U32>:
  match bit:
    case True{}:
      xor_bytes(z, v)
    case False{}:
      gf_z_keep(gf_drop(v), z)

def gf_reduce(hi1: Bool, shifted: List<&2, U32>) -> List<&2, U32>:
  match hi1:
    case True{}:
      xor_bytes(shifted, [225, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
    case False{}:
      shifted

def gf_mul_bits(fuel: Nat, +x: List<&2, U32>, +v: List<&2, U32>, +z: List<&2, U32>) -> List<&2, U32>:
  match fuel:
    case 0n:
      z
    case 1n+f:
      +bit : U32 = U32.and(U32.shrn(U.at(x, 0n), 7n), 1)
      +z2 : List<&2, U32> = gf_z_or(U32.is_eq(bit, 1), z, v)
      +hi : U32 = U32.and(U.at(snd16(take16(v, 15n, Nil{})), 0n), 1)
      +shifted : List<&2, U32> = gf_shift_right(v)
      +reduced : List<&2, U32> = gf_reduce(U32.is_eq(hi, 1), shifted)
      gf_mul_bits(f, gf_shift_left(x), reduced, z2)

# Shift a 16-byte block right by one bit (reflected bit order).

def gf_mul(+x: List<&2, U32>, y: List<&2, U32>) -> List<&2, U32>:
  gf_mul_bits(128n, x, y, List.replicate(U32, 16n, 0))

def ghash_go(xss: List<&2, List<&2, U32>>, +h: List<&2, U32>, y: List<&2, U32>) -> List<&2, U32>:
  match xss:
    case Nil{}:
      y
    case blk <> t:
      ghash_go(t, h, gf_mul(xor_bytes(y, blk), h))

def pad_block(+b: List<&2, U32>) -> List<&2, U32>:
  +n = U.len_bytes(b)
  +r = U32.to_nat(U32.from_nat(n))
  +need : Nat = Nat.sub(16n, Nat.mod(r, 16n))
  +z : Nat = Bool.pick(Nat, U32.is_eq(U32.from_nat(Nat.mod(r, 16n)), 0), 0n, need)
  U.concat_bytes([b, List.replicate(U32, z, 0)])

# Split into padded 16-byte blocks.

@unsafe def blocks16_step(p: List<&2, U32> & List<&2, U32>, fuel: Nat, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  (head, rest) = p
  blocks16_fuel(fuel, rest, pad_block(head) <> acc)

@unsafe def blocks16_fuel(fuel: Nat, +bs: List<&2, U32>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match fuel:
    case 0n:
      List.reverse(&2, List<&2, U32>, acc)
    case 1n+f:
      blocks16_step(take16(bs, 16n, Nil{}), f, acc)

def blocks16(+bs: List<&2, U32>) -> List<&2, List<&2, U32>>:
  +n = U.len_bytes(bs)
  blocks16_fuel(Nat.div(Nat.add(n, 15n), 16n), bs, Nil{})

def len_block(a: Nat, b: Nat) -> List<&2, U32>:
  +al : U32 = U32.from_nat(a)
  +bl : U32 = U32.from_nat(b)
  U.concat_bytes([[0, 0, 0, 0], [U32.shrn(al, 24n), U32.shrn(al, 16n), U32.shrn(al, 8n), al], [0, 0, 0, 0], [U32.shrn(bl, 24n), U32.shrn(bl, 16n), U32.shrn(bl, 8n), bl]])

def ghash(+h: List<&2, U32>, +aad: List<&2, U32>, +ct: List<&2, U32>) -> List<&2, U32>:
  +blocks : List<&2, List<&2, U32>> = List.append(&2, List<&2, U32>, blocks16(aad), blocks16(ct))
  +with_len : List<&2, List<&2, U32>> = List.append(&2, List<&2, U32>, blocks, [len_block(Nat.mul(U.len_bytes(aad), 8n), Nat.mul(U.len_bytes(ct), 8n))])
  ghash_go(with_len, h, List.replicate(U32, 16n, 0))

# ---------------------------------------------------------------- GCM core

def inc32(+block: List<&2, U32>) -> List<&2, U32>:
  +n = U.len_bytes(block)
  +start : Nat = Nat.sub(n, 4n)
  +prefix = U.slice(block, 0n, start)
  +tail = U.slice(block, start, 4n)
  +v = U.u32be(tail, 0n)
  U.concat_bytes([prefix, U.done(U.w_u32be(Nil{}, U32.add(v, 1)))])

# Counter-mode encryption, one 16-byte block per iteration.

def take_bytes(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  fst16(take16(xs, n, Nil{}))

def drop_bytes(xs: List<&2, U32>, n: Nat) -> List<&2, U32>:
  snd16(take16(xs, n, Nil{}))

# Counter-mode encryption, one byte at a time; `pos` is the byte offset in
# the current 16-byte keystream block.
def byte_dup(xs: List<&2, U32>, a: List<&2, U32>, b: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match xs:
    case Nil{}:
      (List.reverse(&2, U32, a), List.reverse(&2, U32, b))
    case +h <> t:
      byte_dup(t, h <> a, h <> b)

@unsafe def ctr_use(b: U32, t: List<&2, U32>, counter: List<&2, U32>, +key: List<&2, U32>, +stream: List<&2, U32>, +pos: Nat, out: List<&2, U32>) -> List<&2, U32>:
  +kb : U32 = U.at(stream, pos)
  ctr_crypt(t, counter, key, stream, Nat.add(pos, 1n), U32.xor(b, kb) <> out)

def ctr_sunk(u: Unit, b: U32, t: List<&2, U32>, counter: List<&2, U32>, key: List<&2, U32>, stream: List<&2, U32>, out: List<&2, U32>) -> List<&2, U32>:
  match u:
    case Unit{}:
      ctr_use(b, t, counter, key, stream, 0n, out)

def ctr_fresh_ks(b: U32, t: List<&2, U32>, counter: List<&2, U32>, key: List<&2, U32>, stream: List<&2, U32>, old: List<&2, U32>, out: List<&2, U32>) -> List<&2, U32>:
  ctr_sunk(gf_drop(old), b, t, counter, key, stream, out)

def ctr_fresh_go(parts: List<&2, U32> & List<&2, U32>, b: U32, t: List<&2, U32>, +key: List<&2, U32>, old: List<&2, U32>, out: List<&2, U32>) -> List<&2, U32>:
  (c_aes, c_inc) = parts
  ctr_fresh_ks(b, t, inc32(c_inc), key, C.aes_encrypt_block(key, c_aes), old, out)

def ctr_fresh(b: U32, t: List<&2, U32>, counter: List<&2, U32>, +key: List<&2, U32>, stream: List<&2, U32>, out: List<&2, U32>) -> List<&2, U32>:
  ctr_fresh_go(byte_dup(counter, Nil{}, Nil{}), b, t, key, stream, out)

def ctr_branch(need: Bool, b: U32, t: List<&2, U32>, counter: List<&2, U32>, +key: List<&2, U32>, stream: List<&2, U32>, pos: Nat, out: List<&2, U32>) -> List<&2, U32>:
  match need:
    case True{}:
      ctr_fresh(b, t, counter, key, stream, out)
    case False{}:
      ctr_use(b, t, counter, key, stream, pos, out)

# One AES block per 16 bytes. A `Bool.pick` here encrypted a fresh block on
# every input byte and freed it, which both burned the CPU and corrupted
# the heap by the time the HTTP range finished.
@unsafe def ctr_crypt(+input: List<&2, U32>, +counter: List<&2, U32>, +key: List<&2, U32>, +stream: List<&2, U32>, +pos: Nat, out: List<&2, U32>) -> List<&2, U32>:
  match input:
    case Nil{}:
      out
    case b <> t:
      ctr_branch(U32.is_eq(U32.from_nat(pos), 16), b, t, counter, key, stream, pos, out)

def ctr(+key: List<&2, U32>, +j0: List<&2, U32>, +input: List<&2, U32>) -> List<&2, U32>:
  List.reverse(&2, U32, ctr_crypt(input, inc32(j0), key, Nil{}, 16n, Nil{}))

# For a 12-byte IV: J0 = IV || 0x00000001.

def j0_of_iv(iv: List<&2, U32>) -> List<&2, U32>:
  U.concat_bytes([iv, [0, 0, 0, 1]])

# AES-128-GCM encrypt: returns (ciphertext, 16-byte tag).

def gcm_encrypt(+key: List<&2, U32>, +iv: List<&2, U32>, +aad: List<&2, U32>, +pt: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +h = C.aes_encrypt_block(key, List.replicate(U32, 16n, 0))
  +j0 = j0_of_iv(iv)
  +ct = ctr(key, j0, pt)
  +s = ghash(h, aad, ct)
  +tag = xor_bytes(s, C.aes_encrypt_block(key, j0))
  (ct, tag)

# AES-128-GCM decrypt: returns (plaintext, 16-byte computed tag).

def gcm_decrypt(+key: List<&2, U32>, +iv: List<&2, U32>, +aad: List<&2, U32>, +ct: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  +h = C.aes_encrypt_block(key, List.replicate(U32, 16n, 0))
  +j0 = j0_of_iv(iv)
  +pt = ctr(key, j0, ct)
  +s = ghash(h, aad, ct)
  +tag = xor_bytes(s, C.aes_encrypt_block(key, j0))
  (pt, tag)
