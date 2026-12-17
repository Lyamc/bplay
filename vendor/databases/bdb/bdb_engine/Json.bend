# Pure-Bend RFC 8259 JSON parser, validator, type inspector, length, and path extractor.
import Base

type JsonVal is Data:
  JNull{}
  JBool{v: Bool}
  JNum{raw: String}
  JStr{v: String}
  JArr{items: List<&2, JsonVal>}
  JObj{fields: List<&2, JsonField>}

type JsonField is Data:
  JsonField{key: String, val: JsonVal}

type JsonRes is Data:
  JsonRes{ok: Bool, val: JsonVal, rest: String}

type StrRes is Data:
  StrRes{ok: Bool, val: String, rest: String}

def jr_ok(r: JsonRes) -> Bool:
  match r:
    case JsonRes{ok, _, _}:
      ok

def jr_val(r: JsonRes) -> JsonVal:
  match r:
    case JsonRes{_, v, _}:
      v

def jr_rest(r: JsonRes) -> String:
  match r:
    case JsonRes{_, _, rest}:
      rest

def sr_ok(r: StrRes) -> Bool:
  match r:
    case StrRes{ok, _, _}:
      ok

def sr_val(r: StrRes) -> String:
  match r:
    case StrRes{_, v, _}:
      v

def sr_rest(r: StrRes) -> String:
  match r:
    case StrRes{_, _, rest}:
      rest

def is_ws(+c: Char) -> Bool:
  +x = Char.to_u32(c)
  Bool.or(U32.is_eq(x, 32), Bool.or(U32.is_eq(x, 9), Bool.or(U32.is_eq(x, 10), U32.is_eq(x, 13))))

def is_digit(+c: Char) -> Bool:
  +x = Char.to_u32(c)
  Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57))

def is_hex(+c: Char) -> Bool:
  +x = Char.to_u32(c)
  Bool.or(is_digit(c), Bool.or(Bool.and(U32.is_ge(x, 65), U32.is_le(x, 70)), Bool.and(U32.is_ge(x, 97), U32.is_le(x, 102))))

def skip_ws_go(t: String, mode: Bool, c: Char) -> String:
  match t mode:
    case _ False{}:
      SCon{c, t}
    case SNil{} True{}:
      SNil{}
    case SCon{+c2, t2} True{}:
      skip_ws_go(t2, is_ws(c2), c2)

def skip_ws(s: String) -> String:
  match s:
    case SNil{}:
      SNil{}
    case SCon{+c, t}:
      skip_ws_go(t, is_ws(c), c)

# String parsing (after opening '"').
def jstr_esc_char(e: Char) -> Maybe<&2, Char>:
  match e:
    case '"':
      Some{'"'}
    case '\\':
      Some{'\\'}
    case '/':
      Some{'/'}
    case 'b':
      Some{Char.from_u32(8)}
    case 'f':
      Some{Char.from_u32(12)}
    case 'n':
      Some{'\n'}
    case 'r':
      Some{'\r'}
    case 't':
      Some{'\t'}
    case _:
      None{}

def jstr_tag(+c: Char) -> Nat:
  +x = Char.to_u32(c)
  Bool.pick(Nat, U32.is_eq(x, 34), 1n,
    Bool.pick(Nat, U32.is_eq(x, 92), 2n,
      Bool.pick(Nat, U32.is_lt(x, 32), 3n, 4n)))

