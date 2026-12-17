# Pure library folder connection grouping.
#
# A user library can mix local phone folders (content://, file://) and multiple
# folders from one or more network shares (smb://<shareId>/..., ftp://...,
# http://...). Folders under the same network share collapse into a single
# ConnGroup so the backend opens one network connection per share instead of
# one per folder.
import Base

type ConnGroup is Data:
  G{key: String, uris: List<&2, String>}

def is_net_scheme(+s: String) -> Bool:
  +lo : String = String.to_lower(s)
  Bool.or(String.eq(lo, "smb:"),
    Bool.or(String.eq(lo, "ftp:"),
      Bool.or(String.eq(lo, "ftps:"),
        Bool.or(String.eq(lo, "http:"), String.eq(lo, "https:")))))

def conn_key_parts(parts: List<&2, String>) -> String:
  match parts:
    case +sc <> "" <> +id <> _:
      Bool.pick(String, Bool.and(is_net_scheme(sc), Bool.not(String.is_empty(id))),
        String.to_lower(sc) ++ "//" ++ id,
        "")
    case _:
      ""

# Network connection identity ("scheme://shareId") for a URI, or "" for local paths.
def conn_key(uri: String) -> String:
  conn_key_parts(String.split(String.trim(uri), '/'))

def is_local_uri(uri: String) -> Bool:
  String.is_empty(conn_key(uri))

def has_str(+x: String, xs: List<&2, String>) -> Bool:
  match xs:
    case Nil{}:
      False{}
    case h <> t:
      Bool.or(String.eq(x, h), has_str(x, t))

def append_uniq(+uri: String, +xs: List<&2, String>) -> List<&2, String>:
  Bool.pick(List<&2, String>, has_str(uri, xs), xs, List.append(&2, String, xs, [uri]))

def insert_group(groups: List<&2, ConnGroup>, +key: String, +uri: String) -> List<&2, ConnGroup>:
  match groups:
    case Nil{}:
      [G{key, [uri]}]
    case G{+k, +us} <> +rest:
      Bool.pick(List<&2, ConnGroup>, String.eq(k, key),
        G{k, append_uniq(uri, us)} <> rest,
        G{k, us} <> insert_group(rest, key, uri))

def add_uri_with_key(groups: List<&2, ConnGroup>, +key: String, +uri: String, is_local: Bool) -> List<&2, ConnGroup>:
  match is_local:
    case True{}:
      groups
    case False{}:
      insert_group(groups, key, uri)

def add_uri(groups: List<&2, ConnGroup>, +uri: String) -> List<&2, ConnGroup>:
  +k : String = conn_key(uri)
  add_uri_with_key(groups, k, uri, String.is_empty(k))

def group_acc(uris: List<&2, String>, acc: List<&2, ConnGroup>) -> List<&2, ConnGroup>:
  match uris:
    case Nil{}:
      acc
    case h <> t:
      group_acc(t, add_uri(acc, h))

# Group network folder URIs by share connection identity; local URIs are skipped.
def group_connections(uris: List<&2, String>) -> List<&2, ConnGroup>:
  group_acc(uris, Nil{})

def network_conn_count(uris: List<&2, String>) -> Nat:
  List.length(&2, ConnGroup, group_connections(uris))

def local_count_step(is_loc: Bool, rest: Nat) -> Nat:
  match is_loc:
    case True{}:
      1n+rest
    case False{}:
      rest

def local_folder_count(uris: List<&2, String>) -> Nat:
  match uris:
    case Nil{}:
      0n
    case h <> t:
      local_count_step(is_local_uri(h), local_folder_count(t))
