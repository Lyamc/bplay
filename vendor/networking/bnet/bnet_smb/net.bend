# Shared media vocabulary: browse entries, URI parsing, kind classification,
# sorting, subtitle sibling matching and best-effort LAN discovery (NetBIOS
# node-status over UDP; Bend's UDP has no broadcast option, so the local /24
# is scanned with unicast queries).
import Base
import ./util.bend as U

type Entry is Data:
  E{name: String, uri: String, dir: Bool, size_lo: U32, size_hi: U32, kind: String, mtime: U32}

type Host is Data:
  H{name: String, ip: String, kind: String}

type Uri is Data:
  U{scheme: String, id: String, path: String}

# Byte range. Offsets are 64-bit (lo/hi). `open` is bytes=N- (no end).
# `suffix` is bytes=-N (last N bytes). `want` is false when no Range header.
type Rng is Data:
  R{start_lo: U32, start_hi: U32, end_lo: U32, end_hi: U32, want: Bool, open: Bool, suffix: Bool}

# Resolved inclusive window against a known 64-bit size.
type Win is Data:
  W{start_lo: U32, start_hi: U32, end_lo: U32, end_hi: U32}

# Ledger for SMB session reuse: second lookup of the same key is a hit and
# does not increment `opens` (the connect count).
type Hold is Data:
  Hold{key: String, opens: U32}

def rng_none() -> Rng:
  R{0, 0, 0, 0, False{}, False{}, False{}}

def range_suffix(p: U32 & U32) -> Rng:
  (elo, ehi) = p
  R{0, 0, elo, ehi, True{}, False{}, True{}}

def range_closed_end(slo: U32, shi: U32, p: U32 & U32) -> Rng:
  (elo, ehi) = p
  R{slo, shi, elo, ehi, True{}, False{}, False{}}

def range_closed(open: Bool, slo: U32, shi: U32, end_raw: String) -> Rng:
  match open:
    case True{}:
      R{slo, shi, 0, 0, True{}, True{}, False{}}
    case False{}:
      range_closed_end(slo, shi, U.parse_u64(end_raw))

def range_from(p: U32 & U32, +end_raw: String) -> Rng:
  (slo, shi) = p
  range_closed(String.is_empty(end_raw), slo, shi, end_raw)

def range_from_to(+bits: List<&2, String>) -> Rng:
  range_from(U.parse_u64(U.at_str(bits, 0n)), String.trim(U.at_str(bits, 1n)))

def range_spec_go(suffix: Bool, spec: String) -> Rng:
  match suffix:
    case True{}:
      range_suffix(U.parse_u64(String.drop(spec, 1n)))
    case False{}:
      range_from_to(String.split(spec, '-'))

def range_spec(+spec: String) -> Rng:
  range_spec_go(String.starts_with(spec, "-"), spec)

def range_value(+l: String) -> Rng:
  +parts : List<&2, String> = String.split(l, '=')
  +spec : String = String.trim(U.at_str(parts, 1n))
  range_spec(spec)

@unsafe def range_lines(lines: List<&2, String>) -> Rng:
  match lines:
    case Nil{}:
      rng_none()
    case +l <> t:
      range_line_if(String.starts_with(String.to_lower(String.trim(l)), "range:"), l, t)

@unsafe def range_line_if(hit: Bool, l: String, t: List<&2, String>) -> Rng:
  match hit:
    case True{}:
      range_value(l)
    case False{}:
      range_lines(t)

def head_rng(head: String) -> Rng:
  range_lines(String.split(head, '\n'))

def size_last(+size_lo: U32, +size_hi: U32) -> U32 & U32:
  Bool.pick(U32 & U32, U.u64_is_zero(size_lo, size_hi), (0, 0), U.u64_sub(size_lo, size_hi, 1, 0))

def win_len_add(p: U32 & U32) -> U32 & U32:
  (dlo, dhi) = p
  U.u64_add(dlo, dhi, 1, 0)

def win_len(w: Win) -> U32 & U32:
  match w:
    case W{slo, shi, elo, ehi}:
      win_len_add(U.u64_sub(elo, ehi, slo, shi))

def clamp_to_last(+vlo: U32, +vhi: U32, +last_lo: U32, +last_hi: U32) -> U32 & U32:
  Bool.pick(U32 & U32, U.u64_is_le(vlo, vhi, last_lo, last_hi), (vlo, vhi), (last_lo, last_hi))