def parse_jstr_go(fuel: Nat, mode: Nat, s: String, acc: List<&2, Char>, esc: Maybe<&2, Char>) -> StrRes:
  match fuel:
    case 0n:
      StrRes{False{}, "", ""}
    case 1n+f:
      match mode:
        case 0n:
          match s:
            case SNil{}:
              StrRes{False{}, "", ""}
            case SCon{+c, rest}:
              parse_jstr_go(f, jstr_tag(c), SCon{c, rest}, acc, None{})
        case 1n:
          match s:
            case SCon{_, rest}:
              StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), rest}
            case _:
              StrRes{False{}, "", ""}
        case 2n:
          match s:
            case SCon{_, SCon{'u', SCon{+h1, SCon{+h2, SCon{+h3, SCon{+h4, r2}}}}}}:
              parse_jstr_go(f, Bool.pick(Nat, Bool.and(is_hex(h1), Bool.and(is_hex(h2), Bool.and(is_hex(h3), is_hex(h4)))), 0n, 3n), r2, '?' <> acc, None{})
            case SCon{_, SCon{e, rest}}:
              parse_jstr_go(f, 5n, rest, acc, jstr_esc_char(e))
            case _:
              StrRes{False{}, "", ""}
        case 3n:
          StrRes{False{}, "", ""}
        case 4n:
          match s:
            case SCon{c, rest}:
              parse_jstr_go(f, 0n, rest, c <> acc, None{})
            case _:
              StrRes{False{}, "", ""}
        case _:
          match esc:
            case Some{ec}:
              parse_jstr_go(f, 0n, s, ec <> acc, None{})
            case None{}:
              StrRes{False{}, "", ""}

def parse_jstr_after_quote(+s: String) -> StrRes:
  +fuel = Nat.add(Nat.mul(String.length(s), 3n), 4n)
  parse_jstr_go(fuel, 0n, s, Nil{}, None{})

def parse_jstr(s: String) -> StrRes:
  match s:
    case SCon{'"', rest}:
      parse_jstr_after_quote(rest)
    case _:
      StrRes{False{}, "", ""}

# Number parsing (RFC 8259).
def take_digits_step(t: String, ok: Bool, c: Char, acc: List<&2, Char>) -> StrRes:
  match t ok:
    case _ False{}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), SCon{c, t}}
    case SNil{} True{}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, c <> acc)), ""}
    case SCon{+c2, t2} True{}:
      take_digits_step(t2, is_digit(c2), c2, c <> acc)

def take_digits(s: String, acc: List<&2, Char>) -> StrRes:
  match s:
    case SNil{}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), ""}
    case SCon{+c, t}:
      take_digits_step(t, is_digit(c), c, acc)

def parse_jnum_exp_body(s: String, +prefix: String) -> StrRes:
  match s:
    case SCon{'+', r2}:
      +d = take_digits(r2, Nil{})
      StrRes{Bool.not(String.is_empty(sr_val(d))), prefix ++ "e+" ++ sr_val(d), sr_rest(d)}
    case SCon{'-', r2}:
      +d = take_digits(r2, Nil{})
      StrRes{Bool.not(String.is_empty(sr_val(d))), prefix ++ "e-" ++ sr_val(d), sr_rest(d)}
    case r2:
      +d = take_digits(r2, Nil{})
      StrRes{Bool.not(String.is_empty(sr_val(d))), prefix ++ "e" ++ sr_val(d), sr_rest(d)}

def parse_jnum_exp_pick(ise: Bool, e: Char, rest: String, +prefix: String) -> StrRes:
  match ise:
    case False{}:
      StrRes{True{}, prefix, SCon{e, rest}}
    case True{}:
      parse_jnum_exp_body(rest, prefix)

def parse_jnum_exp(s: String, +prefix: String) -> StrRes:
  match s:
    case SCon{+e, rest}:
      parse_jnum_exp_pick(Bool.or(Char.is_eq(e, 'e'), Char.is_eq(e, 'E')), e, rest, prefix)
    case SNil{}:
      StrRes{True{}, prefix, ""}

def parse_jnum_frac_fin(empty: Bool, +val: String, rest: String, +prefix: String) -> StrRes:
  match empty:
    case True{}:
      StrRes{False{}, "", ""}
    case False{}:
      parse_jnum_exp(rest, prefix ++ "." ++ val)

def parse_jnum_frac_d(d: StrRes, +prefix: String) -> StrRes:
  match d:
    case StrRes{_, +v, rest}:
      parse_jnum_frac_fin(String.is_empty(v), v, rest, prefix)

def parse_jnum_frac(s: String, +prefix: String) -> StrRes:
  match s:
    case SCon{'.', rest}:
      parse_jnum_frac_d(take_digits(rest, Nil{}), prefix)
    case rest:
      parse_jnum_exp(rest, prefix)

