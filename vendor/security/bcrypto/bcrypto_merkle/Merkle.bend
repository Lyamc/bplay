# Merkle: RFC 6962 Merkle trees over SHA-256.
#
# The tree shape is the RFC one: split at the largest power of two below n,
# which is exactly what pairing adjacent nodes level by level produces. The
# root works for any number of leaves; inclusion verification is implemented
# for perfect (power-of-two) trees.
import Base
import ../bcrypto_bytes/Bytes.bend as B
import ../bcrypto_sha256/Sha256.bend as S

def leaf_hash(+data: List<&2, U32>) -> List<&2, U32>:
  S.hash(0 <> data)

def node_hash(l: List<&2, U32>, r: List<&2, U32>) -> List<&2, U32>:
  B.concat([[1], l, r])

def empty_root() -> List<&2, U32>:
  S.hash(Nil{})

# One level: pair adjacent nodes, carrying an odd tail up.
def pair_level(nodes: List<&2, List<&2, U32>>, acc: List<&2, List<&2, U32>>) -> List<&2, List<&2, U32>>:
  match nodes:
    case Nil{}:
      List.reverse(&2, List<&2, U32>, acc)
    case Con{x, Nil{}}:
      List.reverse(&2, List<&2, U32>, x <> acc)
    case Con{x, Con{y, t}}:
      pair_level(t, node_hash(x, y) <> acc)

def reduce(fuel: Nat, nodes: List<&2, List<&2, U32>>) -> List<&2, U32>:
  match fuel:
    case 1n:
      match nodes:
        case Con{only, Nil{}}:
          only
        case _:
          empty_root()
    case 1n+f:
      reduce(f, pair_level(nodes, Nil{}))
    case 0n:
      empty_root()

def root(+leaves: List<&2, List<&2, U32>>) -> List<&2, U32>:
  reduce(List.length(&2, List<&2, U32>, leaves), leaves)

# Inclusion verification for perfect trees: the path siblings combine bottom
# up according to the bits of the leaf index.
def verify_go(fuel: Nat, +path: List<&2, List<&2, U32>>, +h: List<&2, U32>, +i: Nat) -> List<&2, U32>:
  match fuel:
    case 0n:
      h
    case 1n+f:
      match path:
        case Nil{}:
          h
        case Con{+p, t}:
          +even = Nat.is_eq(Nat.mod(i, 2n), 0n)
          +nh = Bool.pick(List<&2, U32>, even, node_hash(h, p), node_hash(p, h))
          verify_go(f, t, nh, Nat.div(i, 2n))

def verify(+index: Nat, +leaf: List<&2, U32>, +path: List<&2, List<&2, U32>>, root: List<&2, U32>) -> Bool:
  B.eq(verify_go(List.length(&2, List<&2, U32>, path), path, leaf, index), root)
