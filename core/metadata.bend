# Network safety and metadata URL policy (Phase 4.2).
# Pure SSRF allowlist: only http/https, and private/loopback/link-local hosts are
# rejected before a metadata lookup is attempted.
import Base

type Url is Data:
  U{scheme: String, host: String, path: String}

def scheme_tail(s: String, +r: String, starts: Bool) -> Maybe<&2, String>:
  match starts:
    case True{}: Some{s}
    case False{}: None{}

def scheme_check(s: String, +joined: String) -> Maybe<&2, String>:
  scheme_tail(s, joined, String.starts_with(joined, "//"))

def split_parts(parts: List<&2, String>) -> Maybe<&2, String>:
  match parts:
    case s <> rest:
      scheme_check(s, String.join(rest, ":"))
    case _:
      None{}

def split_scheme(uri: String) -> Maybe<&2, String>:
  split_parts(String.split(uri, ':'))

def scheme_pick(m: Maybe<&2, String>) -> String:
  match m:
    case Some{s}: s
    case None{}: ""

def after_pick(uri: String, s: String, empty: Bool) -> String:
  match empty:
    case True{}:
      uri
    case False{}:
      String.drop(uri, Nat.add(String.length(s), 3n))

def after_scheme(+uri: String) -> String:
  +s : String = scheme_pick(split_scheme(uri))
  after_pick(uri, s, String.is_empty(s))

def head(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}: ""
    case h <> _: h

def tail(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}: Nil{}
    case _ <> t: t

def host_part(rest: String) -> String:
  head(String.split(rest, '/'))

def strip_port(host: String) -> String:
  head(String.split(host, ':'))

def host_of(rest: String) -> String:
  strip_port(host_part(rest))

def path_pick(p: String, empty: Bool) -> String:
  match empty:
    case True{}: "/"
    case False{}: "/" ++ p

def path_of(rest: String) -> String:
  +parts : List<&2, String> = String.split(rest, '/')
  +p : String = String.join(tail(parts), "/")
  path_pick(p, String.is_empty(p))

def parse_url(+uri: String) -> Url:
  +scheme : String = scheme_pick(split_scheme(uri))
  +rest : String = after_scheme(uri)
  U{scheme, host_of(rest), path_of(rest)}

def octet_pick(m: Maybe<&2, Nat>) -> Nat:
  match m:
    case Some{n}: n
    case None{}: 300n

def octet(s: String) -> Nat:
  octet_pick(Nat.read(s))

def is_private_quad(+a: Nat, +b: Nat, +c: Nat, +d: Nat) -> Bool:
  +loop : Bool = Nat.is_eq(a, 127n)
  +ten : Bool = Nat.is_eq(a, 10n)
  +lan : Bool = Bool.and(Nat.is_eq(a, 192n), Nat.is_eq(b, 168n))
  +link : Bool = Bool.and(Nat.is_eq(a, 169n), Nat.is_eq(b, 254n))
  +cgnat : Bool = Bool.and(Nat.is_eq(a, 100n), Bool.and(Nat.is_ge(b, 64n), Nat.is_le(b, 127n)))
  +p172 : Bool = Bool.and(Nat.is_eq(a, 172n), Bool.and(Nat.is_ge(b, 16n), Nat.is_le(b, 31n)))
  +zero : Bool = Nat.is_eq(a, 0n)
  Bool.or(loop, Bool.or(ten, Bool.or(lan, Bool.or(link, Bool.or(cgnat, Bool.or(p172, zero))))))

def is_ipv4_parts(parts: List<&2, String>) -> Bool:
  match parts:
    case a <> b <> c <> d <> Nil{}:
      Bool.and(Nat.is_le(octet(a), 255n),
        Bool.and(Nat.is_le(octet(b), 255n),
          Bool.and(Nat.is_le(octet(c), 255n), Nat.is_le(octet(d), 255n))))
    case _:
      False{}

def is_ipv4(host: String) -> Bool:
  is_ipv4_parts(String.split(host, '.'))

def private_parts(parts: List<&2, String>) -> Bool:
  match parts:
    case a <> b <> c <> d <> Nil{}:
      is_private_quad(octet(a), octet(b), octet(c), octet(d))
    case _:
      False{}

def private_ip(host: String) -> Bool:
  private_parts(String.split(host, '.'))

def allowed(url: Url) -> Bool:
  match url:
    case U{+scheme, +host, _}:
      +https : Bool = String.eq(String.to_lower(scheme), "https")
      +http : Bool = String.eq(String.to_lower(scheme), "http")
      +scheme_ok : Bool = Bool.or(https, http)
      +host_ok : Bool = Bool.and(Bool.not(String.is_empty(host)), Bool.not(private_ip(host)))
      Bool.and(scheme_ok, host_ok)

def allowed_uri(uri: String) -> Bool:
  allowed(parse_url(uri))