def parse_jnum_int_pick(d19: Bool, c: Char, rest: String, +sign: String) -> StrRes:
  match d19:
    case False{}:
      StrRes{False{}, "", ""}
    case True{}:
      +d = take_digits(rest, c <> Nil{})
      parse_jnum_frac(sr_rest(d), sign ++ sr_val(d))

def parse_jnum_int(s: String, +sign: String) -> StrRes:
  match s:
    case SCon{'0', rest}:
      parse_jnum_frac(rest, sign ++ "0")
    case SCon{+c, rest}:
      parse_jnum_int_pick(Bool.and(U32.is_ge(Char.to_u32(c), 49), U32.is_le(Char.to_u32(c), 57)), c, rest, sign)
    case SNil{}:
      StrRes{False{}, "", ""}

def parse_jnum(s: String) -> StrRes:
  match s:
    case SCon{'-', rest}:
      parse_jnum_int(rest, "-")
    case rest:
      parse_jnum_int(rest, "")

# Unified non-mutually-recursive JSON parser.
# Modes:
# 0 = skip_ws then dispatch to 1
# 1 = parse value at trimmed s
# 2 = check empty array ']' or start mode 3
# 3 = parse array item -> mode 4
# 4 = continue array after item (cur = JsonRes)
# 5 = check empty object '}' or start mode 6
# 6 = parse object key -> mode 7
# 7 = after object key (kr = StrRes), expect ':' then parse value -> mode 8
# 8 = continue object after value (cur = JsonRes, cur_k = String)
def parse_json_go(fuel: Nat, mode: Nat, s: String, acc_arr: List<&2, JsonVal>, acc_obj: List<&2, JsonField>, cur: JsonRes, kr: StrRes, +cur_k: String) -> JsonRes:
  match fuel:
    case 0n:
      JsonRes{False{}, JNull{}, ""}
    case 1n+f:
      match mode:
        case 0n:
          parse_json_go(f, 1n, skip_ws(s), acc_arr, acc_obj, cur, kr, cur_k)
        case 1n:
          match s:
            case SNil{}:
              JsonRes{False{}, JNull{}, ""}
            case SCon{'n', SCon{'u', SCon{'l', SCon{'l', rest}}}}:
              JsonRes{True{}, JNull{}, rest}
            case SCon{'t', SCon{'r', SCon{'u', SCon{'e', rest}}}}:
              JsonRes{True{}, JBool{True{}}, rest}
            case SCon{'f', SCon{'a', SCon{'l', SCon{'s', SCon{'e', rest}}}}}:
              JsonRes{True{}, JBool{False{}}, rest}
            case SCon{'"', rest}:
              +sr = parse_jstr_after_quote(rest)
              JsonRes{sr_ok(sr), JStr{sr_val(sr)}, sr_rest(sr)}
            case SCon{'[', rest}:
              parse_json_go(f, 2n, skip_ws(rest), Nil{}, Nil{}, cur, kr, "")
            case SCon{'{', rest}:
              parse_json_go(f, 5n, skip_ws(rest), Nil{}, Nil{}, cur, kr, "")
            case rest:
              +nr = parse_jnum(rest)
              JsonRes{sr_ok(nr), JNum{sr_val(nr)}, sr_rest(nr)}
        case 2n:
          match s:
            case SCon{']', r2}:
              JsonRes{True{}, JArr{Nil{}}, r2}
            case r2:
              parse_json_go(f, 3n, r2, Nil{}, Nil{}, cur, kr, "")
        case 3n:
          +f2 = f
          +item = parse_json_go(f2, 0n, s, Nil{}, Nil{}, JsonRes{False{}, JNull{}, ""}, StrRes{False{}, "", ""}, "")
          parse_json_go(f2, 4n, "", acc_arr, Nil{}, item, kr, "")
        case 4n:
          match cur:
            case JsonRes{False{}, _, _}:
              JsonRes{False{}, JNull{}, ""}
            case JsonRes{True{}, v, rest}:
              parse_json_go(f, 9n, skip_ws(rest), v <> acc_arr, Nil{}, JsonRes{False{}, JNull{}, ""}, kr, "")
        case 9n:
          match s:
            case SCon{',', r2}:
              parse_json_go(f, 3n, r2, acc_arr, Nil{}, cur, kr, "")
            case SCon{']', r2}:
              JsonRes{True{}, JArr{List.reverse(&2, JsonVal, acc_arr)}, r2}
            case _:
              JsonRes{False{}, JNull{}, ""}
        case 5n:
          match s:
            case SCon{'}', r2}:
              JsonRes{True{}, JObj{Nil{}}, r2}
            case r2:
              parse_json_go(f, 6n, r2, Nil{}, Nil{}, cur, kr, "")
        case 6n:
          parse_json_go(f, 7n, "", Nil{}, acc_obj, cur, parse_jstr(skip_ws(s)), "")
        case 7n:
          match kr:
            case StrRes{False{}, _, _}:
              JsonRes{False{}, JNull{}, ""}
            case StrRes{True{}, k, rest}:
              parse_json_go(f, 10n, skip_ws(rest), Nil{}, acc_obj, cur, StrRes{False{}, "", ""}, k)
        case 10n:
          match s:
            case SCon{':', r1}:
              +f2 = f
              +vr = parse_json_go(f2, 0n, r1, Nil{}, Nil{}, JsonRes{False{}, JNull{}, ""}, StrRes{False{}, "", ""}, "")
              parse_json_go(f2, 8n, "", Nil{}, acc_obj, vr, kr, cur_k)
            case _:
              JsonRes{False{}, JNull{}, ""}
        case 8n:
          match cur:
            case JsonRes{False{}, _, _}:
              JsonRes{False{}, JNull{}, ""}
            case JsonRes{True{}, v, rest}:
              parse_json_go(f, 11n, skip_ws(rest), Nil{}, JsonField{cur_k, v} <> acc_obj, JsonRes{False{}, JNull{}, ""}, kr, "")
        case _:
          match s:
            case SCon{',', r3}:
              parse_json_go(f, 6n, r3, Nil{}, acc_obj, cur, kr, "")
            case SCon{'}', r3}:
              JsonRes{True{}, JObj{List.reverse(&2, JsonField, acc_obj)}, r3}
            case _:
              JsonRes{False{}, JNull{}, ""}

