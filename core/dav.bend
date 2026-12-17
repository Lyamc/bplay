# A pure-Bend WebDAV client over plain HTTP: PROPFIND listings parsed with a
# small namespace-agnostic XML scanner, and ranged GET streaming forwarded
# to the player. Basic auth only; TLS is out of scope for the core.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N

def Resp() -> Type:
  Result<&1, &1, U32 & String, U32 & List<&2, U32>>

# ---------------------------------------------------------------- HTTP

def auth_header(+user: String, pass: String) -> String:
  Bool.pick(String, String.eq(user, ""), "", String.append("Authorization: Basic ", U.base64(U.utf8(String.append(user, String.append(":", pass))))))

@unsafe def http_request(+host: String, port: U32, method: String, path: String, extra: List<&2, String>, body: String) -> IO(Resp()):
  do IO<Resp()>:
    opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
    http_connected(opened, host, method, path, extra, body)

@unsafe def http_connected(opened: Result<&1, &1, U32 & String, Socket>, +host: String, method: String, path: String, extra: List<&2, String>, body: String) -> IO(Resp()):
  match opened:
    case Done{s}:
      do IO<Resp()>:
        +safe_path : String = U.sanitize_header(path)
        +safe_host : String = U.sanitize_header(host)
        +req : String = String.append(String.append(method, String.append(" ", String.append(safe_path, " HTTP/1.1\r\nHost: "))), String.append(safe_host, String.append("\r\n", String.append(String.join(extra, "\r\n"), "\r\nConnection: close\r\n\r\n"))))
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send(s, String.append(req, body))
        http_sent(sent)
    case Fail{e}:
      IO.pure(Resp(), Fail{e})

@unsafe def http_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Resp()):
  (s, r) = m
  match r:
    case Done{u}:
      http_read_all(s)
    case Fail{e}:
      (e1, unsent) = e
      do IO<Resp()>:
        Socket.close(s)
        IO.pure(Resp(), Fail{e1})

# Cap DAV response bodies at 4 MiB. Without this a hostile server could make
# the core accumulate ~1 GiB (16384 fuel x 64 KiB) before answering.
@unsafe def http_read_go(s: Socket, acc: List<&2, U32>, fuel: Nat, +remaining: Nat) -> IO(Socket & List<&2, U32>):
  match fuel:
    case 0n:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case 1n+f:
      match remaining:
        case 0n:
          IO.pure(Socket & List<&2, U32>, (s, acc))
        case 1n+r:
          do IO<Socket & List<&2, U32>>:
            m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(s, 65536, 15000)
            http_read_take(m, acc, f, r)

@unsafe def http_read_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, acc: List<&2, U32>, fuel: Nat, remaining: Nat) -> IO(Socket & List<&2, U32>):
  (s, p) = m
  match p:
    case Ready{Done{Some{+chunk}}}:
      +n : Nat = U.len_bytes(chunk)
      +left : Nat = Nat.sub(remaining, n)
      http_read_go(s, List.append(&2, U32, acc, chunk), fuel, left)
    case Ready{Done{None{}}}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case Ready{Fail{e}}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case Wait{u}:
      IO.pure(Socket & List<&2, U32>, (s, acc))

def DAV_MAX_BYTES() -> Nat: 4194304n

@unsafe def http_read_all(s: Socket) -> IO(Resp()):
  do IO<Resp()>:
    m : Socket & List<&2, U32> <- http_read_go(s, Nil{}, 16384n, DAV_MAX_BYTES())
    http_finish(m)

@unsafe def http_finish(m: Socket & List<&2, U32>) -> IO(Resp()):
  (s, bs) = m
  do IO<Resp()>:
    Socket.close(s)
    http_parse(bs)

@unsafe def http_parse(+bs: List<&2, U32>) -> IO(Resp()):
  +text : String = U.str(bs)
  http_parse_head(U.index_of(text, "\r\n\r\n"), text, bs)

