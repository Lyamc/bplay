import Base
import ../bdb_value/Protocol.bend as V
import ../bdb_sql/Protocol.bend as SQL

# bdb_storage: immutable radix-tree row store, multi-level B-tree page engine
# with length-prefixed serialization, genuine LRU PageCache, schema-preserving
# write-ahead log with disk persistence & crash recovery, and full DB catalog.

type Row is Data:
  Row{rowid: U32, cells: List<&2, V.SqlValue>}

type Table is Data:
  Table{name: String, columns: List<&2, SQL.ColumnDef>, rows: Map<&2, Row>}

type Index is Data:
  Index{name: String, table: String, column: String, entries: Map<&2, List<&2, U32>>}

type Page is Data:
  Page{no: U32, kind: U32, keys: List<&2, String>, vals: List<&2, String>}

type PageCache is Data:
  PageCache{cap: Nat, pages: Map<&2, Page>, order: List<&2, String>}

type TriggerDef is Data:
  TriggerDef{name: String, timing: String, event: String, table: String, body: SQL.Stmt}

type Catalog is Data:
  Catalog{
    matviews: Map<&2, SQL.Stmt>,
    sequences: Map<&2, U32>,
    roles: Map<&2, String>,
    grants: Map<&2, String>,
    schemas: Map<&2, String>,
    enums: Map<&2, List<&2, String>>,
    tablespaces: Map<&2, String>,
    policies: Map<&2, SQL.Expr>,
    rls_enabled: Map<&2, Bool>,
    event_triggers: Map<&2, String>,
    publications: Map<&2, String>,
    subscriptions: Map<&2, String>,
    fdws: Map<&2, String>,
    servers: Map<&2, String>,
    partitions: Map<&2, String>,
    gucs: Map<&2, String>,
    lobs: Map<&2, List<&2, U32>>,
    advisory_locks: Map<&2, Bool>,
    named_triggers: Map<&2, TriggerDef>
  }

def empty_catalog() -> Catalog:
  Catalog{
    Map.new(&2, SQL.Stmt),
    Map.new(&2, U32),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, List<&2, String>),
    Map.new(&2, String),
    Map.new(&2, SQL.Expr),
    Map.new(&2, Bool),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, String),
    Map.new(&2, List<&2, U32>),
    Map.new(&2, Bool),
    Map.new(&2, TriggerDef)
  }

type Store is Data:
  Store{tables: Map<&2, Table>, next_rowid: U32, wal: List<&2, String>, lsn: U32, indexes: Map<&2, Index>, views: Map<&2, SQL.Stmt>, triggers: Map<&2, SQL.Stmt>, extensions: Map<&2, String>, catalog: Catalog, pager: PageCache}

type SavepointEntry is Data:
  SavepointEntry{name: String, store: Store}

type Database is Data:
  Database{store: Store, snapshot: Maybe<&2, Store>, in_txn: Bool, savepoints: List<&2, SavepointEntry>}

def row_key(rowid: U32) -> String:
  U32.show(rowid)

def empty_cache(cap: Nat) -> PageCache:
  PageCache{cap, Map.new(&2, Page), Nil{}}

def store_tables(store: Store) -> Map<&2, Table>:
  match store:
    case Store{tables, _, _, _, _, _, _, _, _, _}:
      tables

def store_next(store: Store) -> U32:
  match store:
    case Store{_, next, _, _, _, _, _, _, _, _}:
      next

def store_wal(store: Store) -> List<&2, String>:
  match store:
    case Store{_, _, wal, _, _, _, _, _, _, _}:
      wal

def store_lsn(store: Store) -> U32:
  match store:
    case Store{_, _, _, lsn, _, _, _, _, _, _}:
      lsn

def store_indexes(store: Store) -> Map<&2, Index>:
  match store:
    case Store{_, _, _, _, indexes, _, _, _, _, _}:
      indexes

def store_views(store: Store) -> Map<&2, SQL.Stmt>:
  match store:
    case Store{_, _, _, _, _, views, _, _, _, _}:
      views

def store_triggers(store: Store) -> Map<&2, SQL.Stmt>:
  match store:
    case Store{_, _, _, _, _, _, triggers, _, _, _}:
      triggers

def store_extensions(store: Store) -> Map<&2, String>:
  match store:
    case Store{_, _, _, _, _, _, _, extensions, _, _}:
      extensions

def store_catalog(store: Store) -> Catalog:
  match store:
    case Store{_, _, _, _, _, _, _, _, cat, _}:
      cat

def store_pager(store: Store) -> PageCache:
  match store:
    case Store{_, _, _, _, _, _, _, _, _, pager}:
      pager

def table_rows(table: Table) -> Map<&2, Row>:
  match table:
    case Table{_, _, rows}:
      rows

def table_columns(table: Table) -> List<&2, SQL.ColumnDef>:
  match table:
    case Table{_, cols, _}:
      cols

def empty_table(+name: String) -> Table:
  Table{name, Nil{}, Map.new(&2, Row)}

def store_with_tables(store: Store, tables: Map<&2, Table>) -> Store:
  match store:
    case Store{_, next, wal, lsn, idx, views, trigs, exts, cat, pager}:
      Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, pager}

def store_with_indexes(store: Store, idx: Map<&2, Index>) -> Store:
  match store:
    case Store{tables, next, wal, lsn, _, views, trigs, exts, cat, pager}:
      Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, pager}

def store_with_views(store: Store, views: Map<&2, SQL.Stmt>) -> Store:
  match store:
    case Store{tables, next, wal, lsn, idx, _, trigs, exts, cat, pager}:
      Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, pager}

def store_with_catalog(store: Store, cat: Catalog) -> Store:
  match store:
    case Store{tables, next, wal, lsn, idx, views, trigs, exts, _, pager}:
      Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, pager}

def store_with_pager(store: Store, pager: PageCache) -> Store:
  match store:
    case Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, _}:
      Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, pager}

def store_with_next(store: Store, next: U32) -> Store:
  match store:
    case Store{tables, _, wal, lsn, idx, views, trigs, exts, cat, pager}:
      Store{tables, next, wal, lsn, idx, views, trigs, exts, cat, pager}

def put_extension(+store: Store, +name: String, version: String) -> Store:
  match store:
    case Store{tables, next, wal, lsn, indexes, views, triggers, extensions, cat, pager}:
      Store{tables, next, wal, lsn, indexes, views, triggers, Map.set(&2, String, extensions, name, version), cat, pager}

def put_trigger(+store: Store, +key: String, body: SQL.Stmt) -> Store:
  match store:
    case Store{tables, next, wal, lsn, indexes, views, triggers, extensions, cat, pager}:
      Store{tables, next, wal, lsn, indexes, views, Map.set(&2, SQL.Stmt, triggers, key, body), extensions, cat, pager}

def put_view(+store: Store, +name: String, query: SQL.Stmt) -> Store:
  match store:
    case Store{tables, next, wal, lsn, indexes, views, triggers, extensions, cat, pager}:
      Store{tables, next, wal, lsn, indexes, Map.set(&2, SQL.Stmt, views, name, query), triggers, extensions, cat, pager}