def parse_json(+s: String) -> Maybe<&2, JsonVal>:
  +fuel = Nat.add(Nat.mul(String.length(s), 6n), 24n)
  +r = parse_json_go(fuel, 0n, s, Nil{}, Nil{}, JsonRes{False{}, JNull{}, ""}, StrRes{False{}, "", ""}, "")
  +ok = Bool.and(jr_ok(r), String.is_empty(skip_ws(jr_rest(r))))
  Bool.pick(Maybe<&2, JsonVal>, ok, Some{jr_val(r)}, None{})

def json_valid_m(m: Maybe<&2, JsonVal>) -> Bool:
  match m:
    case Some{_}:
      True{}
    case None{}:
      False{}

def json_valid(+s: String) -> Bool:
  json_valid_m(parse_json(s))

def json_val_type(v: JsonVal) -> String:
  match v:
    case JNull{}:
      "null"
    case JBool{_}:
      "boolean"
    case JNum{_}:
      "number"
    case JStr{_}:
      "string"
    case JArr{_}:
      "array"
    case JObj{_}:
      "object"

def json_type_m(m: Maybe<&2, JsonVal>) -> Maybe<&2, String>:
  match m:
    case Some{v}:
      Some{json_val_type(v)}
    case None{}:
      None{}

def json_type(+s: String) -> Maybe<&2, String>:
  json_type_m(parse_json(s))

def json_val_len(v: JsonVal) -> U32:
  match v:
    case JArr{xs}:
      U32.from_nat(List.length(&2, JsonVal, xs))
    case JObj{fs}:
      U32.from_nat(List.length(&2, JsonField, fs))
    case _:
      0

