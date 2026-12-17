# A tiny HTTP/1.1 server: one spawned task per connection, `Connection: close`
# on every answer. Enough for mpv's range reader and the app's JSON calls.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ./api.bend as A

type Reply is Data:
  R{status: U32, ctype: String, body: String}

def json_reason(+code: U32) -> String:
  Bool.pick(String, U32.is_lt(code, 300), "OK", Bool.pick(String, U32.is_lt(code, 400), "Found", Bool.pick(String, U32.is_eq(code, 400), "Bad Request", Bool.pick(String, U32.is_eq(code, 404), "Not Found", Bool.pick(String, U32.is_eq(code, 416), "Range Not Satisfiable", Bool.pick(String, U32.is_eq(code, 502), "Bad Gateway", "Internal Server Error"))))))

def reason(+code: U32) -> String:
  json_reason(code)

# ---------------------------------------------------------------- reading

def has_head_end(bs: List<&2, U32>) -> Bool:
  match bs:
    case 13 <> 10 <> 13 <> 10 <> t:
      True{}
    case _ <> t:
      has_head_end(t)
    case Nil{}:
      False{}

# Content-Length from the head, so a form body that arrives in a later TCP
# segment is still read. The old reader stopped at the blank line, which made
# every POST with a body flaky on localhost.
def clen_lines(lines: List<&2, String>) -> Nat:
  match lines:
    case Nil{}:
      0n
    case l <> t:
      +lt = String.trim(l)
      Bool.pick(Nat, String.starts_with(lt, "Content-Length:"),
                U32.to_nat(U.parse_u32(String.trim(String.drop(lt, 15n)))),
                clen_lines(t))

def content_len(head: String) -> Nat:
  clen_lines(String.split(head, '\n'))

@unsafe def read_head_go(s: Socket, +acc: List<&2, U32>, fuel: Nat, +found: Bool, +he: Nat, +bl: Nat) -> IO(Socket & List<&2, U32>):
  match fuel:
    case 0n:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case 1n+f:
      +enough : Bool = Bool.and(found, Nat.is_ge(U.len_bytes(acc), (4n + he + bl : Nat)))
      read_head_check(s, acc, f, found, he, bl, enough)

@unsafe def read_head_check(s: Socket, +acc: List<&2, U32>, fuel: Nat, +found: Bool, +he: Nat, +bl: Nat, enough: Bool) -> IO(Socket & List<&2, U32>):
  match enough:
    case True{}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case False{}:
      read_head_more(s, acc, fuel, found, he, bl)

@unsafe def read_head_more(s: Socket, +acc: List<&2, U32>, fuel: Nat, +found: Bool, +he: Nat, +bl: Nat) -> IO(Socket & List<&2, U32>):
  do IO<Socket & List<&2, U32>>:
    m : Socket & Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>> <- TCP.recv_bytes(s, 8192)
    read_head_take(m, acc, fuel, found, he, bl)

@unsafe def read_head_take(m: Socket & Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, +acc: List<&2, U32>, fuel: Nat, +found: Bool, +he: Nat, +bl: Nat) -> IO(Socket & List<&2, U32>):
  (s, r) = m
  match r:
    case Done{Some{chunk}}:
      +acc2 = append_chunk(acc, chunk)
      +too_big : Bool = Nat.is_gt(U.len_bytes(acc2), 262144n)
      read_head_size_check(too_big, s, acc2, fuel, found, he, bl)
    case Done{None{}}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case Fail{e}:
      IO.pure(Socket & List<&2, U32>, (s, acc))

@unsafe def read_head_size_check(too_big: Bool, s: Socket, acc: List<&2, U32>,
                                 fuel: Nat, found: Bool, he: Nat, bl: Nat) -> IO(Socket & List<&2, U32>):
  match too_big:
    case True{}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case False{}:
      read_head_continue(s, acc, fuel, found, he, bl)

@unsafe def read_head_continue(s: Socket, +acc: List<&2, U32>, fuel: Nat, +found: Bool, +he: Nat, +bl: Nat) -> IO(Socket & List<&2, U32>):
  +now = Bool.and(Bool.not(found), has_head_end(acc))
  +he2 = Bool.pick(Nat, now, A.head_end_at(acc, 0n, 65536n), he)
  +head2 = U.str(U.slice(acc, 0n, he2))
  +bl2 = Bool.pick(Nat, now, content_len(head2), bl)
  read_head_go(s, acc, fuel, Bool.or(found, now), he2, bl2)

def append_chunk(acc: List<&2, U32>, chunk: List<&2, U32>) -> List<&2, U32>:
  List.append(&2, U32, acc, chunk)

# ---------------------------------------------------------------- writing

def head_text(+status: U32, ctype: String, extra: String, length: Nat) -> String:
  "HTTP/1.1 " ++ U.show_u32(status) ++ " " ++ reason(status) ++ "\r\nContent-Type: " ++ ctype ++ "\r\nContent-Length: " ++ Nat.show(length) ++ "\r\nConnection: close\r\n" ++ extra ++ "\r\n"

# Content-Length as a 64-bit decimal so a multi-gigabyte range does not
# build a unary Nat. `keep` selects Connection: keep-alive vs close.
def head_bytes(+status: U32, ctype: String, extra: String, +len_lo: U32, len_hi: U32, keep: Bool) -> String:
  "HTTP/1.1 " ++ U.show_u32(status) ++ " " ++ reason(status) ++ "\r\nContent-Type: " ++ ctype ++ "\r\nContent-Length: " ++ U.u64_show(len_lo, len_hi) ++ "\r\nConnection: " ++ Bool.pick(String, keep, "keep-alive", "close") ++ "\r\n" ++ extra ++ "\r\n"

def reply_text(+r: Reply, extra: String) -> String:
  match r:
    case R{status, +ctype, +body}:
      head_text(status, ctype, extra, U.len_bytes(U.utf8(body))) ++ body

# Sends `text` then closes the socket. Failures are ignored: the peer left.
def send_text_step(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Unit):
  (s2, r) = m
  Socket.close(s2)

def send_bytes_step(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Unit):
  (s2, r) = m
  Socket.close(s2)

def send_and_close(s: Socket, +text: String) -> IO(Unit):
  do IO<Unit>:
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send(s, text)
    send_text_step(sent)

def send_and_close_bytes(s: Socket, bs: List<&2, U32>) -> IO(Unit):
  do IO<Unit>:
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(s, bs)
    send_bytes_step(sent)

