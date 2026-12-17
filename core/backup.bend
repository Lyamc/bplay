# Backup/export and transactional-ish import for the unified store (Phase 2.3).
# Export is a plain JSON array of {table,key,value} records. Secret tables
# (`share_secrets`) are never exported. Import builds a new store from the
# original; if parsing fails, the original Db is returned unchanged.
import Base
import ./db.bend as D
import ../vendor/databases/bdb/bdb_engine/Json.bend as J

type Rec is Data:
  Rec{table: String, key: String, val: String}

def export_tables() -> List<&2, String>:
  ["shares", "history", "playlist", "favourites", "settings",
   "profiles", "media_prefs", "thumbs"]

def rec_json(r: Rec) -> J.JsonVal:
  match r:
    case Rec{table, key, val}:
      J.JObj{[
        J.JsonField{"table", J.JStr{table}},
        J.JsonField{"key", J.JStr{key}},
        J.JsonField{"value", J.JStr{val}},
      ]}

def recs_json(+rs: List<&2, Rec>, +acc: List<&2, J.JsonVal>) -> List<&2, J.JsonVal>:
  match rs:
    case Nil{}:
      List.reverse(&2, J.JsonVal, acc)
    case r <> t:
      recs_json(t, rec_json(r) <> acc)

def table_recs(+vals: List<&2, String>, +keys: List<&2, String>, +table: String, +acc: List<&2, Rec>) -> List<&2, Rec>:
  match vals:
    case Nil{}:
      acc
    case v <> vt:
      match keys:
        case Nil{}:
          acc
        case k <> kt:
          table_recs(vt, kt, table, Rec{table, k, v} <> acc)

def tables_recs(+tables: List<&2, String>, +db: D.Db, +acc: List<&2, Rec>) -> List<&2, Rec>:
  match tables:
    case Nil{}:
      acc
    case t <> rest:
      table_recs(D.all(db, t), D.keys(db, t), t, tables_recs(rest, db, acc))

def export(db: D.Db) -> String:
  J.json_render(J.JArr{recs_json(tables_recs(export_tables(), db, Nil{}), Nil{})})

# ---------------------------------------------------------------- import

def field_pick(m: Maybe<&2, J.JsonVal>) -> String:
  match m:
    case Some{J.JStr{v}}:
      v
    case _:
      ""

def field_str(fields: List<&2, J.JsonField>, +key: String) -> String:
  field_pick(J.obj_lookup(fields, key))

def rec_pick(t: String, k: String, v: String, empty: Bool) -> Maybe<&2, Rec>:
  match empty:
    case True{}:
      None{}
    case False{}:
      Some{Rec{t, k, v}}

def rec_of(+fields: List<&2, J.JsonField>) -> Maybe<&2, Rec>:
  rec_pick(field_str(fields, "table"), field_str(fields, "key"), field_str(fields, "value"), String.is_empty(field_str(fields, "key")))

def rec_put(db: D.Db, m: Maybe<&2, Rec>) -> D.Db:
  match m:
    case Some{r}:
      match r:
        case Rec{table, key, val}:
          D.put(db, table, key, val)
    case None{}:
      db

def import_items(+items: List<&2, J.JsonVal>, +db: D.Db) -> D.Db:
  match items:
    case Nil{}:
      db
    case h <> t:
      match h:
        case J.JObj{fields}:
          import_items(t, rec_put(db, rec_of(fields)))
        case _:
          import_items(t, db)

def import_val(+db: D.Db, v: J.JsonVal) -> D.Db:
  match v:
    case J.JArr{items}:
      import_items(items, db)
    case _:
      db

def parsed_pick(+db: D.Db, m: Maybe<&2, J.JsonVal>) -> D.Db:
  match m:
    case Some{v}:
      import_val(db, v)
    case None{}:
      db

def import_json(+db: D.Db, +text: String) -> D.Db:
  parsed_pick(db, J.parse_json(text))
