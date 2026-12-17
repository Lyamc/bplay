# Request parsing and JSON helpers. Every handler answers one HTTP request;
# long-lived readers (media streams) are handled in main.bend.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U

type Req is Data:
  Q{method: String, path: String, query: String, body: String, head: String}

def nth_str(xs: List<&2, String>, i: Nat, d: String) -> String:
  Maybe.default(&2, String, List.get(&2, String, xs, i), d)

# Byte index of the blank line that ends the head, or the end of the buffer.
@unsafe def head_end_at(bs: List<&2, U32>, +i: Nat, fuel: Nat) -> Nat:
  match bs:
    case 13 <> 10 <> 13 <> 10 <> t:
      i
    case _ <> t:
      head_end_next(t, i, fuel)
    case Nil{}:
      i

@unsafe def head_end_next(t: List<&2, U32>, +i: Nat, fuel: Nat) -> Nat:
  match fuel:
    case 0n:
      i
    case 1n+f:
      head_end_at(t, 1n+i, f)

# Case-insensitive header lookup from the raw request head.
@unsafe def header_lines(lines: List<&2, String>, +name: String) -> String:
  match lines:
    case Nil{}:
      ""
    case l <> t:
      header_line(l, t, name)

@unsafe def header_line(l: String, t: List<&2, String>, +name: String) -> String:
  +parts : List<&2, String> = String.split(l, ':')
  +k : String = String.trim(nth_str(parts, 0n, ""))
  +hit : Bool = String.eq(String.to_upper(k), String.to_upper(name))
  header_pick(hit, parts, t, name)

@unsafe def header_pick(hit: Bool, parts: List<&2, String>, t: List<&2, String>, +name: String) -> String:
  match hit:
    case True{}:
      String.trim(nth_str(parts, 1n, ""))
    case False{}:
      header_lines(t, name)

def header(head: String, name: String) -> String:
  header_lines(String.split(head, '\n'), name)

def parse_req(+raw: List<&2, U32>) -> Req:
  +n = U.len_bytes(raw)
  +hl = head_end_at(raw, 0n, 65536n)
  +hs = U.slice(raw, 0n, hl)
  +rest = U.slice(raw, 4n+hl, n)
  +head = U.str(hs)
  +body = U.str(rest)
  +lines = String.split(head, '\n')
  +first = String.trim(nth_str(lines, 0n, ""))
  +parts = String.split(first, ' ')
  +target = nth_str(parts, 1n, "/")
  +bits = String.split(target, '?')
  path = nth_str(bits, 0n, "/")
  query = nth_str(bits, 1n, "")
  Q{nth_str(parts, 0n, "GET"), path, query, body, head}

@unsafe def scan_pair(pairs: List<&2, String>, +name: String, +d: String) -> String:
  match pairs:
    case Nil{}:
      d
    case p <> t:
      +kv = String.split(p, '=')
      +k = String.trim(nth_str(kv, 0n, ""))
      +v = nth_str(kv, 1n, "")
      scan_pair_if(String.eq(k, name), v, t, name, d)

@unsafe def scan_pair_if(hit: Bool, v: String, t: List<&2, String>, name: String, d: String) -> String:
  match hit:
    case True{}:
      U.url_decode(U.utf8(v))
    case False{}:
      scan_pair(t, name, d)

# Query first, then a form-encoded body. `name` must not prefix another key.
def param(query: String, body: String, +name: String, d: String) -> String:
  scan_pair(String.split(query, '&'), name, scan_pair(String.split(body, '&'), name, d))

# Token from header first, then query parameter (cast receivers cannot set headers).
def token_of(head: String, query: String) -> String:
  +h : String = header(head, "X-BPlay-Token")
  Bool.pick(String, String.is_empty(h), param(query, "", "token", ""), h)

def json_ok() -> String:
  "{\"ok\":true}"

def json_err(msg: String) -> String:
  "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"
