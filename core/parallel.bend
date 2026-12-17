# Parallel range fetch: split one HTTP range into N windows, each read over
# its own SMB session by a separate task. A single writer drains the per-window
# channels in order and pushes bytes to the HTTP socket, so the client sees a
# normal contiguous body while several NAS sessions work concurrently.

import Base
import ../vendor/networking/bnet/bnet_smb/smb.bend as B
import ../vendor/networking/bnet/bnet_smb/util.bend as U

type Chunk is Data:
  CData{bs: List<&2, U32>}
  CEnd{}

def csend(m: Chunk, ch: Chan(Chunk)) -> IO(Unit):
  do IO<Unit>:
    sent : Result<&1, &1, Chunk, Unit> <- Chan.send(Chunk, ch, m)
    IO.pure(Unit, Unit{})

@unsafe def pread_go(done: Bool, smb: B.Smb, +fid: List<&2, U32>, +off: U32, +rem: U32, ch: Chan(Chunk)) -> IO(B.Smb & Unit):
  match done:
    case True{}:
      do IO<B.Smb & Unit>:
        z : Unit <- csend(CEnd{}, ch)
        IO.pure(B.Smb & Unit, (smb, Unit{}))
    case False{}:
      +len : U32 = Bool.pick(U32, U32.is_le(rem, 65536), rem, 65536)
      pread_read(smb, fid, off, len, rem, ch)

@unsafe def pread_read(smb: B.Smb, +fid: List<&2, U32>, +off: U32, +len: U32, +rem: U32, ch: Chan(Chunk)) -> IO(B.Smb & Unit):
  do IO<B.Smb & Unit>:
    rd : B.Smb & Result<&1, &1, U32 & String, U32 & List<&2, U32>> <- B.smb_read_ask(smb, fid, off, 0, len, 128)
    pread_got(rd, fid, off, len, rem, ch)

@unsafe def pread_got(m: B.Smb & Result<&1, &1, U32 & String, U32 & List<&2, U32>>, +fid: List<&2, U32>, +off: U32, +len: U32, +rem: U32, +ch: Chan(Chunk)) -> IO(B.Smb & Unit):
  (smb, r) = m
  match r:
    case Fail{e}:
      do IO<B.Smb & Unit>:
        z : Unit <- csend(CEnd{}, ch)
        IO.pure(B.Smb & Unit, (smb, Unit{}))
    case Done{body}:
      (n, bs) = body
      do IO<B.Smb & Unit>:
        z : Unit <- csend(CData{bs}, ch)
        pread(smb, fid, U32.add(off, len), U32.sub(rem, len), ch)

@unsafe def pread(smb: B.Smb, fid: List<&2, U32>, +off: U32, +rem: U32, ch: Chan(Chunk)) -> IO(B.Smb & Unit):
  pread_go(U32.is_eq(rem, 0), smb, fid, off, rem, ch)

@unsafe def pworker_tree(m: B.Smb & Result<&1, &1, U32 & String, Unit>, +path: String, +off: U32, +len: U32, ch: Chan(Chunk)) -> IO(Unit):
  (smb, r) = m
  match r:
    case Fail{e}:
      do IO<Unit>:
        y : Unit <- B.smb_disconnect(smb)
        csend(CEnd{}, ch)
    case Done{u}:
      do IO<Unit>:
        cr : B.Smb & Result<&1, &1, U32 & String, B.Finfo> <- B.smb_create(smb, path, False{})
        pworker_create(cr, off, len, ch)

@unsafe def pworker_create(m: B.Smb & Result<&1, &1, U32 & String, B.Finfo>, +off: U32, +len: U32, ch: Chan(Chunk)) -> IO(Unit):
  (smb, r) = m
  match r:
    case Fail{e}:
      do IO<Unit>:
        y : Unit <- B.smb_disconnect(smb)
        csend(CEnd{}, ch)
    case Done{f}:
      match f:
        case B.F{fid, size_lo, size_hi, attrs}:
          pread_then_close(smb, fid, off, len, ch)

