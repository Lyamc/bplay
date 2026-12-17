# Unified bdb-backed metadata store (bplay.wal). Share passwords are encrypted
# with a per-install key from bplay.key; legacy plaintext share records are
# transparently accepted and rewritten encrypted on the next save.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ./db.bend as D
import ../vendor/databases/bdb/bdb_engine/Json.bend as J

type Share is Data:
  S{id: String, name: String, scheme: String, host: String, share: String, path: String, user: String, pass: String, domain: String, host_name: String}

type Hist is Data:
  H{uri: String, title: String, pos: String, dur: String, at: String}

type Track is Data:
  T{uri: String, title: String, dur: String}

# ---------------------------------------------------------------- bdb store

def db_file(data: String) -> String:
  U.join_path(data, "bplay.wal")

def open_store(data: String) -> IO(D.Db):
  D.open(db_file(data))

def json_pick(m: Maybe<&2, J.JsonVal>) -> String:
  match m:
    case Some{J.JStr{v}}:
      v
    case _:
      ""

def json_field(doc: String, +path: String) -> String:
  json_pick(J.json_extract(doc, path))

def share_of_json_key(+key: String, +doc: String) -> Maybe<&2, Share>:
  +id : String = json_field(doc, "id")
  +raw : String = json_field(doc, "pass")
  +enc : Bool = String.eq(json_field(doc, "passEnc"), "true")
  +pass : String = Bool.pick(String, enc, D.dec(raw, key), raw)
  Bool.pick(Maybe<&2, Share>, String.is_empty(id), None{},
    Some{S{id, json_field(doc, "name"), json_field(doc, "scheme"),
           json_field(doc, "host"), json_field(doc, "share"),
           json_field(doc, "path"), json_field(doc, "user"),
           pass, json_field(doc, "domain"),
           json_field(doc, "hostName")}})

def hist_of_json(+doc: String) -> Maybe<&2, Hist>:
  +uri : String = json_field(doc, "uri")
  Bool.pick(Maybe<&2, Hist>, String.is_empty(uri), None{},
    Some{H{uri, json_field(doc, "title"), json_field(doc, "pos"),
           json_field(doc, "dur"), json_field(doc, "at")}})

def track_of_json(+doc: String) -> Maybe<&2, Track>:
  +uri : String = json_field(doc, "uri")
  Bool.pick(Maybe<&2, Track>, String.is_empty(uri), None{},
    Some{T{uri, json_field(doc, "title"), json_field(doc, "dur")}})

def share_store_json_key(+key: String, +s: Share) -> String:
  match s:
    case S{id, name, scheme, host, share, path, user, pass, domain, host_name}:
      +has_pass : Bool = Bool.not(String.eq(pass, ""))
      +stored_pass : String = Bool.pick(String, has_pass, D.enc(pass, key), "")
      +enc_flag : String = Bool.pick(String, has_pass, "true", "false")
      "{\"id\":" ++ U.json_str(id) ++ ",\"name\":" ++ U.json_str(name)
      ++ ",\"scheme\":" ++ U.json_str(scheme) ++ ",\"host\":" ++ U.json_str(host)
      ++ ",\"share\":" ++ U.json_str(share) ++ ",\"path\":" ++ U.json_str(path)
      ++ ",\"user\":" ++ U.json_str(user) ++ ",\"pass\":" ++ U.json_str(stored_pass)
      ++ ",\"passEnc\":\"" ++ enc_flag ++ "\""
      ++ ",\"domain\":" ++ U.json_str(domain) ++ ",\"hostName\":" ++ U.json_str(host_name) ++ "}"

def hist_store_json(+h: Hist) -> String:
  match h:
    case H{uri, title, pos, dur, at}:
      "{\"uri\":" ++ U.json_str(uri) ++ ",\"title\":" ++ U.json_str(title)
      ++ ",\"pos\":" ++ U.json_str(pos) ++ ",\"dur\":" ++ U.json_str(dur)
      ++ ",\"at\":" ++ U.json_str(at) ++ "}"

def track_store_json(+t: Track) -> String:
  match t:
    case T{uri, title, dur}:
      "{\"uri\":" ++ U.json_str(uri) ++ ",\"title\":" ++ U.json_str(title)
      ++ ",\"dur\":" ++ U.json_str(dur) ++ "}"

