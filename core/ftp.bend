# A pure-Bend FTP client: passive-mode data connections, MLSD listings with
# a Unix/DOS LIST fallback, SIZE, and REST+RETR ranged streaming forwarded
# straight to the player's HTTP connection.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N

type Ftp is Type:
  Ftp{sock: Socket, mlsd: Bool}

def FtpRes() -> Type:
  Socket & Result<&1, &1, U32 & String, String>

# ---------------------------------------------------------------- control

def ftp_send(s: Socket, cmd: String) -> IO(Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>):
  TCP.send(s, String.append(cmd, "\r\n"))

@unsafe def resp_multi(+text: String, +code: String) -> Bool:
  resp_multi_go(U.index_of(text, String.append(String.append("\r\n", code), " ")))

def resp_multi_go(m: Maybe<&2, Nat>) -> Bool:
  match m:
    case Some{j}:
      True{}
    case None{}:
      False{}

@unsafe def resp_done(+text: String) -> Bool:
  resp_done_go(U.index_of(text, "\r\n"), text)

@unsafe def resp_done_go(m: Maybe<&2, Nat>, +text: String) -> Bool:
  match m:
    case Some{i}:
      resp_done_code(text, String.take(text, 3n), String.take(String.drop(text, 3n), 1n))
    case None{}:
      False{}

def resp_done_code(text: String, code: String, fourth: String) -> Bool:
  Bool.pick(Bool, String.eq(fourth, " "), True{}, resp_multi(text, code))

# Cap FTP control responses at 1 MiB so a hostile server cannot exhaust memory.
def FTP_RESP_MAX() -> Nat: 1048576n

@unsafe def ftp_resp_go(s: Socket, acc: List<&2, U32>, fuel: Nat, +remaining: Nat) -> IO(FtpRes()):
  match fuel:
    case 0n:
      IO.pure(FtpRes(), (s, Fail{(1, "FTP response timeout")}))
    case 1n+f:
      match remaining:
        case 0n:
          IO.pure(FtpRes(), (s, Fail{(1, "FTP response too large")}))
        case 1n+r:
          do IO<FtpRes()>:
            m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(s, 4096, 15000)
            ftp_resp_take(m, acc, f, r)

@unsafe def ftp_resp_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, acc: List<&2, U32>, fuel: Nat, remaining: Nat) -> IO(FtpRes()):
  (s, p) = m
  match p:
    case Ready{Done{Some{+chunk}}}:
      +n : Nat = U.len_bytes(chunk)
      +acc2 : List<&2, U32> = List.append(&2, U32, acc, chunk)
      +text : String = U.str(acc2)
      ftp_resp_check(s, acc2, text, resp_done(text), fuel, Nat.sub(remaining, n))
    case Ready{Done{None{}}}:
      IO.pure(FtpRes(), (s, Done{U.str(acc)}))
    case Ready{Fail{e}}:
      IO.pure(FtpRes(), (s, Fail{e}))
    case Wait{u}:
      IO.pure(FtpRes(), (s, Fail{(1, "FTP response timeout")}))

@unsafe def ftp_resp_check(s: Socket, acc: List<&2, U32>, text: String, done: Bool, fuel: Nat, remaining: Nat) -> IO(FtpRes()):
  match done:
    case True{}:
      IO.pure(FtpRes(), (s, Done{text}))
    case False{}:
      ftp_resp_go(s, acc, fuel, remaining)

def ftp_resp(s: Socket) -> IO(FtpRes()):
  ftp_resp_go(s, Nil{}, 512n, FTP_RESP_MAX())

@unsafe def ftp_cmd(s: Socket, cmd: String) -> IO(FtpRes()):
  do IO<FtpRes()>:
    sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- ftp_send(s, cmd)
    ftp_cmd_sent(sent)

def ftp_cmd_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(FtpRes()):
  (s, r) = m
  match r:
    case Done{u}:
      ftp_resp(s)
    case Fail{e}:
      (e1, unsent) = e
      IO.pure(FtpRes(), (s, Fail{e1}))

def resp_code(text: String) -> U32:
  U.parse_u32(String.take(text, 3n))

# ---------------------------------------------------------------- passive

@unsafe def pasv_nums(+text: String) -> List<&2, String>:
  pasv_nums_go(U.index_of(text, "("), text)