def json_len_m(m: Maybe<&2, JsonVal>) -> Maybe<&2, U32>:
  match m:
    case Some{v}:
      Some{json_val_len(v)}
    case None{}:
      None{}

def json_length(+s: String) -> Maybe<&2, U32>:
  json_len_m(parse_json(s))

def escape_jstr_go(s: String, acc: List<&2, Char>) -> String:
  match s:
    case SNil{}:
      String.from_list(List.reverse(&2, Char, acc))
    case SCon{'"', t}:
      escape_jstr_go(t, '"' <> ('\\' <> acc))
    case SCon{'\\', t}:
      escape_jstr_go(t, '\\' <> ('\\' <> acc))
    case SCon{'\n', t}:
      escape_jstr_go(t, 'n' <> ('\\' <> acc))
    case SCon{'\r', t}:
      escape_jstr_go(t, 'r' <> ('\\' <> acc))
    case SCon{'\t', t}:
      escape_jstr_go(t, 't' <> ('\\' <> acc))
    case SCon{c, t}:
      escape_jstr_go(t, c <> acc)

def render_json_go(fuel: Nat, mode: Nat, v: JsonVal, xs: List<&2, JsonVal>, fs: List<&2, JsonField>, +acc: String, first: Bool) -> String:
  match fuel:
    case 0n:
      acc
    case 1n+f:
      match mode:
        case 0n:
          match v:
            case JNull{}:
              "null"
            case JBool{b}:
              Bool.pick(String, b, "true", "false")
            case JNum{raw}:
              raw
            case JStr{sv}:
              "\"" ++ escape_jstr_go(sv, Nil{}) ++ "\""
            case JArr{items}:
              "[" ++ render_json_go(f, 1n, JNull{}, items, Nil{}, "", True{}) ++ "]"
            case JObj{fields}:
              "{" ++ render_json_go(f, 2n, JNull{}, Nil{}, fields, "", True{}) ++ "}"
        case 1n:
          match xs:
            case Nil{}:
              acc
            case h <> t:
              +f2 = f
              +sep = Bool.pick(String, first, "", ",")
              +part = render_json_go(f2, 0n, h, Nil{}, Nil{}, "", True{})
              render_json_go(f2, 1n, JNull{}, t, Nil{}, acc ++ sep ++ part, False{})
        case _:
          match fs:
            case Nil{}:
              acc
            case JsonField{k, fv} <> t:
              +f2 = f
              +sep = Bool.pick(String, first, "", ",")
              +part = "\"" ++ escape_jstr_go(k, Nil{}) ++ "\":" ++ render_json_go(f2, 0n, fv, Nil{}, Nil{}, "", True{})
              render_json_go(f2, 2n, JNull{}, Nil{}, t, acc ++ sep ++ part, False{})

def json_render(v: JsonVal) -> String:
  render_json_go(256n, 0n, v, Nil{}, Nil{}, "", True{})

def json_to_scalar(v: JsonVal) -> String:
  match v:
    case JStr{sv}:
      sv
    case JNum{raw}:
      raw
    case JBool{b}:
      Bool.pick(String, b, "true", "false")
    case JNull{}:
      "null"
    case other:
      json_render(other)

# Path parsing: supports "$.a.b[0].c", "a.b", "$[1]".
type PathSeg is Data:
  PKey{k: String}
  PIdx{i: Nat}

def parse_nat_step(t: String, ok: Bool, c: Char, acc: Nat) -> Nat:
  match t ok:
    case _ False{}:
      acc
    case SNil{} True{}:
      Nat.add(Nat.mul(acc, 10n), U32.to_nat(U32.sub(Char.to_u32(c), 48)))
    case SCon{+c2, t2} True{}:
      parse_nat_step(t2, is_digit(c2), c2, Nat.add(Nat.mul(acc, 10n), U32.to_nat(U32.sub(Char.to_u32(c), 48))))