def empty_store() -> Store:
  Store{Map.new(&2, Table), 1, Nil{}, 0, Map.new(&2, Index), Map.new(&2, SQL.Stmt), Map.new(&2, SQL.Stmt), Map.new(&2, String), empty_catalog(), empty_cache(64n)}

def empty_db() -> Database:
  Database{empty_store(), None{}, False{}, Nil{}}

def db_store(db: Database) -> Store:
  match db:
    case Database{s, _, _, _}:
      s

def db_snapshot(db: Database) -> Maybe<&2, Store>:
  match db:
    case Database{_, snap, _, _}:
      snap

def db_in_txn(db: Database) -> Bool:
  match db:
    case Database{_, _, flag, _}:
      flag

def db_savepoints(db: Database) -> List<&2, SavepointEntry>:
  match db:
    case Database{_, _, _, sps}:
      sps

def db_with_store(db: Database, s: Store) -> Database:
  match db:
    case Database{_, snap, flag, sps}:
      Database{s, snap, flag, sps}

def db_push_savepoint(db: Database, +name: String) -> Database:
  match db:
    case Database{+s, snap, flag, sps}:
      Database{s, snap, flag, SavepointEntry{name, s} <> sps}

def sp_find(sps: List<&2, SavepointEntry>, +name: String) -> Maybe<&2, Store>:
  match sps:
    case Nil{}:
      None{}
    case SavepointEntry{n, st} <> t:
      Bool.pick(Maybe<&2, Store>, String.eq(String.to_upper(n), String.to_upper(name)), Some{st}, sp_find(t, name))

def sp_drop_until(sps: List<&2, SavepointEntry>, +name: String) -> List<&2, SavepointEntry>:
  match sps:
    case Nil{}:
      Nil{}
    case SavepointEntry{+n, +st} <> +t:
      Bool.pick(List<&2, SavepointEntry>, String.eq(String.to_upper(n), String.to_upper(name)), SavepointEntry{n, st} <> t, sp_drop_until(t, name))

def sp_release_until(sps: List<&2, SavepointEntry>, +name: String) -> List<&2, SavepointEntry>:
  match sps:
    case Nil{}:
      Nil{}
    case SavepointEntry{n, _} <> +t:
      Bool.pick(List<&2, SavepointEntry>, String.eq(String.to_upper(n), String.to_upper(name)), t, sp_release_until(t, name))

def db_rollback_found(found: Maybe<&2, Store>, s: Store, snap: Maybe<&2, Store>, flag: Bool, +sps: List<&2, SavepointEntry>, +name: String) -> Database:
  match found:
    case Some{restored}:
      Database{restored, snap, flag, sp_drop_until(sps, name)}
    case None{}:
      Database{s, snap, flag, sps}

def db_rollback_savepoint(db: Database, +name: String) -> Database:
  match db:
    case Database{+s, snap, flag, +sps}:
      db_rollback_found(sp_find(sps, name), s, snap, flag, sps, name)

def db_release_savepoint(db: Database, +name: String) -> Database:
  match db:
    case Database{s, snap, flag, sps}:
      Database{s, snap, flag, sp_release_until(sps, name)}

# Cell codec.

type Decoded is Data:
  Decoded{v: V.SqlValue, rest: String, ok: Bool}

def decode_flag(got: Maybe<&1, V.SqlValue & String>) -> Decoded:
  match got:
    case Some{(v, rest)}:
      Decoded{v, rest, True{}}
    case None{}:
      Decoded{V.Null{}, SNil{}, False{}}

def decode_all(fuel: Nat, mode: Nat, +s: String, acc: List<&2, V.SqlValue>, got: Decoded) -> List<&2, V.SqlValue>:
  match fuel:
    case 0n:
      List.reverse(&2, V.SqlValue, acc)
    case 1n+f:
      match mode:
        case 1n:
          decode_all(f, 2n, s, acc, decode_flag(V.decode(s)))
        case 2n:
          match got:
            case Decoded{v, +rest, ok}:
              match ok:
                case True{}:
                  decode_all(f, 1n, rest, v <> acc, Decoded{V.Null{}, SNil{}, False{}})
                case False{}:
                  List.reverse(&2, V.SqlValue, acc)
        case _:
          List.reverse(&2, V.SqlValue, acc)

# Fixed decode_cells: decrements `n` only once per decoded cell (not twice).
def decode_cells(fuel: Nat, n: Nat, +s: String, acc: List<&2, V.SqlValue>, mode: Nat, got: Decoded) -> List<&2, V.SqlValue> & String:
  match fuel:
    case 0n:
      (List.reverse(&2, V.SqlValue, acc), s)
    case 1n+f:
      match n:
        case 0n:
          (List.reverse(&2, V.SqlValue, acc), s)
        case 1n+p:
          match mode:
            case 1n:
              decode_cells(f, 1n+p, s, acc, 2n, decode_flag(V.decode(s)))
            case 2n:
              match got:
                case Decoded{v, +rest, ok}:
                  match ok:
                    case True{}:
                      decode_cells(f, p, rest, v <> acc, 1n, Decoded{V.Null{}, SNil{}, False{}})
                    case False{}:
                      (List.reverse(&2, V.SqlValue, acc), s)
            case _:
              (List.reverse(&2, V.SqlValue, acc), s)

def encode_cells(cells: List<&2, V.SqlValue>) -> String:
  match cells:
    case Nil{}:
      SNil{}
    case h <> t:
      String.append(V.encode(h), encode_cells(t))

def encode_row(row: Row) -> String:
  match row:
    case Row{rowid, cells}:
      U32.show(rowid) ++ "|" ++ encode_cells(cells)

def finish_row(id: String, +rest: String) -> Maybe<&2, Row>:
  +n = V.digits_to_u32(id, 0)
  +fuel = Nat.add(Nat.mul(String.length(rest), 2n), 4n)
  +cells = decode_all(fuel, 1n, rest, Nil{}, Decoded{V.Null{}, SNil{}, False{}})
  Some{Row{n, cells}}

def split_row(s: String, id: String) -> Maybe<&2, Row>:
  match s:
    case SNil{}:
      None{}
    case SCon{'|', rest}:
      finish_row(id, rest)
    case SCon{c, t}:
      split_row(t, String.append(id, SCon{c, SNil{}}))

def decode_row(line: String) -> Maybe<&2, Row>:
  split_row(line, SNil{})

# Schema encoding for WAL CREATE entries (preserves column names, kinds, flags).
def encode_col_def(c: SQL.ColumnDef) -> String:
  match c:
    case SQL.ColumnDef{nm, kd, pk, nn, uq, ai, _}:
      +f = Bool.pick(String, pk, "1", "0") ++ Bool.pick(String, nn, "1", "0") ++ Bool.pick(String, uq, "1", "0") ++ Bool.pick(String, ai, "1", "0")
      V.encode(V.Str{nm}) ++ V.encode(V.Str{kd}) ++ V.encode(V.Str{f})

