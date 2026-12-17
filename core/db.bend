# Unified Bend storage (Phase 2).
#
# One durable bdb store (`bplay.wal`) holds every table the app used to split
# across SharedPreferences, ProfileStore and the TSV files. Each table is a
# key/value pair of TEXT cells; records are JSON documents in the value cell.
# Writes append one WAL record, so updating one setting no longer rewrites 120
# keys, and a crash replays to the last committed record.
import Base
import ../vendor/databases/bdb/bdb_storage/Protocol.bend as S
import ../vendor/databases/bdb/bdb_sql/Protocol.bend as SQL
import ../vendor/databases/bdb/bdb_value/Protocol.bend as V
import ../vendor/databases/bdb/bdb_engine/Crypto.bend as Crypto

type Db is Data:
  Db{store: S.Store, path: String}

def table_names() -> List<&2, String>:
  ["shares", "history", "playlist", "favourites", "settings",
   "profiles", "media_prefs", "thumbs"]

def col_key() -> SQL.ColumnDef:
  SQL.ColumnDef{"k", "TEXT", True{}, True{}, True{}, False{}, None{}}

def col_val() -> SQL.ColumnDef:
  SQL.ColumnDef{"v", "TEXT", False{}, False{}, False{}, False{}, None{}}

def schema() -> List<&2, SQL.ColumnDef>:
  [col_key(), col_val()]

# ---------------------------------------------------------------- schema

def create_table_go(store: S.Store, +name: String, exists: Bool) -> S.Store:
  match exists:
    case True{}:
      store
    case False{}:
      +t : S.Table = S.Table{name, schema(), Map.new(&2, S.Row)}
      S.wal_append(S.put_table(store, t), "CREATE", name, S.encode_cols(schema()))

def ensure_acc(+names: List<&2, String>, +store: S.Store) -> S.Store:
  match names:
    case Nil{}:
      store
    case n <> t:
      ensure_acc(t, create_table_go(store, n, S.table_exists(store, n)))

def ensure_all(store: S.Store) -> S.Store:
  ensure_acc(table_names(), store)

# ---------------------------------------------------------------- records

type KeyScan is Data:
  KFound{rid: U32}
  KMore{}

type ValScan is Data:
  VFound{v: String}
  VMore{}

def key_eq_scan(rid: U32, eq: Bool) -> KeyScan:
  match eq:
    case True{}:
      KFound{rid}
    case False{}:
      KMore{}

def key_cell(cell: V.SqlValue, +key: String, rid: U32) -> KeyScan:
  match cell:
    case V.Str{kk}:
      key_eq_scan(rid, String.eq(kk, key))
    case _:
      KMore{}

def key_pick(scan: KeyScan, next: Maybe<&2, U32>) -> Maybe<&2, U32>:
  match scan:
    case KFound{rid}:
      Some{rid}
    case KMore{}:
      next

def key_row(+rows: List<&2, S.Row>, +key: String) -> Maybe<&2, U32>:
  match rows:
    case Nil{}:
      None{}
    case r <> t:
      match r:
        case S.Row{rid, cells}:
          match cells:
            case k <> _ <> Nil{}:
              key_pick(key_cell(k, key, rid), key_row(t, key))
            case _:
              key_row(t, key)

def val_eq_scan(v: String, eq: Bool) -> ValScan:
  match eq:
    case True{}:
      VFound{v}
    case False{}:
      VMore{}

def value_cell(cell: V.SqlValue, +key: String, tkey: String) -> ValScan:
  match cell:
    case V.Str{kk}:
      val_eq_scan(tkey, String.eq(kk, key))
    case _:
      VMore{}

def val_pick(scan: ValScan, next: Maybe<&2, String>) -> Maybe<&2, String>:
  match scan:
    case VFound{v}:
      Some{v}
    case VMore{}:
      next

def value_pair(k: V.SqlValue, v: V.SqlValue, +key: String, next: Maybe<&2, String>) -> Maybe<&2, String>:
  match v:
    case V.Str{vv}:
      val_pick(value_cell(k, key, vv), next)
    case _:
      next

def value_row(+rows: List<&2, S.Row>, +key: String) -> Maybe<&2, String>:
  match rows:
    case Nil{}:
      None{}
    case r <> t:
      match r:
        case S.Row{_, cells}:
          match cells:
            case k <> v <> Nil{}:
              value_pair(k, v, key, value_row(t, key))
            case _:
              value_row(t, key)

def list_cell(cell: V.SqlValue) -> String:
  match cell:
    case V.Str{vv}:
      vv
    case _:
      ""

def list_go(+rows: List<&2, S.Row>, +acc: List<&2, String>) -> List<&2, String>:
  match rows:
    case Nil{}:
      acc
    case r <> t:
      match r:
        case S.Row{_, cells}:
          match cells:
            case _ <> v <> Nil{}:
              list_go(t, list_cell(v) <> acc)
            case _:
              list_go(t, acc)

def table_of(store: S.Store, +name: String) -> S.Table:
  S.table_lookup(store, name)

def put_new(store: S.Store, +name: String, +key: String, +val: String, p: U32 & S.Store) -> S.Store:
  (rid, +s1) = p
  +row : S.Row = S.Row{rid, [V.Str{key}, V.Str{val}]}
  +t = S.table_lookup(s1, name)
  S.wal_append(S.put_table(s1, S.rows_insert(t, row)), "INSERT", name, S.encode_row(row))