def parse_nat_str(s: String, acc: Nat) -> Nat:
  match s:
    case SNil{}:
      acc
    case SCon{+c, t}:
      parse_nat_step(t, is_digit(c), c, acc)

def parse_path_idx(s: String, acc: List<&2, Char>) -> StrRes:
  match s:
    case SNil{}:
      StrRes{False{}, "", ""}
    case SCon{']', rest}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), rest}
    case SCon{c, t}:
      parse_path_idx(t, c <> acc)

def parse_path_key(s: String, acc: List<&2, Char>) -> StrRes:
  match s:
    case SNil{}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), ""}
    case SCon{'.', rest}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), SCon{'.', rest}}
    case SCon{'[', rest}:
      StrRes{True{}, String.from_list(List.reverse(&2, Char, acc)), SCon{'[', rest}}
    case SCon{c, t}:
      parse_path_key(t, c <> acc)

def parse_path_go(fuel: Nat, mode: Nat, s: String, sr: StrRes, acc: List<&2, PathSeg>) -> List<&2, PathSeg>:
  match fuel:
    case 0n:
      List.reverse(&2, PathSeg, acc)
    case 1n+f:
      match mode:
        case 0n:
          match s:
            case SNil{}:
              List.reverse(&2, PathSeg, acc)
            case SCon{'$', rest}:
              parse_path_go(f, 0n, rest, sr, acc)
            case SCon{'.', rest}:
              parse_path_go(f, 0n, rest, sr, acc)
            case SCon{'[', rest}:
              parse_path_go(f, 1n, "", parse_path_idx(rest, Nil{}), acc)
            case rest:
              parse_path_go(f, 2n, "", parse_path_key(rest, Nil{}), acc)
        case 1n:
          match sr:
            case StrRes{True{}, v, rest}:
              parse_path_go(f, 0n, rest, StrRes{False{}, "", ""}, PIdx{parse_nat_str(v, 0n)} <> acc)
            case StrRes{False{}, _, _}:
              List.reverse(&2, PathSeg, acc)
        case _:
          match sr:
            case StrRes{_, SNil{}, _}:
              List.reverse(&2, PathSeg, acc)
            case StrRes{_, k, rest}:
              parse_path_go(f, 0n, rest, StrRes{False{}, "", ""}, PKey{k} <> acc)

def obj_lookup(fs: List<&2, JsonField>, +k: String) -> Maybe<&2, JsonVal>:
  match fs:
    case Nil{}:
      None{}
    case JsonField{fk, fv} <> t:
      Bool.pick(Maybe<&2, JsonVal>, String.eq(fk, k), Some{fv}, obj_lookup(t, k))

def extract_step(v: JsonVal, seg: PathSeg) -> Maybe<&2, JsonVal>:
  match v seg:
    case JObj{fs} PKey{k}:
      obj_lookup(fs, k)
    case JArr{xs} PIdx{i}:
      List.get(&2, JsonVal, xs, i)
    case _ _:
      None{}

def extract_path_go(fuel: Nat, mode: Nat, +v: JsonVal, cur: Maybe<&2, JsonVal>, segs: List<&2, PathSeg>) -> Maybe<&2, JsonVal>:
  match fuel:
    case 0n:
      None{}
    case 1n+f:
      match mode:
        case 0n:
          match segs:
            case Nil{}:
              Some{v}
            case seg <> t:
              extract_path_go(f, 1n, v, extract_step(v, seg), t)
        case _:
          match cur:
            case None{}:
              None{}
            case Some{next}:
              extract_path_go(f, 0n, next, None{}, segs)

def json_extract_m(m: Maybe<&2, JsonVal>, +path: String) -> Maybe<&2, JsonVal>:
  match m:
    case None{}:
      None{}
    case Some{v}:
      +fuel = Nat.add(Nat.mul(String.length(path), 3n), 16n)
      extract_path_go(fuel, 0n, v, None{}, parse_path_go(fuel, 0n, path, StrRes{False{}, "", ""}, Nil{}))

def json_extract(+doc: String, +path: String) -> Maybe<&2, JsonVal>:
  json_extract_m(parse_json(doc), path)