@unsafe def pasv_nums_go(m: Maybe<&2, Nat>, text: String) -> List<&2, String>:
  match m:
    case Some{i}:
      pasv_inner(String.drop(text, Nat.add(i, 1n)))
    case None{}:
      Nil{}

@unsafe def pasv_inner(+s: String) -> List<&2, String>:
  pasv_inner_go(U.index_of(s, ")"), s)

def pasv_inner_go(m: Maybe<&2, Nat>, s: String) -> List<&2, String>:
  match m:
    case Some{j}:
      String.split(String.take(s, j), ',')
    case None{}:
      Nil{}

def pasv_host(nums: List<&2, String>) -> String:
  String.join(List.take(&2, String, nums, 4n), ".")

def pasv_port(+nums: List<&2, String>) -> U32:
  +a = U.parse_u32(U.at_str(nums, 4n))
  +b = U.parse_u32(U.at_str(nums, 5n))
  U32.add(U32.mul(a, 256), b)

@unsafe def ftp_pasv(s: Socket) -> IO(Socket & Result<&1, &1, U32 & String, String & U32>):
  do IO<Socket & Result<&1, &1, U32 & String, String & U32>>:
    m : FtpRes() <- ftp_cmd(s, "PASV")
    ftp_pasv_got(m)

@unsafe def ftp_pasv_got(m: FtpRes()) -> IO(Socket & Result<&1, &1, U32 & String, String & U32>):
  (s, r) = m
  match r:
    case Done{+text}:
      ftp_pasv_ok(s, resp_code(text), text)
    case Fail{e}:
      IO.pure(Socket & Result<&1, &1, U32 & String, String & U32>, (s, Fail{e}))

@unsafe def ftp_pasv_ok(s: Socket, +code: U32, text: String) -> IO(Socket & Result<&1, &1, U32 & String, String & U32>):
  ftp_pasv_ok_go(U32.is_eq(code, 227), s, code, text)

def ftp_pasv_ok_go(ok: Bool, s: Socket, code: U32, text: String) -> IO(Socket & Result<&1, &1, U32 & String, String & U32>):
  match ok:
    case True{}:
      +nums : List<&2, String> = pasv_nums(text)
      IO.pure(Socket & Result<&1, &1, U32 & String, String & U32>, (s, Done{(pasv_host(nums), pasv_port(nums))}))
    case False{}:
      IO.pure(Socket & Result<&1, &1, U32 & String, String & U32>, (s, Fail{(code, "FTP PASV failed")}))

# ---------------------------------------------------------------- login

@unsafe def ftp_login(s: Socket, user: String, pass: String) -> IO(FtpRes()):
  do IO<FtpRes()>:
    g : FtpRes() <- ftp_resp(s)
    ftp_login_greet(g, user, pass)

@unsafe def ftp_login_greet(m: FtpRes(), user: String, pass: String) -> IO(FtpRes()):
  (s, r) = m
  match r:
    case Done{text}:
      do IO<FtpRes()>:
        u : FtpRes() <- ftp_cmd(s, String.append("USER ", user))
        ftp_login_user(u, pass)
    case Fail{e}:
      IO.pure(FtpRes(), (s, Fail{e}))

@unsafe def ftp_login_user(m: FtpRes(), pass: String) -> IO(FtpRes()):
  (s, r) = m
  match r:
    case Done{text}:
      ftp_login_user_code(s, resp_code(text), pass)
    case Fail{e}:
      IO.pure(FtpRes(), (s, Fail{e}))

@unsafe def ftp_login_user_code(s: Socket, +code: U32, pass: String) -> IO(FtpRes()):
  ftp_login_user_go(U32.is_eq(code, 331), s, code, pass)

@unsafe def ftp_login_user_go(ok: Bool, s: Socket, code: U32, pass: String) -> IO(FtpRes()):
  match ok:
    case True{}:
      do IO<FtpRes()>:
        p : FtpRes() <- ftp_cmd(s, String.append("PASS ", pass))
        ftp_login_done(p)
    case False{}:
      ftp_login_done(m_done(s, code))

def m_done(s: Socket, code: U32) -> FtpRes():
  (s, Done{U32.show(code)})

@unsafe def ftp_login_done(m: FtpRes()) -> IO(FtpRes()):
  (s, r) = m
  match r:
    case Done{text}:
      ftp_login_check(s, resp_code(text))
    case Fail{e}:
      IO.pure(FtpRes(), (s, Fail{e}))