def resolve_order(ok: Bool, slo: U32, shi: U32, elo: U32, ehi: U32, +last_lo: U32, +last_hi: U32) -> Win:
  match ok:
    case True{}:
      W{slo, shi, elo, ehi}
    case False{}:
      W{last_lo, last_hi, last_lo, last_hi}

def resolve_open_e2(+s2lo: U32, +s2hi: U32, +e2lo: U32, +e2hi: U32, last_lo: U32, last_hi: U32) -> Win:
  resolve_order(U.u64_is_le(s2lo, s2hi, e2lo, e2hi), s2lo, s2hi, e2lo, e2hi, last_lo, last_hi)

def resolve_open_e(s2lo: U32, s2hi: U32, ep: U32 & U32, last_lo: U32, last_hi: U32) -> Win:
  (e2lo, e2hi) = ep
  resolve_open_e2(s2lo, s2hi, e2lo, e2hi, last_lo, last_hi)

def resolve_open_go(open: Bool, s2lo: U32, s2hi: U32, elo: U32, ehi: U32, +last_lo: U32, +last_hi: U32) -> Win:
  match open:
    case True{}:
      W{s2lo, s2hi, last_lo, last_hi}
    case False{}:
      resolve_open_e(s2lo, s2hi, clamp_to_last(elo, ehi, last_lo, last_hi), last_lo, last_hi)

def resolve_open_s(sp: U32 & U32, open: Bool, elo: U32, ehi: U32, last_lo: U32, last_hi: U32) -> Win:
  (s2lo, s2hi) = sp
  resolve_open_go(open, s2lo, s2hi, elo, ehi, last_lo, last_hi)

def resolve_open(open: Bool, slo: U32, shi: U32, elo: U32, ehi: U32, +last_lo: U32, +last_hi: U32) -> Win:
  resolve_open_s(clamp_to_last(slo, shi, last_lo, last_hi), open, elo, ehi, last_lo, last_hi)

def resolve_suffix_sub(p: U32 & U32, last_lo: U32, last_hi: U32) -> Win:
  (slo, shi) = p
  W{slo, shi, last_lo, last_hi}

def resolve_suffix_win(whole: Bool, nlo: U32, nhi: U32, size_lo: U32, size_hi: U32, last_lo: U32, last_hi: U32) -> Win:
  match whole:
    case True{}:
      W{0, 0, last_lo, last_hi}
    case False{}:
      resolve_suffix_sub(U.u64_sub(size_lo, size_hi, nlo, nhi), last_lo, last_hi)

def resolve_suffix(suffix: Bool, slo: U32, shi: U32, +elo: U32, +ehi: U32, open: Bool, +size_lo: U32, +size_hi: U32, last_lo: U32, last_hi: U32) -> Win:
  match suffix:
    case True{}:
      resolve_suffix_win(U.u64_is_ge(elo, ehi, size_lo, size_hi), elo, ehi, size_lo, size_hi, last_lo, last_hi)
    case False{}:
      resolve_open(open, slo, shi, elo, ehi, last_lo, last_hi)

def resolve_want(want: Bool, slo: U32, shi: U32, elo: U32, ehi: U32, open: Bool, suffix: Bool, size_lo: U32, size_hi: U32, last_lo: U32, last_hi: U32) -> Win:
  match want:
    case False{}:
      W{0, 0, last_lo, last_hi}
    case True{}:
      resolve_suffix(suffix, slo, shi, elo, ehi, open, size_lo, size_hi, last_lo, last_hi)

def resolve_last(last: U32 & U32, slo: U32, shi: U32, elo: U32, ehi: U32, want: Bool, open: Bool, suffix: Bool, size_lo: U32, size_hi: U32) -> Win:
  (last_lo, last_hi) = last
  resolve_want(want, slo, shi, elo, ehi, open, suffix, size_lo, size_hi, last_lo, last_hi)

def resolve_range(rng: Rng, +size_lo: U32, +size_hi: U32) -> Win:
  match rng:
    case R{slo, shi, elo, ehi, want, open, suffix}:
      resolve_last(size_last(size_lo, size_hi), slo, shi, elo, ehi, want, open, suffix, size_lo, size_hi)

def rng_want(rng: Rng) -> Bool:
  match rng:
    case R{slo, shi, elo, ehi, want, open, suffix}:
      want