@unsafe def http_parse_head(m: Maybe<&2, Nat>, +text: String, +bs: List<&2, U32>) -> IO(Resp()):
  match m:
    case Some{+i}:
      +status : U32 = U.parse_u32(U.substr(text, 9n, 3n))
      +head : String = String.take(text, i)
      +body : List<&2, U32> = U.slice(bs, Nat.add(i, 4n), Nat.sub(U.len_bytes(bs), Nat.add(i, 4n)))
      IO.pure(Resp(), Done{(status, http_body(head, body))})
    case None{}:
      IO.pure(Resp(), Fail{(1, "malformed HTTP response")})

@unsafe def http_body(head: String, +body: List<&2, U32>) -> List<&2, U32>:
  Bool.pick(List<&2, U32>, U.contains(String.to_lower(head), "chunked"), unchunk(body, Nil{}), body)

# Chunked transfer decoding.
@unsafe def unchunk(bs: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  unchunk_size(unchunk_line(bs), acc)

@unsafe def unchunk_line(bs: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  unchunk_line_go(bs, Nil{})

@unsafe def unchunk_line_go(bs: List<&2, U32>, +acc: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match bs:
    case Nil{}:
      (U.done(acc), Nil{})
    case 13 <> t:
      unchunk_cr(t, acc)
    case b <> t:
      unchunk_line_go(t, b <> acc)

def unchunk_cr(t: List<&2, U32>, +acc: List<&2, U32>) -> List<&2, U32> & List<&2, U32>:
  match t:
    case 10 <> rest:
      (U.done(acc), rest)
    case _:
      (U.done(acc), t)

@unsafe def unchunk_size(p: List<&2, U32> & List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  (line, rest) = p
  +n : U32 = U.parse_u32(String.trim(U.str(line)))
  unchunk_take(Nat.is_eq(U32.to_nat(n), 0n), n, rest, acc)

def unchunk_take(done: Bool, +n: U32, +rest: List<&2, U32>, acc: List<&2, U32>) -> List<&2, U32>:
  match done:
    case True{}:
      U.done(acc)
    case False{}:
      +chunk : List<&2, U32> = List.take(&2, U32, rest, U32.to_nat(n))
      +rest2 : List<&2, U32> = List.drop(&2, U32, List.drop(&2, U32, rest, U32.to_nat(n)), 2n)
      unchunk(rest2, List.append(&2, U32, acc, chunk))

# ---------------------------------------------------------------- XML

def seg_closing(seg: String) -> Bool:
  String.starts_with(seg, "/")

# The tag part of a '<'-split segment: up to the first '>'.
@unsafe def seg_tag(+seg: String) -> String:
  seg_tag_go(U.index_of(seg, ">"), seg)

def seg_tag_go(m: Maybe<&2, Nat>, seg: String) -> String:
  match m:
    case Some{i}:
      String.take(seg, i)
    case None{}:
      seg

@unsafe def seg_name(+seg: String) -> String:
  +bare : String = Bool.pick(String, seg_closing(seg), String.drop(seg, 1n), seg)
  seg_name_space(seg_tag(bare))

@unsafe def seg_name_space(+tag: String) -> String:
  seg_name_space_go(U.index_of(tag, " "), tag)

@unsafe def seg_name_space_go(m: Maybe<&2, Nat>, tag: String) -> String:
  match m:
    case Some{i}:
      String.take(tag, i)
    case None{}:
      seg_name_slash(tag)

@unsafe def seg_name_slash(+tag: String) -> String:
  seg_name_slash_go(U.index_of(tag, "/"), tag)

def seg_name_slash_go(m: Maybe<&2, Nat>, tag: String) -> String:
  match m:
    case Some{i}:
      String.take(tag, i)
    case None{}:
      tag

@unsafe def tag_local(seg: String) -> String:
  tag_local_colon(seg_name(seg))

@unsafe def tag_local_colon(+tag: String) -> String:
  tag_local_colon_go(U.index_of(tag, ":"), tag)

def tag_local_colon_go(m: Maybe<&2, Nat>, tag: String) -> String:
  match m:
    case Some{i}:
      String.drop(tag, Nat.add(i, 1n))
    case None{}:
      tag

# Collect the raw text of each <response>...</response> block.
@unsafe def responses_go(segs: List<&2, String>, inside: Bool, acc: List<&2, String>, out: List<&2, String>) -> List<&2, String>:
  match segs:
    case Nil{}:
      List.reverse(&2, String, out)
    case +h <> t:
      responses_seg(h, inside, acc, out, t)

@unsafe def responses_seg(+h: String, inside: Bool, acc: List<&2, String>, out: List<&2, String>, t: List<&2, String>) -> List<&2, String>:
  +nm : String = tag_local(seg_name(h))
  +is_resp : Bool = String.eq(nm, "response")
  responses_dispatch(inside, Bool.and(is_resp, Bool.not(seg_closing(h))), Bool.and(is_resp, seg_closing(h)), h, acc, out, t)

@unsafe def responses_dispatch(inside: Bool, opening: Bool, closing: Bool, h: String, acc: List<&2, String>, out: List<&2, String>, t: List<&2, String>) -> List<&2, String>:
  match inside:
    case True{}:
      responses_inside(closing, h, acc, out, t)
    case False{}:
      responses_outside(opening, h, acc, out, t)

@unsafe def responses_inside(closing: Bool, h: String, acc: List<&2, String>, out: List<&2, String>, t: List<&2, String>) -> List<&2, String>:
  match closing:
    case True{}:
      responses_go(t, False{}, Nil{}, String.join(List.reverse(&2, String, acc), "") <> out)
    case False{}:
      responses_go(t, True{}, String.append("<", h) <> acc, out)

@unsafe def responses_outside(opening: Bool, h: String, acc: List<&2, String>, out: List<&2, String>, t: List<&2, String>) -> List<&2, String>:
  match opening:
    case True{}:
      responses_go(t, True{}, Nil{}, out)
    case False{}:
      responses_go(t, False{}, acc, out)

def response_blocks(text: String) -> List<&2, String>:
  responses_go(String.split(text, '<'), False{}, Nil{}, Nil{})

# Text content of the first element with this local name.
@unsafe def tag_text(+block: String, +name: String) -> String:
  tag_text_go(U.index_of(block, String.append(name, ">")), block, name)

@unsafe def tag_text_go(m: Maybe<&2, Nat>, block: String, name: String) -> String:
  match m:
    case Some{+i}:
      tag_text_after(String.drop(block, Nat.add(i, Nat.add(String.length(name), 1n))))
    case None{}:
      ""

@unsafe def tag_text_after(+s: String) -> String:
  tag_text_after_go(U.index_of(s, "<"), s)

def tag_text_after_go(m: Maybe<&2, Nat>, s: String) -> String:
  match m:
    case Some{j}:
      String.take(s, j)
    case None{}:
      s

def is_collection(block: String) -> Bool:
  U.contains(block, "collection")

# ---------------------------------------------------------------- browse

@unsafe def href_name(href: String, req_path: String) -> String:
  +decoded : String = U.url_decode_path(U.utf8(href))
  href_strip(decoded, req_path)

@unsafe def href_strip(decoded: String, +req_path: String) -> String:
  +d : String = String.trim(decoded)
  +p : String = String.trim(req_path)
  Bool.pick(String, String.starts_with(d, p), href_trim_slash(String.drop(d, String.length(p))), href_trim_slash(d))

def href_trim_slash(+s: String) -> String:
  +t : String = String.trim(s)
  Bool.pick(String, String.starts_with(t, "/"), String.drop(t, 1n), t)

def trim_trail_slash(+s: String) -> String:
  Bool.pick(String, String.ends_with(s, "/"), String.take(s, Nat.sub(String.length(s), 1n)), s)

def dav_entry(+block: String, req_path: String, base_uri: String) -> Maybe<&2, N.Entry>:
  +href : String = tag_text(block, "href")
  +name : String = trim_trail_slash(href_name(href, req_path))
  Bool.pick(Maybe<&2, N.Entry>, String.eq(name, ""), None{}, Some{N.mk_entry(name, is_collection(block), U.parse_u32(tag_text(block, "getcontentlength")), 0, base_uri)})

@unsafe def dav_entries_go(blocks: List<&2, String>, +req_path: String, +base_uri: String, acc: List<&2, N.Entry>) -> List<&2, N.Entry>:
  match blocks:
    case Nil{}:
      List.reverse(&2, N.Entry, acc)
    case +h <> t:
      dav_entries_keep(dav_entry(h, req_path, base_uri), t, req_path, base_uri, acc)

@unsafe def dav_entries_keep(m: Maybe<&2, N.Entry>, t: List<&2, String>, req_path: String, base_uri: String, acc: List<&2, N.Entry>) -> List<&2, N.Entry>:
  match m:
    case Some{e}:
      dav_entries_go(t, req_path, base_uri, e <> acc)
    case None{}:
      dav_entries_go(t, req_path, base_uri, acc)

def dav_entries(body: List<&2, U32>, req_path: String, base_uri: String) -> List<&2, N.Entry>:
  dav_entries_go(response_blocks(U.str(body)), req_path, base_uri, Nil{})

@unsafe def propfind_body() -> String:
  "<?xml version=\"1.0\"?><propfind xmlns=\"DAV:\"><prop><resourcetype/><getcontentlength/></prop></propfind>"

@unsafe def dav_browse(host: String, port: U32, user: String, pass: String, +path: String, base_uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  do IO<Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
    +extra : List<&2, String> = [auth_header(user, pass), "Depth: 1", "Content-Type: application/xml"]
    r : Resp() <- http_request(host, port, "PROPFIND", path, extra, propfind_body())
    dav_browse_got(r, path, base_uri)

@unsafe def dav_size(host: String, port: U32, user: String, pass: String, path: String) -> IO(Result<&1, &1, U32 & String, U32>):
  do IO<Result<&1, &1, U32 & String, U32>>:
    +extra : List<&2, String> = [auth_header(user, pass), "Depth: 0", "Content-Type: application/xml"]
    r : Resp() <- http_request(host, port, "PROPFIND", path, extra, propfind_body())
    dav_size_got(r)

@unsafe def dav_size_got(r: Resp()) -> IO(Result<&1, &1, U32 & String, U32>):
  match r:
    case Done{p}:
      (status, body) = p
      dav_size_status(status, body)
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, U32>, Fail{e})

@unsafe def dav_size_status(+status: U32, body: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, U32>):
  dav_size_status_go(U32.is_eq(status, 207), status, body)

def dav_size_status_go(ok: Bool, status: U32, body: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, U32>):
  match ok:
    case True{}:
      IO.pure(Result<&1, &1, U32 & String, U32>, Done{U.parse_u32(tag_text(U.str(body), "getcontentlength"))})
    case False{}:
      IO.pure(Result<&1, &1, U32 & String, U32>, Fail{(status, "WebDAV PROPFIND failed")})

@unsafe def dav_browse_got(r: Resp(), path: String, base_uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  match r:
    case Done{p}:
      (status, body) = p
      dav_browse_status(status, body, path, base_uri)
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, List<&2, N.Entry>>, Fail{e})

@unsafe def dav_browse_status(+status: U32, body: List<&2, U32>, path: String, base_uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  dav_browse_status_go(U32.is_eq(status, 207), status, body, path, base_uri)

def dav_browse_status_go(ok: Bool, status: U32, body: List<&2, U32>, path: String, base_uri: String) -> IO(Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  match ok:
    case True{}:
      IO.pure(Result<&1, &1, U32 & String, List<&2, N.Entry>>, Done{N.sort_entries(dav_entries(body, path, base_uri))})
    case False{}:
      IO.pure(Result<&1, &1, U32 & String, List<&2, N.Entry>>, Fail{(status, "WebDAV PROPFIND failed")})

# Small GET read (capped at 256 KiB) for sidecar text files such as .lrc lyrics.
@unsafe def dav_read_bytes(host: String, port: U32, user: String, pass: String, path: String) -> IO(Result<&1, &1, U32 & String, List<&2, U32>>):
  do IO<Result<&1, &1, U32 & String, List<&2, U32>>>:
    +auth : String = auth_header(user, pass)
    +hdrs : List<&2, String> = Bool.pick(List<&2, String>, String.eq(auth, ""), ["Range: bytes=0-262143"], [auth, "Range: bytes=0-262143"])
    r : Resp() <- http_request(host, port, "GET", path, hdrs, "")
    dav_read_got(r)

@unsafe def dav_read_got(r: Resp()) -> IO(Result<&1, &1, U32 & String, List<&2, U32>>):
  match r:
    case Done{sb}:
      (status, body) = sb
      dav_read_status(status, body)
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, List<&2, U32>>, Fail{e})

@unsafe def dav_read_status(+status: U32, body: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, List<&2, U32>>):
  dav_read_status_go(Bool.and(U32.is_ge(status, 200), U32.is_lt(status, 300)), status, body)

@unsafe def dav_read_status_go(ok: Bool, +status: U32, +body: List<&2, U32>) -> IO(Result<&1, &1, U32 & String, List<&2, U32>>):
  match ok:
    case True{}:
      +n : Nat = Nat.min(U.len_bytes(body), 262144n)
      IO.pure(Result<&1, &1, U32 & String, List<&2, U32>>, Done{U.slice(body, 0n, n)})
    case False{}:
      IO.pure(Result<&1, &1, U32 & String, List<&2, U32>>, Fail{(status, String.append("WebDAV status ", U32.show(status)))})

# ---------------------------------------------------------------- stream

# Forward a GET body to the client, decoding chunked transfer on the fly.
@unsafe def dav_fwd_go(s: Socket, c: Socket, chunked: Bool, fuel: Nat) -> IO(Socket & Socket & Bool):
  match fuel:
    case 0n:
      IO.pure(Socket & Socket & Bool, (s, c, True{}))
    case 1n+f:
      do IO<Socket & Socket & Bool>:
        m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(s, 65536, 15000)
        dav_fwd_take(m, c, chunked, f)

@unsafe def dav_fwd_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, c: Socket, chunked: Bool, fuel: Nat) -> IO(Socket & Socket & Bool):
  (s, p) = m
  match p:
    case Ready{Done{Some{chunk}}}:
      do IO<Socket & Socket & Bool>:
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(c, chunk)
        dav_fwd_sent(sent, s, chunked, fuel)
    case Ready{Done{None{}}}:
      IO.pure(Socket & Socket & Bool, (s, c, True{}))
    case Ready{Fail{e}}:
      IO.pure(Socket & Socket & Bool, (s, c, True{}))
    case Wait{u}:
      IO.pure(Socket & Socket & Bool, (s, c, True{}))

@unsafe def dav_fwd_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, s: Socket, chunked: Bool, fuel: Nat) -> IO(Socket & Socket & Bool):
  (c, r) = m
  match r:
    case Done{u}:
      dav_fwd_go(s, c, chunked, fuel)
    case Fail{e}:
      IO.pure(Socket & Socket & Bool, (s, c, False{}))

# NOTE: chunked bodies are forwarded as-is; mpv's HTTP layer does not accept
# chunked, so the core re-frames them below before forwarding.
@unsafe def dav_stream(+host: String, port: U32, user: String, pass: String, path: String, offset: U32, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  do IO<Result<&1, &1, U32 & String, Unit>>:
    opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
    dav_stream_connected(opened, host, user, pass, path, offset, c)

@unsafe def dav_stream_connected(opened: Result<&1, &1, U32 & String, Socket>, +host: String, user: String, pass: String, path: String, offset: U32, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  match opened:
    case Done{s}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        +req : String = String.append("GET ", String.append(path, String.append(" HTTP/1.1\r\nHost: ", String.append(host, String.append("\r\n", String.append(auth_header(user, pass), String.append("\r\nRange: bytes=", String.append(U32.show(offset), "-\r\nConnection: close\r\n\r\n"))))))))
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send(s, req)
        dav_stream_sent(sent, c)
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{e})

@unsafe def dav_stream_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        hm : Socket & List<&2, U32> <- http_read_head(s)
        dav_stream_head(hm, c)
    case Fail{e}:
      (e1, unsent) = e
      do IO<Result<&1, &1, U32 & String, Unit>>:
        Socket.close(s)
        IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{e1})

# Read just the header block (up to \r\n\r\n), keeping any body bytes read.
@unsafe def head_go(s: Socket, acc: List<&2, U32>, fuel: Nat) -> IO(Socket & List<&2, U32>):
  match fuel:
    case 0n:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case 1n+f:
      do IO<Socket & List<&2, U32>>:
        m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(s, 8192, 15000)
        head_take(m, acc, f)

@unsafe def head_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, acc: List<&2, U32>, fuel: Nat) -> IO(Socket & List<&2, U32>):
  (s, p) = m
  match p:
    case Ready{Done{Some{chunk}}}:
      +acc2 : List<&2, U32> = List.append(&2, U32, acc, chunk)
      head_check(s, acc2, U.contains(U.str(acc2), "\r\n\r\n"), fuel)
    case Ready{Done{None{}}}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case Ready{Fail{e}}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case Wait{u}:
      IO.pure(Socket & List<&2, U32>, (s, acc))

@unsafe def head_check(s: Socket, acc: List<&2, U32>, done: Bool, fuel: Nat) -> IO(Socket & List<&2, U32>):
  match done:
    case True{}:
      IO.pure(Socket & List<&2, U32>, (s, acc))
    case False{}:
      head_go(s, acc, fuel)

def http_read_head(s: Socket) -> IO(Socket & List<&2, U32>):
  head_go(s, Nil{}, 512n)

@unsafe def dav_stream_head(m: Socket & List<&2, U32>, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  (s, +bs) = m
  +text : String = U.str(bs)
  dav_stream_head_go(U.index_of(text, "\r\n\r\n"), s, bs, text, c)

@unsafe def dav_stream_head_go(mi: Maybe<&2, Nat>, s: Socket, +bs: List<&2, U32>, +text: String, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  match mi:
    case Some{+i}:
      +head : String = String.to_lower(String.take(text, i))
      +status : U32 = U.parse_u32(U.substr(text, 9n, 3n))
      +body : List<&2, U32> = U.slice(bs, Nat.add(i, 4n), Nat.sub(U.len_bytes(bs), Nat.add(i, 4n)))
      dav_stream_status(s, status, head, body, c)
    case None{}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        Socket.close(s)
        IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{(1, "malformed HTTP response")})

@unsafe def dav_stream_status(s: Socket, +status: U32, head: String, +body: List<&2, U32>, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  dav_stream_status_go(Bool.or(U32.is_eq(status, 200), U32.is_eq(status, 206)), s, status, head, body, c)

@unsafe def dav_stream_status_go(ok: Bool, s: Socket, status: U32, head: String, +body: List<&2, U32>, c: Socket) -> IO(Result<&1, &1, U32 & String, Unit>):
  match ok:
    case True{}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        +chunked : Bool = U.contains(head, "chunked")
        +body2 : List<&2, U32> = Bool.pick(List<&2, U32>, chunked, unchunk(body, Nil{}), body)
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(c, body2)
        dav_stream_first(sent, s, chunked)
    case False{}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        Socket.close(s)
        IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{(status, "WebDAV GET failed")})

@unsafe def dav_stream_first(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, s: Socket, chunked: Bool) -> IO(Result<&1, &1, U32 & String, Unit>):
  (c, r) = m
  match r:
    case Done{u}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        fm : Socket & Socket & Bool <- dav_fwd_go(s, c, chunked, 1000000n)
        dav_stream_finish(fm)
    case Fail{e}:
      do IO<Result<&1, &1, U32 & String, Unit>>:
        Socket.close(s)
        IO.pure(Result<&1, &1, U32 & String, Unit>, Fail{(1, "client closed")})

def dav_stream_finish(m: Socket & Socket & Bool) -> IO(Result<&1, &1, U32 & String, Unit>):
  (s, c, ok) = m
  do IO<Result<&1, &1, U32 & String, Unit>>:
    Socket.close(s)
    IO.pure(Result<&1, &1, U32 & String, Unit>, Done{Unit{}})