def put_go(+store: S.Store, +name: String, +key: String, +val: String, found: Maybe<&2, U32>) -> S.Store:
  match found:
    case Some{rid}:
      +row : S.Row = S.Row{rid, [V.Str{key}, V.Str{val}]}
      +t = S.table_lookup(store, name)
      S.wal_append(S.put_table(store, S.rows_update(t, row)), "UPDATE", name, S.encode_row(row))
    case None{}:
      put_new(store, name, key, val, S.next_rowid(store))

def put(db: Db, +name: String, +key: String, +val: String) -> Db:
  match db:
    case Db{+store, path}:
      +t = table_of(store, name)
      +found = key_row(S.rows_list(t), key)
      Db{put_go(store, name, key, val, found), path}

def get(db: Db, +name: String, +key: String) -> Maybe<&2, String>:
  match db:
    case Db{store, _}:
      value_row(S.rows_list(table_of(store, name)), key)

def delete_go(+store: S.Store, +name: String, +key: String, found: Maybe<&2, U32>) -> S.Store:
  match found:
    case None{}:
      store
    case Some{+rid}:
      +t = S.table_lookup(store, name)
      S.wal_append(S.put_table(store, S.rows_delete(t, rid)), "DELETE", name, U32.show(rid))

def delete(db: Db, +name: String, +key: String) -> Db:
  match db:
    case Db{+store, path}:
      +found = key_row(S.rows_list(table_of(store, name)), key)
      Db{delete_go(store, name, key, found), path}

def clear(db: Db, +name: String) -> Db:
  match db:
    case Db{+store, path}:
      +t = S.table_lookup(store, name)
      +empty : S.Table = S.Table{name, S.table_columns(t), Map.new(&2, S.Row)}
      +s1 = S.wal_append(store, "TRUNCATE", name, "")
      Db{S.put_table(s1, empty), path}

type DbPair is Data:
  P{k: String, v: String}

def pair_add(m: Maybe<&2, DbPair>, +acc: List<&2, DbPair>) -> List<&2, DbPair>:
  match m:
    case Some{p}:
      p <> acc
    case None{}:
      acc

def pair_vals(k: V.SqlValue, v: V.SqlValue) -> Maybe<&2, DbPair>:
  match k v:
    case V.Str{kk} V.Str{vv}:
      Some{P{kk, vv}}
    case _ _:
      None{}

def pair_of_row(r: S.Row) -> Maybe<&2, DbPair>:
  match r:
    case S.Row{_, cells}:
      match cells:
        case k <> v <> Nil{}:
          pair_vals(k, v)
        case _:
          None{}

def pairs_rows(+rows: List<&2, S.Row>, +acc: List<&2, DbPair>) -> List<&2, DbPair>:
  match rows:
    case Nil{}:
      acc
    case r <> t:
      pairs_rows(t, pair_add(pair_of_row(r), acc))

def pair_le(a: DbPair, b: DbPair) -> Bool:
  match a b:
    case P{ka, _} P{kb, _}:
      String.is_le(ka, kb)

def vals_of(+ps: List<&2, DbPair>, +acc: List<&2, String>) -> List<&2, String>:
  match ps:
    case Nil{}:
      acc
    case P{_, v} <> t:
      vals_of(t, v <> acc)

def pairs_of_store(db: Db, +name: String) -> List<&2, DbPair>:
  match db:
    case Db{store, _}:
      List.sort(~DbPair, ~pair_le, pairs_rows(S.rows_list(table_of(store, name)), Nil{}))

def all_sorted(db: Db, +name: String) -> List<&2, String>:
  match db:
    case Db{store, _}:
      +ps = List.sort(~DbPair, ~pair_le, pairs_rows(S.rows_list(table_of(store, name)), Nil{}))
      List.reverse(&2, String, vals_of(ps, Nil{}))

def store_of(db: Db) -> S.Store:
  match db:
    case Db{store, _}:
      store

def all(db: Db, +name: String) -> List<&2, String>:
  match db:
    case Db{store, _}:
      List.reverse(&2, String, list_go(S.rows_list(table_of(store, name)), Nil{}))

def key_cell_out(cell: V.SqlValue) -> String:
  match cell:
    case V.Str{kk}:
      kk
    case _:
      ""

def fold_keys(+rows: List<&2, S.Row>, +acc: List<&2, String>) -> List<&2, String>:
  match rows:
    case Nil{}:
      List.reverse(&2, String, acc)
    case r <> t:
      match r:
        case S.Row{_, cells}:
          match cells:
            case k <> _ <> Nil{}:
              fold_keys(t, key_cell_out(k) <> acc)
            case _:
              fold_keys(t, acc)

def keys(db: Db, +name: String) -> List<&2, String>:
  fold_keys(S.rows_list(table_of(store_of(db), name)), Nil{})
# ---------------------------------------------------------------- crypto

def enc(+plain: String, +key: String) -> String:
  Crypto.enc_text(plain, key)

def dec(+cipher: String, +key: String) -> String:
  Crypto.dec_text(cipher, key)

# ---------------------------------------------------------------- IO

# In-memory dictionary with the full schema (tests, import staging).
def empty() -> Db:
  Db{ensure_all(S.empty_store()), ""}

def open(+path: String) -> IO(Db):  do IO<Db>:
    store : S.Store <- S.recover_store(path)
    ready : S.Store = ensure_all(store)
    IO.pure(Db, Db{ready, path})

def save(db: Db) -> IO(Unit):
  match db:
    case Db{store, path}:
      S.save_wal(path, S.wal_compact(store))

def save_now(+db: Db) -> IO(Db):
  do IO<Db>:
    save(db)
    return db