@unsafe def pread_close_done(m: B.Smb & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (smb, r) = m
  match r:
    case Fail{e}:
      B.smb_disconnect(smb)
    case Done{u}:
      B.smb_disconnect(smb)

@unsafe def pread_close(m: B.Smb & Unit, +fid: List<&2, U32>, ch: Chan(Chunk)) -> IO(Unit):
  (smb, u) = m
  do IO<Unit>:
    cl : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_close(smb, fid)
    pread_close_done(cl)

@unsafe def pread_then_close(smb: B.Smb, +fid: List<&2, U32>, +off: U32, +len: U32, +ch: Chan(Chunk)) -> IO(Unit):
  do IO<Unit>:
    r : B.Smb & Unit <- pread(smb, fid, off, len, ch)
    pread_close(r, fid, ch)
@unsafe def pworker(+host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +port: U32, +off: U32, +len: U32, ch: Chan(Chunk)) -> IO(Unit):
  do IO<Unit>:
    conn : Result<&1, &1, U32 & String, B.Smb> <- B.smb_connect(host, port, user, pass, domain)
    pworker_conn(conn, host, share, path, off, len, ch)

@unsafe def pworker_conn(conn: Result<&1, &1, U32 & String, B.Smb>, +host: String, +share: String, +path: String, +off: U32, +len: U32, ch: Chan(Chunk)) -> IO(Unit):
  match conn:
    case Fail{e}:
      csend(CEnd{}, ch)
    case Done{smb}:
      do IO<Unit>:
        tr : B.Smb & Result<&1, &1, U32 & String, Unit> <- B.smb_tree(smb, host, share)
        pworker_tree(tr, path, off, len, ch)

# Drain one worker's channel in order. Returns the socket affinely.
@unsafe def pdrain(+ch: Chan(Chunk), +c: Socket) -> IO(Socket & Unit):
  do IO<Socket & Unit>:
    msg : Maybe<&1, Chunk> <- Chan.recv(Chunk, ch)
    pdrain_got(msg, ch, c)

@unsafe def pdrain_got(msg: Maybe<&1, Chunk>, ch: Chan(Chunk), +c: Socket) -> IO(Socket & Unit):
  match msg:
    case None{}:
      IO.pure(Socket & Unit, (c, Unit{}))
    case Some{CEnd{}}:
      IO.pure(Socket & Unit, (c, Unit{}))
    case Some{CData{bs}}:
      psent(bs, ch, c)

@unsafe def psent(bs: List<&2, U32>, ch: Chan(Chunk), +c: Socket) -> IO(Socket & Unit):
  do IO<Socket & Unit>:
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(c, bs)
    psent_got(sent, ch)

@unsafe def psent_got(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, ch: Chan(Chunk)) -> IO(Socket & Unit):
  (c, r) = m
  match r:
    case Done{u}:
      pdrain(ch, c)
    case Fail{e}:
      IO.pure(Socket & Unit, (c, Unit{}))

@unsafe def pwrite(+chs: List<&2, Chan(Chunk)>, +c: Socket) -> IO(Socket & Unit):
  match chs:
    case Nil{}:
      IO.pure(Socket & Unit, (c, Unit{}))
    case ch <> rest:
      do IO<Socket & Unit>:
        r : Socket & Unit <- pdrain(ch, c)
        pwrite_got(r, rest)

@unsafe def pwrite_got(r: Socket & Unit, +rest: List<&2, Chan(Chunk)>) -> IO(Socket & Unit):
  (c, u) = r
  pwrite(rest, c)

# Spawn N workers for consecutive windows. Channels are prepended, then
# reversed so the writer drains them in window order.
@unsafe def pspawn(n: Nat, +off: U32, +stride: U32, +remaining: U32, +acc: List<&2, Chan(Chunk)>, +host: String, +share: String, +path: String, +user: String, +pass: String, +domain: String, +port: U32) -> IO(List<&2, Chan(Chunk)>):
  match n:
    case 0n:
      IO.pure(List<&2, Chan(Chunk)>, List.reverse(&2, Chan(Chunk), acc))
    case 1n+p:
      do IO<List<&2, Chan(Chunk)>>:
        +wlen : U32 = Bool.pick(U32, U32.is_le(remaining, stride), remaining, stride)
        +ch : Chan(Chunk) <- Chan.new(Chunk, 32)
        +wch : Chan(Chunk) = ch
        u : Unit <- IO.spawn(Unit, pworker(host, share, path, user, pass, domain, port, off, wlen, wch))
        pspawn(p, U32.add(off, wlen), stride, U32.sub(remaining, wlen), ch <> acc, host, share, path, user, pass, domain, port)