def encode_cols(cs: List<&2, SQL.ColumnDef>) -> String:
  match cs:
    case Nil{}:
      ""
    case h <> t:
      String.append(encode_col_def(h), encode_cols(t))

def str_char_maybe(m: Maybe<&2, Char>, ch: Char) -> Bool:
  match m:
    case Some{c}:
      Char.is_eq(c, ch)
    case None{}:
      False{}

def str_char_eq(s: String, idx: Nat, ch: Char) -> Bool:
  str_char_maybe(String.get(s, idx), ch)

def parse_col_from_strs(vs: List<&2, V.SqlValue>, acc: List<&2, SQL.ColumnDef>) -> List<&2, SQL.ColumnDef>:
  match vs:
    case V.Str{nm} <> V.Str{kd} <> V.Str{+fl} <> t:
      +pk = str_char_eq(fl, 0n, '1')
      +nn = str_char_eq(fl, 1n, '1')
      +uq = str_char_eq(fl, 2n, '1')
      +ai = str_char_eq(fl, 3n, '1')
      parse_col_from_strs(t, SQL.ColumnDef{nm, kd, pk, nn, uq, ai, None{}} <> acc)
    case _:
      List.reverse(&2, SQL.ColumnDef, acc)

def decode_cols(+s: String) -> List<&2, SQL.ColumnDef>:
  +fuel = Nat.add(Nat.mul(String.length(s), 2n), 4n)
  parse_col_from_strs(decode_all(fuel, 1n, s, Nil{}, Decoded{V.Null{}, SNil{}, False{}}), Nil{})

# Table lookup, mutation, and WAL append.

def table_default() -> Table:
  empty_table("")

def table_lookup_fin(got: Map<&2, Table> & Table) -> Table:
  (_, table) = got
  table

def table_has_fin(got: Map<&2, Table> & Bool) -> Bool:
  (_, ok) = got
  ok

def table_exists(store: Store, +name: String) -> Bool:
  table_has_fin(Map.has(&2, Table, store_tables(store), name))

def table_lookup(store: Store, +name: String) -> Table:
  table_lookup_fin(Map.get(Table, table_default(), store_tables(store), name))

def row_lookup_fin(got: Map<&2, Row> & Row) -> Row:
  (_, row) = got
  row

def row_has_fin(got: Map<&2, Row> & Bool) -> Bool:
  (_, ok) = got
  ok

def table_get_row(+table: Table, +rowid: U32) -> Maybe<&2, Row>:
  match table:
    case Table{_, _, +rows}:
      +k = row_key(rowid)
      Bool.pick(Maybe<&2, Row>, row_has_fin(Map.has(&2, Row, rows, k)), Some{row_lookup_fin(Map.get(Row, Row{0, Nil{}}, rows, k))}, None{})

def put_table(+store: Store, table: Table) -> Store:
  match table:
    case Table{+name, _, _}:
      store_with_tables(store, Map.set(&2, Table, store_tables(store), name, table))

def wal_line(+lsn: U32, +op: String, +table: String, +payload: String) -> String:
  U32.show(lsn) ++ "|" ++ op ++ "|" ++ table ++ "|" ++ payload

def wal_append(+store: Store, +op: String, +table: String, +payload: String) -> Store:
  match store:
    case Store{tables, next, wal, +lsn, idx, views, trigs, exts, cat, pager}:
      +next_lsn = U32.add(lsn, 1)
      Store{tables, next, wal_line(next_lsn, op, table, payload) <> wal, next_lsn, idx, views, trigs, exts, cat, pager}

def rows_insert(table: Table, row: Row) -> Table:
  match table row:
    case Table{+name, columns, rows} Row{+rowid, _}:
      Table{name, columns, Map.set(&2, Row, rows, row_key(rowid), row)}

def rows_update(table: Table, row: Row) -> Table:
  rows_insert(table, row)

def rows_delete(table: Table, rowid: U32) -> Table:
  match table:
    case Table{+name, columns, rows}:
      Table{name, columns, Map.del(&2, Row, rows, row_key(rowid))}

def rows_list(table: Table) -> List<&2, Row>:
  match table:
    case Table{_, _, rows}:
      Map.values(&2, Row, rows)

def table_set_columns(table: Table, columns: List<&2, SQL.ColumnDef>) -> Table:
  match table:
    case Table{+name, _, rows}:
      Table{name, columns, rows}

def next_rowid(+store: Store) -> U32 & Store:
  +n = store_next(store)
  (n, store_with_next(store, U32.add(n, 1)))

def show_cells(cells: List<&2, V.SqlValue>) -> String:
  match cells:
    case Nil{}:
      ""
    case h <> t:
      V.label(h) ++ " " ++ show_cells(t)

def show_row(+row: Row) -> String:
  match row:
    case Row{rowid, cells}:
      U32.show(rowid) ++ ":" ++ show_cells(cells)

def show_table(+table: Table) -> String:
  match table:
    case Table{name, columns, rows}:
      "TABLE " ++ name ++ " cols=" ++ Nat.show(List.length(&2, SQL.ColumnDef, columns)) ++ " rows=" ++ Nat.show(Map.size(&2, Row, rows))

def show_store(+store: Store) -> String:
  "STORE lsn=" ++ U32.show(store_lsn(store)) ++ " next=" ++ U32.show(store_next(store)) ++ " tables=" ++ Nat.show(Map.size(&2, Table, store_tables(store)))

# B-tree page engine: parallel merge-sorted (key, val) entries, true multi-level
# internal nodes bounded by `cap`, B-tree key search, and collision-free encoding.

type RowEntry is Data:
  RowEntry{key: String, val: String}

def entry_key(e: RowEntry) -> String:
  match e:
    case RowEntry{k, _}:
      k

def entry_val(e: RowEntry) -> String:
  match e:
    case RowEntry{_, v}:
      v

type EntrySplit is Data:
  EntrySplit{left: List<&2, RowEntry>, right: List<&2, RowEntry>}

def es_left(s: EntrySplit) -> List<&2, RowEntry>:
  match s:
    case EntrySplit{l, _}:
      l

def es_right(s: EntrySplit) -> List<&2, RowEntry>:
  match s:
    case EntrySplit{_, r}:
      r

def split_entries(xs: List<&2, RowEntry>, a: List<&2, RowEntry>, b: List<&2, RowEntry>) -> EntrySplit:
  match xs:
    case Nil{}:
      EntrySplit{a, b}
    case x <> Nil{}:
      EntrySplit{x <> a, b}
    case x <> y <> t:
      split_entries(t, x <> a, y <> b)