@unsafe def ftp_login_check(s: Socket, +code: U32) -> IO(FtpRes()):
  ftp_login_check_go(U32.is_eq(code, 230), s, code)

@unsafe def ftp_login_check_go(ok: Bool, s: Socket, code: U32) -> IO(FtpRes()):
  match ok:
    case True{}:
      do IO<FtpRes()>:
        t : FtpRes() <- ftp_cmd(s, "TYPE I")
        ftp_feat(t)
    case False{}:
      IO.pure(FtpRes(), (s, Fail{(code, "FTP login failed")}))

@unsafe def ftp_feat(m: FtpRes()) -> IO(FtpRes()):
  (s, r) = m
  match r:
    case Done{text}:
      do IO<FtpRes()>:
        f : FtpRes() <- ftp_cmd(s, "FEAT")
        ftp_feat_got(f)
    case Fail{e}:
      IO.pure(FtpRes(), (s, Fail{e}))

def ftp_feat_got(m: FtpRes()) -> IO(FtpRes()):
  (s, r) = m
  match r:
    case Done{text}:
      IO.pure(FtpRes(), (s, Done{Bool.pick(String, String.contains(text, "MLSD"), "MLSD", "LIST")}))
    case Fail{e}:
      IO.pure(FtpRes(), (s, Done{"LIST"}))

@unsafe def ftp_connect(host: String, port: U32, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, Ftp>):
  do IO<Result<&1, &1, U32 & String, Ftp>>:
    opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
    ftp_connected(opened, user, pass)

@unsafe def ftp_connected(opened: Result<&1, &1, U32 & String, Socket>, user: String, pass: String) -> IO(Result<&1, &1, U32 & String, Ftp>):
  match opened:
    case Done{s}:
      do IO<Result<&1, &1, U32 & String, Ftp>>:
        m : FtpRes() <- ftp_login(s, user, pass)
        ftp_login_finish(m)
    case Fail{e}:
      IO.pure(Result<&1, &1, U32 & String, Ftp>, Fail{e})

def ftp_login_finish(m: FtpRes()) -> IO(Result<&1, &1, U32 & String, Ftp>):
  (s, r) = m
  match r:
    case Done{mode}:
      IO.pure(Result<&1, &1, U32 & String, Ftp>, Done{Ftp{s, String.eq(mode, "MLSD")}})
    case Fail{e}:
      do IO<Result<&1, &1, U32 & String, Ftp>>:
        Socket.close(s)
        IO.pure(Result<&1, &1, U32 & String, Ftp>, Fail{e})

# ---------------------------------------------------------------- listing

def ftp_fullpath(+root: String, +path: String) -> String:
  Bool.pick(String, String.eq(path, ""), Bool.pick(String, String.eq(root, ""), "/", root), U.join_path(root, path))

# Read a data connection to EOF, accumulating bytes.
def FTP_DATA_MAX() -> Nat: 16777216n

@unsafe def data_go(s: Socket, acc: List<&2, U32>, fuel: Nat, +remaining: Nat) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  match fuel:
    case 0n:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{acc}))
    case 1n+f:
      match remaining:
        case 0n:
          IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{acc}))
        case 1n+r:
          do IO<Socket & Result<&1, &1, U32 & String, List<&2, U32>>>:
            m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(s, 65536, 15000)
            data_take(m, acc, f, r)

@unsafe def data_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, acc: List<&2, U32>, fuel: Nat, remaining: Nat) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, p) = m
  match p:
    case Ready{Done{Some{+chunk}}}:
      +n : Nat = U.len_bytes(chunk)
      data_go(s, List.append(&2, U32, acc, chunk), fuel, Nat.sub(remaining, n))
    case Ready{Done{None{}}}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{acc}))
    case Ready{Fail{e}}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{acc}))
    case Wait{u}:
      IO.pure(Socket & Result<&1, &1, U32 & String, List<&2, U32>>, (s, Done{acc}))

def data_read(s: Socket) -> IO(Socket & Result<&1, &1, U32 & String, List<&2, U32>>):
  data_go(s, Nil{}, 4096n, FTP_DATA_MAX())