# READ length: min(remaining, negotiated max_read). A zero max_read falls
# back to 64 KiB so a missing negotiate field still streams.
def chunk_len(+rem_lo: U32, rem_hi: U32, +max_read: U32) -> U32:
  +cap : U32 = Bool.pick(U32, U32.is_eq(max_read, 0), 65536, max_read)
  +fits : Bool = Bool.and(U32.is_eq(rem_hi, 0), U32.is_le(rem_lo, cap))
  Bool.pick(U32, fits, rem_lo, cap)

def hold_empty() -> Hold:
  Hold{"", 0}

def hold_key(+host: String, +share: String, +user: String, +domain: String) -> String:
  host ++ "|" ++ share ++ "|" ++ user ++ "|" ++ domain

def hold_take_hit(hit: Bool, k: String, n: U32, key: String) -> Hold & Bool:
  match hit:
    case True{}:
      (Hold{k, n}, True{})
    case False{}:
      (Hold{key, U32.add(n, 1)}, False{})

def hold_take(+h: Hold, +key: String) -> Hold & Bool:
  match h:
    case Hold{k, n}:
      +hit : Bool = Bool.and(Bool.not(String.is_empty(k)), String.eq(k, key))
      hold_take_hit(hit, k, n, key)

def hold_opens(h: Hold) -> U32:
  match h:
    case Hold{k, n}:
      n

# ---------------------------------------------------------------- kinds

def ext_in(+ext: String, xs: List<&2, String>) -> Bool:
  match xs:
    case Nil{}:
      False{}
    case h <> t:
      Bool.pick(Bool, String.eq(h, ext), True{}, ext_in(ext, t))

def videos() -> List<&2, String>:
  ["mkv", "mp4", "avi", "mov", "wmv", "flv", "webm", "m4v", "mpg", "mpeg", "ts", "m2ts", "3gp", "ogv", "vob", "rmvb"]

def audios() -> List<&2, String>:
  ["mp3", "flac", "wav", "ogg", "oga", "m4a", "aac", "wma", "opus", "ape", "alac", "aiff", "mid", "midi", "mka"]

def images() -> List<&2, String>:
  ["jpg", "jpeg", "png", "gif", "bmp", "webp"]

def subs() -> List<&2, String>:
  ["srt", "ass", "ssa", "sub", "idx", "vtt", "smi"]

def ext_of(+name: String) -> String:
  Bool.pick(String, String.contains(name, "."),
    String.to_lower(Maybe.default(&2, String, List.last(&2, String, String.split(name, '.')), "")),
    "")

def kind_ext(+ext: String) -> String:
  Bool.pick(String, ext_in(ext, videos()), "video", Bool.pick(String, ext_in(ext, audios()), "audio", Bool.pick(String, ext_in(ext, images()), "image", Bool.pick(String, ext_in(ext, subs()), "sub", "other"))))

def kind_for(+name: String, dir: Bool) -> String:
  Bool.pick(String, dir, "dir", kind_ext(ext_of(name)))

def is_sub_kind(kind: String) -> Bool:
  String.eq(kind, "sub")

def dent_skip(+name: String) -> Bool:
  Bool.or(String.eq(name, "."), String.eq(name, ".."))

# ---------------------------------------------------------------- entries

def mk_entry_at(+name: String, +dir: Bool, size_lo: U32, size_hi: U32, base_uri: String, mtime: U32) -> Entry:
  E{name, U.join_path(base_uri, U.url_encode_seg(name)), dir, size_lo, size_hi, kind_for(name, dir), mtime}

def mk_entry(+name: String, +dir: Bool, size_lo: U32, size_hi: U32, base_uri: String) -> Entry:
  mk_entry_at(name, dir, size_lo, size_hi, base_uri, 0)

def entry_le(a: Entry, b: Entry) -> Bool:
  match a:
    case E{an, au, +ad, alo, ahi, ak, am}:
      match b:
        case E{bn, bu, bd, blo, bhi, bk, bm}:
          Bool.pick(Bool, Bool.not(Bool.xor(ad, bd)), Bool.not(Cmp.is_gt(String.order(String.to_lower(an), String.to_lower(bn)))), ad)

def sort_entries(xs: List<&2, Entry>) -> List<&2, Entry>:
  List.sort(~Entry, ~entry_le, xs)

