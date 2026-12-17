# Minimal credentials-file support: read a TOML file of the form
#
#   [nas.example.com]
#   user = "alice"
#   pass = "secret"
#
# The section name is the host (or a label). The first `user`/`pass` pair is
# used. Intentionally small: no TOML dependency beyond the string helpers in
# util.bend and the file reader in store.bend.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ./store.bend as S

type Creds is Data:
  C{host: String, user: String, pass: String}

def creds_res() -> Type:
  Result<&1, &1, U32 & String, Creds>

# Text between the first pair of double quotes, or "" when there is none.
def quoted_end(+rest: String, +e: Maybe<&2, Nat>) -> String:
  match e:
    case None{}:
      ""
    case Some{j}:
      String.take(rest, j)

def quoted_from(+s: String, +q: Maybe<&2, Nat>) -> String:
  match q:
    case None{}:
      ""
    case Some{i}:
      +rest : String = String.drop(s, Nat.add(i, 1n))
      +e : Maybe<&2, Nat> = U.index_of(rest, "\"")
      quoted_end(rest, e)

def quoted(+s: String) -> String:
  +q : Maybe<&2, Nat> = U.index_of(s, "\"")
  quoted_from(s, q)

# Host from a `[section]` line, or "" for any other line.
def toml_host_end(+line: String, +e: Maybe<&2, Nat>) -> String:
  match e:
    case None{}:
      ""
    case Some{i}:
      String.take(String.drop(line, 1n), Nat.sub(i, 1n))

def toml_host_go(+line: String, +b: Bool) -> String:
  match b:
    case False{}:
      ""
    case True{}:
      +e : Maybe<&2, Nat> = U.index_of(line, "]")
      toml_host_end(line, e)

def toml_host(+line: String) -> String:
  +b : Bool = String.starts_with(line, "[")
  toml_host_go(line, b)

# Value of a `key = "..."` line, or "" when the key does not match.
def toml_field_go(+line: String, +b: Bool) -> String:
  match b:
    case False{}:
      ""
    case True{}:
      quoted(line)

def toml_field(+key: String, +line: String) -> String:
  +prefix : String = String.append(String.append(key, " "), "=")
  +b : Bool = String.starts_with(line, prefix)
  toml_field_go(line, b)

# Non-empty string test.
def has(s: String) -> Bool:
  Bool.pick(Bool, String.is_empty(s), False{}, True{})

@unsafe def parse_lines(+lines: List<&2, String>, +host: String, +user: String, +pass: String) -> Creds:
  match lines:
    case Nil{}:
      C{host, user, pass}
    case line <> rest:
      +h : String = toml_host(line)
      +u : String = toml_field("user", line)
      +p : String = toml_field("pass", line)
      parse_lines(rest,
        Bool.pick(String, String.eq(h, ""), host, h),
        Bool.pick(String, String.eq(u, ""), user, u),
        Bool.pick(String, String.eq(p, ""), pass, p))

@unsafe def load_check(c: Creds) -> IO(creds_res()):
  IO.pure(creds_res(), Done{c})

@unsafe def loaded(+text: String) -> IO(creds_res()):
  +c : Creds = parse_lines(String.split(text, '\n'), "", "", "")
  load_check(c)

@unsafe def load(+path: String) -> IO(creds_res()):
  do IO<creds_res()>:
    text : String <- S.read_file(path)
    loaded(text)