@unsafe def data_close(m: Socket & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(List<&2, U32>):
  (s, r) = m
  do IO<List<&2, U32>>:
    Socket.close(s)
    data_close_ret(r)

def data_close_ret(r: Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(List<&2, U32>):
  match r:
    case Done{bs}:
      IO.pure(List<&2, U32>, bs)
    case Fail{e}:
      IO.pure(List<&2, U32>, Nil{})

# MLSD fact lookup: "type=dir;size=123" -> value for a key.
@unsafe def fact_val(facts: List<&2, String>, +key: String) -> String:
  match facts:
    case Nil{}:
      ""
    case +h <> t:
      fact_val_pick(String.starts_with(h, String.append(key, "=")), h, key, t)

def fact_val_pick(hit: Bool, h: String, key: String, t: List<&2, String>) -> String:
  match hit:
    case True{}:
      String.drop(h, Nat.add(String.length(key), 1n))
    case False{}:
      fact_val(t, key)

def mlsd_dir(facts: List<&2, String>) -> Bool:
  +ty : String = fact_val(facts, "type")
  Bool.or(String.eq(ty, "dir"), Bool.or(String.eq(ty, "pdir"), String.eq(ty, "cdir")))

@unsafe def mlsd_entry(+line: String, base_uri: String) -> Maybe<&2, N.Entry>:
  mlsd_entry_split(U.index_of(line, " "), line, base_uri)

@unsafe def mlsd_entry_split(m: Maybe<&2, Nat>, +line: String, base_uri: String) -> Maybe<&2, N.Entry>:
  match m:
    case Some{+i}:
      mlsd_entry_go(String.take(line, i), String.drop(line, Nat.add(i, 1n)), base_uri)
    case None{}:
      None{}

def mlsd_entry_go(facts_s: String, +name: String, base_uri: String) -> Maybe<&2, N.Entry>:
  +facts : List<&2, String> = String.split(facts_s, ';')
  Bool.pick(Maybe<&2, N.Entry>, N.dent_skip(name), None{}, Some{N.mk_entry(name, mlsd_dir(facts), U.parse_u32(fact_val(facts, "size")), 0, base_uri)})

# Unix ls -l style: perms links owner group size month day time name...
@unsafe def unix_entry(line: String, base_uri: String) -> Maybe<&2, N.Entry>:
  +toks : List<&2, String> = List.filter(~String, ~(t => Bool.not(String.eq(t, ""))), String.split(line, ' '))
  unix_entry_go(toks, base_uri)

@unsafe def unix_entry_go(+toks: List<&2, String>, base_uri: String) -> Maybe<&2, N.Entry>:
  unix_entry_len(Nat.is_lt(List.length(&2, String, toks), 9n), toks, base_uri)

def unix_entry_len(short: Bool, +toks: List<&2, String>, base_uri: String) -> Maybe<&2, N.Entry>:
  match short:
    case True{}:
      None{}
    case False{}:
      +name : String = String.join(List.drop(&2, String, toks, 8n), " ")
      +dir : Bool = String.starts_with(U.at_str(toks, 0n), "d")
      Bool.pick(Maybe<&2, N.Entry>, N.dent_skip(name), None{}, Some{N.mk_entry(name, dir, U.parse_u32(U.at_str(toks, 4n)), 0, base_uri)})

# DOS style: date time <DIR>|size name...
@unsafe def dos_entry(line: String, base_uri: String) -> Maybe<&2, N.Entry>:
  +toks : List<&2, String> = List.filter(~String, ~(t => Bool.not(String.eq(t, ""))), String.split(line, ' '))
  dos_entry_go(toks, base_uri)

@unsafe def dos_entry_go(+toks: List<&2, String>, base_uri: String) -> Maybe<&2, N.Entry>:
  dos_entry_len(Nat.is_lt(List.length(&2, String, toks), 4n), toks, base_uri)

def dos_entry_len(short: Bool, +toks: List<&2, String>, base_uri: String) -> Maybe<&2, N.Entry>:
  match short:
    case True{}:
      None{}
    case False{}:
      +name : String = String.join(List.drop(&2, String, toks, 3n), " ")
      +dir : Bool = String.eq(U.at_str(toks, 2n), "<DIR>")
      Bool.pick(Maybe<&2, N.Entry>, N.dent_skip(name), None{}, Some{N.mk_entry(name, dir, Bool.pick(U32, dir, 0, U.parse_u32(U.at_str(toks, 2n))), 0, base_uri)})

@unsafe def list_entry(+line: String, base_uri: String) -> Maybe<&2, N.Entry>:
  Bool.pick(Maybe<&2, N.Entry>, String.starts_with(line, "total "), None{}, list_entry_style(line, base_uri))

def list_entry_style(+line: String, +base_uri: String) -> Maybe<&2, N.Entry>:
  +c : String = String.take(line, 1n)
  Bool.pick(Maybe<&2, N.Entry>, Bool.or(String.eq(c, "d"), Bool.or(String.eq(c, "-"), String.eq(c, "l"))), unix_entry(line, base_uri), dos_entry(line, base_uri))

def strip_cr(+line: String) -> String:
  Bool.pick(String, String.ends_with(line, "\r"), String.take(line, Nat.sub(String.length(line), 1n)), line)

@unsafe def entries_go(lines: List<&2, String>, +mlsd: Bool, +base_uri: String, acc: List<&2, N.Entry>) -> List<&2, N.Entry>:
  match lines:
    case Nil{}:
      List.reverse(&2, N.Entry, acc)
    case +h <> t:
      +clean : String = strip_cr(h)
      entries_keep(entry_pick(clean, mlsd, base_uri), clean, t, mlsd, base_uri, acc)

def entry_pick(+line: String, mlsd: Bool, +base_uri: String) -> Maybe<&2, N.Entry>:
  Bool.pick(Maybe<&2, N.Entry>, mlsd, mlsd_entry(line, base_uri), list_entry(line, base_uri))

@unsafe def entries_keep(m: Maybe<&2, N.Entry>, h: String, t: List<&2, String>, mlsd: Bool, base_uri: String, acc: List<&2, N.Entry>) -> List<&2, N.Entry>:
  match m:
    case Some{e}:
      entries_go(t, mlsd, base_uri, e <> acc)
    case None{}:
      entries_go(t, mlsd, base_uri, acc)

def parse_listing(bs: List<&2, U32>, mlsd: Bool, base_uri: String) -> List<&2, N.Entry>:
  +text : String = U.str(bs)
  entries_go(String.split(text, '\n'), mlsd, base_uri, Nil{})

# One listing exchange: PASV, connect data, MLSD/LIST, drain, 226.
@unsafe def ftp_list(ftp: Ftp, fullpath: String, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  match ftp:
    case Ftp{s, mlsd}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        p : Socket & Result<&1, &1, U32 & String, String & U32> <- ftp_pasv(s)
        ftp_list_pasv(p, mlsd, fullpath, base_uri)

@unsafe def ftp_list_pasv(m: Socket & Result<&1, &1, U32 & String, String & U32>, mlsd: Bool, fullpath: String, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  (s, r) = m
  match r:
    case Done{hp}:
      (host, port) = hp
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
        ftp_list_data(opened, s, mlsd, fullpath, base_uri)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_list_data(opened: Result<&1, &1, U32 & String, Socket>, s: Socket, +mlsd: Bool, fullpath: String, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  match opened:
    case Done{d}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        +cmd : String = Bool.pick(String, mlsd, "MLSD ", "LIST ")
        c : FtpRes() <- ftp_cmd(s, String.append(cmd, fullpath))
        ftp_list_cmd(c, d, mlsd, base_uri)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_list_cmd(m: FtpRes(), d: Socket, mlsd: Bool, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  (s, r) = m
  match r:
    case Done{text}:
      ftp_list_code(s, resp_code(text), d, mlsd, base_uri)
    case Fail{e}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        Socket.close(d)
        IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_list_code(s: Socket, +code: U32, d: Socket, mlsd: Bool, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  ftp_list_code_go(Bool.or(U32.is_eq(code, 150), U32.is_eq(code, 125)), s, code, d, mlsd, base_uri)

@unsafe def ftp_list_code_go(ok: Bool, s: Socket, code: U32, d: Socket, mlsd: Bool, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  match ok:
    case True{}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        dm : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- data_read(d)
        bs : List<&2, U32> <- data_close(dm)
        fin : FtpRes() <- ftp_resp(s)
        ftp_list_finish(fin, mlsd, bs, base_uri)
    case False{}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>>:
        Socket.close(d)
        IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>, (Ftp{s, mlsd}, Fail{(code, "FTP listing failed")}))

def ftp_list_finish(m: FtpRes(), +mlsd: Bool, bs: List<&2, U32>, base_uri: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>):
  (s, r) = m
  IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, N.Entry>>, (Ftp{s, mlsd}, Done{N.sort_entries(parse_listing(bs, mlsd, base_uri))}))

# ---------------------------------------------------------------- small text read (e.g. .lrc)

@unsafe def ftp_read_bytes(ftp: Ftp, fullpath: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  match ftp:
    case Ftp{s, mlsd}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, U32>>>:
        p : Socket & Result<&1, &1, U32 & String, String & U32> <- ftp_pasv(s)
        ftp_read_pasv(p, mlsd, fullpath)

@unsafe def ftp_read_pasv(m: Socket & Result<&1, &1, U32 & String, String & U32>, mlsd: Bool, fullpath: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{hp}:
      (host, port) = hp
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, U32>>>:
        opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
        ftp_read_data(opened, s, mlsd, fullpath)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_read_data(opened: Result<&1, &1, U32 & String, Socket>, s: Socket, +mlsd: Bool, fullpath: String) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  match opened:
    case Done{d}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, U32>>>:
        c : FtpRes() <- ftp_cmd(s, String.append("RETR ", fullpath))
        ftp_read_cmd(c, d, mlsd)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_read_cmd(m: FtpRes(), d: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  match r:
    case Done{text}:
      ftp_read_code(s, resp_code(text), d, mlsd)
    case Fail{e}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, U32>>>:
        Socket.close(d)
        IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_read_code(s: Socket, +code: U32, d: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  ftp_read_code_go(Bool.or(U32.is_eq(code, 150), U32.is_eq(code, 125)), s, code, d, mlsd)

@unsafe def ftp_read_code_go(ok: Bool, s: Socket, code: U32, d: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  match ok:
    case True{}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, U32>>>:
        dm : Socket & Result<&1, &1, U32 & String, List<&2, U32>> <- data_go(d, Nil{}, 64n, 262144n)
        bs : List<&2, U32> <- data_close(dm)
        fin : FtpRes() <- ftp_resp(s)
        ftp_read_finish(fin, mlsd, bs)
    case False{}:
      do IO<Ftp & Result<&1, &1, U32 & String, List<&2, U32>>>:
        Socket.close(d)
        IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>, (Ftp{s, mlsd}, Fail{(code, "FTP RETR failed")}))

def ftp_read_finish(m: FtpRes(), +mlsd: Bool, bs: List<&2, U32>) -> IO(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>):
  (s, r) = m
  IO.pure(Ftp & Result<&1, &1, U32 & String, List<&2, U32>>, (Ftp{s, mlsd}, Done{bs}))

# ---------------------------------------------------------------- size

@unsafe def ftp_size(ftp: Ftp, fullpath: String) -> IO(Ftp & Result<&1, &1, U32 & String, U32>):
  match ftp:
    case Ftp{s, mlsd}:
      do IO<Ftp & Result<&1, &1, U32 & String, U32>>:
        m : FtpRes() <- ftp_cmd(s, String.append("SIZE ", fullpath))
        ftp_size_got(m, mlsd)

@unsafe def ftp_size_got(m: FtpRes(), mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, U32>):
  (s, r) = m
  match r:
    case Done{+text}:
      ftp_size_code(s, resp_code(text), text, mlsd)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, U32>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_size_code(s: Socket, +code: U32, text: String, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, U32>):
  ftp_size_code_go(U32.is_eq(code, 213), s, code, text, mlsd)

def ftp_size_code_go(ok: Bool, s: Socket, code: U32, text: String, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, U32>):
  match ok:
    case True{}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, U32>, (Ftp{s, mlsd}, Done{U.parse_u32(String.trim(String.drop(text, 4n)))}))
    case False{}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, U32>, (Ftp{s, mlsd}, Fail{(code, "FTP SIZE failed")}))

# ---------------------------------------------------------------- stream

# Forward the data connection to the client socket until EOF or a send
# failure (the player seeked or stopped). REST positions the transfer.
@unsafe def stream_go(d: Socket, c: Socket, fuel: Nat) -> IO(Socket & Socket & Bool):
  match fuel:
    case 0n:
      IO.pure(Socket & Socket & Bool, (d, c, True{}))
    case 1n+f:
      do IO<Socket & Socket & Bool>:
        m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit> <- TCP.try_recv_bytes(d, 65536, 15000)
        stream_take(m, c, f)

@unsafe def stream_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, Maybe<&1, List<&2, U32>>>, Unit>, c: Socket, fuel: Nat) -> IO(Socket & Socket & Bool):
  (d, p) = m
  match p:
    case Ready{Done{Some{chunk}}}:
      do IO<Socket & Socket & Bool>:
        sent : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- TCP.send_bytes(c, chunk)
        stream_sent(sent, d, fuel)
    case Ready{Done{None{}}}:
      IO.pure(Socket & Socket & Bool, (d, c, True{}))
    case Ready{Fail{e}}:
      IO.pure(Socket & Socket & Bool, (d, c, True{}))
    case Wait{u}:
      IO.pure(Socket & Socket & Bool, (d, c, True{}))

@unsafe def stream_sent(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>, d: Socket, fuel: Nat) -> IO(Socket & Socket & Bool):
  (c, r) = m
  match r:
    case Done{u}:
      stream_go(d, c, fuel)
    case Fail{e}:
      IO.pure(Socket & Socket & Bool, (d, c, False{}))

def stream_close(m: Socket & Socket & Bool) -> IO(Bool):
  (d, c, ok) = m
  do IO<Bool>:
    Socket.close(d)
    IO.pure(Bool, ok)

@unsafe def ftp_stream(ftp: Ftp, fullpath: String, offset: U32, c: Socket) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  match ftp:
    case Ftp{s, mlsd}:
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        r : FtpRes() <- ftp_cmd(s, String.append("REST ", U32.show(offset)))
        ftp_stream_rest(r, fullpath, c, mlsd)

@unsafe def ftp_stream_rest(m: FtpRes(), fullpath: String, c: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  match r:
    case Done{text}:
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        p : Socket & Result<&1, &1, U32 & String, String & U32> <- ftp_pasv(s)
        ftp_stream_pasv(p, fullpath, c, mlsd)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, Unit>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_stream_pasv(m: Socket & Result<&1, &1, U32 & String, String & U32>, fullpath: String, c: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  match r:
    case Done{hp}:
      (host, port) = hp
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        opened : Result<&1, &1, U32 & String, Socket> <- TCP.connect(host, port)
        ftp_stream_data(opened, s, fullpath, c, mlsd)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, Unit>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_stream_data(opened: Result<&1, &1, U32 & String, Socket>, s: Socket, fullpath: String, c: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  match opened:
    case Done{d}:
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        cmd : FtpRes() <- ftp_cmd(s, String.append("RETR ", fullpath))
        ftp_stream_cmd(cmd, d, c, mlsd)
    case Fail{e}:
      IO.pure(Ftp & Result<&1, &1, U32 & String, Unit>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_stream_cmd(m: FtpRes(), d: Socket, c: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  match r:
    case Done{text}:
      ftp_stream_code(s, resp_code(text), d, c, mlsd)
    case Fail{e}:
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        Socket.close(d)
        IO.pure(Ftp & Result<&1, &1, U32 & String, Unit>, (Ftp{s, mlsd}, Fail{e}))

@unsafe def ftp_stream_code(s: Socket, +code: U32, d: Socket, c: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  ftp_stream_code_go(Bool.or(U32.is_eq(code, 150), U32.is_eq(code, 125)), s, code, d, c, mlsd)

@unsafe def ftp_stream_code_go(ok: Bool, s: Socket, code: U32, d: Socket, c: Socket, mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  match ok:
    case True{}:
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        sm : Socket & Socket & Bool <- stream_go(d, c, 1000000n)
        ok2 : Bool <- stream_close(sm)
        fin : FtpRes() <- ftp_resp(s)
        ftp_stream_finish(fin, mlsd)
    case False{}:
      do IO<Ftp & Result<&1, &1, U32 & String, Unit>>:
        Socket.close(d)
        IO.pure(Ftp & Result<&1, &1, U32 & String, Unit>, (Ftp{s, mlsd}, Fail{(code, "FTP RETR failed")}))

def ftp_stream_finish(m: FtpRes(), mlsd: Bool) -> IO(Ftp & Result<&1, &1, U32 & String, Unit>):
  (s, r) = m
  IO.pure(Ftp & Result<&1, &1, U32 & String, Unit>, (Ftp{s, mlsd}, Done{Unit{}}))

@unsafe def ftp_quit(ftp: Ftp) -> IO(Unit):
  match ftp:
    case Ftp{s, mlsd}:
      do IO<Unit>:
        m : FtpRes() <- ftp_cmd(s, "QUIT")
        ftp_sock_close(m)

def ftp_sock_close(m: FtpRes()) -> IO(Unit):
  (s, r) = m
  Socket.close(s)