# Non-mutually-recursive merge of two sorted RowEntry lists.
def merge_entries_go(fuel: Nat, mode: Nat, le: Bool, xs: List<&2, RowEntry>, ys: List<&2, RowEntry>, +hx: RowEntry, +hy: RowEntry) -> List<&2, RowEntry>:
  match fuel:
    case 0n:
      List.append(&2, RowEntry, xs, ys)
    case 1n+f:
      match mode:
        case 0n:
          match xs ys:
            case Nil{} b:
              b
            case a Nil{}:
              a
            case +x <> xt +y <> yt:
              merge_entries_go(f, 1n, String.is_le(entry_key(x), entry_key(y)), xt, yt, x, y)
        case _:
          match le:
            case True{}:
              hx <> merge_entries_go(f, 0n, False{}, xs, hy <> ys, hx, hy)
            case False{}:
              hy <> merge_entries_go(f, 0n, False{}, hx <> xs, ys, hx, hy)

def merge_entries(+xs: List<&2, RowEntry>, +ys: List<&2, RowEntry>) -> List<&2, RowEntry>:
  +fuel = Nat.add(Nat.mul(Nat.add(List.length(&2, RowEntry, xs), List.length(&2, RowEntry, ys)), 2n), 2n)
  merge_entries_go(fuel, 0n, False{}, xs, ys, RowEntry{"", ""}, RowEntry{"", ""})

# Parallel divide-and-conquer merge sort for B-tree entries!
def par_sort_entries(+fuel: Nat, xs: List<&2, RowEntry>) -> List<&2, RowEntry>:
  match fuel:
    case 0n:
      xs
    case 1n+f:
      match xs:
        case Nil{}:
          Nil{}
        case x <> Nil{}:
          x <> Nil{}
        case other:
          +sp = split_entries(other, Nil{}, Nil{})
          a b = par_sort_entries(f, es_left(sp)) par_sort_entries(f, es_right(sp))
          merge_entries(a, b)

def sort_entries(+xs: List<&2, RowEntry>) -> List<&2, RowEntry>:
  par_sort_entries(Nat.add(List.length(&2, RowEntry, xs), 2n), xs)

# Fixed lazy insert_str / sort_strs (never drops elements!).
def insert_str_mode(fuel: Nat, mode: Nat, le: Bool, +s: String, xs: List<&2, String>, acc: List<&2, String>, +h: String) -> List<&2, String>:
  match fuel:
    case 0n:
      List.append(&2, String, List.reverse(&2, String, acc), s <> xs)
    case 1n+f:
      match mode:
        case 0n:
          match xs:
            case Nil{}:
              List.reverse(&2, String, s <> acc)
            case +hh <> tt:
              insert_str_mode(f, 1n, String.is_le(s, hh), s, tt, acc, hh)
        case _:
          match le:
            case True{}:
              List.append(&2, String, List.reverse(&2, String, acc), s <> h <> xs)
            case False{}:
              insert_str_mode(f, 0n, False{}, s, xs, h <> acc, "")