def entry_json(+e: Entry) -> String:
  match e:
    case E{name, uri, dir, size_lo, size_hi, kind, mtime}:
      "{\"name\":" ++ U.json_str(name) ++ ",\"uri\":" ++ U.json_str(uri) ++ ",\"dir\":" ++ Bool.pick(String, dir, "true", "false") ++ ",\"size\":" ++ U.u64_show(size_lo, size_hi) ++ ",\"kind\":" ++ U.json_str(kind) ++ ",\"mtime\":" ++ U32.show(mtime) ++ "}"

def entries_json_go(xs: List<&2, Entry>, acc: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      String.join(List.reverse(&2, String, acc), ",")
    case h <> t:
      entries_json_go(t, entry_json(h) <> acc)

def entries_json(xs: List<&2, Entry>) -> String:
  entries_json_go(xs, Nil{})

def hosts_json_go(xs: List<&2, Host>, acc: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      String.join(List.reverse(&2, String, acc), ",")
    case h <> t:
      match h:
        case H{name, ip, kind}:
          hosts_json_go(t, ("{\"name\":" ++ U.json_str(name) ++ ",\"ip\":" ++ U.json_str(ip) ++ ",\"kind\":" ++ U.json_str(kind) ++ "}") <> acc)

def hosts_json(xs: List<&2, Host>) -> String:
  hosts_json_go(xs, Nil{})

# ---------------------------------------------------------------- URIs

@unsafe def uri_rest(+uri: String, +i: Nat) -> Uri:
  +rest : String = String.drop(uri, Nat.add(i, 3n))
  +scheme : String = String.to_lower(String.take(uri, i))
  Bool.pick(Uri, String.eq(scheme, "file"), U{"file", "", U.url_decode_path(U.utf8(rest))}, uri_share(scheme, rest))

@unsafe def uri_share(+scheme: String, +rest: String) -> Uri:
  uri_share_go(U.index_of(rest, "/"), scheme, rest)

def uri_share_go(m: Maybe<&2, Nat>, +scheme: String, +rest: String) -> Uri:
  match m:
    case Some{+j}:
      U{scheme, String.take(rest, j), U.url_decode_path(U.utf8(String.drop(rest, Nat.add(j, 1n))))}
    case None{}:
      U{scheme, rest, ""}

@unsafe def parse_uri(+uri: String) -> Uri:
  parse_uri_go(U.index_of(uri, "://"), uri)

def parse_uri_go(m: Maybe<&2, Nat>, +uri: String) -> Uri:
  match m:
    case Some{i}:
      uri_rest(uri, i)
    case None{}:
      U{"file", "", uri}

def last_char_go(s: String, +c: Char, +i: Nat, +last: Maybe<&2, Nat>) -> Maybe<&2, Nat>:
  match s:
    case SNil{}:
      last
    case SCon{h, t}:
      last_char_go(t, c, 1n+i, Bool.pick(Maybe<&2, Nat>, U32.is_eq(Char.to_u32(h), Char.to_u32(c)), Some{i}, last))

def last_char(s: String, c: Char) -> Maybe<&2, Nat>:
  last_char_go(s, c, 0n, None{})

# The URI of the directory containing this URI (root maps to itself).
@unsafe def parent_uri(+uri: String) -> String:
  parent_uri_go(parse_uri(uri), uri)

@unsafe def parent_uri_go(u: Uri, +uri: String) -> String:
  match u:
    case U{scheme, id, path}:
      Bool.pick(String, String.eq(path, ""), uri, parent_cut(uri))

@unsafe def parent_cut(+uri: String) -> String:
  parent_cut_go(last_char(uri, '/'), uri)

def parent_cut_go(m: Maybe<&2, Nat>, +uri: String) -> String:
  match m:
    case Some{i}:
      String.take(uri, i)
    case None{}:
      uri

# One walk. `+uri` plus `last_char` frees the tail cells and the later
# `String.drop` reads them again, which is the segfault after a range.
def name_rev(s: String, acc: String) -> String:
  match s:
    case SNil{}:
      acc
    case SCon{h, t}:
      name_rev(t, SCon{h, acc})

@unsafe def name_walk(s: String, cur: String) -> String:
  match s:
    case SNil{}:
      name_rev(cur, SNil{})
    case SCon{+h, t}:
      name_slash(Char.is_eq(h, '/'), h, t, cur)

@unsafe def name_slash(slash: Bool, h: Char, t: String, cur: String) -> String:
  match slash:
    case True{}:
      name_clear(cur, t)
    case False{}:
      name_walk(t, SCon{h, cur})

@unsafe def name_clear(cur: String, t: String) -> String:
  match cur:
    case SNil{}:
      name_walk(t, SNil{})
    case SCon{h, r}:
      name_clear_h(Char.to_u32(h), r, t)

@unsafe def name_clear_z(z: Bool, r: String, t: String) -> String:
  match z:
    case True{}:
      name_clear(r, t)
    case False{}:
      name_clear(r, t)

@unsafe def name_clear_h(n: U32, r: String, t: String) -> String:
  name_clear_z(U32.is_eq(n, 0), r, t)

@unsafe def name_of(uri: String) -> String:
  name_walk(uri, SNil{})

@unsafe def strip_ext(+name: String) -> String:
  strip_ext_go(last_char(name, '.'), name)

def strip_ext_go(m: Maybe<&2, Nat>, +name: String) -> String:
  match m:
    case Some{i}:
      String.take(name, i)
    case None{}:
      name

def media_base(uri: String) -> String:
  String.to_lower(strip_ext(U.url_decode_path(U.utf8(name_of(uri)))))

def sub_matches(mbase: String, e: Entry) -> Bool:
  match e:
    case E{name, uri, dir, size_lo, size_hi, kind, mtime}:
      Bool.pick(Bool, Bool.and(is_sub_kind(kind), Bool.not(dir)), String.starts_with(String.to_lower(strip_ext(name)), mbase), False{})

@unsafe def subs_keep(hit: Bool, h: Entry, mbase: String, t: List<&2, Entry>) -> List<&2, Entry>:
  match hit:
    case True{}:
      h <> subs_filter(mbase, t)
    case False{}:
      subs_filter(mbase, t)

@unsafe def subs_filter(+mbase: String, xs: List<&2, Entry>) -> List<&2, Entry>:
  match xs:
    case Nil{}:
      Nil{}
    case +h <> t:
      subs_keep(sub_matches(mbase, h), h, mbase, t)

# ---------------------------------------------------------------- discovery

def nbstat_query() -> List<&2, U32>:
  U.concat_bytes([[76, 80, 0, 16, 0, 1, 0, 0, 0, 0, 0, 0, 32, 67, 75], List.replicate(U32, 30n, 65), [0, 0, 33, 0, 1]])

@unsafe def parse_inet(+text: String) -> Maybe<&2, String>:
  parse_inet_go(U.index_of(text, "inet "), text)

@unsafe def parse_inet_go(m: Maybe<&2, Nat>, text: String) -> Maybe<&2, String>:
  match m:
    case Some{i}:
      parse_inet_cut(String.drop(text, Nat.add(i, 5n)))
    case None{}:
      None{}

@unsafe def parse_inet_cut(+s: String) -> Maybe<&2, String>:
  parse_inet_cut_go(U.index_of(s, "/"), s)

def parse_inet_cut_go(m: Maybe<&2, Nat>, s: String) -> Maybe<&2, String>:
  match m:
    case Some{j}:
      Some{String.take(s, j)}
    case None{}:
      None{}

@unsafe def parse_ipconfig(+text: String) -> Maybe<&2, String>:
  parse_ipconfig_go(U.index_of(text, "IPv4 Address"), text)

@unsafe def parse_ipconfig_go(m: Maybe<&2, Nat>, text: String) -> Maybe<&2, String>:
  match m:
    case Some{i}:
      parse_ipconfig_colon(String.drop(text, i))
    case None{}:
      None{}

@unsafe def parse_ipconfig_colon(+s: String) -> Maybe<&2, String>:
  parse_ipconfig_colon_go(U.index_of(s, ": "), s)

@unsafe def parse_ipconfig_colon_go(m: Maybe<&2, Nat>, s: String) -> Maybe<&2, String>:
  match m:
    case Some{j}:
      parse_ipconfig_end(String.drop(s, Nat.add(j, 2n)))
    case None{}:
      None{}

@unsafe def parse_ipconfig_end(+s: String) -> Maybe<&2, String>:
  parse_ipconfig_end_go(U.index_of(s, "\r"), s)

def parse_ipconfig_end_go(m: Maybe<&2, Nat>, +s: String) -> Maybe<&2, String>:
  match m:
    case Some{k}:
      Some{String.trim(String.take(s, k))}
    case None{}:
      Some{String.trim(s)}

@unsafe def local_ip_result(r: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Maybe<&2, String>:
  match r:
    case Done{p}:
      local_ip_out(p)
    case Fail{e}:
      None{}

def local_ip_out(p: U32 & (String & String)) -> Maybe<&2, String>:
  (code, outs) = p
  (out, err) = outs
  parse_inet(out)

@unsafe def local_ip_win(r: Result<&1, &1, U32 & String, U32 & (String & String)>) -> Maybe<&2, String>:
  match r:
    case Done{p}:
      local_ip_win_out(p)
    case Fail{e}:
      None{}

def local_ip_win_out(p: U32 & (String & String)) -> Maybe<&2, String>:
  (code, outs) = p
  (out, err) = outs
  parse_ipconfig(out)

# Legacy protocol opt-ins. Both default to off: SMB1 and NTLMv1 are insecure
# and must only be enabled explicitly for legacy servers.
@unsafe def env_flag(name: String) -> IO(Bool):
  do IO<Bool>:
    env : Result<&1, &1, U32 & String, String> <- IO.get_env(name)
    env_flag_value(env)

@unsafe def env_flag_value(env: Result<&1, &1, U32 & String, String>) -> IO(Bool):
  match env:
    case Done{+v}:
      +s : String = String.to_upper(String.trim(v))
      IO.pure(Bool, Bool.or(String.eq(s, "1"), String.eq(s, "YES")))
    case Fail{e}:
      IO.pure(Bool, False{})

def allow_smb1() -> IO(Bool): env_flag("BPLAY_ALLOW_SMB1")
def allow_ntlmv1() -> IO(Bool): env_flag("BPLAY_ALLOW_NTLMV1")

# Per-install bearer token supplied by the app through the environment.
@unsafe def read_token() -> IO(String):
  do IO<String>:
    env : Result<&1, &1, U32 & String, String> <- IO.get_env("BPLAY_TOKEN")
    read_token_env(env)

@unsafe def read_token_env(env: Result<&1, &1, U32 & String, String>) -> IO(String):
  match env:
    case Done{+v}:
      IO.pure(String, String.trim(v))
    case Fail{e}:
      IO.pure(String, "")

# Address the HTTP API listens on. Defaults to all interfaces so a DLNA/UPnP
# renderer on the LAN can fetch streams. The app may override with BPLAY_BIND.
@unsafe def bind_addr() -> IO(String):
  do IO<String>:
    env : Result<&1, &1, U32 & String, String> <- IO.get_env("BPLAY_BIND")
    bind_addr_env(env)

@unsafe def bind_addr_env(env: Result<&1, &1, U32 & String, String>) -> IO(String):
  match env:
    case Done{+v}:
      +blank : Bool = String.eq(v, "")
      IO.pure(String, Bool.pick(String, blank, "0.0.0.0", v))
    case Fail{e}:
      IO.pure(String, "0.0.0.0")

# Android apps have a restricted PATH, so Process.run("ip") often fails. The
# app computes its own address and passes it in BPLAY_LOCAL_IP.
@unsafe def local_ip() -> IO(Maybe<&2, String>):
  do IO<Maybe<&2, String>>:
    env : Result<&1, &1, U32 & String, String> <- IO.get_env("BPLAY_LOCAL_IP")
    local_ip_env(env)

@unsafe def local_ip_env(env: Result<&1, &1, U32 & String, String>) -> IO(Maybe<&2, String>):
  match env:
    case Done{+v}:
      local_ip_env_value(v, String.eq(v, ""))
    case Fail{e}:
      local_ip_fallback()

@unsafe def local_ip_env_value(v: String, blank: Bool) -> IO(Maybe<&2, String>):
  match blank:
    case True{}:
      local_ip_fallback()
    case False{}:
      IO.pure(Maybe<&2, String>, Some{v})

@unsafe def local_ip_fallback() -> IO(Maybe<&2, String>):
  do IO<Maybe<&2, String>>:
    r : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("/system/bin/ip", ["-4", "addr", "show", "scope", "global"], "", 65536, 3000)
    local_ip_pick(local_ip_result(r))

@unsafe def local_ip_pick(ip: Maybe<&2, String>) -> IO(Maybe<&2, String>):
  match ip:
    case Some{v}:
      IO.pure(Maybe<&2, String>, Some{v})
    case None{}:
      do IO<Maybe<&2, String>>:
        r : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("ipconfig", [], "", 65536, 3000)
        IO.pure(Maybe<&2, String>, local_ip_win(r))

@unsafe def ip_prefix(+ip: String) -> String:
  ip_prefix_go(last_char(ip, '.'), ip)

def ip_prefix_go(m: Maybe<&2, Nat>, ip: String) -> String:
  match m:
    case Some{i}:
      String.take(ip, Nat.add(i, 1n))
    case None{}:
      ""

# One node-status answer: the unique workstation name, and whether the
# host offers the server service (type 0x20) -> an SMB share candidate.
def nb_name(bs: List<&2, U32>, off: Nat) -> String:
  String.trim(U.str(U.slice(bs, off, 15n)))

def nb_scan(n: Nat, +bs: List<&2, U32>, +off: Nat, +name: String, +server: Bool) -> String & Bool:
  match n:
    case 0n:
      (name, server)
    case 1n+k:
      +ty = U.at(bs, Nat.add(off, 15n))
      +flags = U.u16be(bs, Nat.add(off, 16n))
      +nm = nb_name(bs, off)
      +is_name = Bool.and(U32.is_eq(ty, 0), Bool.and(U32.is_eq(U32.and(flags, 32768), 0), String.eq(name, "")))
      nb_scan(k, bs, Nat.add(off, 18n), Bool.pick(String, is_name, nm, name), Bool.or(server, U32.is_eq(ty, 32)))

def nb_rdata_off(bs: List<&2, U32>) -> Nat:
  Bool.pick(Nat, U32.is_eq(U.at(bs, 50n), 192), 62n, 96n)

# NBSTAT layouts vary by server; scan for the 16-byte name record whose suffix
# is 0x20 (the server service) instead of relying on fixed response offsets.
@unsafe def nb_find_smb(+bs: List<&2, U32>, +i: Nat, fuel: Nat) -> String:
  match fuel:
    case 0n:
      ""
    case 1n+f:
      +enough : Bool = Nat.is_ge(U.len_bytes(bs), Nat.add(i, 16n))
      nb_find_smb_check(bs, i, f, enough)

@unsafe def nb_find_smb_check(+bs: List<&2, U32>, +i: Nat, fuel: Nat, enough: Bool) -> String:
  match enough:
    case False{}:
      ""
    case True{}:
      +suffix : U32 = U.at(bs, Nat.add(i, 15n))
      nb_find_smb_suffix(bs, i, fuel, U32.is_eq(suffix, 32))

def nb_printable(+b: U32) -> Bool:
  Bool.and(U32.is_ge(b, 32), U32.is_le(b, 126))

@unsafe def nb_valid_name(+bs: List<&2, U32>, +i: Nat, n: Nat) -> Bool:
  match n:
    case 0n:
      True{}
    case 1n++k:
      +b : U32 = U.at(bs, Nat.add(i, k))
      Bool.and(nb_printable(b), nb_valid_name(bs, i, k))

@unsafe def nb_find_smb_suffix(+bs: List<&2, U32>, +i: Nat, fuel: Nat, hit: Bool) -> String:
  match hit:
    case True{}:
      nb_find_smb_name_ok(nb_valid_name(bs, i, 15n), bs, i, fuel)
    case False{}:
      nb_find_smb(bs, Nat.add(i, 1n), fuel)

@unsafe def nb_find_smb_name_ok(valid: Bool, +bs: List<&2, U32>, +i: Nat, fuel: Nat) -> String:
  match valid:
    case True{}:
      String.trim(U.str(U.slice(bs, i, 15n)))
    case False{}:
      nb_find_smb(bs, Nat.add(i, 1n), fuel)

@unsafe def parse_nbstat(+bs: List<&2, U32>, ip: String) -> Maybe<&2, Host>:
  +name : String = nb_find_smb(bs, 0n, U.len_bytes(bs))
  parse_nbstat_pair((name, True{}), ip)

def parse_nbstat_pair(r: String & Bool, ip: String) -> Maybe<&2, Host>:
  (+name, +server) = r
  Bool.pick(Maybe<&2, Host>, String.eq(name, ""), None{}, Some{H{name, ip, Bool.pick(String, server, "smb", "host")}})

def parse_nbstat_go(+bs: List<&2, U32>, ip: String) -> Maybe<&2, Host>:
  +rd = nb_rdata_off(bs)
  +count = U32.to_nat(U.at(bs, rd))
  parse_nbstat_pair(nb_scan(count, bs, Nat.add(rd, 1n), "", False{}), ip)

@unsafe def disc_send(s: Socket, prefix: String, i: U32) -> IO(Socket):
  do IO<Socket>:
    r : Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit> <- UDP.send_bytes_to(s, String.append(prefix, U32.show(i)), 137, nbstat_query())
    disc_send_ret(r)

def disc_send_ret(m: Socket & Result<&1, &1, (U32 & String) & List<&2, U32>, Unit>) -> IO(Socket):
  (s, r) = m
  IO.pure(Socket, s)

@unsafe def disc_send_all(s: Socket, prefix: String, +i: U32) -> IO(Socket):
  disc_send_all_go(U32.is_gt(i, 254), s, prefix, i)

@unsafe def disc_send_all_go(done: Bool, s: Socket, +prefix: String, +i: U32) -> IO(Socket):
  match done:
    case True{}:
      IO.pure(Socket, s)
    case False{}:
      do IO<Socket>:
        s2 : Socket <- disc_send(s, prefix, i)
        disc_send_all(s2, prefix, U32.add(i, 1))

@unsafe def disc_take(m: Socket & Poll<&1, &1, Result<&1, &1, U32 & String, String & U32 & List<&2, U32>>, Unit>, acc: List<&2, Host>) -> IO(Socket & List<&2, Host>):
  (s, p) = m
  match p:
    case Ready{Done{d}}:
      disc_take_host(d, s, acc)
    case Ready{Fail{e}}:
      IO.pure(Socket & List<&2, Host>, (s, acc))
    case Wait{u}:
      IO.pure(Socket & List<&2, Host>, (s, acc))

@unsafe def disc_take_host(d: String & U32 & List<&2, U32>, s: Socket, acc: List<&2, Host>) -> IO(Socket & List<&2, Host>):
  (host, port, bs) = d
  disc_take_host_go(parse_nbstat(bs, host), s, acc)

def disc_take_host_go(m: Maybe<&2, Host>, s: Socket, acc: List<&2, Host>) -> IO(Socket & List<&2, Host>):
  match m:
    case Some{h}:
      IO.pure(Socket & List<&2, Host>, (s, h <> acc))
    case None{}:
      IO.pure(Socket & List<&2, Host>, (s, acc))

@unsafe def disc_recv(s: Socket, acc: List<&2, Host>, fuel: Nat) -> IO(Socket & List<&2, Host>):
  # recv loop: each poll waits up to 100ms, fuel caps the collection window
  match fuel:
    case 0n:
      IO.pure(Socket & List<&2, Host>, (s, acc))
    case 1n+f:
      do IO<Socket & List<&2, Host>>:
        m : Socket & Poll<&1, &1, Result<&1, &1, U32 & String, String & U32 & List<&2, U32>>, Unit> <- UDP.try_recv_bytes_from(s, 2048, 100)
        p : Socket & List<&2, Host> <- disc_take(m, acc)
        disc_recv_more(p, f)

@unsafe def disc_recv_more(p: Socket & List<&2, Host>, fuel: Nat) -> IO(Socket & List<&2, Host>):
  (s, acc) = p
  disc_recv(s, acc, fuel)

def disc_finish(m: Socket & List<&2, Host>) -> IO(List<&2, Host>):
  (s, acc) = m
  do IO<List<&2, Host>>:
    Socket.close(s)
    IO.pure(List<&2, Host>, List.reverse(&2, Host, acc))

@unsafe def discover(ip: Maybe<&2, String>) -> IO(List<&2, Host>):
  match ip:
    case Some{v}:
      do IO<List<&2, Host>>:
        opened : Result<&1, &1, U32 & String, Socket> <- UDP.bind("0.0.0.0", 0)
        disc_bound(opened, ip_prefix(v))
    case None{}:
      IO.pure(List<&2, Host>, Nil{})

@unsafe def disc_bound(opened: Result<&1, &1, U32 & String, Socket>, prefix: String) -> IO(List<&2, Host>):
  match opened:
    case Done{s}:
      do IO<List<&2, Host>>:
        s2 : Socket <- disc_send_all(s, prefix, 1)
        p : Socket & List<&2, Host> <- disc_recv(s2, Nil{}, 20n)
        disc_finish(p)
    case Fail{e}:
      IO.pure(List<&2, Host>, Nil{})

def discover_hosts() -> IO(List<&2, Host>):
  do IO<List<&2, Host>>:
    ip : Maybe<&2, String> <- local_ip()
    discover(ip)