def pad6(n: Nat) -> String:
  +s : String = Nat.show(n)
  String.repeat("0", Nat.sub(6n, Nat.min(6n, String.length(s)))) ++ s

def index_key(i: Nat) -> String:
  pad6(i)

# ---------------------------------------------------------------- files

@unsafe def read_finish(m: File & Result<&1, &1, U32 & String, List<&2, U32>>) -> IO(String):
  (f, r) = m
  match r:
    case Done{bs}:
      do IO<String>:
        File.close(f)
        return U.str(bs)
    case Fail{e}:
      do IO<String>:
        File.close(f)
        return ""

def read_content(f: File) -> IO(String):
  do IO<String>:
    got : File & Result<&1, &1, U32 & String, List<&2, U32>> <- File.read_bytes(f, 8388608)
    read_finish(got)

def read_open(opened: Result<&1, &1, U32 & String, File>) -> IO(String):
  match opened:
    case Done{f}:
      read_content(f)
    case Fail{e}:
      IO.pure(String, "")

def read_file(path: String) -> IO(String):
  do IO<String>:
    opened : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
    read_open(opened)

@unsafe def write_finish(m: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (f, r) = m
  File.close(f)

def write_open(opened: Result<&1, &1, U32 & String, File>, text: String) -> IO(Unit):
  match opened:
    case Done{f}:
      do IO<Unit>:
        w : File & Result<&1, &1, U32 & String, Unit> <- File.write(f, text)
        write_finish(w)
    case Fail{e}:
      IO.pure(Unit, Unit{})

def write_file(path: String, text: String) -> IO(Unit):
  do IO<Unit>:
    opened : Result<&1, &1, U32 & String, File> <- File.open(path, "w")
    write_open(opened, text)

def append_file(path: String, text: String) -> IO(Unit):
  do IO<Unit>:
    opened : Result<&1, &1, U32 & String, File> <- File.open(path, "a")
    write_open(opened, text)

def ends_nl_go(empty: Bool, +s: String) -> Bool:
  match empty:
    case True{}:
      False{}
    case False{}:
      String.eq(String.drop(s, Nat.sub(String.length(s), 1n)), "\n")

def ends_nl(+s: String) -> Bool:
  +empty : Bool = String.eq(s, "")
  ends_nl_go(empty, s)

# Append one record without gluing it onto an existing last line.  Rewrites
# (delete, reorder) use join_lines, which has no trailing newline, so a plain
# `existing ++ line` used to merge the new record into the previous one and
# make it invisible to the loader.
def append_record(+path: String, +line: String) -> IO(Unit):
  do IO<Unit>:
    +existing : String <- read_file(path)
    +sep : String = Bool.pick(String, Bool.or(String.eq(existing, ""), ends_nl(existing)), "", "\n")
    write_file(path, existing ++ sep ++ line)

# ---------------------------------------------------------------- text codecs

def nth_str(xs: List<&2, String>, i: Nat, d: String) -> String:
  Maybe.default(&2, String, List.get(&2, String, xs, i), d)

def dec(+s: String) -> String:
  U.url_decode(U.utf8(s))

def join_tab(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      match t:
        case Nil{}:
          h
        case _ <> _:
          h ++ "\t" ++ join_tab(t)

# ---------------------------------------------------------------- shares

def shares_path(data: String) -> String:
  U.join_path(data, "shares.tsv")

@unsafe def parse_share_lines(lines: List<&2, String>) -> List<&2, Share>:
  match lines:
    case Nil{}:
      Nil{}
    case +l <> rest:
      parse_share_if(String.eq(l, ""), l, rest)

@unsafe def parse_share_if(blank: Bool, l: String, rest: List<&2, String>) -> List<&2, Share>:
  match blank:
    case True{}:
      parse_share_lines(rest)
    case False{}:
      parse_share_line(l) <> parse_share_lines(rest)

def parse_share_line(line: String) -> Share:
  +fs = String.split(line, '\t')
  S{dec(nth_str(fs, 0n, "")), dec(nth_str(fs, 1n, "")), dec(nth_str(fs, 2n, "smb")), dec(nth_str(fs, 3n, "")), dec(nth_str(fs, 4n, "")), dec(nth_str(fs, 5n, "")), dec(nth_str(fs, 6n, "")), dec(nth_str(fs, 7n, "")), dec(nth_str(fs, 8n, "")), dec(nth_str(fs, 9n, ""))}

def enc(+s: Share) -> String:
  match s:
    case S{id, name, scheme, host, share, path, user, pass, domain, host_name}:
      join_tab([U.url_encode(id), U.url_encode(name), U.url_encode(scheme), U.url_encode(host), U.url_encode(share), U.url_encode(path), U.url_encode(user), U.url_encode(pass), U.url_encode(domain), U.url_encode(host_name)])

def share_json(+s: Share) -> String:
  match s:
    case S{id, name, scheme, host, share, path, user, pass, domain, host_name}:
      "{\"id\":" ++ U.json_str(id) ++ ",\"name\":" ++ U.json_str(name) ++ ",\"scheme\":" ++ U.json_str(scheme) ++ ",\"host\":" ++ U.json_str(host) ++ ",\"hostName\":" ++ U.json_str(host_name) ++ ",\"share\":" ++ U.json_str(share) ++ ",\"path\":" ++ U.json_str(path) ++ ",\"user\":" ++ U.json_str(user) ++ ",\"domain\":" ++ U.json_str(domain) ++ ",\"hasPass\":" ++ Bool.pick(String, String.eq(pass, ""), "false", "true") ++ "}"

def shares_json(xs: List<&2, Share>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      match t:
        case Nil{}:
          share_json(h)
        case _ <> _:
          share_json(h) ++ "," ++ shares_json(t)

# ---------------------------------------------------------------- generic load/save

def join_lines(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      match t:
        case Nil{}:
          h
        case _ <> _:
          h ++ "\n" ++ join_lines(t)

def load_list(path: String) -> IO(List<&2, String>):
  do IO<List<&2, String>>:
    text : String <- read_file(path)
    return String.split(text, '\n')

def write_list(path: String, +xs: List<&2, String>) -> IO(Unit):
  write_file(path, join_lines(xs))

def share_or_empty(m: Maybe<&2, Share>) -> List<&2, Share>:
  match m:
    case Some{s}:
      [s]
    case None{}:
      Nil{}

def json_list_shares(+key: String, +docs: List<&2, String>, +acc: List<&2, Share>) -> List<&2, Share>:
  match docs:
    case Nil{}:
      List.reverse(&2, Share, acc)
    case d <> t:
      json_list_shares(key, t, List.append(&2, Share, share_or_empty(share_of_json_key(key, d)), acc))

# ---------------------------------------------------------------- share key

def key_path(data: String) -> String:
  U.join_path(data, "bplay.key")

def rand_pick(r: Result<&1, &1, U32 & String, U32>) -> String:
  match r:
    case Done{v}:
      Nat.show(U32.to_nat(v))
    case Fail{e}:
      "0"

def key_part(i: Nat, +acc: String) -> IO(String):
  match i:
    case 0n:
      IO.pure(String, acc)
    case 1n+k:
      do IO<String>:
        r : Result<&1, &1, U32 & String, U32> <- IO.random_u32()
        key_part(k, acc ++ rand_pick(r) ++ ":")

def text_val(+text: String) -> String:
  match text:
    case SNil{}:
      ""
    case SCon{h, t}:
      SCon{h, t}

def key_create(+data: String) -> IO(Unit):
  do IO<Unit>:
    gen : String <- key_part(10n, "")
    write_file(key_path(data), gen)

def key_if(+data: String, +text: String, create: Bool) -> IO(String):
  match text:
    case SNil{}:
      match create:
        case True{}:
          do IO<String>:
            z : Unit <- key_create(data)
            txt : String <- read_file(key_path(data))
            IO.pure(String, text_val(txt))
        case False{}:
          IO.pure(String, "")
    case SCon{h, t}:
      IO.pure(String, SCon{h, t})

def load_key_opt(+data: String) -> IO(String):
  do IO<String>:
    text : String <- read_file(key_path(data))
    key_if(data, text, False{})

def store_key(+data: String) -> IO(String):
  do IO<String>:
    text : String <- read_file(key_path(data))
    key_if(data, text, True{})

def load_shares(+data: String) -> IO(List<&2, Share>):
  do IO<List<&2, Share>>:
    key : String <- load_key_opt(data)
    db : D.Db <- open_store(data)
    return json_list_shares(key, D.all_sorted(db, "shares"), Nil{})

# Kept as the stable entry point; the db read is a single WAL replay, so the
# old 8x8ms retry loop is gone.
def load_shares_stable(+data: String) -> IO(List<&2, Share>):
  load_shares(data)

def put_share_one(+key: String, db: D.Db, h: Share) -> D.Db:
  match h:
    case S{+id, _, _, _, _, _, _, _, _, _}:
      D.put(db, "shares", id, share_store_json_key(key, h))

def put_shares_go(+xs: List<&2, Share>, db: D.Db, +key: String) -> D.Db:
  match xs:
    case Nil{}:
      db
    case h <> t:
      put_shares_go(t, put_share_one(key, db, h), key)

def save_shares(+data: String, xs: List<&2, Share>) -> IO(Unit):
  do IO<Unit>:
    key : String <- store_key(data)
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = put_shares_go(xs, D.clear(db0, "shares"), key)
    D.save(db1)

def append_share(+data: String, s: Share) -> IO(Unit):
  do IO<Unit>:
    key : String <- store_key(data)
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = put_share_one(key, db0, s)
    D.save(db1)

def delete_share(data: String, +id: String) -> IO(Unit):
  do IO<Unit>:
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = D.delete(db0, "shares", id)
    D.save(db1)

# ---------------------------------------------------------------- share records

def share_id_of(+s: Share) -> String:
  match s:
    case S{+id, +name, +scheme, +host, +share, +path, +user, +pass, +domain, +host_name}:
      id

@unsafe def find_share(xs: List<&2, Share>, +id: String) -> Maybe<&2, Share>:
  match xs:
    case Nil{}:
      None{}
    case +s <> t:
      find_share_eq(String.eq(share_id_of(s), id), s, t, id)

# Used when a settings import rewrites a share without a password: keep the
# credential already stored for that id instead of clearing it.
def share_pass_of(+s: Share) -> String:
  match s:
    case S{+id, +name, +scheme, +host, +share, +path, +user, +pass, +domain, +host_name}:
      pass

@unsafe def pass_of_shares(xs: List<&2, Share>, +id: String) -> String:
  match xs:
    case Nil{}:
      ""
    case +h <> t:
      pass_of_shares_if(String.eq(share_id_of(h), id), h, t, id)

@unsafe def pass_of_shares_if(same: Bool, h: Share, t: List<&2, Share>, +id: String) -> String:
  match same:
    case True{}:
      share_pass_of(h)
    case False{}:
      pass_of_shares(t, id)

@unsafe def find_share_eq(same: Bool, s: Share, t: List<&2, Share>, id: String) -> Maybe<&2, Share>:
  match same:
    case True{}:
      Some{s}
    case False{}:
      find_share(t, id)

# ---------------------------------------------------------------- history

@unsafe def parse_hist_lines(lines: List<&2, String>) -> List<&2, Hist>:
  match lines:
    case Nil{}:
      Nil{}
    case +l <> rest:
      parse_hist_if(String.eq(l, ""), l, rest)

@unsafe def parse_hist_if(blank: Bool, l: String, rest: List<&2, String>) -> List<&2, Hist>:
  match blank:
    case True{}:
      parse_hist_lines(rest)
    case False{}:
      parse_hist_line(l) <> parse_hist_lines(rest)

def parse_hist_line(line: String) -> Hist:
  +fs = String.split(line, '\t')
  H{dec(nth_str(fs, 0n, "")), dec(nth_str(fs, 1n, "")), dec(nth_str(fs, 2n, "0")), dec(nth_str(fs, 3n, "0")), dec(nth_str(fs, 4n, "0"))}

# History is newest-first, and the player writes a position every few seconds.
# The share id in `smb://<id>/...` changes when a share is edited, so key a
# record by the path inside the share plus its title, not by the raw URI.
# This collapses intervals, repeated plays and share edits to one RECENT row.
def uri_inside(+uri: String) -> String:
  +parts = String.split(uri, '/')
  String.join(List.drop(&2, String, parts, 3n), "/")

def hist_key(+uri: String, +title: String) -> String:
  uri_inside(uri) ++ "|" ++ title

@unsafe def hist_has_key(xs: List<&2, Hist>, +key: String) -> Bool:
  match xs:
    case Nil{}:
      False{}
    case +h <> t:
      hist_has_key_one(h, t, key)

@unsafe def hist_has_key_one(h: Hist, t: List<&2, Hist>, +key: String) -> Bool:
  match h:
    case H{+uri, +title, +pos, +dur, +at}:
      hist_has_key_go(String.eq(hist_key(uri, title), key), t, key)

@unsafe def hist_has_key_go(hit: Bool, t: List<&2, Hist>, +key: String) -> Bool:
  match hit:
    case True{}:
      True{}
    case False{}:
      hist_has_key(t, key)

@unsafe def dedupe_hist(xs: List<&2, Hist>, acc: List<&2, Hist>) -> List<&2, Hist>:
  match xs:
    case Nil{}:
      List.reverse(&2, Hist, acc)
    case +h <> t:
      dedupe_hist_one(h, t, acc)

@unsafe def dedupe_hist_one(h: Hist, t: List<&2, Hist>, +acc: List<&2, Hist>) -> List<&2, Hist>:
  match h:
    case H{+uri, +title, +pos, +dur, +at}:
      dedupe_hist_go(hist_has_key(acc, hist_key(uri, title)), H{uri, title, pos, dur, at}, t, acc)

@unsafe def dedupe_hist_go(seen: Bool, h: Hist, t: List<&2, Hist>, acc: List<&2, Hist>) -> List<&2, Hist>:
  match seen:
    case True{}:
      dedupe_hist(t, acc)
    case False{}:
      dedupe_hist(t, h <> acc)

# Remove every older record for `key` before writing the new position, so the
# file does not grow by one line every five seconds of playback.
@unsafe def drop_hist_key(xs: List<&2, Hist>, +key: String) -> List<&2, Hist>:
  match xs:
    case Nil{}:
      Nil{}
    case +h <> t:
      drop_hist_key_one(h, t, key)

@unsafe def drop_hist_key_one(h: Hist, t: List<&2, Hist>, +key: String) -> List<&2, Hist>:
  match h:
    case H{+uri, +title, +pos, +dur, +at}:
      drop_hist_key_if(String.eq(hist_key(uri, title), key), H{uri, title, pos, dur, at}, t, key)

@unsafe def drop_hist_key_if(hit: Bool, h: Hist, t: List<&2, Hist>, +key: String) -> List<&2, Hist>:
  match hit:
    case True{}:
      drop_hist_key(t, key)
    case False{}:
      h <> drop_hist_key(t, key)

def enc_hist(+h: Hist) -> String:
  match h:
    case H{uri, title, pos, dur, at}:
      join_tab([U.url_encode(uri), U.url_encode(title), U.url_encode(pos), U.url_encode(dur), U.url_encode(at)])

def hist_json(+h: Hist) -> String:
  match h:
    case H{uri, title, pos, dur, at}:
      "{\"uri\":" ++ U.json_str(uri) ++ ",\"title\":" ++ U.json_str(title) ++ ",\"pos\":" ++ pos ++ ",\"dur\":" ++ dur ++ ",\"at\":" ++ at ++ "}"

def hist_json_list(xs: List<&2, Hist>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      match t:
        case Nil{}:
          hist_json(h)
        case _ <> _:
          hist_json(h) ++ "," ++ hist_json_list(t)

# ---------------------------------------------------------------- playlist

@unsafe def parse_track_lines(lines: List<&2, String>) -> List<&2, Track>:
  match lines:
    case Nil{}:
      Nil{}
    case +l <> rest:
      parse_track_if(String.eq(l, ""), l, rest)

@unsafe def parse_track_if(blank: Bool, l: String, rest: List<&2, String>) -> List<&2, Track>:
  match blank:
    case True{}:
      parse_track_lines(rest)
    case False{}:
      parse_track_line(l) <> parse_track_lines(rest)

def parse_track_line(line: String) -> Track:
  +fs = String.split(line, '\t')
  T{dec(nth_str(fs, 0n, "")), dec(nth_str(fs, 1n, "")), dec(nth_str(fs, 2n, "0"))}

def enc_track(+t: Track) -> String:
  match t:
    case T{uri, title, dur}:
      join_tab([U.url_encode(uri), U.url_encode(title), U.url_encode(dur)])

def track_json(+t: Track) -> String:
  match t:
    case T{uri, title, dur}:
      "{\"uri\":" ++ U.json_str(uri) ++ ",\"title\":" ++ U.json_str(title) ++ ",\"duration\":" ++ dur ++ "}"

def track_json_list(xs: List<&2, Track>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> t:
      match t:
        case Nil{}:
          track_json(h)
        case _ <> _:
          track_json(h) ++ "," ++ track_json_list(t)

def track_at(xs: List<&2, Track>, i: Nat) -> Maybe<&2, Track>:
  List.get(&2, Track, xs, i)

@unsafe def track_drop_go(drop: Bool, h: Track, t: List<&2, Track>, i: Nat) -> List<&2, Track>:
  match drop:
    case True{}:
      t
    case False{}:
      h <> track_drop(t, Nat.sub(i, 1n))

@unsafe def track_drop(xs: List<&2, Track>, +i: Nat) -> List<&2, Track>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      track_drop_go(Nat.is_eq(i, 0n), h, t, i)

@unsafe def track_insert_go(ins: Bool, h: Track, tail: List<&2, Track>, t: Track, to: Nat) -> List<&2, Track>:
  match ins:
    case True{}:
      t <> h <> tail
    case False{}:
      h <> track_insert(tail, t, Nat.sub(to, 1n))

@unsafe def track_insert(xs: List<&2, Track>, t: Track, +to: Nat) -> List<&2, Track>:
  match xs:
    case Nil{}:
      [t]
    case h <> tail:
      track_insert_go(Nat.is_eq(to, 0n), h, tail, t, to)

def track_move_go(m: Maybe<&2, Track>, xs: List<&2, Track>, from: Nat, to: Nat) -> List<&2, Track>:
  match m:
    case None{}:
      xs
    case Some{t}:
      track_insert(track_drop(xs, from), t, to)

@unsafe def track_move(+xs: List<&2, Track>, +from: Nat, to: Nat) -> List<&2, Track>:
  track_move_go(track_at(xs, from), xs, from, to)

@unsafe def shares_text(xs: List<&2, Share>) -> String:
  join_lines(enc_lines(xs))

def enc_lines(xs: List<&2, Share>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      enc(h) <> enc_lines(t)

@unsafe def drop_share(xs: List<&2, Share>, +id: String) -> List<&2, Share>:
  match xs:
    case Nil{}:
      Nil{}
    case +h <> t:
      drop_share_if(String.eq(share_id_of(h), id), h, t, id)

@unsafe def drop_share_if(hit: Bool, h: Share, t: List<&2, Share>, id: String) -> List<&2, Share>:
  match hit:
    case True{}:
      t
    case False{}:
      h <> drop_share(t, id)

def path_of_share(+s: Share) -> String:
  match s:
    case S{id, name, scheme, host, share, path, user, pass, domain, host_name}:
      scheme ++ "://" ++ host ++ "/" ++ share ++ path

@unsafe def hist_text(xs: List<&2, Hist>) -> String:
  join_lines(hist_lines(xs))

def hist_lines(xs: List<&2, Hist>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      enc_hist(h) <> hist_lines(t)

def take_hist(n: Nat, xs: List<&2, Hist>) -> List<&2, Hist>:
  match n:
    case 0n:
      Nil{}
    case 1n+k:
      match xs:
        case Nil{}:
          Nil{}
        case h <> t:
          h <> take_hist(k, t)

def track_lines(xs: List<&2, Track>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      enc_track(h) <> track_lines(t)

@unsafe def track_text(xs: List<&2, Track>) -> String:
  join_lines(track_lines(xs))

# ---------------------------------------------------------------- config

@unsafe def cfg_get(+key: String, text: String) -> U32:
  cfg_get_lines(key, String.split(text, '\n'))

@unsafe def cfg_get_lines(+key: String, lines: List<&2, String>) -> U32:
  match lines:
    case Nil{}:
      0
    case +l <> t:
      cfg_get_line(key, l, t)

@unsafe def cfg_get_line(+key: String, line: String, +t: List<&2, String>) -> U32:
  +fs = String.split(line, '\t')
  +first = nth_str(fs, 0n, "")
  +hit : Bool = String.eq(first, "")
  +k = dec(first)
  +same : Bool = String.eq(k, key)
  +v : U32 = U.parse_u32(dec(nth_str(fs, 1n, "0")))
  Bool.pick(U32, hit, cfg_get_lines(key, t),
    Bool.pick(U32, same, v, cfg_get_lines(key, t)))

@unsafe def cfg_json(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case +l <> t:
      cfg_json_if(String.eq(l, ""), l, t)

@unsafe def cfg_json_if(blank: Bool, l: String, t: List<&2, String>) -> String:
  match blank:
    case True{}:
      cfg_json(t)
    case False{}:
      cfg_one(l, t)

@unsafe def cfg_one(l: String, t: List<&2, String>) -> String:
  +fs = String.split(l, '\t')
  +key = dec(nth_str(fs, 0n, ""))
  +val = dec(nth_str(fs, 1n, ""))
  cfg_tail(U.json_str(key) ++ ":" ++ U.json_str(val), t)

def cfg_empty(xs: List<&2, String>) -> Bool:
  match xs:
    case Nil{}:
      True{}
    case +l <> t:
      # config.tsv ends with a newline, so split() leaves a final blank line.
      # Treating it as content puts a trailing comma in /api/config JSON.
      Bool.and(String.eq(l, ""), cfg_empty(t))

@unsafe def cfg_tail(+head: String, +t: List<&2, String>) -> String:
  cfg_tail_go(cfg_empty(t), head, t)

@unsafe def cfg_tail_go(empty: Bool, +head: String, t: List<&2, String>) -> String:
  match empty:
    case True{}:
      head
    case False{}:
      head ++ "," ++ cfg_json(t)

# Replaces the value for `key`, keeping every other line.
@unsafe def cfg_set_text(text: String, +key: String, +value: String) -> String:
  cfg_set_lines(String.split(text, '\n'), U.url_encode(key), U.url_encode(value), key, value)

@unsafe def cfg_set_lines(lines: List<&2, String>, +ek: String, +ev: String, +key: String, +value: String) -> String:
  join_lines(cfg_rewrite(lines, ek, ev, key, value))

@unsafe def cfg_rewrite(xs: List<&2, String>, +ek: String, +ev: String, +key: String, +value: String) -> List<&2, String>:
  match xs:
    case Nil{}:
      [ek ++ "\t" ++ ev]
    case +h <> t:
      cfg_rewrite_if(String.eq(h, ""), String.starts_with(h, ek ++ "\t"), h, t, ek, ev, key, value)

@unsafe def cfg_rewrite_if(blank: Bool, hit: Bool, h: String, t: List<&2, String>, +ek: String, +ev: String, +key: String, +value: String) -> List<&2, String>:
  match blank:
    case True{}:
      cfg_rewrite(t, ek, ev, key, value)
    case False{}:
      match hit:
        case True{}:
          (ek ++ "\t" ++ ev) <> t
        case False{}:
          h <> cfg_rewrite(t, ek, ev, key, value)

# ---------------------------------------------------------------- db history

def hist_or_empty(m: Maybe<&2, Hist>) -> List<&2, Hist>:
  match m:
    case Some{h}:
      [h]
    case None{}:
      Nil{}

def json_list_hist(+docs: List<&2, String>, +acc: List<&2, Hist>) -> List<&2, Hist>:
  match docs:
    case Nil{}:
      List.reverse(&2, Hist, acc)
    case d <> t:
      json_list_hist(t, List.append(&2, Hist, hist_or_empty(hist_of_json(d)), acc))

def load_hist(data: String) -> IO(List<&2, Hist>):
  do IO<List<&2, Hist>>:
    db : D.Db <- open_store(data)
    return json_list_hist(D.all_sorted(db, "history"), Nil{})

def put_hist_go(+xs: List<&2, Hist>, +i: Nat, db: D.Db) -> D.Db:
  match xs:
    case Nil{}:
      db
    case h <> t:
      put_hist_go(t, Nat.add(i, 1n), D.put(db, "history", index_key(i), hist_store_json(h)))

def save_hist(data: String, xs: List<&2, Hist>) -> IO(Unit):
  do IO<Unit>:
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = put_hist_go(xs, 0n, D.clear(db0, "history"))
    D.save(db1)

def hist_prepend(h: Hist, xs: List<&2, Hist>) -> List<&2, Hist>:
  match h:
    case H{+uri, +title, pos, dur, at}:
      H{uri, title, pos, dur, at} <> take_hist(200n, drop_hist_key(xs, hist_key(uri, title)))

def append_hist(+data: String, h: Hist) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, Hist> <- load_hist(data)
    save_hist(data, hist_prepend(h, xs))

def delete_hist(+data: String, +key: String) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, Hist> <- load_hist(data)
    save_hist(data, drop_hist_key(xs, key))

def clear_hist(data: String) -> IO(Unit):
  do IO<Unit>:
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = D.clear(db0, "history")
    D.save(db1)

# ---------------------------------------------------------------- db playlist

def track_or_empty(m: Maybe<&2, Track>) -> List<&2, Track>:
  match m:
    case Some{t}:
      [t]
    case None{}:
      Nil{}

def json_list_track(+docs: List<&2, String>, +acc: List<&2, Track>) -> List<&2, Track>:
  match docs:
    case Nil{}:
      List.reverse(&2, Track, acc)
    case d <> t:
      json_list_track(t, List.append(&2, Track, track_or_empty(track_of_json(d)), acc))

def load_playlist(data: String) -> IO(List<&2, Track>):
  do IO<List<&2, Track>>:
    db : D.Db <- open_store(data)
    return json_list_track(D.all_sorted(db, "playlist"), Nil{})

def put_track_go(+xs: List<&2, Track>, +i: Nat, db: D.Db) -> D.Db:
  match xs:
    case Nil{}:
      db
    case h <> t:
      put_track_go(t, Nat.add(i, 1n), D.put(db, "playlist", index_key(i), track_store_json(h)))

def save_playlist(data: String, xs: List<&2, Track>) -> IO(Unit):
  do IO<Unit>:
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = put_track_go(xs, 0n, D.clear(db0, "playlist"))
    D.save(db1)

def append_track(+data: String, t: Track) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, Track> <- load_playlist(data)
    save_playlist(data, List.append(&2, Track, xs, [t]))

def drop_track_at(+data: String, +i: Nat) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, Track> <- load_playlist(data)
    save_playlist(data, track_drop(xs, i))

def move_track_at(+data: String, +from: Nat, to: Nat) -> IO(Unit):
  do IO<Unit>:
    xs : List<&2, Track> <- load_playlist(data)
    save_playlist(data, track_move(xs, from, to))

def clear_playlist(data: String) -> IO(Unit):
  do IO<Unit>:
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = D.clear(db0, "playlist")
    D.save(db1)

# ---------------------------------------------------------------- db config

def cfg_line(p: D.DbPair) -> String:
  match p:
    case D.P{k, v}:
      U.url_encode(k) ++ "\t" ++ U.url_encode(v) ++ "\n"

def cfg_lines(+ps: List<&2, D.DbPair>, +acc: String) -> String:
  match ps:
    case Nil{}:
      acc
    case h <> t:
      cfg_lines(t, acc ++ cfg_line(h))

# Reads the settings table through the WAL at the core's working directory.
type StreamCfg is Data:
  SC{limit: U32, mode: U32, pace: U32}

def cfg_stream(+text: String) -> StreamCfg:
  SC{cfg_get("bandwidth_kbps", text), cfg_get("cache_refresh", text), cfg_get("cache_pace", text)}

def sc_limit(sc: StreamCfg) -> U32:
  match sc:
    case SC{l, _, _}:
      l

def sc_mode(sc: StreamCfg) -> U32:
  match sc:
    case SC{_, m, _}:
      m

def sc_pace(sc: StreamCfg) -> U32:
  match sc:
    case SC{_, _, p}:
      p

def cfg_text_at(data: String) -> IO(String):
  do IO<String>:
    db : D.Db <- D.open(db_file(data))
    return cfg_lines(D.pairs_of_store(db, "settings"), "")

def cfg_text() -> IO(String):
  cfg_text_at(".")

def maybe_or(m: Maybe<&2, String>, d: String) -> String:
  match m:
    case Some{v}:
      v
    case None{}:
      d

def cfg_get_db(data: String, +key: String) -> IO(String):
  do IO<String>:
    db : D.Db <- open_store(data)
    return maybe_or(D.get(db, "settings", key), "")

def cfg_set(data: String, +key: String, +value: String) -> IO(Unit):
  do IO<Unit>:
    db0 : D.Db <- open_store(data)
    +db1 : D.Db = D.put(db0, "settings", key, value)
    D.save(db1)