def sort_strs_fold(xs: List<&2, String>, +acc: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      +fuel = Nat.add(Nat.mul(List.length(&2, String, acc), 2n), 4n)
      sort_strs_fold(t, insert_str_mode(fuel, 0n, False{}, h, acc, Nil{}, ""))

def sort_strs(s: List<&2, String>) -> List<&2, String>:
  sort_strs_fold(s, Nil{})

def entries_of_rows(rows: List<&2, Row>, acc: List<&2, RowEntry>) -> List<&2, RowEntry>:
  match rows:
    case Nil{}:
      acc
    case Row{+rid, cells} <> t:
      entries_of_rows(t, RowEntry{row_key(rid), encode_row(Row{rid, cells})} <> acc)

def entries_keys(es: List<&2, RowEntry>, acc: List<&2, String>) -> List<&2, String>:
  match es:
    case Nil{}:
      List.reverse(&2, String, acc)
    case RowEntry{k, _} <> t:
      entries_keys(t, k <> acc)

def entries_vals(es: List<&2, RowEntry>, acc: List<&2, String>) -> List<&2, String>:
  match es:
    case Nil{}:
      List.reverse(&2, String, acc)
    case RowEntry{_, v} <> t:
      entries_vals(t, v <> acc)

type EntryChunk is Data:
  EntryChunk{taken: List<&2, RowEntry>, rest: List<&2, RowEntry>}

def ec_taken(c: EntryChunk) -> List<&2, RowEntry>:
  match c:
    case EntryChunk{t, _}:
      t

def ec_rest(c: EntryChunk) -> List<&2, RowEntry>:
  match c:
    case EntryChunk{_, r}:
      r

def take_entries(n: Nat, xs: List<&2, RowEntry>, acc: List<&2, RowEntry>) -> EntryChunk:
  match n:
    case 0n:
      EntryChunk{List.reverse(&2, RowEntry, acc), xs}
    case 1n+p:
      match xs:
        case Nil{}:
          EntryChunk{List.reverse(&2, RowEntry, acc), Nil{}}
        case h <> t:
          take_entries(p, t, h <> acc)

def leaf_pages_from_entries(fuel: Nat, +no: U32, es: List<&2, RowEntry>, +cap: Nat, acc: List<&2, Page>) -> List<&2, Page>:
  match fuel:
    case 0n:
      List.reverse(&2, Page, acc)
    case 1n+f:
      match es:
        case Nil{}:
          List.reverse(&2, Page, acc)
        case other:
          +ch = take_entries(cap, other, Nil{})
          +ks = entries_keys(ec_taken(ch), Nil{})
          +vs = entries_vals(ec_taken(ch), Nil{})
          +pg : Page = Page{no, 0, ks, vs}
          leaf_pages_from_entries(f, U32.add(no, 1), ec_rest(ch), cap, pg <> acc)

type PageChunk is Data:
  PageChunk{taken: List<&2, Page>, rest: List<&2, Page>}

def pc_taken(c: PageChunk) -> List<&2, Page>:
  match c:
    case PageChunk{t, _}:
      t

def pc_rest(c: PageChunk) -> List<&2, Page>:
  match c:
    case PageChunk{_, r}:
      r

def take_pages(n: Nat, xs: List<&2, Page>, acc: List<&2, Page>) -> PageChunk:
  match n:
    case 0n:
      PageChunk{List.reverse(&2, Page, acc), xs}
    case 1n+p:
      match xs:
        case Nil{}:
          PageChunk{List.reverse(&2, Page, acc), Nil{}}
        case h <> t:
          take_pages(p, t, h <> acc)

def page_first_key(p: Page) -> String:
  match p:
    case Page{_, _, k <> _, _}:
      k
    case _:
      ""

def find_page_no(pages: List<&2, Page>, +no: U32) -> Maybe<&2, Page>:
  match pages:
    case Nil{}:
      None{}
    case Page{+pno, k, ks, vs} <> t:
      Bool.pick(Maybe<&2, Page>, U32.is_eq(pno, no), Some{Page{pno, k, ks, vs}}, find_page_no(t, no))

def page_min_key(fuel: Nat, +all: List<&2, Page>, cur: Maybe<&2, Page>) -> String:
  match fuel:
    case 0n:
      ""
    case 1n+f:
      match cur:
        case None{}:
          ""
        case Some{Page{_, kind, ks, vs}}:
          match kind:
            case 0:
              match ks:
                case k <> _:
                  k
                case Nil{}:
                  ""
            case _:
              match vs:
                case v <> _:
                  page_min_key(f, all, find_page_no(all, V.digits_to_u32(v, 0)))
                case Nil{}:
                  ""

def page_numbers(pages: List<&2, Page>, acc: List<&2, String>) -> List<&2, String>:
  match pages:
    case Nil{}:
      List.reverse(&2, String, acc)
    case Page{no, _, _, _} <> t:
      page_numbers(t, U32.show(no) <> acc)

def separators(+all: List<&2, Page>, pages: List<&2, Page>, acc: List<&2, String>) -> List<&2, String>:
  match pages:
    case Nil{}:
      List.reverse(&2, String, acc)
    case _ <> Nil{}:
      List.reverse(&2, String, acc)
    case _ <> +next <> t:
      separators(all, next <> t, page_min_key(32n, all, Some{next}) <> acc)

type LevelOut is Data:
  LevelOut{next_no: U32, parents: List<&2, Page>}

def lo_no(x: LevelOut) -> U32:
  match x:
    case LevelOut{n, _}:
      n

def lo_parents(x: LevelOut) -> List<&2, Page>:
  match x:
    case LevelOut{_, ps}:
      ps

def build_parents_chunked(fuel: Nat, +all: List<&2, Page>, +no: U32, ps: List<&2, Page>, +cap: Nat, acc: List<&2, Page>) -> LevelOut:
  match fuel:
    case 0n:
      LevelOut{no, List.reverse(&2, Page, acc)}
    case 1n+f:
      match ps:
        case Nil{}:
          LevelOut{no, List.reverse(&2, Page, acc)}
        case other:
          +fan = Nat.max(cap, 2n)
          +ch = take_pages(fan, other, Nil{})
          +grp = pc_taken(ch)
          +parent : Page = Page{no, 1, separators(all, grp, Nil{}), page_numbers(grp, Nil{})}
          build_parents_chunked(f, all, U32.add(no, 1), pc_rest(ch), cap, parent <> acc)

# True multi-level B-tree builder: groups each level by `cap` until a single root remains.
def build_level(fuel: Nat, +no: U32, +pages: List<&2, Page>, +cap: Nat, +acc: List<&2, Page>) -> List<&2, Page>:
  match fuel:
    case 0n:
      List.append(&2, Page, acc, pages)
    case 1n+f:
      match pages:
        case Nil{}:
          acc
        case _ <> Nil{}:
          List.append(&2, Page, acc, pages)
        case other:
          +all = List.append(&2, Page, acc, other)
          +lvl = build_parents_chunked(Nat.add(List.length(&2, Page, other), 1n), all, no, other, cap, Nil{})
          build_level(f, lo_no(lvl), lo_parents(lvl), cap, all)

def pagify_rows(+rows: List<&2, Row>, +cap: Nat) -> List<&2, Page>:
  +sorted = sort_entries(entries_of_rows(rows, Nil{}))
  +step_cap = Nat.max(cap, 1n)
  +l_fuel = Nat.add(List.length(&2, RowEntry, sorted), 2n)
  +leaves = leaf_pages_from_entries(l_fuel, 1, sorted, step_cap, Nil{})
  +start_no = U32.add(U32.from_nat(List.length(&2, Page, leaves)), 1)
  build_level(64n, start_no, leaves, step_cap, Nil{})

def page_of_table(table: Table, cap: Nat) -> List<&2, Page>:
  match table:
    case Table{_, _, rows}:
      pagify_rows(Map.values(&2, Row, rows), cap)

# B-tree page search: navigates internal separator keys down to leaf pages.
def find_page_by_no(pages: List<&2, Page>, +no: U32) -> Maybe<&2, Page>:
  match pages:
    case Nil{}:
      None{}
    case Page{+pno, k, ks, vs} <> t:
      Bool.pick(Maybe<&2, Page>, U32.is_eq(pno, no), Some{Page{pno, k, ks, vs}}, find_page_by_no(t, no))

def leaf_scan(ks: List<&2, String>, vs: List<&2, String>, +target: String) -> Maybe<&2, String>:
  match ks vs:
    case k <> kt v <> vt:
      Bool.pick(Maybe<&2, String>, String.eq(k, target), Some{v}, leaf_scan(kt, vt, target))
    case _ _:
      None{}

def internal_child_idx(seps: List<&2, String>, +target: String, +idx: Nat) -> Nat:
  match seps:
    case Nil{}:
      idx
    case s <> t:
      Bool.pick(Nat, String.is_lt(target, s), idx, internal_child_idx(t, target, Nat.add(idx, 1n)))

def nth_str(xs: List<&2, String>, n: Nat) -> String:
  match xs n:
    case Nil{} _:
      ""
    case h <> _ 0n:
      h
    case _ <> t 1n+p:
      nth_str(t, p)

def btree_search_go(fuel: Nat, +all: List<&2, Page>, cur: Maybe<&2, Page>, +target: String) -> Maybe<&2, String>:
  match fuel:
    case 0n:
      None{}
    case 1n+f:
      match cur:
        case None{}:
          None{}
        case Some{Page{_, kind, ks, vs}}:
          match kind:
            case 0:
              leaf_scan(ks, vs, target)
            case _:
              +idx = internal_child_idx(ks, target, 0n)
              +child_no = V.digits_to_u32(nth_str(vs, idx), 0)
              btree_search_go(f, all, find_page_by_no(all, child_no), target)

def last_page(pages: List<&2, Page>) -> Maybe<&2, Page>:
  match pages:
    case Nil{}:
      None{}
    case p <> Nil{}:
      Some{p}
    case _ <> t:
      last_page(t)

def btree_search(+pages: List<&2, Page>, +key: String) -> Maybe<&2, String>:
  btree_search_go(64n, pages, last_page(pages), key)

def show_page(p: Page) -> String:
  match p:
    case Page{no, kind, keys, vals}:
      "PAGE " ++ U32.show(no) ++ " " ++ U32.show(kind) ++ " " ++ U32.show(U32.from_nat(List.length(&2, String, keys))) ++ " " ++ U32.show(U32.from_nat(List.length(&2, String, vals)))

def show_pages(ps: List<&2, Page>) -> String:
  match ps:
    case Nil{}:
      ""
    case p <> t:
      show_page(p) ++ "\n" ++ show_pages(t)

# Collision-free page serialization: <no>|<kind>|T<klen>:<encoded_keys>T<vlen>:<encoded_vals>
def encode_strings(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      SNil{}
    case h <> t:
      String.append(V.encode(V.Str{h}), encode_strings(t))

def decode_strings_from_vals(vs: List<&2, V.SqlValue>, acc: List<&2, String>) -> List<&2, String>:
  match vs:
    case Nil{}:
      List.reverse(&2, String, acc)
    case V.Str{s} <> t:
      decode_strings_from_vals(t, s <> acc)
    case _ <> t:
      decode_strings_from_vals(t, acc)

def decode_strings_all(+s: String) -> List<&2, String>:
  +fuel = Nat.add(Nat.mul(String.length(s), 2n), 4n)
  decode_strings_from_vals(decode_all(fuel, 1n, s, Nil{}, Decoded{V.Null{}, SNil{}, False{}}), Nil{})

def encode_page(p: Page) -> String:
  match p:
    case Page{no, kind, keys, vals}:
      +ek = encode_strings(keys)
      +ev = encode_strings(vals)
      U32.show(no) ++ "|" ++ U32.show(kind) ++ "|" ++ V.encode(V.Str{ek}) ++ V.encode(V.Str{ev})

def decode_page_b2(+no: U32, +kind: U32, +ek: String, d2: Decoded) -> Maybe<&2, Page>:
  match d2:
    case Decoded{V.Str{ev}, _, True{}}:
      Some{Page{no, kind, decode_strings_all(ek), decode_strings_all(ev)}}
    case _:
      None{}

def decode_page_b1(+no: U32, +kind: U32, d1: Decoded) -> Maybe<&2, Page>:
  match d1:
    case Decoded{V.Str{ek}, after1, True{}}:
      decode_page_b2(no, kind, ek, decode_flag(V.decode(after1)))
    case _:
      None{}

def decode_page_blocks(+no: U32, +kind: U32, +rest: String) -> Maybe<&2, Page>:
  decode_page_b1(no, kind, decode_flag(V.decode(rest)))

def decode_page_kind(s: String, +no: U32, body: String) -> Maybe<&2, Page>:
  match s:
    case SNil{}:
      None{}
    case SCon{'|', rest}:
      decode_page_blocks(no, V.digits_to_u32(body, 0), rest)
    case SCon{c, t}:
      decode_page_kind(t, no, String.append(body, SCon{c, SNil{}}))

def decode_page_parts(s: String, head: String) -> Maybe<&2, Page>:
  match s:
    case SNil{}:
      None{}
    case SCon{'|', rest}:
      decode_page_kind(rest, V.digits_to_u32(head, 0), SNil{})
    case SCon{c, t}:
      decode_page_parts(t, String.append(head, SCon{c, SNil{}}))

def decode_page(line: String) -> Maybe<&2, Page>:
  decode_page_parts(line, SNil{})

# Write-ahead log: parse, schema-preserving replay, compaction across DDL
# boundaries, and on-disk WAL persistence/recovery.

type WalEntry is Data:
  WalEntry{lsn: U32, op: String, table: String, payload: String}

def wal_split(fuel: Nat, mode: Nat, line: String, +part: String, n: Nat, +lsn: U32, op: String, table: String) -> WalEntry:
  match fuel:
    case 0n:
      WalEntry{0, "", "", ""}
    case 1n+f:
      match mode:
        case 0n:
          match line:
            case SNil{}:
              WalEntry{0, "", "", ""}
            case SCon{'|', rest}:
              wal_split(f, 1n, rest, part, n, lsn, op, table)
            case SCon{c, t}:
              wal_split(f, 0n, t, String.append(part, SCon{c, SNil{}}), n, lsn, op, table)
        case 1n:
          match n:
            case 0n:
              +l = V.digits_to_u32(part, 0)
              wal_split(f, 0n, line, SNil{}, 1n, l, op, table)
            case 1n:
              wal_split(f, 0n, line, SNil{}, 2n, lsn, part, table)
            case 2n:
              WalEntry{lsn, op, part, line}
            case _:
              WalEntry{0, "", "", ""}
        case _:
          WalEntry{0, "", "", ""}

def wal_parse(+line: String) -> WalEntry:
  +fuel = Nat.add(Nat.mul(String.length(line), 2n), 8n)
  wal_split(fuel, 0n, line, SNil{}, 0n, 0, "", "")

def show_wal_entry(e: WalEntry) -> String:
  match e:
    case WalEntry{lsn, op, table, payload}:
      U32.show(lsn) ++ "|" ++ op ++ "|" ++ table ++ "|" ++ payload

def show_wal(entries: List<&2, WalEntry>) -> String:
  match entries:
    case Nil{}:
      ""
    case e <> t:
      show_wal_entry(e) ++ "\n" ++ show_wal(t)

def wal_entries_go(lines: List<&2, String>, acc: List<&2, WalEntry>) -> List<&2, WalEntry>:
  match lines:
    case Nil{}:
      List.reverse(&2, WalEntry, acc)
    case line <> t:
      wal_entries_go(t, wal_parse(line) <> acc)

def wal_entries(store: Store) -> List<&2, WalEntry>:
  wal_entries_go(store_wal(store), Nil{})

def row_id_of(r: Row) -> U32:
  match r:
    case Row{rid, _}:
      rid

def bump_next_rowid(+store: Store, +rid: U32) -> Store:
  +cand = U32.add(rid, 1)
  +cur = store_next(store)
  store_with_next(store, U32.max(cur, cand))

def apply_row_maybe(got: Maybe<&2, Row>, +store: Store, +table: String) -> Store:
  match got:
    case Some{+r}:
      +old = table_lookup(store, table)
      +s1 = put_table(store, rows_insert(old, r))
      bump_next_rowid(s1, row_id_of(r))
    case None{}:
      store

def apply_row_payload(+store: Store, +table: String, +payload: String) -> Store:
  apply_row_maybe(decode_row(payload), store, table)

def replay_dispatch(op: String, +store: Store, +table: String, +payload: String) -> Store:
  match op:
    case "CREATE":
      +cols = decode_cols(payload)
      +t : Table = Table{table, cols, Map.new(&2, Row)}
      put_table(store, t)
    case "INSERT":
      apply_row_payload(store, table, payload)
    case "UPSERT":
      apply_row_payload(store, table, payload)
    case "UPDATE":
      apply_row_payload(store, table, payload)
    case "DELETE":
      +id = V.digits_to_u32(payload, 0)
      +old = table_lookup(store, table)
      put_table(store, rows_delete(old, id))
    case "TRUNCATE":
      +old = table_lookup(store, table)
      put_table(store, Table{table, table_columns(old), Map.new(&2, Row)})
    case "DROP":
      store_with_tables(store, Map.del(&2, Table, store_tables(store), table))
    case _:
      store

def replay_record_wal(s1: Store, +lsn: U32, +op: String, +table: String, +payload: String) -> Store:
  match s1:
    case Store{tables, next, wal, cur_lsn, idx, views, trigs, exts, cat, pager}:
      Store{tables, next, wal_line(lsn, op, table, payload) <> wal, U32.max(cur_lsn, lsn), idx, views, trigs, exts, cat, pager}

def replay_apply(store: Store, e: WalEntry) -> Store:
  match e:
    case WalEntry{+lsn, +op, +table, +payload}:
      +s1 = replay_dispatch(String.to_upper(op), store, table, payload)
      replay_record_wal(s1, lsn, op, table, payload)

def replay_fold(entries: List<&2, WalEntry>, current: Store) -> Store:
  match entries:
    case Nil{}:
      current
    case e <> t:
      replay_fold(t, replay_apply(current, e))

def wal_replay(+store: Store) -> Store:
  +entries = wal_entries(store)
  replay_fold(List.reverse(&2, WalEntry, entries), empty_store())

def wal_replay_lines(+lines: List<&2, String>) -> Store:
  +entries = wal_entries_go(lines, Nil{})
  replay_fold(entries, empty_store())

def rowid_text(payload: String, acc: String) -> String:
  match payload:
    case SNil{}:
      String.reverse(acc)
    case SCon{'|', _}:
      String.reverse(acc)
    case SCon{c, t}:
      rowid_text(t, SCon{c, acc})

def op_key(+op: String, +table: String, +payload: String) -> String:
  +isdel = String.eq(op, "DELETE")
  +rid = Bool.pick(String, isdel, payload, rowid_text(payload, SNil{}))
  String.append(String.append(table, "|"), rid)

def clear_table_keys(keys: List<&2, String>, +prefix: String, +seen: Map<&2, Unit>) -> Map<&2, Unit>:
  match keys:
    case Nil{}:
      seen
    case +k <> t:
      +next = Bool.pick(Map<&2, Unit>, String.starts_with(k, prefix), Map.del(&2, Unit, seen, k), seen)
      clear_table_keys(t, prefix, next)

def map_has_bool(got: Map<&2, Unit> & Bool) -> Bool:
  (_, b) = got
  b

def wal_op_kind(+upper: String) -> Nat:
  Bool.pick(Nat, String.eq(upper, "CREATE"), 1n,
    Bool.pick(Nat, String.eq(upper, "TRUNCATE"), 2n,
      Bool.pick(Nat, String.eq(upper, "DROP"), 3n, 0n)))

def wal_keep_mode(fuel: Nat, mode: Nat, kind: Nat, has_k: Bool, is_tr: Bool, entries: List<&2, WalEntry>, +seen: Map<&2, Unit>, +trunc: Map<&2, Unit>, acc: List<&2, WalEntry>, +e: WalEntry, +tbl: String, +prefix: String, +key: String) -> List<&2, WalEntry>:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      match mode:
        case 0n:
          match entries:
            case Nil{}:
              acc
            case WalEntry{+lsn, +op, +table, +payload} <> t:
              +upper = String.to_upper(op)
              +kd = wal_op_kind(upper)
              +we : WalEntry = WalEntry{lsn, op, table, payload}
              +pref = String.append(table, "|")
              +k = op_key(upper, table, payload)
              +hk = map_has_bool(Map.has(&2, Unit, seen, k))
              +tr = map_has_bool(Map.has(&2, Unit, trunc, table))
              wal_keep_mode(f, 1n, kd, hk, tr, t, seen, trunc, acc, we, table, pref, k)
        case _:
          match kind:
            case 1n:
              +cleared = clear_table_keys(Map.keys(&2, Unit, seen), prefix, seen)
              wal_keep_mode(f, 0n, 0n, False{}, False{}, entries, cleared, Map.del(&2, Unit, trunc, tbl), e <> acc, e, "", "", "")
            case 2n:
              match is_tr:
                case True{}:
                  wal_keep_mode(f, 0n, 0n, False{}, False{}, entries, seen, trunc, acc, e, "", "", "")
                case False{}:
                  +cleared = clear_table_keys(Map.keys(&2, Unit, seen), prefix, seen)
                  wal_keep_mode(f, 0n, 0n, False{}, False{}, entries, cleared, Map.set(&2, Unit, trunc, tbl, Unit{}), e <> acc, e, "", "", "")
            case 3n:
              +cleared = clear_table_keys(Map.keys(&2, Unit, seen), prefix, seen)
              wal_keep_mode(f, 0n, 0n, False{}, False{}, entries, cleared, Map.set(&2, Unit, trunc, tbl, Unit{}), e <> acc, e, "", "", "")
            case _:
              match has_k is_tr:
                case False{} False{}:
                  wal_keep_mode(f, 0n, 0n, False{}, False{}, entries, Map.set(&2, Unit, seen, key, Unit{}), trunc, e <> acc, e, "", "", "")
                case _ _:
                  wal_keep_mode(f, 0n, 0n, False{}, False{}, entries, seen, trunc, acc, e, "", "", "")

def wal_keep_go(+entries: List<&2, WalEntry>, +seen: Map<&2, Unit>, acc: List<&2, WalEntry>) -> List<&2, WalEntry>:
  +fuel = Nat.add(Nat.mul(List.length(&2, WalEntry, entries), 2n), 4n)
  wal_keep_mode(fuel, 0n, 0n, False{}, False{}, entries, seen, Map.new(&2, Unit), acc, WalEntry{0, "", "", ""}, "", "", "")

def renumber(entries: List<&2, WalEntry>, +n: U32, acc: List<&2, String>) -> List<&2, String>:
  match entries:
    case Nil{}:
      acc
    case WalEntry{_, op, table, payload} <> t:
      +line : String = U32.show(n) ++ "|" ++ op ++ "|" ++ table ++ "|" ++ payload
      renumber(t, U32.add(n, 1), line <> acc)

def wal_compact(+store: Store) -> Store:
  match store:
    case Store{tables, next, wal, _, idx, views, trigs, exts, cat, pager}:
      +kept = wal_keep_go(wal_entries_go(wal, Nil{}), Map.new(&2, Unit), Nil{})
      +lines = renumber(kept, 1, Nil{})
      Store{tables, next, lines, U32.from_nat(List.length(&2, String, lines)), idx, views, trigs, exts, cat, pager}

# On-disk WAL persistence and crash recovery.

def filter_nonempty(xs: List<&2, String>, +acc: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      List.reverse(&2, String, acc)
    case +h <> t:
      +tr = String.trim(h)
      +next = Bool.pick(List<&2, String>, String.is_empty(tr), acc, tr <> acc)
      filter_nonempty(t, next)

def close_written(pair: File & Result<&1, &1, U32 & String, Unit>) -> IO(Unit):
  (f, _) = pair
  File.close(f)

def write_file_opened(got: Result<&1, &1, U32 & String, File>, text: String) -> IO(Unit):
  match got:
    case Done{f}:
      do IO<Unit>:
        pair : File & Result<&1, &1, U32 & String, Unit> <- File.write(f, text)
        close_written(pair)
    case Fail{_}:
      do IO<Unit>:
        return Unit{}

def write_text_file(path: String, text: String) -> IO(Unit):
  do IO<Unit>:
    got : Result<&1, &1, U32 & String, File> <- File.open(path, "w")
    write_file_opened(got, text)

def read_result_text(r: Result<&1, &1, U32 & String, String>) -> String:
  match r:
    case Done{s}:
      s
    case Fail{_}:
      ""

def close_read_text(pair: File & Result<&1, &1, U32 & String, String>) -> IO(String):
  (f, r) = pair
  do IO<String>:
    File.close(f)
    return read_result_text(r)

def read_file_opened(got: Result<&1, &1, U32 & String, File>) -> IO(String):
  match got:
    case Done{f}:
      do IO<String>:
        pair : File & Result<&1, &1, U32 & String, String> <- File.read(f, 1048576)
        close_read_text(pair)
    case Fail{_}:
      do IO<String>:
        return ""

def read_text_file(path: String) -> IO(String):
  do IO<String>:
    got : Result<&1, &1, U32 & String, File> <- File.open(path, "r")
    read_file_opened(got)

def save_wal(path: String, +store: Store) -> IO(Unit):
  +lines = List.reverse(&2, String, store_wal(store))
  write_text_file(path, String.join(lines, "\n"))

def recover_store(path: String) -> IO(Store):
  do IO<Store>:
    text : String <- read_text_file(path)
    return wal_replay_lines(filter_nonempty(String.lines(text), Nil{}))

# On-disk B-tree page file persistence.

def encode_pages_lines(ps: List<&2, Page>, acc: List<&2, String>) -> List<&2, String>:
  match ps:
    case Nil{}:
      List.reverse(&2, String, acc)
    case p <> t:
      encode_pages_lines(t, encode_page(p) <> acc)

def cons_maybe_page(mp: Maybe<&2, Page>, acc: List<&2, Page>) -> List<&2, Page>:
  match mp:
    case Some{p}:
      p <> acc
    case None{}:
      acc

def decode_pages_lines(lines: List<&2, String>, acc: List<&2, Page>) -> List<&2, Page>:
  match lines:
    case Nil{}:
      List.reverse(&2, Page, acc)
    case l <> t:
      decode_pages_lines(t, cons_maybe_page(decode_page(l), acc))

def save_pages(path: String, ps: List<&2, Page>) -> IO(Unit):
  write_text_file(path, String.join(encode_pages_lines(ps, Nil{}), "\n"))

def load_pages(path: String) -> IO(List<&2, Page>):
  do IO<List<&2, Page>>:
    text : String <- read_text_file(path)
    return decode_pages_lines(filter_nonempty(String.lines(text), Nil{}), Nil{})

# Genuine LRU PageCache (fixed cache_hit(0) bug, LRU promotion on hit/update).

def cache_key(no: U32) -> String:
  U32.show(no)

def page_no(+p: Page) -> U32:
  match p:
    case Page{no, _, _, _}:
      no

def page_from_pair(got: Map<&2, Page> & Page) -> Page:
  (_, p) = got
  p

def page_has_fin(got: Map<&2, Page> & Bool) -> Bool:
  (_, ok) = got
  ok

def cache_lookup(cache: PageCache, no: U32) -> Page:
  match cache:
    case PageCache{_, pages, _}:
      page_from_pair(Map.get(Page, Page{0, 0, Nil{}, Nil{}}, pages, cache_key(no)))

def cache_hit(+cache: PageCache, +no: U32) -> Bool:
  match cache:
    case PageCache{_, pages, _}:
      page_has_fin(Map.has(&2, Page, pages, cache_key(no)))

def cache_size(cache: PageCache) -> U32:
  match cache:
    case PageCache{_, pages, _}:
      U32.from_nat(Map.size(&2, Page, pages))

def remove_key(xs: List<&2, String>, +target: String, +acc: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      List.reverse(&2, String, acc)
    case +h <> t:
      +next = Bool.pick(List<&2, String>, String.eq(h, target), acc, h <> acc)
      remove_key(t, target, next)

def touch_key(order: List<&2, String>, +key: String) -> List<&2, String>:
  List.append(&2, String, remove_key(order, key, Nil{}), key <> Nil{})

def cache_evict(cache: PageCache) -> PageCache:
  match cache:
    case PageCache{cap, pages, order}:
      match order:
        case Nil{}:
          cache
        case +oldest <> rest:
          PageCache{cap, Map.del(&2, Page, pages, oldest), rest}

def cache_put(+cache: PageCache, +page: Page) -> PageCache:
  match cache:
    case PageCache{+cap, +pages, +order}:
      +key = cache_key(page_no(page))
      +newpages = Map.set(&2, Page, pages, key, page)
      +after = Map.size(&2, Page, newpages)
      +neworder = touch_key(order, key)
      +full = Nat.is_lt(cap, after)
      Bool.pick(PageCache, full, cache_evict(PageCache{cap, newpages, neworder}), PageCache{cap, newpages, neworder})

type CacheGet is Data:
  CacheGet{cache: PageCache, page: Maybe<&2, Page>}

def cg_cache(g: CacheGet) -> PageCache:
  match g:
    case CacheGet{c, _}:
      c

def cg_page(g: CacheGet) -> Maybe<&2, Page>:
  match g:
    case CacheGet{_, p}:
      p

def cache_get(+cache: PageCache, +no: U32) -> CacheGet:
  match cache:
    case PageCache{+cap, +pages, +order}:
      +key = cache_key(no)
      +hit = page_has_fin(Map.has(&2, Page, pages, key))
      +pg = page_from_pair(Map.get(Page, Page{0, 0, Nil{}, Nil{}}, pages, key))
      +promoted : PageCache = PageCache{cap, pages, touch_key(order, key)}
      Bool.pick(CacheGet, hit, CacheGet{promoted, Some{pg}}, CacheGet{cache, None{}})

# WAL-delta sync codec (lives in bdb_storage so bdb_engine/Replica.bend has zero
# upward dependency on bdb_http!).

def sync_request(last_lsn: U32) -> String:
  "SYNC " ++ U32.show(last_lsn)

def sync_parse_req(+text: String) -> Maybe<&2, U32>:
  +trimmed = String.trim(text)
  +ok = String.starts_with(trimmed, "SYNC ")
  +rest = String.drop(trimmed, 5n)
  Bool.pick(Maybe<&2, U32>, ok, Some{V.digits_to_u32(rest, 0)}, None{})

def sync_since_go(es: List<&2, WalEntry>, +last: U32, +acc: List<&2, WalEntry>) -> List<&2, WalEntry>:
  match es:
    case Nil{}:
      acc
    case WalEntry{+lsn, +op, +tbl, +pay} <> t:
      +keep = U32.is_gt(lsn, last)
      +next = Bool.pick(List<&2, WalEntry>, keep, WalEntry{lsn, op, tbl, pay} <> acc, acc)
      sync_since_go(t, last, next)

def wal_delta_entries(+store: Store, +last_lsn: U32) -> List<&2, WalEntry>:
  sync_since_go(wal_entries(store), last_lsn, Nil{})

def sync_delta_lines(es: List<&2, WalEntry>, acc: List<&2, String>) -> List<&2, String>:
  match es:
    case Nil{}:
      List.reverse(&2, String, acc)
    case e <> t:
      sync_delta_lines(t, show_wal_entry(e) <> acc)

def sync_encode_response(+store: Store, +last_lsn: U32) -> String:
  +es = wal_delta_entries(store, last_lsn)
  +head = "SYNC " ++ U32.show(U32.from_nat(List.length(&2, WalEntry, es))) ++ " " ++ U32.show(store_lsn(store))
  +lines = sync_delta_lines(es, Nil{})
  Bool.pick(String, List.is_empty(&2, String, lines), head, head ++ "\n" ++ String.join(lines, "\n"))
