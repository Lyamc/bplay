import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/smb.bend as S

def show_dents(xs: List<&2, S.Dent>) -> IO(Unit):
  match xs:
    case Nil{}:
      IO.pure(Unit, Unit{})
    case d <> t:
      match d:
        case S.D{name, dir, size_lo, size_hi, mtime}:
          do IO<Unit>:
            IO.print("entry: " ++ name ++ " dir=" ++ Bool.pick(String, dir, "1", "0") ++ " size=" ++ U.u64_show(size_lo, size_hi))
            show_dents(t)

def print_err(e: U32 & String, s: S.Smb) -> IO(Unit):
  (code, msg) = e
  do IO<Unit>:
    IO.print("ERR " ++ U32.show(code) ++ " " ++ msg)
    S.smb_disconnect(s)

def t_done(m: S.Smb & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (s, r) = m
  S.smb_disconnect(s)

def t_read2(m: S.RdRes(), fid: List<&2, U32>) -> IO(Unit):
  (s, r) = m
  match r:
    case Done{f}:
      (n, bs) = f
      do IO<Unit>:
        IO.print("tail len=" ++ U32.show(n) ++ " hex=" ++ U.hex(bs))
        cl : S.Smb & Result<&1, &1, U32 & String, Unit> <- S.smb_close(s, fid)
        t_done(cl)
    case Fail{e}:
      print_err(e, s)

def t_read(m: S.RdRes(), +fid: List<&2, U32>) -> IO(Unit):
  (s, r) = m
  match r:
    case Done{f}:
      (n, bs) = f
      do IO<Unit>:
        IO.print("read len=" ++ U32.show(n) ++ " hex=" ++ U.hex(bs))
        rd2 : S.RdRes() <- S.smb_read(s, fid, 990, 0, 50)
        t_read2(rd2, fid)
    case Fail{e}:
      print_err(e, s)

def t_file(m: S.Smb & Result<&1, &1, U32 & String, S.Finfo>) -> IO(Unit):
  (s, r) = m
  match r:
    case Done{f}:
      match f:
        case S.F{+fid, size_lo, size_hi, attrs}:
          do IO<Unit>:
            IO.print("file size=" ++ U.u64_show(size_lo, size_hi))
            rd : S.RdRes() <- S.smb_read(s, fid, 10, 0, 20)
            t_read(rd, fid)
    case Fail{e}:
      print_err(e, s)

def t_closed(m: S.Smb & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (s, r) = m
  do IO<Unit>:
    cr2 : S.Smb & Result<&1, &1, U32 & String, S.Finfo> <- S.smb_create(s, "readtest.bin", False{})
    t_file(cr2)

def t_query(m: S.Smb & Result<&1, &1, U32 & String, List<&2, S.Dent>>, +fid: List<&2, U32>) -> IO(Unit):
  (s, r) = m
  match r:
    case Done{xs}:
      do IO<Unit>:
        show_dents(xs)
        cl : S.Smb & Result<&1, &1, U32 & String, Unit> <- S.smb_close(s, fid)
        t_closed(cl)
    case Fail{e}:
      print_err(e, s)

def t_create_dir(m: S.Smb & Result<&1, &1, U32 & String, S.Finfo>) -> IO(Unit):
  (s, r) = m
  match r:
    case Done{f}:
      match f:
        case S.F{+fid, size_lo, size_hi, attrs}:
          do IO<Unit>:
            q : S.Smb & Result<&1, &1, U32 & String, List<&2, S.Dent>> <- S.smb_query_loop(s, fid, Nil{})
            t_query(q, fid)
    case Fail{e}:
      print_err(e, s)

def t_tree(m: S.Smb & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (s, r) = m
  match r:
    case Done{u}:
      do IO<Unit>:
        cr : S.Smb & Result<&1, &1, U32 & String, S.Finfo> <- S.smb_create(s, "", True{})
        t_create_dir(cr)
    case Fail{e}:
      print_err(e, s)

def t_conn(conn: Result<&1, &1, U32 & String, S.Smb>) -> IO(Unit):
  match conn:
    case Done{s}:
      do IO<Unit>:
        IO.print("connected")
        tree : S.Smb & Result<&1, &1, U32 & String, Unit> <- S.smb_tree(s, "127.0.0.1", "TESTSHARE")
        t_tree(tree)
    case Fail{e}:
      (code, msg) = e
      IO.print("CONNECT ERR " ++ U32.show(code) ++ " " ++ msg)

def main() -> IO(Unit):
  do IO<Unit>:
    conn : Result<&1, &1, U32 & String, S.Smb> <- S.smb_connect("127.0.0.1", 4450, "tester", "secret", "")
    t_conn(conn)