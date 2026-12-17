import Base
import ../bdb_value/Protocol.bend as V

# bdb_sql: full SQL tokenizer and recursive-descent parser for bdb.
# Supports comments (-- and /* */), escaped quotes (''), quoted identifiers ("..."),
# nested function expressions, CASE WHEN, IN lists & subqueries, EXISTS, scalar
# subqueries, window functions with PARTITION BY / ORDER BY, multi-column ORDER BY,
# multi-expr GROUP BY, LIMIT/OFFSET, multi-table JOINs (INNER/LEFT/RIGHT/FULL/CROSS),
# column constraints, CTEs, set operations, and full PostgreSQL/SQLite/MSSQL DDL.

type Token is Data:
  Word{v: String}
  Number{v: String}
  Quoted{v: String}
  Op{v: String}
  End{}

def is_digit_char(+c: Char) -> Bool:
  +x = Char.to_u32(c)
  Bool.and(U32.is_ge(x, 48), U32.is_le(x, 57))

def is_alpha_char(+c: Char) -> Bool:
  +x = Char.to_u32(c)
  upper = Bool.and(U32.is_ge(x, 65), U32.is_le(x, 90))
  lower = Bool.and(U32.is_ge(x, 97), U32.is_le(x, 122))
  Bool.or(upper, lower)

def is_word_char(+c: Char) -> Bool:
  Bool.or(is_alpha_char(c), Bool.or(is_digit_char(c), Char.is_eq(c, '_')))

def char_string(+c: Char) -> String:
  String.from_list(c <> Nil{})

def token_string(t: Token) -> String:
  match t:
    case Word{v}:
      v
    case Number{v}:
      v
    case Quoted{v}:
      v
    case Op{v}:
      v
    case End{}:
      ""

def is_word(t: Token, +s: String) -> Bool:
  match t:
    case Word{v}:
      String.eq(String.to_upper(v), s)
    case _:
      False{}

def is_op(t: Token, +s: String) -> Bool:
  match t:
    case Op{v}:
      String.eq(v, s)
    case _:
      False{}

def pick_nat(a: Nat, b: Nat, cond: Bool) -> Nat:
  match cond:
    case True{}:
      a
    case False{}:
      b

def pick_string(a: String, b: String, cond: Bool) -> String:
  match cond:
    case True{}:
      a
    case False{}:
      b

def pick_tokens(a: List<&2, Token>, b: List<&2, Token>, cond: Bool) -> List<&2, Token>:
  match cond:
    case True{}:
      a
    case False{}:
      b

def finish_tokens(out: List<&2, Token>) -> List<&2, Token>:
  List.reverse(&2, Token, End{} <> out)

def mode_word(+c: Char, word: Bool) -> Nat:
  match word:
    case True{}:
      2n
    case False{}:
      0n

def mode_digit(+c: Char, digit: Bool) -> Nat:
  match digit:
    case True{}:
      3n
    case False{}:
      mode_word(c, is_word_char(c))

def mode_dquote(+c: Char, dq: Bool) -> Nat:
  match dq:
    case True{}:
      4n
    case False{}:
      mode_digit(c, is_digit_char(c))

def mode_quote(+c: Char, quote: Bool) -> Nat:
  match quote:
    case True{}:
      1n
    case False{}:
      mode_dquote(c, Char.is_eq(c, '"'))

def start_mode(+c: Char) -> Nat:
  mode_quote(c, Char.is_eq(c, '\''))

def is_quote_char(+c: Char) -> Bool:
  Bool.or(Char.is_eq(c, '\''), Char.is_eq(c, '"'))

def start_acc_of(+c: Char, word: Bool) -> String:
  match word:
    case True{}:
      char_string(c)
    case False{}:
      SNil{}

def start_normal_acc(+c: Char, space: Bool) -> String:
  match space:
    case True{}:
      SNil{}
    case False{}:
      start_acc_of(c, Bool.and(Bool.not(is_quote_char(c)), is_word_char(c)))

def out_op(+c: Char, out: List<&2, Token>, quote: Bool) -> List<&2, Token>:
  match quote:
    case True{}:
      out
    case False{}:
      Op{char_string(c)} <> out

def out_word(+c: Char, out: List<&2, Token>, word: Bool) -> List<&2, Token>:
  match word:
    case True{}:
      out
    case False{}:
      out_op(c, out, is_quote_char(c))

def start_out(+c: Char, out: List<&2, Token>, space: Bool) -> List<&2, Token>:
  match space:
    case True{}:
      out
    case False{}:
      out_word(c, out, is_word_char(c))

def word_flush_out(+c: Char, +acc: String, out: List<&2, Token>, cont: Bool) -> List<&2, Token>:
  match cont:
    case True{}:
      out
    case False{}:
      start_out(c, Word{acc} <> out, Char.is_space(c))

def num_flush_out(+c: Char, +acc: String, out: List<&2, Token>, cont: Bool) -> List<&2, Token>:
  match cont:
    case True{}:
      out
    case False{}:
      start_out(c, Number{acc} <> out, Char.is_space(c))

def lex_all(s: String, mode: Nat, +acc: String, +out: List<&2, Token>) -> List<&2, Token>:
  match s mode:
    case SNil{} 0n:
      finish_tokens(out)
    case SCon{'-', SCon{'-', t}} 0n:
      lex_all(t, 5n, SNil{}, out)
    case SCon{'/', SCon{'*', t}} 0n:
      lex_all(t, 6n, SNil{}, out)
    case SCon{+c, t} 0n:
      +space = Char.is_space(c)
      m2 = pick_nat(0n, start_mode(c), space)
      a2 = pick_string(SNil{}, start_normal_acc(c, space), space)
      o2 = pick_tokens(out, start_out(c, out, space), space)
      lex_all(t, m2, a2, o2)
    case SNil{} 1n:
      finish_tokens(Quoted{acc} <> out)
    case SCon{'\'', SCon{'\'', t}} 1n:
      lex_all(t, 1n, String.append(acc, "'"), out)
    case SCon{'\'', t} 1n:
      lex_all(t, 0n, SNil{}, Quoted{acc} <> out)
    case SCon{c, t} 1n:
      lex_all(t, 1n, String.append(acc, char_string(c)), out)
    case SNil{} 2n:
      finish_tokens(Word{acc} <> out)
    case SCon{'-', SCon{'-', t}} 2n:
      lex_all(t, 5n, SNil{}, Word{acc} <> out)
    case SCon{'/', SCon{'*', t}} 2n:
      lex_all(t, 6n, SNil{}, Word{acc} <> out)
    case SCon{+c, t} 2n:
      +cont = is_word_char(c)
      m2 = pick_nat(2n, start_mode(c), cont)
      a2 = pick_string(String.append(acc, char_string(c)), start_acc_of(c, is_word_char(c)), cont)
      o2 = word_flush_out(c, acc, out, cont)
      lex_all(t, m2, a2, o2)
    case SNil{} 3n:
      finish_tokens(Number{acc} <> out)
    case SCon{'-', SCon{'-', t}} 3n:
      lex_all(t, 5n, SNil{}, Number{acc} <> out)
    case SCon{'/', SCon{'*', t}} 3n:
      lex_all(t, 6n, SNil{}, Number{acc} <> out)
    case SCon{+c, t} 3n:
      +cont = Bool.or(is_digit_char(c), Char.is_eq(c, '.'))
      m2 = pick_nat(3n, start_mode(c), cont)
      a2 = pick_string(String.append(acc, char_string(c)), start_acc_of(c, is_word_char(c)), cont)
      o2 = num_flush_out(c, acc, out, cont)
      lex_all(t, m2, a2, o2)
    case SNil{} 4n:
      finish_tokens(Word{acc} <> out)
    case SCon{'"', SCon{'"', t}} 4n:
      lex_all(t, 4n, String.append(acc, "\""), out)
    case SCon{'"', t} 4n:
      lex_all(t, 0n, SNil{}, Word{acc} <> out)
    case SCon{c, t} 4n:
      lex_all(t, 4n, String.append(acc, char_string(c)), out)
    case SNil{} 5n:
      finish_tokens(out)
    case SCon{'\n', t} 5n:
      lex_all(t, 0n, SNil{}, out)
    case SCon{_, t} 5n:
      lex_all(t, 5n, SNil{}, out)
    case SNil{} 6n:
      finish_tokens(out)
    case SCon{'*', SCon{'/', t}} 6n:
      lex_all(t, 0n, SNil{}, out)
    case SCon{_, t} 6n:
      lex_all(t, 6n, SNil{}, out)
    case _ _:
      finish_tokens(out)

def lex(s: String) -> List<&2, Token>:
  lex_all(s, 0n, SNil{}, Nil{})

# AST types.

type OrderItem is Data:
  OrderItem{expr: Expr, desc: Bool}

type JoinKind is Data:
  InnerJoin{}
  LeftJoin{}
  RightJoin{}
  FullJoin{}
  CrossJoin{}

type Expr is Data:
  Lit{v: V.SqlValue}
  Col{name: String}
  Star{}
  Bin{op: String, lhs: Expr, rhs: Expr}
  Neg{e: Expr}
  Group{e: Expr}
  Alias{name: String, expr: Expr}
  Func{name: String, arg: Expr}
  Func2{name: String, lhs: Expr, rhs: Expr}
  FuncN{name: String, args: List<&2, Expr>}
  Between{x: Expr, lo: Expr, hi: Expr}
  If{cond: Expr, yes: Expr, no: Expr}
  InList{x: Expr, vals: List<&2, Expr>, negated: Bool}
  InSubquery{x: Expr, query: Stmt, negated: Bool}
  Exists{query: Stmt, negated: Bool}
  Subquery{query: Stmt}
  InSubqueryToks{x: Expr, toks: List<&2, Token>, negated: Bool}
  ExistsToks{toks: List<&2, Token>, negated: Bool}
  SubqueryToks{toks: List<&2, Token>}
  Window{name: String, arg: Maybe<&2, Expr>, partition: List<&2, Expr>, order: List<&2, OrderItem>}

type ColumnDef is Data:
  ColumnDef{name: String, kind: String, primary: Bool, not_null: Bool, unique: Bool, autoinc: Bool, default_val: Maybe<&2, Expr>}

type Assignment is Data:
  Assignment{name: String, value: Expr}

type JoinSpec is Data:
  JoinSpec{kind: JoinKind, table: String, alias: String, cond: Maybe<&2, Expr>}

type Stmt is Data:
  CreateTable{name: String, cols: List<&2, ColumnDef>}
  Insert{table: String, cols: List<&2, String>, rows: List<&2, List<&2, Expr>>, returning: List<&2, Expr>}
  Replace{table: String, cols: List<&2, String>, rows: List<&2, List<&2, Expr>>}
  Select{table: String, alias: String, cols: List<&2, Expr>, cond: Maybe<&2, Expr>, orders: List<&2, OrderItem>, limit: Maybe<&2, U32>, offset: Maybe<&2, U32>, distinct: Bool, groups: List<&2, Expr>, having: Maybe<&2, Expr>, joins: List<&2, JoinSpec>}
  Update{table: String, sets: List<&2, Assignment>, cond: Maybe<&2, Expr>}
  Delete{table: String, cond: Maybe<&2, Expr>}
  DropTable{name: String}
  DropObject{kind: String, name: String, if_exists: Bool}
  Begin{}
  Commit{}
  Rollback{}
  Savepoint{name: String}
  ReleaseSavepoint{name: String}
  RollbackTo{name: String}
  Vacuum{}
  Truncate{table: String}
  Explain{stmt: Stmt}
  CreateIndex{name: String, table: String, col: String}
  CreateView{name: String, query: Stmt}
  CreateMatView{name: String, query: Stmt}
  RefreshMatView{name: String}
  CreateTrigger{name: String, timing: String, event: String, table: String, body: Stmt}
  AlterTable{table: String, action: String, col: String, kind: String}
  CreateSequence{name: String, start: U32}
  CreateRole{name: String, password: String}
  Grant{priv: String, target: String, role: String}
  Revoke{priv: String, target: String, role: String}
  CreateSchema{name: String}
  CreateTypeEnum{name: String, values: List<&2, String>}
  CreateTablespace{name: String, location: String}
  CreatePolicy{name: String, table: String, cond: Maybe<&2, Expr>}
  CreateEventTrigger{name: String, event: String, func: String}
  CreatePublication{name: String, table: String}
  CreateSubscription{name: String, pub: String}
  CreateFdw{name: String}
  CreateServer{name: String, fdw: String}
  CreateForeignTable{name: String, cols: List<&2, ColumnDef>, server: String}
  CreatePartition{name: String, parent: String, bound: String}
  LoadExtension{name: String}
  ShowExtensions{}
  SetGuc{name: String, value: String}
  ShowGuc{name: String}
  LockTable{table: String, mode: String}
  Listen{channel: String}
  Unlisten{channel: String}
  Notify{channel: String, payload: String}
  With{name: String, query: Stmt, body: Stmt}
  SetOp{op: String, left: Stmt, right: Stmt, all: Bool}

def simple_col(name: String, kind: String, primary: Bool) -> ColumnDef:
  ColumnDef{name, kind, primary, False{}, False{}, False{}, None{}}

# Data-kinded parser result wrappers (reusable with +, zero computed destructuring).

type TokPair is Data:
  TokPair{a: List<&2, Token>, b: List<&2, Token>}

def tp_a(p: TokPair) -> List<&2, Token>:
  match p:
    case TokPair{a, _}:
      a

def tp_b(p: TokPair) -> List<&2, Token>:
  match p:
    case TokPair{_, b}:
      b

type TokSplit is Data:
  TokSplit{ok: Bool, before: List<&2, Token>, after: List<&2, Token>}

def ts_ok(s: TokSplit) -> Bool:
  match s:
    case TokSplit{ok, _, _}:
      ok

def ts_before(s: TokSplit) -> List<&2, Token>:
  match s:
    case TokSplit{_, a, _}:
      a

def ts_after(s: TokSplit) -> List<&2, Token>:
  match s:
    case TokSplit{_, _, b}:
      b

type SetSplit is Data:
  SetSplit{op: String, left: List<&2, Token>, right: List<&2, Token>}

def ss_op(s: SetSplit) -> String:
  match s:
    case SetSplit{op, _, _}:
      op

def ss_left(s: SetSplit) -> List<&2, Token>:
  match s:
    case SetSplit{_, l, _}:
      l

def ss_right(s: SetSplit) -> List<&2, Token>:
  match s:
    case SetSplit{_, _, r}:
      r

type BoolToks is Data:
  BoolToks{flag: Bool, toks: List<&2, Token>}

def bt_flag(x: BoolToks) -> Bool:
  match x:
    case BoolToks{f, _}:
      f

def bt_toks(x: BoolToks) -> List<&2, Token>:
  match x:
    case BoolToks{_, t}:
      t

type ERes is Data:
  ERes{val: Maybe<&2, Expr>, rest: List<&2, Token>}

def eres_val(r: ERes) -> Maybe<&2, Expr>:
  match r:
    case ERes{v, _}:
      v

def eres_rest(r: ERes) -> List<&2, Token>:
  match r:
    case ERes{_, t}:
      t

type StrRes is Data:
  StrRes{val: String, rest: List<&2, Token>}

def strres_val(r: StrRes) -> String:
  match r:
    case StrRes{v, _}:
      v

def strres_rest(r: StrRes) -> List<&2, Token>:
  match r:
    case StrRes{_, t}:
      t

type NameRes is Data:
  NameRes{val: Maybe<&2, String>, rest: List<&2, Token>}

def nameres_val(r: NameRes) -> Maybe<&2, String>:
  match r:
    case NameRes{v, _}:
      v

def nameres_rest(r: NameRes) -> List<&2, Token>:
  match r:
    case NameRes{_, t}:
      t

type NamesRes is Data:
  NamesRes{val: List<&2, String>, rest: List<&2, Token>}

def namesres_val(r: NamesRes) -> List<&2, String>:
  match r:
    case NamesRes{v, _}:
      v

def namesres_rest(r: NamesRes) -> List<&2, Token>:
  match r:
    case NamesRes{_, t}:
      t

type ExprsRes is Data:
  ExprsRes{val: List<&2, Expr>, rest: List<&2, Token>}

def exprsres_val(r: ExprsRes) -> List<&2, Expr>:
  match r:
    case ExprsRes{v, _}:
      v

def exprsres_rest(r: ExprsRes) -> List<&2, Token>:
  match r:
    case ExprsRes{_, t}:
      t

type OrdsRes is Data:
  OrdsRes{val: List<&2, OrderItem>, rest: List<&2, Token>}

def ordsres_val(r: OrdsRes) -> List<&2, OrderItem>:
  match r:
    case OrdsRes{v, _}:
      v

def ordsres_rest(r: OrdsRes) -> List<&2, Token>:
  match r:
    case OrdsRes{_, t}:
      t

type JoinsRes is Data:
  JoinsRes{val: List<&2, JoinSpec>, rest: List<&2, Token>}

def joinsres_val(r: JoinsRes) -> List<&2, JoinSpec>:
  match r:
    case JoinsRes{v, _}:
      v

def joinsres_rest(r: JoinsRes) -> List<&2, Token>:
  match r:
    case JoinsRes{_, t}:
      t

type U32Res is Data:
  U32Res{val: Maybe<&2, U32>, rest: List<&2, Token>}

def u32res_val(r: U32Res) -> Maybe<&2, U32>:
  match r:
    case U32Res{v, _}:
      v

def u32res_rest(r: U32Res) -> List<&2, Token>:
  match r:
    case U32Res{_, t}:
      t

type ColRes is Data:
  ColRes{val: ColumnDef, rest: List<&2, Token>}

def colres_val(r: ColRes) -> ColumnDef:
  match r:
    case ColRes{v, _}:
      v

def colres_rest(r: ColRes) -> List<&2, Token>:
  match r:
    case ColRes{_, t}:
      t

type ColsRes is Data:
  ColsRes{val: List<&2, ColumnDef>, rest: List<&2, Token>}

def colsres_val(r: ColsRes) -> List<&2, ColumnDef>:
  match r:
    case ColsRes{v, _}:
      v

def colsres_rest(r: ColsRes) -> List<&2, Token>:
  match r:
    case ColsRes{_, t}:
      t

type RowsRes is Data:
  RowsRes{val: List<&2, List<&2, Expr>>, rest: List<&2, Token>}

def rowsres_val(r: RowsRes) -> List<&2, List<&2, Expr>>:
  match r:
    case RowsRes{v, _}:
      v

def rowsres_rest(r: RowsRes) -> List<&2, Token>:
  match r:
    case RowsRes{_, t}:
      t

type AssignsRes is Data:
  AssignsRes{val: List<&2, Assignment>, rest: List<&2, Token>}

def assignsres_val(r: AssignsRes) -> List<&2, Assignment>:
  match r:
    case AssignsRes{v, _}:
      v

def assignsres_rest(r: AssignsRes) -> List<&2, Token>:
  match r:
    case AssignsRes{_, t}:
      t

type SRes is Data:
  SRes{val: Maybe<&2, Stmt>, rest: List<&2, Token>}

def sres_val(r: SRes) -> Maybe<&2, Stmt>:
  match r:
    case SRes{v, _}:
      v

def sres_rest(r: SRes) -> List<&2, Token>:
  match r:
    case SRes{_, t}:
      t

def sres_to_pair(r: SRes) -> Maybe<&2, Stmt> & List<&2, Token>:
  match r:
    case SRes{v, t}:
      (v, t)

def eres_to_pair(r: ERes) -> Maybe<&2, Expr> & List<&2, Token>:
  match r:
    case ERes{v, t}:
      (v, t)

# Token utilities.

def peek_word(toks: List<&2, Token>, +s: String) -> Bool:
  match toks:
    case Con{Word{v}, _}:
      String.eq(String.to_upper(v), s)
    case _:
      False{}

def peek_op(toks: List<&2, Token>, +s: String) -> Bool:
  match toks:
    case Con{Op{v}, _}:
      String.eq(v, s)
    case _:
      False{}

def skip_op_choose(+toks: List<&2, Token>, t: List<&2, Token>, same: Bool) -> List<&2, Token>:
  match same:
    case True{}:
      t
    case False{}:
      toks

def skip_op(+toks: List<&2, Token>, +s: String) -> List<&2, Token>:
  match toks:
    case Con{Op{v}, t}:
      skip_op_choose(toks, t, String.eq(v, s))
    case _:
      toks

def skip_word_choose(+toks: List<&2, Token>, t: List<&2, Token>, same: Bool) -> List<&2, Token>:
  match same:
    case True{}:
      t
    case False{}:
      toks

def skip_word(+toks: List<&2, Token>, +s: String) -> List<&2, Token>:
  match toks:
    case Con{Word{v}, t}:
      skip_word_choose(toks, t, String.eq(String.to_upper(v), s))
    case _:
      toks

def next_word(toks: List<&2, Token>) -> String:
  match toks:
    case Con{Word{v}, _}:
      v
    case _:
      ""

def next_quoted(toks: List<&2, Token>) -> String:
  match toks:
    case Con{Quoted{v}, _}:
      v
    case _:
      ""

def next_val_tok(toks: List<&2, Token>) -> String:
  match toks:
    case Con{Quoted{v}, _}:
      v
    case Con{Word{v}, _}:
      v
    case Con{Number{v}, _}:
      v
    case _:
      ""

def maybe_str_or(m: Maybe<&2, String>, defv: String) -> String:
  match m:
    case Some{v}:
      v
    case None{}:
      defv

def maybe_u32_or(m: Maybe<&2, U32>, defv: U32) -> U32:
  match m:
    case Some{v}:
      v
    case None{}:
      defv

def parse_digits(s: String, acc: Nat) -> Nat:
  match s:
    case SNil{}:
      acc
    case SCon{c, t}:
      x = Char.to_u32(c)
      d = U32.sub(x, 48)
      parse_digits(t, Nat.add(Nat.mul(acc, 10n), U32.to_nat(d)))

def take_inner_go(done: Bool, +t: List<&2, Token>, +depth: Nat, +acc: List<&2, Token>) -> TokPair:
  match done:
    case True{}:
      TokPair{List.reverse(&2, Token, acc), t}
    case False{}:
      TokPair{acc, t}

def take_inner(+toks: List<&2, Token>, +depth: Nat, +acc: List<&2, Token>) -> TokPair:
  match toks:
    case Nil{}:
      TokPair{List.reverse(&2, Token, acc), Nil{}}
    case Con{Op{"("}, t}:
      take_inner(t, Nat.add(depth, 1n), Con{Op{"("}, acc})
    case Con{Op{")"}, t}:
      match depth:
        case 0n:
          TokPair{List.reverse(&2, Token, acc), t}
        case 1n+d:
          take_inner(t, d, Con{Op{")"}, acc})
    case h <> t:
      take_inner(t, depth, h <> acc)

def skip_parens(toks: List<&2, Token>) -> List<&2, Token>:
  match toks:
    case Con{Op{"("}, t}:
      tp_b(take_inner(t, 0n, Nil{}))
    case _:
      toks

def is_clause_kw(+u: String) -> Bool:
  Bool.or(String.eq(u, "FROM"),
  Bool.or(String.eq(u, "WHERE"),
  Bool.or(String.eq(u, "JOIN"),
  Bool.or(String.eq(u, "INNER"),
  Bool.or(String.eq(u, "LEFT"),
  Bool.or(String.eq(u, "RIGHT"),
  Bool.or(String.eq(u, "FULL"),
  Bool.or(String.eq(u, "CROSS"),
  Bool.or(String.eq(u, "ON"),
  Bool.or(String.eq(u, "GROUP"),
  Bool.or(String.eq(u, "HAVING"),
  Bool.or(String.eq(u, "ORDER"),
  Bool.or(String.eq(u, "LIMIT"),
  Bool.or(String.eq(u, "OFFSET"),
  Bool.or(String.eq(u, "UNION"),
  Bool.or(String.eq(u, "INTERSECT"),
  Bool.or(String.eq(u, "EXCEPT"),
  Bool.or(String.eq(u, "THEN"),
  Bool.or(String.eq(u, "ELSE"),
  Bool.or(String.eq(u, "END"),
  Bool.or(String.eq(u, "WHEN"),
  Bool.or(String.eq(u, "ASC"),
  Bool.or(String.eq(u, "DESC"),
  Bool.or(String.eq(u, "SET"),
  Bool.or(String.eq(u, "VALUES"),
  Bool.or(String.eq(u, "RETURNING"),
  Bool.or(String.eq(u, "INTO"),
          String.eq(u, "AS"))))))))))))))))))))))))))))

def word_kind(+s: String, upper: String) -> Nat:
  match upper:
    case "NULL":
      0n
    case "TRUE":
      1n
    case "FALSE":
      2n
    case _:
      3n

def word_expr(+s: String, +kind: Nat) -> Expr:
  match kind:
    case 0n:
      Lit{V.Null{}}
    case 1n:
      Lit{V.Bool{True{}}}
    case 2n:
      Lit{V.Bool{False{}}}
    case _:
      Col{s}

def primary_word(+v: String, upper: String) -> Expr:
  word_expr(v, word_kind(v, upper))

def array_text_of(+toks: List<&2, Token>, +acc: String) -> String:
  match toks:
    case Nil{}:
      acc
    case Con{Op{"]"}, _}:
      acc
    case Con{Op{","}, t}:
      array_text_of(t, acc)
    case Con{Number{v}, t}:
      array_text_of(t, Bool.pick(String, String.is_empty(acc), v, String.append(acc, String.append(",", v))))
    case Con{Quoted{v}, t}:
      array_text_of(t, Bool.pick(String, String.is_empty(acc), v, String.append(acc, String.append(",", v))))
    case Con{Word{v}, t}:
      array_text_of(t, Bool.pick(String, String.is_empty(acc), v, String.append(acc, String.append(",", v))))
    case _ <> t:
      array_text_of(t, acc)

def array_rest(+toks: List<&2, Token>) -> List<&2, Token>:
  match toks:
    case Nil{}:
      Nil{}
    case Con{Op{"]"}, t}:
      t
    case _ <> t:
      array_rest(t)

# Precedence rebalancing (single def using fuel + mode, zero mutual recursion).

def precedence(+op: String) -> U32:
  match op:
    case "OR":
      1
    case "AND":
      2
    case "=":
      3
    case "<":
      3
    case ">":
      3
    case "<=":
      3
    case ">=":
      3
    case "!=":
      3
    case "<>":
      3
    case "LIKE":
      3
    case "NOTLIKE":
      3
    case "ISNULL":
      3
    case "ISNOTNULL":
      3
    case "BETWEEN":
      3
    case "+":
      4
    case "-":
      4
    case "||":
      4
    case "*":
      5
    case "/":
      5
    case "%":
      5
    case _:
      6

def bin_rhs(e: Expr) -> Expr:
  match e:
    case Bin{_, _, rhs}:
      rhs
    case _:
      Lit{V.Null{}}

def rotate(fuel: Nat, mode: Nat, +op: String, l: Expr, r: Expr, lop: String, ll: Expr, less: Bool) -> Expr:
  match fuel:
    case 0n:
      Bin{op, l, r}
    case 1n+f:
      match mode:
        case 0n:
          match l:
            case Bin{+lop, +ll, _}:
              +low = U32.is_lt(precedence(lop), precedence(op))
              rotate(f, 1n, op, l, r, lop, ll, low)
            case _:
              Bin{op, l, r}
        case 1n:
          match less:
            case True{}:
              +inner = rotate(f, 0n, op, bin_rhs(l), r, "", Lit{V.Null{}}, False{})
              Bin{lop, ll, inner}
            case False{}:
              Bin{op, l, r}
        case _:
          Bin{op, l, r}

def unwrap_rebal_list(e: Expr) -> List<&2, Expr>:
  match e:
    case FuncN{"__LIST__", es}:
      es
    case _:
      Nil{}

def unwrap_rebal_ords(e: Expr) -> List<&2, OrderItem>:
  match e:
    case Window{"__ORD__", _, _, os}:
      os
    case _:
      Nil{}

def unwrap_rebal_maybe(e: Expr) -> Maybe<&2, Expr>:
  match e:
    case FuncN{"__NONE__", _}:
      None{}
    case other:
      Some{other}

def rebal_go(+fuel: Nat, mode: Nat, e: Expr, es: List<&2, Expr>, os: List<&2, OrderItem>, acc_e: List<&2, Expr>, acc_o: List<&2, OrderItem>) -> Expr:
  match fuel:
    case 0n:
      e
    case 1n+f:
      match mode:
        case 0n:
          match e:
            case Bin{op, lhs, rhs}:
              +l = rebal_go(f, 0n, lhs, Nil{}, Nil{}, Nil{}, Nil{})
              +r = rebal_go(f, 0n, rhs, Nil{}, Nil{}, Nil{}, Nil{})
              rotate(100n, 0n, op, l, r, "", Lit{V.Null{}}, False{})
            case Func{name, arg}:
              Func{name, rebal_go(f, 0n, arg, Nil{}, Nil{}, Nil{}, Nil{})}
            case Func2{name, lhs, rhs}:
              Func2{name, rebal_go(f, 0n, lhs, Nil{}, Nil{}, Nil{}, Nil{}), rebal_go(f, 0n, rhs, Nil{}, Nil{}, Nil{}, Nil{})}
            case FuncN{name, args}:
              FuncN{name, unwrap_rebal_list(rebal_go(f, 1n, Lit{V.Null{}}, args, Nil{}, Nil{}, Nil{}))}
            case Between{x, lo, hi}:
              Between{rebal_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}), rebal_go(f, 0n, lo, Nil{}, Nil{}, Nil{}, Nil{}), rebal_go(f, 0n, hi, Nil{}, Nil{}, Nil{}, Nil{})}
            case If{cond, yes, no}:
              If{rebal_go(f, 0n, cond, Nil{}, Nil{}, Nil{}, Nil{}), rebal_go(f, 0n, yes, Nil{}, Nil{}, Nil{}, Nil{}), rebal_go(f, 0n, no, Nil{}, Nil{}, Nil{}, Nil{})}
            case InList{x, vals, neg}:
              InList{rebal_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}), unwrap_rebal_list(rebal_go(f, 1n, Lit{V.Null{}}, vals, Nil{}, Nil{}, Nil{})), neg}
            case InSubqueryToks{x, toks, neg}:
              InSubqueryToks{rebal_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}), toks, neg}
            case Window{name, arg, part, ord}:
              match arg:
                case Some{a}:
                  +npart = unwrap_rebal_list(rebal_go(f, 1n, Lit{V.Null{}}, part, Nil{}, Nil{}, Nil{}))
                  +nord = unwrap_rebal_ords(rebal_go(f, 2n, Lit{V.Null{}}, Nil{}, ord, Nil{}, Nil{}))
                  Window{name, Some{rebal_go(f, 0n, a, Nil{}, Nil{}, Nil{}, Nil{})}, npart, nord}
                case None{}:
                  +npart = unwrap_rebal_list(rebal_go(f, 1n, Lit{V.Null{}}, part, Nil{}, Nil{}, Nil{}))
                  +nord = unwrap_rebal_ords(rebal_go(f, 2n, Lit{V.Null{}}, Nil{}, ord, Nil{}, Nil{}))
                  Window{name, None{}, npart, nord}
            case Neg{x}:
              Neg{rebal_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{})}
            case Group{x}:
              Group{rebal_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{})}
            case Alias{name, x}:
              Alias{name, rebal_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{})}
            case other:
              other
        case 1n:
          match es:
            case Nil{}:
              FuncN{"__LIST__", List.reverse(&2, Expr, acc_e)}
            case h <> t:
              rebal_go(f, 1n, e, t, Nil{}, rebal_go(f, 0n, h, Nil{}, Nil{}, Nil{}, Nil{}) <> acc_e, Nil{})
        case 2n:
          match os:
            case Nil{}:
              Window{"__ORD__", None{}, Nil{}, List.reverse(&2, OrderItem, acc_o)}
            case OrderItem{oe, d} <> t:
              rebal_go(f, 2n, e, Nil{}, t, Nil{}, OrderItem{rebal_go(f, 0n, oe, Nil{}, Nil{}, Nil{}, Nil{}), d} <> acc_o)
        case _:
          e

def rebalance(e: Expr) -> Expr:
  rebal_go(200n, 0n, e, Nil{}, Nil{}, Nil{}, Nil{})

# Token splitting helpers.

def split_commas_go(toks: List<&2, Token>, +depth: Nat, +cur: List<&2, Token>, +acc: List<&2, List<&2, Token>>) -> List<&2, List<&2, Token>>:
  match toks:
    case Nil{}:
      +final_acc = Bool.pick(List<&2, List<&2, Token>>, List.is_empty(&2, Token, cur), acc, List.reverse(&2, Token, cur) <> acc)
      List.reverse(&2, List<&2, Token>, final_acc)
    case Con{Op{"("}, t}:
      split_commas_go(t, Nat.add(depth, 1n), Con{Op{"("}, cur}, acc)
    case Con{Op{")"}, t}:
      split_commas_go(t, Nat.sub(depth, 1n), Con{Op{")"}, cur}, acc)
    case Con{Op{","}, t}:
      +top = Nat.is_eq(depth, 0n)
      +ncur = Bool.pick(List<&2, Token>, top, Nil{}, Con{Op{","}, cur})
      +nacc = Bool.pick(List<&2, List<&2, Token>>, top, List.reverse(&2, Token, cur) <> acc, acc)
      split_commas_go(t, depth, ncur, nacc)
    case h <> t:
      split_commas_go(t, depth, h <> cur, acc)

def split_commas(toks: List<&2, Token>) -> List<&2, List<&2, Token>>:
  split_commas_go(toks, 0n, Nil{}, Nil{})

def split_at_kw_mode(fuel: Nat, mode: Nat, hit: Bool, +toks: List<&2, Token>, +kw: String, +depth: Nat, +acc: List<&2, Token>, +v: String) -> TokSplit:
  match fuel:
    case 0n:
      TokSplit{False{}, List.reverse(&2, Token, acc), toks}
    case 1n+f:
      match mode:
        case 0n:
          match toks:
            case Nil{}:
              TokSplit{False{}, List.reverse(&2, Token, acc), Nil{}}
            case Con{Op{"("}, t}:
              split_at_kw_mode(f, 0n, False{}, t, kw, Nat.add(depth, 1n), Con{Op{"("}, acc}, "")
            case Con{Op{")"}, t}:
              split_at_kw_mode(f, 0n, False{}, t, kw, Nat.sub(depth, 1n), Con{Op{")"}, acc}, "")
            case Con{Word{+wv}, t}:
              +h = Bool.and(Nat.is_eq(depth, 0n), String.eq(String.to_upper(wv), kw))
              split_at_kw_mode(f, 1n, h, t, kw, depth, acc, wv)
            case h <> t:
              split_at_kw_mode(f, 0n, False{}, t, kw, depth, h <> acc, "")
        case _:
          match hit:
            case True{}:
              TokSplit{True{}, List.reverse(&2, Token, acc), toks}
            case False{}:
              split_at_kw_mode(f, 0n, False{}, toks, kw, depth, Con{Word{v}, acc}, "")

def split_at_kw_go(+toks: List<&2, Token>, +kw: String, +depth: Nat, +acc: List<&2, Token>) -> TokSplit:
  split_at_kw_mode(Nat.add(Nat.mul(List.length(&2, Token, toks), 2n), 2n), 0n, False{}, toks, kw, depth, acc, "")

def build_func_call(+name: String, args: List<&2, Expr>) -> Expr:
  match args:
    case Nil{}:
      FuncN{name, Nil{}}
    case a <> Nil{}:
      Func{name, a}
    case a <> b <> Nil{}:
      Func2{name, a, b}
    case other:
      FuncN{name, other}

def first_maybe_expr(args: List<&2, Expr>) -> Maybe<&2, Expr>:
  match args:
    case Nil{}:
      None{}
    case a <> _:
      Some{a}

def take_case_mode(fuel: Nat, mode: Nat, done: Bool, +toks: List<&2, Token>, +depth: Nat, +acc: List<&2, Token>, +v: String) -> TokPair:
  match fuel:
    case 0n:
      TokPair{List.reverse(&2, Token, acc), toks}
    case 1n+f:
      match mode:
        case 0n:
          match toks:
            case Nil{}:
              TokPair{List.reverse(&2, Token, acc), Nil{}}
            case Con{Word{+wv}, t}:
              +up = String.to_upper(wv)
              +is_case = String.eq(up, "CASE")
              +is_end = String.eq(up, "END")
              +d = Bool.and(is_end, Nat.is_eq(depth, 0n))
              +nd = Bool.pick(Nat, is_case, Nat.add(depth, 1n), Bool.pick(Nat, is_end, Nat.sub(depth, 1n), depth))
              take_case_mode(f, 1n, d, t, nd, acc, wv)
            case h <> t:
              take_case_mode(f, 0n, False{}, t, depth, h <> acc, "")
        case _:
          match done:
            case True{}:
              TokPair{List.reverse(&2, Token, acc), toks}
            case False{}:
              take_case_mode(f, 0n, False{}, toks, depth, Con{Word{v}, acc}, "")

def take_case_body(+toks: List<&2, Token>, +depth: Nat, +acc: List<&2, Token>) -> TokPair:
  take_case_mode(Nat.add(Nat.mul(List.length(&2, Token, toks), 2n), 2n), 0n, False{}, toks, depth, acc, "")

def order_strip_dir_rev(+toks: List<&2, Token>, rev: List<&2, Token>) -> BoolToks:
  match rev:
    case Con{Word{+w}, t}:
      +up = String.to_upper(w)
      +is_desc = String.eq(up, "DESC")
      +is_asc = String.eq(up, "ASC")
      +strip = Bool.or(is_desc, is_asc)
      BoolToks{is_desc, Bool.pick(List<&2, Token>, strip, List.reverse(&2, Token, t), toks)}
    case _:
      BoolToks{False{}, toks}

def order_strip_dir(+toks: List<&2, Token>) -> BoolToks:
  order_strip_dir_rev(toks, List.reverse(&2, Token, toks))

def parse_over_parts(+over_toks: List<&2, Token>) -> TokPair:
  +so = split_at_kw_go(over_toks, "ORDER", 0n, Nil{})
  +ord_toks = Bool.pick(List<&2, Token>, ts_ok(so), skip_word(ts_after(so), "BY"), Nil{})
  +part_src = Bool.pick(List<&2, Token>, ts_ok(so), ts_before(so), over_toks)
  +sp = split_at_kw_go(part_src, "PARTITION", 0n, Nil{})
  +part_toks = Bool.pick(List<&2, Token>, ts_ok(sp), skip_word(ts_after(sp), "BY"), Nil{})
  TokPair{part_toks, ord_toks}

def unwrap_list_expr(e: Maybe<&2, Expr>) -> List<&2, Expr>:
  match e:
    case Some{FuncN{"__LIST__", es}}:
      es
    case _:
      Nil{}

def unwrap_ord_expr(e: Maybe<&2, Expr>) -> List<&2, OrderItem>:
  match e:
    case Some{Window{"__ORD__", _, _, os}}:
      os
    case _:
      Nil{}

def wrap_case_cond(subj: Maybe<&2, Expr>, c: Expr) -> Expr:
  match subj:
    case Some{s}:
      Bin{"=", s, c}
    case None{}:
      c

def is_hex_prefix(+v: String) -> Bool:
  String.eq(String.to_upper(v), "X")

def is_isnull_kw(toks: List<&2, Token>) -> Nat:
  match toks:
    case Con{Word{+w}, Con{Word{+w2}, _}}:
      +u1 = String.to_upper(w)
      +u2 = String.to_upper(w2)
      Bool.pick(Nat, Bool.and(String.eq(u1, "NOT"), String.eq(u2, "NULL")), 2n, 0n)
    case Con{Word{+w}, _}:
      Bool.pick(Nat, String.eq(String.to_upper(w), "NULL"), 1n, 0n)
    case _:
      0n

def drop_n_toks(n: Nat, toks: List<&2, Token>) -> List<&2, Token>:
  match n toks:
    case 0n xs:
      xs
    case 1n+p Con{_, t}:
      drop_n_toks(p, t)
    case _ Nil{}:
      Nil{}

def pe_bin_step(op: String, lhs: Expr, rhs: ERes) -> ERes:
  match rhs:
    case ERes{Some{r}, t}:
      ERes{Some{Bin{op, lhs, r}}, t}
    case ERes{None{}, t}:
      ERes{None{}, t}

def pe_unary_step(op: String, rhs: ERes) -> ERes:
  match rhs:
    case ERes{Some{r}, t}:
      ERes{Some{Func{op, r}}, t}
    case ERes{None{}, t}:
      ERes{None{}, t}

def pe_neg_step(rhs: ERes) -> ERes:
  match rhs:
    case ERes{Some{r}, t}:
      ERes{Some{Neg{r}}, t}
    case ERes{None{}, t}:
      ERes{None{}, t}

def pe_between_step(x: Expr, lo: Expr, hi: ERes, +neg: Bool) -> ERes:
  match hi:
    case ERes{Some{h}, t}:
      +b : Expr = Between{x, lo, h}
      ERes{Some{Bool.pick(Expr, neg, Func{"NOT", b}, b)}, t}
    case ERes{None{}, t}:
      ERes{None{}, t}

def pe_cast_res(e: ERes, +ty: String, +after: List<&2, Token>) -> ERes:
  match e:
    case ERes{Some{x}, _}:
      ERes{Some{Func2{"CAST", x, Lit{V.Str{ty}}}}, after}
    case ERes{None{}, _}:
      ERes{None{}, after}

def pe_group_res(e: ERes, +after: List<&2, Token>) -> ERes:
  match e:
    case ERes{Some{x}, _}:
      ERes{Some{Group{x}}, after}
    case ERes{None{}, _}:
      ERes{None{}, after}

def pe_case_then_else(c: ERes, y: ERes, n: ERes, +subj: Maybe<&2, Expr>, +after: List<&2, Token>) -> ERes:
  match c y n:
    case ERes{Some{cv}, _} ERes{Some{yv}, _} ERes{Some{nv}, _}:
      ERes{Some{If{wrap_case_cond(subj, cv), yv, nv}}, after}
    case _ _ _:
      ERes{None{}, after}

def pe_chunk_cons(r: ERes, acc: List<&2, Expr>) -> List<&2, Expr>:
  match r:
    case ERes{Some{e}, _}:
      e <> acc
    case ERes{None{}, _}:
      acc

def pe_ord_cons(r: ERes, desc: Bool, acc: List<&2, OrderItem>) -> List<&2, OrderItem>:
  match r:
    case ERes{Some{e}, _}:
      OrderItem{e, desc} <> acc
    case ERes{None{}, _}:
      acc

def pe_in_build(is_sel: Bool, +neg: Bool, +lhs: Expr, +inner: List<&2, Token>, +vals: List<&2, Expr>, +after: List<&2, Token>) -> ERes:
  match is_sel:
    case True{}:
      ERes{Some{InSubqueryToks{lhs, inner, neg}}, after}
    case False{}:
      ERes{Some{InList{lhs, vals, neg}}, after}

def pe_exists_paren(toks: List<&2, Token>, +neg: Bool) -> ERes:
  match toks:
    case Con{Op{"("}, t}:
      +sp = take_inner(t, 0n, Nil{})
      ERes{Some{ExistsToks{tp_a(sp), neg}}, tp_b(sp)}
    case _:
      ERes{None{}, toks}

def pe_over_check(toks: List<&2, Token>) -> Bool:
  match toks:
    case Con{Word{w}, Con{Op{"("}, _}}:
      String.eq(String.to_upper(w), "OVER")
    case _:
      False{}

def pe_over_extract(toks: List<&2, Token>) -> TokPair:
  match toks:
    case Con{Word{_}, Con{Op{"("}, t}}:
      take_inner(t, 0n, Nil{})
    case _:
      TokPair{Nil{}, toks}

def pe_not_exists(toks: List<&2, Token>) -> Bool:
  match toks:
    case Con{Word{w}, Con{Op{"("}, _}}:
      String.eq(String.to_upper(w), "EXISTS")
    case _:
      False{}

def pe_drop1(toks: List<&2, Token>) -> List<&2, Token>:
  match toks:
    case Con{_, t}:
      t
    case Nil{}:
      Nil{}

def pe_is_op2(toks: List<&2, Token>) -> String:
  match toks:
    case Con{Op{"<"}, Con{Op{"="}, _}}:
      "<="
    case Con{Op{">"}, Con{Op{"="}, _}}:
      ">="
    case Con{Op{"!"}, Con{Op{"="}, _}}:
      "!="
    case Con{Op{"<"}, Con{Op{">"}, _}}:
      "<>"
    case Con{Op{"|"}, Con{Op{"|"}, _}}:
      "||"
    case _:
      ""

def pe_is_op1(toks: List<&2, Token>) -> String:
  match toks:
    case Con{Op{"+"}, _}:
      "+"
    case Con{Op{"-"}, _}:
      "-"
    case Con{Op{"*"}, _}:
      "*"
    case Con{Op{"/"}, _}:
      "/"
    case Con{Op{"%"}, _}:
      "%"
    case Con{Op{"="}, _}:
      "="
    case Con{Op{"<"}, _}:
      "<"
    case Con{Op{">"}, _}:
      ">"
    case _:
      ""

def pe_word_op(toks: List<&2, Token>) -> String:
  match toks:
    case Con{Word{v}, _}:
      +u = String.to_upper(v)
      Bool.pick(String, Bool.or(String.eq(u, "AND"), Bool.or(String.eq(u, "OR"), String.eq(u, "LIKE"))), u, "")
    case _:
      ""

def pe_cast_ty(p: List<&2, Token>) -> String:
  match p:
    case Con{Word{t}, _}:
      t
    case _:
      "TEXT"

def pe_alias_wrap(r: ERes) -> ERes:
  match r:
    case ERes{Some{+ie}, +irest}:
      match irest:
        case Con{Word{+asw}, Con{Word{+aname}, atail}}:
          +is_as = String.eq(String.to_upper(asw), "AS")
          Bool.pick(ERes, is_as, ERes{Some{Alias{aname, ie}}, atail}, ERes{Some{ie}, irest})
        case _:
          ERes{Some{ie}, irest}
    case other:
      other

def pe_is_some(r: ERes) -> Bool:
  match r:
    case ERes{Some{_}, _}:
      True{}
    case ERes{None{}, _}:
      False{}

def pe_val_or(r: ERes, defv: Expr) -> Expr:
  match r:
    case ERes{Some{e}, _}:
      e
    case ERes{None{}, _}:
      defv

# Lazy tag classifiers for `pe` (so ONLY the taken branch ever recurses!).

def classify_call(+up: String) -> Nat:
  match up:
    case "NOT":
      1n
    case "EXISTS":
      2n
    case "CAST":
      3n
    case _:
      4n

def classify_word(+up: String) -> Nat:
  match up:
    case "NOT":
      1n
    case "CASE":
      2n
    case "ARRAY":
      3n
    case _:
      Bool.pick(Nat, is_clause_kw(up), 5n, 4n)

def classify_not_word(up: String) -> Nat:
  match up:
    case "IN":
      10n
    case "LIKE":
      11n
    case "BETWEEN":
      12n
    case _:
      0n

def classify_not_infix(toks: List<&2, Token>) -> Nat:
  match toks:
    case Con{Word{w}, _}:
      classify_not_word(String.to_upper(w))
    case _:
      0n

def classify_infix(+toks: List<&2, Token>) -> Nat:
  +op2 = pe_is_op2(toks)
  +op1 = pe_is_op1(toks)
  +wop = pe_word_op(toks)
  +t0 = Bool.pick(Nat, peek_word(toks, "NOT"), classify_not_infix(pe_drop1(toks)), 0n)
  +t1 = Bool.pick(Nat, peek_word(toks, "BETWEEN"), 6n, t0)
  +t2 = Bool.pick(Nat, peek_word(toks, "IN"), 5n, t1)
  +t3 = Bool.pick(Nat, peek_word(toks, "IS"), 4n, t2)
  +t4 = Bool.pick(Nat, Bool.not(String.is_empty(wop)), 3n, t3)
  +t5 = Bool.pick(Nat, Bool.not(String.is_empty(op1)), 2n, t4)
  Bool.pick(Nat, Bool.not(String.is_empty(op2)), 1n, t5)

def classify_case_word(up: String) -> Nat:
  match up:
    case "WHEN":
      1n
    case "ELSE":
      2n
    case _:
      0n

def classify_case_kw(toks: List<&2, Token>) -> Nat:
  match toks:
    case Con{Word{w}, _}:
      classify_case_word(String.to_upper(w))
    case _:
      0n

# Single unified fuel-bounded LAZY expression parser.
# mode:
#   0n  = full expr + optional AS alias
#   1n  = primary atom
#   2n  = infix dispatch (computes tag -> mode 20n)
#   3n  = comma-separated Expr chunks
#   4n  = ORDER BY chunks
#   5n  = CASE branches dispatch (computes tag -> mode 50n)
#   6n  = full expr WITHOUT trailing AS alias
#   10n = primary Word/Call dispatch by `tag`
#   11n = primary Paren dispatch (`tag` = 1 if subquery else 0)
#   12n = primary Call-after-args dispatch (`tag` = 1 if OVER else 0)
#   20n = infix branch execution by `tag`
#   21n = continue infix loop if `eres` is Some (lazy!)
#   50n = CASE branch execution by `tag`

def pe(+fuel: Nat, mode: Nat, tag: Nat, +toks: List<&2, Token>, +lhs: Maybe<&2, Expr>, chunks: List<&2, List<&2, Token>>, acc_e: List<&2, Expr>, acc_o: List<&2, OrderItem>, cur_er: ERes, +cur_s: String) -> ERes:
  match fuel:
    case 0n:
      ERes{lhs, toks}
    case 1n+f:
      match mode:
        case 0n:
          +p = pe(f, 1n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
          pe_alias_wrap(pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, p, ""))
        case 6n:
          +p = pe(f, 1n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
          pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, p, "")
        case 21n:
          match cur_er:
            case ERes{Some{e}, rest}:
              pe(f, 2n, 0n, rest, Some{e}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case ERes{None{}, rest}:
              ERes{None{}, rest}
        case 1n:
          match toks:
            case Nil{}:
              ERes{None{}, Nil{}}
            case Con{End{}, _}:
              ERes{None{}, toks}
            case Con{Number{v}, t}:
              ERes{Some{Lit{V.number_literal(v)}}, t}
            case Con{Quoted{v}, t}:
              ERes{Some{Lit{V.Str{v}}}, t}
            case Con{Op{"*"}, t}:
              ERes{Some{Star{}}, t}
            case Con{Op{"-"}, Con{Number{v}, t}}:
              ERes{Some{Lit{V.neg_value(V.number_literal(v))}}, t}
            case Con{Op{"-"}, t}:
              pe_neg_step(pe(f, 1n, 0n, t, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
            case Con{Op{"+"}, t}:
              pe(f, 1n, 0n, t, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case Con{Op{"("}, t}:
              +sp = take_inner(t, 0n, Nil{})
              +inner = tp_a(sp)
              +after = tp_b(sp)
              +is_sub = Bool.or(peek_word(inner, "SELECT"), peek_word(inner, "WITH"))
              pe(f, 11n, Bool.pick(Nat, is_sub, 1n, 0n), inner, None{}, after <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case Con{Word{+v}, Con{Op{"."}, Con{Word{w}, t}}}:
              ERes{Some{Col{String.append(String.append(v, "."), w)}}, t}
            case Con{Word{+v}, Con{Op{"("}, t}}:
              +up = String.to_upper(v)
              +sp = take_inner(t, 0n, Nil{})
              pe(f, 10n, classify_call(up), tp_a(sp), None{}, tp_b(sp) <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, v)
            case Con{Word{+v}, Con{Quoted{+h}, t}}:
              +is_x = is_hex_prefix(v)
              +blob_res : ERes = ERes{Some{Lit{V.Blob{V.unhex(h, Nil{})}}}, t}
              +word_res : ERes = ERes{Some{primary_word(v, String.to_upper(v))}, Con{Quoted{h}, t}}
              Bool.pick(ERes, is_x, blob_res, word_res)
            case Con{Word{+v}, t}:
              +up = String.to_upper(v)
              pe(f, 13n, classify_word(up), t, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, v)
            case _:
              ERes{None{}, toks}
        case 11n:
          match tag chunks:
            case 1n after <> _:
              ERes{Some{SubqueryToks{toks}}, after}
            case _ after <> _:
              pe_group_res(pe(f, 6n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""), after)
            case _ Nil{}:
              ERes{None{}, toks}
        case 10n:
          match tag chunks:
            case 1n +after <> _:
              +nr = pe_unary_step("NOT", pe(f, 6n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
              ERes{eres_val(nr), after}
            case 2n +after <> _:
              ERes{Some{ExistsToks{toks, False{}}}, after}
            case 3n +after <> _:
              +cs = split_at_kw_go(toks, "AS", 0n, Nil{})
              pe_cast_res(pe(f, 6n, 0n, ts_before(cs), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""), pe_cast_ty(ts_after(cs)), after)
            case _ +after <> _:
              +arg_chunks = Bool.pick(List<&2, List<&2, Token>>, List.is_empty(&2, Token, toks), Nil{}, split_commas(toks))
              +args = unwrap_list_expr(eres_val(pe(f, 3n, 0n, Nil{}, None{}, arg_chunks, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")))
              +is_win = pe_over_check(after)
              pe(f, 12n, Bool.pick(Nat, is_win, 1n, 0n), after, None{}, Nil{}, args, Nil{}, ERes{None{}, Nil{}}, cur_s)
            case _ Nil{}:
              ERes{None{}, toks}
        case 12n:
          match tag:
            case 1n:
              +ov = pe_over_extract(toks)
              +ov_parts = parse_over_parts(tp_a(ov))
              +p_toks = tp_a(ov_parts)
              +o_toks = tp_b(ov_parts)
              +p_chunks = Bool.pick(List<&2, List<&2, Token>>, List.is_empty(&2, Token, p_toks), Nil{}, split_commas(p_toks))
              +o_chunks = Bool.pick(List<&2, List<&2, Token>>, List.is_empty(&2, Token, o_toks), Nil{}, split_commas(o_toks))
              +p_exprs = unwrap_list_expr(eres_val(pe(f, 3n, 0n, Nil{}, None{}, p_chunks, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")))
              +o_items = unwrap_ord_expr(eres_val(pe(f, 4n, 0n, Nil{}, None{}, o_chunks, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")))
              ERes{Some{Window{String.to_upper(cur_s), first_maybe_expr(acc_e), p_exprs, o_items}}, tp_b(ov)}
            case _:
              ERes{Some{build_func_call(cur_s, acc_e)}, toks}
        case 13n:
          match tag:
            case 1n:
              +not_ex = pe_not_exists(toks)
              pe(f, 14n, Bool.pick(Nat, not_ex, 1n, 0n), toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 2n:
              +cb = take_case_body(toks, 0n, Nil{})
              +cbody = tp_a(cb)
              +cafter = tp_b(cb)
              +has_subj = Bool.not(peek_word(cbody, "WHEN"))
              pe(f, 15n, Bool.pick(Nat, has_subj, 1n, 0n), cbody, None{}, cafter <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 3n:
              ERes{Some{Lit{V.Str{array_text_of(toks, "")}}}, array_rest(toks)}
            case 4n:
              ERes{Some{primary_word(cur_s, String.to_upper(cur_s))}, toks}
            case _:
              ERes{None{}, Con{Word{cur_s}, toks}}
        case 14n:
          match tag:
            case 1n:
              pe_exists_paren(pe_drop1(toks), True{})
            case _:
              pe_unary_step("NOT", pe(f, 1n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
        case 15n:
          match tag chunks:
            case 1n cafter <> _:
              +sw = split_at_kw_go(toks, "WHEN", 0n, Nil{})
              +subj_r = pe(f, 6n, 0n, ts_before(sw), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              +cr = pe(f, 5n, 0n, Con{Word{"WHEN"}, ts_after(sw)}, eres_val(subj_r), Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              ERes{eres_val(cr), cafter}
            case _ cafter <> _:
              +cr = pe(f, 5n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              ERes{eres_val(cr), cafter}
            case _ Nil{}:
              ERes{None{}, toks}
        case 2n:
          match lhs:
            case None{}:
              ERes{None{}, toks}
            case Some{+e}:
              pe(f, 20n, classify_infix(toks), toks, Some{e}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
        case 20n:
          match tag lhs:
            case 1n Some{+e}:
              +op2 = pe_is_op2(toks)
              +r = pe_bin_step(op2, e, pe(f, 1n, 0n, drop_n_toks(2n, toks), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
              pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, r, "")
            case 2n Some{+e}:
              +op1 = pe_is_op1(toks)
              +r = pe_bin_step(op1, e, pe(f, 1n, 0n, drop_n_toks(1n, toks), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
              pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, r, "")
            case 3n Some{+e}:
              +wop = pe_word_op(toks)
              +r = pe_bin_step(wop, e, pe(f, 1n, 0n, drop_n_toks(1n, toks), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
              pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, r, "")
            case 4n Some{+e}:
              +is_tail = drop_n_toks(1n, toks)
              +isn = is_isnull_kw(is_tail)
              pe(f, 22n, isn, is_tail, Some{e}, toks <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 5n Some{+e}:
              +in_tail = drop_n_toks(1n, toks)
              pe(f, 23n, Bool.pick(Nat, peek_op(in_tail, "("), 1n, 0n), in_tail, Some{e}, toks <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 6n Some{+e}:
              +b_lo = pe(f, 1n, 0n, drop_n_toks(1n, toks), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              pe(f, 24n, 0n, toks, Some{e}, Nil{}, Nil{}, Nil{}, b_lo, "")
            case 10n Some{+e}:
              +nin_tail = drop_n_toks(2n, toks)
              pe(f, 23n, Bool.pick(Nat, peek_op(nin_tail, "("), 2n, 0n), nin_tail, Some{e}, toks <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 11n Some{+e}:
              +r = pe_bin_step("NOTLIKE", e, pe(f, 1n, 0n, drop_n_toks(2n, toks), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))
              pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, r, "")
            case 12n Some{+e}:
              +nb_lo = pe(f, 1n, 0n, drop_n_toks(2n, toks), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              pe(f, 24n, 1n, toks, Some{e}, Nil{}, Nil{}, Nil{}, nb_lo, "")
            case _ Some{+e}:
              ERes{Some{e}, toks}
            case _ None{}:
              ERes{None{}, toks}
        case 22n:
          match tag lhs chunks:
            case 1n Some{+e} _:
              pe(f, 2n, 0n, drop_n_toks(1n, toks), Some{Bin{"ISNULL", e, Lit{V.Null{}}}}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 2n Some{+e} _:
              pe(f, 2n, 0n, drop_n_toks(2n, toks), Some{Bin{"ISNOTNULL", e, Lit{V.Null{}}}}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case _ Some{+e} orig <> _:
              ERes{Some{e}, orig}
            case _ Some{+e} Nil{}:
              ERes{Some{e}, toks}
            case _ None{} _:
              ERes{None{}, toks}
        case 23n:
          match tag lhs chunks:
            case 0n Some{+e} orig <> _:
              ERes{Some{e}, orig}
            case 0n Some{+e} Nil{}:
              ERes{Some{e}, toks}
            case +tg Some{+e} _:
              +neg = Nat.is_eq(tg, 2n)
              +sp = take_inner(drop_n_toks(1n, toks), 0n, Nil{})
              +inner = tp_a(sp)
              +after = tp_b(sp)
              +is_sel = Bool.or(peek_word(inner, "SELECT"), peek_word(inner, "WITH"))
              pe(f, 25n, Bool.pick(Nat, is_sel, Bool.pick(Nat, neg, 3n, 1n), Bool.pick(Nat, neg, 4n, 2n)), inner, Some{e}, after <> Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case _ None{} _:
              ERes{None{}, toks}
        case 25n:
          match tag lhs chunks:
            case 1n Some{+e} +after <> _:
              pe(f, 2n, 0n, after, Some{InSubqueryToks{e, toks, False{}}}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 3n Some{+e} +after <> _:
              pe(f, 2n, 0n, after, Some{InSubqueryToks{e, toks, True{}}}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case 2n Some{+e} +after <> _:
              +ch = Bool.pick(List<&2, List<&2, Token>>, List.is_empty(&2, Token, toks), Nil{}, split_commas(toks))
              +vs = unwrap_list_expr(eres_val(pe(f, 3n, 0n, Nil{}, None{}, ch, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")))
              pe(f, 2n, 0n, after, Some{InList{e, vs, False{}}}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case _ Some{+e} +after <> _:
              +ch = Bool.pick(List<&2, List<&2, Token>>, List.is_empty(&2, Token, toks), Nil{}, split_commas(toks))
              +vs = unwrap_list_expr(eres_val(pe(f, 3n, 0n, Nil{}, None{}, ch, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")))
              pe(f, 2n, 0n, after, Some{InList{e, vs, True{}}}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case _ Some{+e} Nil{}:
              ERes{Some{e}, toks}
            case _ None{} _:
              ERes{None{}, toks}
        case 24n:
          match lhs cur_er:
            case Some{+e} ERes{Some{lo}, lo_rest}:
              +b_hi = pe(f, 1n, 0n, skip_word(lo_rest, "AND"), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              +b_res = pe_between_step(e, lo, b_hi, Nat.is_eq(tag, 1n))
              pe(f, 21n, 0n, Nil{}, None{}, Nil{}, Nil{}, Nil{}, b_res, "")
            case Some{+e} ERes{None{}, _}:
              ERes{Some{e}, toks}
            case None{} _:
              ERes{None{}, toks}
        case 3n:
          match chunks:
            case Nil{}:
              ERes{Some{FuncN{"__LIST__", List.reverse(&2, Expr, acc_e)}}, Nil{}}
            case c <> t:
              +r = pe(f, 6n, 0n, c, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              pe(f, 3n, 0n, Nil{}, None{}, t, pe_chunk_cons(r, acc_e), acc_o, ERes{None{}, Nil{}}, "")
        case 4n:
          match chunks:
            case Nil{}:
              ERes{Some{Window{"__ORD__", None{}, Nil{}, List.reverse(&2, OrderItem, acc_o)}}, Nil{}}
            case c <> t:
              +ds = order_strip_dir(c)
              +r = pe(f, 6n, 0n, bt_toks(ds), None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              pe(f, 4n, 0n, Nil{}, None{}, t, acc_e, pe_ord_cons(r, bt_flag(ds), acc_o), ERes{None{}, Nil{}}, "")
        case 5n:
          pe(f, 50n, classify_case_kw(toks), pe_drop1(toks), lhs, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
        case 50n:
          match tag:
            case 1n:
              +st = split_at_kw_go(toks, "THEN", 0n, Nil{})
              +cond_toks = ts_before(st)
              +after_then = ts_after(st)
              +sw2 = split_at_kw_go(after_then, "WHEN", 0n, Nil{})
              +se2 = split_at_kw_go(after_then, "ELSE", 0n, Nil{})
              +has_w2 = ts_ok(sw2)
              +has_e2 = ts_ok(se2)
              +val_toks = Bool.pick(List<&2, Token>, has_w2, ts_before(sw2), Bool.pick(List<&2, Token>, has_e2, ts_before(se2), after_then))
              +next_toks = Bool.pick(List<&2, Token>, has_w2, Con{Word{"WHEN"}, ts_after(sw2)}, Bool.pick(List<&2, Token>, has_e2, Con{Word{"ELSE"}, ts_after(se2)}, Nil{}))
              +c_res = pe(f, 6n, 0n, cond_toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              +y_res = pe(f, 6n, 0n, val_toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              +n_res = pe(f, 5n, 0n, next_toks, lhs, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
              pe_case_then_else(c_res, y_res, n_res, lhs, Nil{})
            case 2n:
              pe(f, 6n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, "")
            case _:
              ERes{Some{Lit{V.Null{}}}, Nil{}}
        case _:
          ERes{None{}, toks}

def rebal_er(r: ERes) -> ERes:
  match r:
    case ERes{Some{e}, rest}:
      ERes{Some{rebalance(e)}, rest}
    case ERes{None{}, rest}:
      ERes{None{}, rest}

def parse_expr_er(toks: List<&2, Token>) -> ERes:
  rebal_er(pe(500n, 0n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))

def parse_expr_no_alias_er(toks: List<&2, Token>) -> ERes:
  rebal_er(pe(500n, 6n, 0n, toks, None{}, Nil{}, Nil{}, Nil{}, ERes{None{}, Nil{}}, ""))

def parse_expr(toks: List<&2, Token>) -> Maybe<&2, Expr> & List<&2, Token>:
  eres_to_pair(parse_expr_er(toks))

# Statement parsing helpers (all returning Data wrappers).

def parse_name_r(toks: List<&2, Token>) -> NameRes:
  match toks:
    case Con{Word{v}, t}:
      NameRes{Some{v}, t}
    case _:
      NameRes{None{}, toks}

def parse_names_r(toks: List<&2, Token>, acc: List<&2, String>) -> NamesRes:
  match toks:
    case Con{Word{v}, t}:
      parse_names_r(t, v <> acc)
    case Con{Op{","}, t}:
      parse_names_r(t, acc)
    case Con{Op{")"}, t}:
      NamesRes{List.reverse(&2, String, acc), t}
    case _:
      NamesRes{List.reverse(&2, String, acc), toks}

def skip_to_scan(fuel: Nat, mode: Nat, toks: List<&2, Token>, +word: String, +saved: List<&2, Token>, same: Bool) -> List<&2, Token>:
  match fuel:
    case 0n:
      saved
    case 1n+f:
      match mode:
        case 0n:
          match toks:
            case Nil{}:
              saved
            case Con{Word{v}, t}:
              +upper = String.to_upper(v)
              skip_to_scan(f, 1n, t, word, saved, String.eq(upper, word))
            case _ <> t:
              skip_to_scan(f, 0n, t, word, saved, False{})
        case 1n:
          match same:
            case True{}:
              toks
            case False{}:
              skip_to_scan(f, 0n, toks, word, saved, False{})
        case _:
          saved

def skip_to(+toks: List<&2, Token>, +word: String) -> List<&2, Token>:
  skip_to_scan(200n, 0n, toks, word, toks, False{})

def parse_exprs_go(fuel: Nat, mode: Nat, +allow_alias: Bool, +toks: List<&2, Token>, acc: List<&2, Expr>, got: ERes) -> ExprsRes:
  match fuel:
    case 0n:
      ExprsRes{List.reverse(&2, Expr, acc), toks}
    case 1n+f:
      match mode:
        case 1n:
          +r = Bool.pick(ERes, allow_alias, parse_expr_er(toks), parse_expr_no_alias_er(toks))
          parse_exprs_go(f, 2n, allow_alias, toks, acc, r)
        case 2n:
          match got:
            case ERes{Some{+e}, rest}:
              parse_exprs_go(f, 3n, allow_alias, rest, e <> acc, ERes{None{}, Nil{}})
            case ERes{None{}, rest}:
              ExprsRes{List.reverse(&2, Expr, acc), rest}
        case 3n:
          match toks:
            case Con{Op{","}, t}:
              parse_exprs_go(f, 1n, allow_alias, t, acc, ERes{None{}, Nil{}})
            case _:
              ExprsRes{List.reverse(&2, Expr, acc), toks}
        case _:
          ExprsRes{List.reverse(&2, Expr, acc), toks}

def parse_order_list_go(fuel: Nat, mode: Nat, +toks: List<&2, Token>, acc: List<&2, OrderItem>, got: ERes) -> OrdsRes:
  match fuel:
    case 0n:
      OrdsRes{List.reverse(&2, OrderItem, acc), toks}
    case 1n+f:
      match mode:
        case 1n:
          parse_order_list_go(f, 2n, toks, acc, parse_expr_no_alias_er(toks))
        case 2n:
          match got:
            case ERes{Some{e}, +rest}:
              +is_desc = peek_word(rest, "DESC")
              +r1 = skip_word(skip_word(rest, "DESC"), "ASC")
              parse_order_list_go(f, 3n, r1, OrderItem{e, is_desc} <> acc, ERes{None{}, Nil{}})
            case ERes{None{}, rest}:
              OrdsRes{List.reverse(&2, OrderItem, acc), rest}
        case 3n:
          match toks:
            case Con{Op{","}, t}:
              parse_order_list_go(f, 1n, t, acc, ERes{None{}, Nil{}})
            case _:
              OrdsRes{List.reverse(&2, OrderItem, acc), toks}
        case _:
          OrdsRes{List.reverse(&2, OrderItem, acc), toks}

def parse_opt_alias(+toks: List<&2, Token>) -> StrRes:
  match toks:
    case Con{Word{+w}, Con{Word{+a}, t}}:
      +is_as = String.eq(String.to_upper(w), "AS")
      Bool.pick(StrRes, is_as, StrRes{a, t}, Bool.pick(StrRes, is_clause_kw(String.to_upper(w)), StrRes{"", toks}, StrRes{w, Con{Word{a}, t}}))
    case Con{Word{+w}, t}:
      Bool.pick(StrRes, is_clause_kw(String.to_upper(w)), StrRes{"", toks}, StrRes{w, t})
    case _:
      StrRes{"", toks}

def detect_join_word(up: String) -> Maybe<&2, JoinKind>:
  match up:
    case "JOIN":
      Some{InnerJoin{}}
    case "INNER":
      Some{InnerJoin{}}
    case "LEFT":
      Some{LeftJoin{}}
    case "RIGHT":
      Some{RightJoin{}}
    case "FULL":
      Some{FullJoin{}}
    case "CROSS":
      Some{CrossJoin{}}
    case _:
      None{}

def detect_join_kind(toks: List<&2, Token>) -> Maybe<&2, JoinKind>:
  match toks:
    case Con{Word{w}, _}:
      detect_join_word(String.to_upper(w))
    case _:
      None{}

def is_some_str(m: Maybe<&2, String>) -> Bool:
  match m:
    case Some{_}:
      True{}
    case None{}:
      False{}

def parse_joins_go(+fuel: Nat, mode: Nat, ok: Bool, +toks: List<&2, Token>, +acc: List<&2, JoinSpec>, cur_jk: Maybe<&2, JoinKind>) -> JoinsRes:
  match fuel:
    case 0n:
      JoinsRes{List.reverse(&2, JoinSpec, acc), toks}
    case 1n+f:
      match mode:
        case 1n:
          parse_joins_go(f, 2n, False{}, toks, acc, detect_join_kind(toks))
        case 2n:
          match cur_jk:
            case None{}:
              JoinsRes{List.reverse(&2, JoinSpec, acc), toks}
            case Some{+jk}:
              +after_j = skip_to(toks, "JOIN")
              +nr = parse_name_r(after_j)
              +has_n = is_some_str(nameres_val(nr))
              +jt = maybe_str_or(nameres_val(nr), "")
              +ar = parse_opt_alias(nameres_rest(nr))
              +r2 = strres_rest(ar)
              +has_on = peek_word(r2, "ON")
              +cr = Bool.pick(ERes, has_on, parse_expr_no_alias_er(skip_word(r2, "ON")), ERes{None{}, r2})
              parse_joins_go(f, 3n, has_n, eres_rest(cr), JoinSpec{jk, jt, strres_val(ar), eres_val(cr)} <> acc, None{})
        case 3n:
          match ok:
            case True{}:
              parse_joins_go(f, 1n, False{}, toks, acc, None{})
            case False{}:
              JoinsRes{List.reverse(&2, JoinSpec, acc), toks}
        case _:
          JoinsRes{List.reverse(&2, JoinSpec, acc), toks}

def parse_u32_tok(toks: List<&2, Token>) -> U32Res:
  match toks:
    case Con{Number{v}, t}:
      U32Res{Some{U32.from_nat(parse_digits(v, 0n))}, t}
    case _:
      U32Res{None{}, toks}

def select_start_r(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(toks, "SELECT")
  +distinct = peek_word(t0, "DISTINCT")
  +t1 = skip_word(t0, "DISTINCT")
  +cr = parse_exprs_go(200n, 1n, True{}, t1, Nil{}, ERes{None{}, Nil{}})
  +t2 = exprsres_rest(cr)
  +has_from = peek_word(t2, "FROM")
  +nr = Bool.pick(NameRes, has_from, parse_name_r(skip_word(t2, "FROM")), NameRes{Some{""}, t2})
  +tbl = maybe_str_or(nameres_val(nr), "")
  +ar = Bool.pick(StrRes, has_from, parse_opt_alias(nameres_rest(nr)), StrRes{"", nameres_rest(nr)})
  +jr = parse_joins_go(32n, 1n, False{}, strres_rest(ar), Nil{}, None{})
  +t6 = joinsres_rest(jr)
  +has_w = peek_word(t6, "WHERE")
  +wr = Bool.pick(ERes, has_w, parse_expr_no_alias_er(skip_word(t6, "WHERE")), ERes{None{}, t6})
  +t7 = eres_rest(wr)
  +has_g = peek_word(t7, "GROUP")
  +gr = Bool.pick(ExprsRes, has_g, parse_exprs_go(100n, 1n, False{}, skip_word(skip_word(t7, "GROUP"), "BY"), Nil{}, ERes{None{}, Nil{}}), ExprsRes{Nil{}, t7})
  +t8 = exprsres_rest(gr)
  +has_h = peek_word(t8, "HAVING")
  +hr = Bool.pick(ERes, has_h, parse_expr_no_alias_er(skip_word(t8, "HAVING")), ERes{None{}, t8})
  +t9 = eres_rest(hr)
  +has_o = peek_word(t9, "ORDER")
  +or1 = Bool.pick(OrdsRes, has_o, parse_order_list_go(64n, 1n, skip_word(skip_word(t9, "ORDER"), "BY"), Nil{}, ERes{None{}, Nil{}}), OrdsRes{Nil{}, t9})
  +t10 = ordsres_rest(or1)
  +has_l1 = peek_word(t10, "LIMIT")
  +lr1 = Bool.pick(U32Res, has_l1, parse_u32_tok(skip_word(t10, "LIMIT")), U32Res{None{}, t10})
  +t11 = u32res_rest(lr1)
  +has_off = peek_word(t11, "OFFSET")
  +ofr = Bool.pick(U32Res, has_off, parse_u32_tok(skip_word(t11, "OFFSET")), U32Res{None{}, t11})
  +t12 = u32res_rest(ofr)
  +has_l2 = peek_word(t12, "LIMIT")
  +lr2 = Bool.pick(U32Res, has_l2, parse_u32_tok(skip_word(t12, "LIMIT")), U32Res{u32res_val(lr1), t12})
  SRes{Some{Select{tbl, strres_val(ar), exprsres_val(cr), eres_val(wr), ordsres_val(or1), u32res_val(lr2), u32res_val(ofr), distinct, exprsres_val(gr), eres_val(hr), joinsres_val(jr)}}, u32res_rest(lr2)}

# CREATE TABLE column definitions.

def col_set_pk(c: ColumnDef) -> ColumnDef:
  match c:
    case ColumnDef{n, k, _, nn, uq, ai, dv}:
      ColumnDef{n, k, True{}, nn, uq, ai, dv}

def col_set_nn(c: ColumnDef) -> ColumnDef:
  match c:
    case ColumnDef{n, k, pk, _, uq, ai, dv}:
      ColumnDef{n, k, pk, True{}, uq, ai, dv}

def col_set_uq(c: ColumnDef) -> ColumnDef:
  match c:
    case ColumnDef{n, k, pk, nn, _, ai, dv}:
      ColumnDef{n, k, pk, nn, True{}, ai, dv}

def col_set_ai(c: ColumnDef) -> ColumnDef:
  match c:
    case ColumnDef{n, k, pk, nn, uq, _, dv}:
      ColumnDef{n, k, pk, nn, uq, True{}, dv}

def col_set_def(c: ColumnDef, d: Maybe<&2, Expr>) -> ColumnDef:
  match c:
    case ColumnDef{n, k, pk, nn, uq, ai, _}:
      ColumnDef{n, k, pk, nn, uq, ai, d}

def col_kw_step(+u: String, +t: List<&2, Token>, +c: ColumnDef) -> ColRes:
  match u:
    case "PRIMARY":
      ColRes{col_set_pk(c), skip_word(t, "KEY")}
    case "NOT":
      ColRes{col_set_nn(c), skip_word(t, "NULL")}
    case "UNIQUE":
      ColRes{col_set_uq(c), t}
    case "AUTOINCREMENT":
      ColRes{col_set_ai(c), t}
    case "DEFAULT":
      +dr = parse_expr_no_alias_er(t)
      ColRes{col_set_def(c, eres_val(dr)), eres_rest(dr)}
    case _:
      ColRes{c, t}

def parse_col_constraints(fuel: Nat, +toks: List<&2, Token>, +c: ColumnDef) -> ColRes:
  match fuel:
    case 0n:
      ColRes{c, toks}
    case 1n+f:
      match toks:
        case Con{Op{","}, t}:
          ColRes{c, t}
        case Con{Op{")"}, _}:
          ColRes{c, toks}
        case Nil{}:
          ColRes{c, Nil{}}
        case Con{End{}, _}:
          ColRes{c, toks}
        case Con{Op{"("}, _}:
          parse_col_constraints(f, skip_parens(toks), c)
        case Con{Word{+w}, t}:
          +step = col_kw_step(String.to_upper(w), t, c)
          parse_col_constraints(f, colres_rest(step), colres_val(step))
        case _ <> t:
          parse_col_constraints(f, t, c)

def parse_column_defs(+fuel: Nat, mode: Nat, is_con: Bool, +toks: List<&2, Token>, +acc: List<&2, ColumnDef>, +t2: List<&2, Token>, +cd: ColumnDef) -> ColsRes:
  match fuel:
    case 0n:
      ColsRes{List.reverse(&2, ColumnDef, acc), toks}
    case 1n+f:
      match mode:
        case 0n:
          match toks:
            case Con{Op{")"}, t}:
              ColsRes{List.reverse(&2, ColumnDef, acc), t}
            case Nil{}:
              ColsRes{List.reverse(&2, ColumnDef, acc), Nil{}}
            case Con{End{}, _}:
              ColsRes{List.reverse(&2, ColumnDef, acc), toks}
            case Con{Word{+cname}, Con{Word{+ctype}, t}}:
              +cu = String.to_upper(cname)
              +is_tbl_con = Bool.or(String.eq(cu, "PRIMARY"), Bool.or(String.eq(cu, "FOREIGN"), Bool.or(String.eq(cu, "UNIQUE"), Bool.or(String.eq(cu, "CHECK"), String.eq(cu, "CONSTRAINT")))))
              +is_ser = Bool.or(String.eq(String.to_upper(ctype), "SERIAL"), String.eq(String.to_upper(ctype), "BIGSERIAL"))
              +kind = Bool.pick(String, is_ser, "INTEGER", ctype)
              +base : ColumnDef = ColumnDef{cname, kind, False{}, is_ser, False{}, is_ser, None{}}
              +cr = parse_col_constraints(64n, skip_parens(t), base)
              +skip_r = skip_op(skip_parens(skip_word(t, "KEY")), ",")
              parse_column_defs(f, 1n, is_tbl_con, colres_rest(cr), acc, skip_r, colres_val(cr))
            case Con{Op{","}, t}:
              parse_column_defs(f, 0n, False{}, t, acc, Nil{}, cd)
            case _ <> t:
              parse_column_defs(f, 0n, False{}, t, acc, Nil{}, cd)
        case _:
          match is_con:
            case True{}:
              parse_column_defs(f, 0n, False{}, t2, acc, Nil{}, cd)
            case False{}:
              parse_column_defs(f, 0n, False{}, toks, cd <> acc, Nil{}, cd)

def tokens_join_words(toks: List<&2, Token>, +acc: String) -> String:
  match toks:
    case Nil{}:
      acc
    case Con{End{}, _}:
      acc
    case h <> t:
      +s = token_string(h)
      +next = Bool.pick(String, String.is_empty(acc), s, String.append(acc, String.append(" ", s)))
      tokens_join_words(t, next)

def parse_quoted_list(toks: List<&2, Token>, acc: List<&2, String>) -> NamesRes:
  match toks:
    case Con{Quoted{v}, t}:
      parse_quoted_list(t, v <> acc)
    case Con{Op{","}, t}:
      parse_quoted_list(t, acc)
    case Con{Op{")"}, t}:
      NamesRes{List.reverse(&2, String, acc), t}
    case _:
      NamesRes{List.reverse(&2, String, acc), toks}

def create_table_run(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(skip_word(skip_word(skip_word(skip_word(toks, "CREATE"), "TEMP"), "TABLE"), "IF"), "NOT")
  +t1 = skip_word(t0, "EXISTS")
  +nr = parse_name_r(t1)
  +has_n = is_some_str(nameres_val(nr))
  +nm = maybe_str_or(nameres_val(nr), "")
  +r1 = nameres_rest(nr)
  +is_part = peek_word(r1, "PARTITION")
  +pr = parse_name_r(skip_word(skip_word(r1, "PARTITION"), "OF"))
  +part_res = Bool.pick(SRes, is_some_str(nameres_val(pr)), SRes{Some{CreatePartition{nm, maybe_str_or(nameres_val(pr), ""), tokens_join_words(nameres_rest(pr), "")}}, Nil{}}, SRes{None{}, nameres_rest(pr)})
  +cols_r = parse_column_defs(200n, 0n, False{}, skip_op(r1, "("), Nil{}, Nil{}, simple_col("", "", False{}))
  +tbl_res : SRes = SRes{Some{CreateTable{nm, colsres_val(cols_r)}}, colsres_rest(cols_r)}
  Bool.pick(SRes, has_n, Bool.pick(SRes, is_part, part_res, tbl_res), SRes{None{}, r1})

def create_index_run(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(skip_word(skip_word(toks, "CREATE"), "UNIQUE"), "INDEX")
  +t1 = skip_word(skip_word(skip_word(t0, "IF"), "NOT"), "EXISTS")
  +n1 = parse_name_r(t1)
  +n2 = parse_name_r(skip_to(nameres_rest(n1), "ON"))
  +n3 = parse_name_r(skip_op(nameres_rest(n2), "("))
  +ok = Bool.and(is_some_str(nameres_val(n1)), Bool.and(is_some_str(nameres_val(n2)), is_some_str(nameres_val(n3))))
  Bool.pick(SRes, ok, SRes{Some{CreateIndex{maybe_str_or(nameres_val(n1), ""), maybe_str_or(nameres_val(n2), ""), maybe_str_or(nameres_val(n3), "")}}, skip_op(nameres_rest(n3), ")")}, SRes{None{}, nameres_rest(n3)})

def wrap_view_stmt(+nm: String, mat: Bool, qr: SRes) -> SRes:
  match qr:
    case SRes{Some{+q}, r2}:
      SRes{Some{Bool.pick(Stmt, mat, CreateMatView{nm, q}, CreateView{nm, q})}, r2}
    case SRes{None{}, r2}:
      SRes{None{}, r2}

def create_view_run(+toks: List<&2, Token>, mat: Bool) -> SRes:
  +t0 = skip_word(skip_word(skip_word(toks, "CREATE"), "MATERIALIZED"), "VIEW")
  +t1 = skip_word(skip_word(skip_word(t0, "IF"), "NOT"), "EXISTS")
  +nr = parse_name_r(t1)
  +ok = is_some_str(nameres_val(nr))
  Bool.pick(SRes, ok, wrap_view_stmt(maybe_str_or(nameres_val(nr), ""), mat, select_start_r(skip_to(nameres_rest(nr), "AS"))), SRes{None{}, nameres_rest(nr)})

# INSERT / REPLACE

def has_next_row(toks: List<&2, Token>) -> Bool:
  match toks:
    case Con{Op{","}, Con{Op{"("}, _}}:
      True{}
    case _:
      False{}

def parse_value_rows(+fuel: Nat, mode: Nat, more: Bool, +toks: List<&2, Token>, +acc: List<&2, List<&2, Expr>>) -> RowsRes:
  match fuel:
    case 0n:
      RowsRes{List.reverse(&2, List<&2, Expr>, acc), toks}
    case 1n+f:
      match mode:
        case 0n:
          +er = parse_exprs_go(200n, 1n, False{}, skip_op(toks, "("), Nil{}, ERes{None{}, Nil{}})
          +r2 = skip_op(exprsres_rest(er), ")")
          +nacc : List<&2, List<&2, Expr>> = exprsres_val(er) <> acc
          parse_value_rows(f, 1n, has_next_row(r2), r2, nacc)
        case _:
          match more:
            case True{}:
              parse_value_rows(f, 0n, False{}, skip_op(toks, ","), acc)
            case False{}:
              RowsRes{List.reverse(&2, List<&2, Expr>, acc), toks}

def insert_run(+toks: List<&2, Token>, is_rep: Bool) -> SRes:
  +t0 = skip_word(skip_word(skip_word(toks, "INSERT"), "REPLACE"), "INTO")
  +nr = parse_name_r(t0)
  +ok = is_some_str(nameres_val(nr))
  +tbl = maybe_str_or(nameres_val(nr), "")
  +r1 = nameres_rest(nr)
  +has_cols = peek_op(r1, "(")
  +cnr = Bool.pick(NamesRes, has_cols, parse_names_r(skip_op(r1, "("), Nil{}), NamesRes{Nil{}, r1})
  +t_vals = skip_to(namesres_rest(cnr), "VALUES")
  +rr = parse_value_rows(500n, 0n, False{}, t_vals, Nil{})
  +r3 = rowsres_rest(rr)
  +has_ret = peek_word(r3, "RETURNING")
  +retr = Bool.pick(ExprsRes, has_ret, parse_exprs_go(100n, 1n, True{}, skip_word(r3, "RETURNING"), Nil{}, ERes{None{}, Nil{}}), ExprsRes{Nil{}, r3})
  +st = Bool.pick(Stmt, is_rep, Replace{tbl, namesres_val(cnr), rowsres_val(rr)}, Insert{tbl, namesres_val(cnr), rowsres_val(rr), exprsres_val(retr)})
  Bool.pick(SRes, ok, SRes{Some{st}, exprsres_rest(retr)}, SRes{None{}, r1})

# UPDATE / DELETE

def parse_assigns_go(+fuel: Nat, mode: Nat, more: Bool, +toks: List<&2, Token>, +acc: List<&2, Assignment>) -> AssignsRes:
  match fuel:
    case 0n:
      AssignsRes{List.reverse(&2, Assignment, acc), toks}
    case 1n+f:
      match mode:
        case 0n:
          match toks:
            case Con{Word{+col}, Con{Op{"="}, t}}:
              +er = parse_expr_no_alias_er(t)
              +ok = pe_is_some(er)
              +r1 = eres_rest(er)
              +nacc : List<&2, Assignment> = Bool.pick(List<&2, Assignment>, ok, Assignment{col, pe_val_or(er, Lit{V.Null{}})} <> acc, acc)
              parse_assigns_go(f, 1n, Bool.and(ok, peek_op(r1, ",")), r1, nacc)
            case _:
              AssignsRes{List.reverse(&2, Assignment, acc), toks}
        case _:
          match more:
            case True{}:
              parse_assigns_go(f, 0n, False{}, skip_op(toks, ","), acc)
            case False{}:
              AssignsRes{List.reverse(&2, Assignment, acc), toks}

def update_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(toks, "UPDATE"))
  +ok = is_some_str(nameres_val(nr))
  +tbl = maybe_str_or(nameres_val(nr), "")
  +ar = parse_assigns_go(100n, 0n, False{}, skip_word(nameres_rest(nr), "SET"), Nil{})
  +r2 = assignsres_rest(ar)
  +has_w = peek_word(r2, "WHERE")
  +wr = Bool.pick(ERes, has_w, parse_expr_no_alias_er(skip_word(r2, "WHERE")), ERes{None{}, r2})
  Bool.pick(SRes, ok, SRes{Some{Update{tbl, assignsres_val(ar), eres_val(wr)}}, eres_rest(wr)}, SRes{None{}, nameres_rest(nr)})

def delete_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(skip_word(toks, "DELETE"), "FROM"))
  +ok = is_some_str(nameres_val(nr))
  +tbl = maybe_str_or(nameres_val(nr), "")
  +r1 = nameres_rest(nr)
  +has_w = peek_word(r1, "WHERE")
  +wr = Bool.pick(ERes, has_w, parse_expr_no_alias_er(skip_word(r1, "WHERE")), ERes{None{}, r1})
  Bool.pick(SRes, ok, SRes{Some{Delete{tbl, eres_val(wr)}}, eres_rest(wr)}, SRes{None{}, r1})

# CREATE TRIGGER

def trig_body_kw(up: String, +t0: List<&2, Token>) -> SRes:
  match up:
    case "INSERT":
      insert_run(t0, False{})
    case "REPLACE":
      insert_run(t0, True{})
    case "UPDATE":
      update_run(t0)
    case "DELETE":
      delete_run(t0)
    case _:
      SRes{None{}, t0}

def trigger_body_parse(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(skip_word(toks, "DO"), "BEGIN")
  trig_body_kw(String.to_upper(next_word(t0)), t0)

def wrap_trig_stmt(nm: String, timing: String, ev: String, tbl: String, br: SRes) -> SRes:
  match br:
    case SRes{Some{body}, r4}:
      SRes{Some{CreateTrigger{nm, timing, ev, tbl, body}}, r4}
    case SRes{None{}, r4}:
      SRes{None{}, r4}

def trigger_run(+toks: List<&2, Token>) -> SRes:
  +n1 = parse_name_r(skip_word(skip_word(toks, "CREATE"), "TRIGGER"))
  +r1 = nameres_rest(n1)
  +is_before = peek_word(r1, "BEFORE")
  +timing = Bool.pick(String, is_before, "BEFORE", "AFTER")
  +r2 = skip_word(skip_word(r1, "BEFORE"), "AFTER")
  +ev = String.to_upper(next_word(r2))
  +n2 = parse_name_r(skip_to(r2, "ON"))
  +r3 = nameres_rest(n2)
  +bt0 = Bool.pick(List<&2, Token>, peek_word(r3, "DO"), skip_word(r3, "DO"), Bool.pick(List<&2, Token>, peek_word(r3, "BEGIN"), skip_word(r3, "BEGIN"), skip_to(r3, "DO")))
  +bt1 = Bool.pick(List<&2, Token>, Bool.or(peek_word(bt0, "INSERT"), Bool.or(peek_word(bt0, "UPDATE"), Bool.or(peek_word(bt0, "DELETE"), peek_word(bt0, "REPLACE")))), bt0, skip_to(r3, "BEGIN"))
  +ok = Bool.and(is_some_str(nameres_val(n1)), is_some_str(nameres_val(n2)))
  Bool.pick(SRes, ok, wrap_trig_stmt(maybe_str_or(nameres_val(n1), ""), timing, ev, maybe_str_or(nameres_val(n2), ""), trigger_body_parse(bt1)), SRes{None{}, r3})

# Additional CREATE statements.

def create_foreign_kw(up: String, +t2: List<&2, Token>) -> SRes:
  match up:
    case "TABLE":
      +nr = parse_name_r(t2)
      +cols_r = parse_column_defs(200n, 0n, False{}, skip_op(nameres_rest(nr), "("), Nil{}, Nil{}, simple_col("", "", False{}))
      +srv = next_word(skip_word(colsres_rest(cols_r), "SERVER"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateForeignTable{maybe_str_or(nameres_val(nr), ""), colsres_val(cols_r), srv}}, colsres_rest(cols_r)}, SRes{None{}, nameres_rest(nr)})
    case _:
      +nr = parse_name_r(skip_word(skip_word(t2, "DATA"), "WRAPPER"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateFdw{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

def create_other_kw(up: String, +t1: List<&2, Token>) -> SRes:
  match up:
    case "SEQUENCE":
      +t2 = skip_word(skip_word(skip_word(t1, "IF"), "NOT"), "EXISTS")
      +nr = parse_name_r(t2)
      +sr = parse_u32_tok(skip_word(skip_word(nameres_rest(nr), "START"), "WITH"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateSequence{maybe_str_or(nameres_val(nr), ""), maybe_u32_or(u32res_val(sr), 1)}}, u32res_rest(sr)}, SRes{None{}, nameres_rest(nr)})
    case "ROLE":
      +nr = parse_name_r(t1)
      +pw = next_quoted(skip_to(nameres_rest(nr), "PASSWORD"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateRole{maybe_str_or(nameres_val(nr), ""), pw}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "USER":
      +nr = parse_name_r(t1)
      +pw = next_quoted(skip_to(nameres_rest(nr), "PASSWORD"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateRole{maybe_str_or(nameres_val(nr), ""), pw}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "SCHEMA":
      +t2 = skip_word(skip_word(skip_word(t1, "IF"), "NOT"), "EXISTS")
      +nr = parse_name_r(t2)
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateSchema{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "TYPE":
      +nr = parse_name_r(t1)
      +ev = skip_op(skip_word(skip_word(nameres_rest(nr), "AS"), "ENUM"), "(")
      +qr = parse_quoted_list(ev, Nil{})
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateTypeEnum{maybe_str_or(nameres_val(nr), ""), namesres_val(qr)}}, namesres_rest(qr)}, SRes{None{}, nameres_rest(nr)})
    case "TABLESPACE":
      +nr = parse_name_r(t1)
      +loc = next_quoted(skip_word(nameres_rest(nr), "LOCATION"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateTablespace{maybe_str_or(nameres_val(nr), ""), loc}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "POLICY":
      +n1 = parse_name_r(t1)
      +n2 = parse_name_r(skip_word(nameres_rest(n1), "ON"))
      +r2 = nameres_rest(n2)
      +has_u = peek_word(r2, "USING")
      +cr = Bool.pick(ERes, has_u, parse_expr_no_alias_er(skip_word(r2, "USING")), ERes{None{}, r2})
      +ok = Bool.and(is_some_str(nameres_val(n1)), is_some_str(nameres_val(n2)))
      Bool.pick(SRes, ok, SRes{Some{CreatePolicy{maybe_str_or(nameres_val(n1), ""), maybe_str_or(nameres_val(n2), ""), eres_val(cr)}}, eres_rest(cr)}, SRes{None{}, r2})
    case "EVENT":
      +n1 = parse_name_r(skip_word(t1, "TRIGGER"))
      +n2 = parse_name_r(skip_word(nameres_rest(n1), "ON"))
      +fn = next_word(skip_word(skip_word(skip_word(nameres_rest(n2), "EXECUTE"), "FUNCTION"), "PROCEDURE"))
      +ok = Bool.and(is_some_str(nameres_val(n1)), is_some_str(nameres_val(n2)))
      Bool.pick(SRes, ok, SRes{Some{CreateEventTrigger{maybe_str_or(nameres_val(n1), ""), maybe_str_or(nameres_val(n2), ""), fn}}, nameres_rest(n2)}, SRes{None{}, nameres_rest(n2)})
    case "PUBLICATION":
      +nr = parse_name_r(t1)
      +tbl = next_word(skip_word(skip_word(nameres_rest(nr), "FOR"), "TABLE"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreatePublication{maybe_str_or(nameres_val(nr), ""), tbl}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "SUBSCRIPTION":
      +nr = parse_name_r(t1)
      +pub = next_word(skip_to(nameres_rest(nr), "PUBLICATION"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateSubscription{maybe_str_or(nameres_val(nr), ""), pub}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "FOREIGN":
      create_foreign_kw(String.to_upper(next_word(t1)), pe_drop1(t1))
    case "SERVER":
      +nr = parse_name_r(t1)
      +fdw = next_word(skip_word(skip_word(skip_word(nameres_rest(nr), "FOREIGN"), "DATA"), "WRAPPER"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{CreateServer{maybe_str_or(nameres_val(nr), ""), fdw}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case _:
      SRes{None{}, t1}

def create_dispatch(up: String, +toks: List<&2, Token>, +t1: List<&2, Token>) -> SRes:
  match up:
    case "TABLE":
      create_table_run(toks)
    case "TEMP":
      create_table_run(toks)
    case "INDEX":
      create_index_run(toks)
    case "UNIQUE":
      create_index_run(toks)
    case "VIEW":
      create_view_run(toks, False{})
    case "MATERIALIZED":
      create_view_run(toks, True{})
    case "TRIGGER":
      trigger_run(toks)
    case _:
      create_other_kw(up, t1)

def create_stmt(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(toks, "CREATE")
  create_dispatch(String.to_upper(next_word(t0)), toks, pe_drop1(t0))

# DROP statements (fixed: skips Word{"TABLE"} and optional IF EXISTS).

def drop_dispatch(ku: String, +t1: List<&2, Token>) -> SRes:
  match ku:
    case "TABLE":
      +t2 = skip_word(skip_word(t1, "IF"), "EXISTS")
      +nr = parse_name_r(t2)
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{DropTable{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "MATERIALIZED":
      +t2 = skip_word(t1, "VIEW")
      +ie = peek_word(t2, "IF")
      +nr = parse_name_r(skip_word(skip_word(t2, "IF"), "EXISTS"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{DropObject{"MATVIEW", maybe_str_or(nameres_val(nr), ""), ie}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "EVENT":
      +t2 = skip_word(t1, "TRIGGER")
      +ie = peek_word(t2, "IF")
      +nr = parse_name_r(skip_word(skip_word(t2, "IF"), "EXISTS"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{DropObject{"EVENT_TRIGGER", maybe_str_or(nameres_val(nr), ""), ie}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "FOREIGN":
      +t2 = skip_word(t1, "TABLE")
      +ie = peek_word(t2, "IF")
      +nr = parse_name_r(skip_word(skip_word(t2, "IF"), "EXISTS"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{DropObject{"FOREIGN_TABLE", maybe_str_or(nameres_val(nr), ""), ie}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case _:
      +ie = peek_word(t1, "IF")
      +nr = parse_name_r(skip_word(skip_word(t1, "IF"), "EXISTS"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{DropObject{ku, maybe_str_or(nameres_val(nr), ""), ie}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

def drop_run(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(toks, "DROP")
  drop_dispatch(String.to_upper(next_word(t0)), pe_drop1(t0))

# ALTER TABLE, TRUNCATE, REFRESH, SAVEPOINT, RELEASE, ROLLBACK, GRANT/REVOKE, SET/SHOW, LOCK, LISTEN/NOTIFY, LOAD.

def alter_action(+tbl: String, au: String, +r2: List<&2, Token>) -> SRes:
  match au:
    case "ADD":
      +nr = parse_name_r(skip_word(r2, "COLUMN"))
      +kd = next_word(nameres_rest(nr))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{AlterTable{tbl, "ADD", maybe_str_or(nameres_val(nr), ""), Bool.pick(String, String.is_empty(kd), "TEXT", kd)}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "DROP":
      +nr = parse_name_r(skip_word(r2, "COLUMN"))
      Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{AlterTable{tbl, "DROP", maybe_str_or(nameres_val(nr), ""), ""}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})
    case "RENAME":
      +is_to = peek_word(r2, "TO")
      +n1 = parse_name_r(skip_word(skip_word(r2, "COLUMN"), "TO"))
      +n2 = parse_name_r(skip_word(nameres_rest(n1), "TO"))
      +kind = Bool.pick(String, is_to, "RENAME_TABLE", "RENAME_COL")
      Bool.pick(SRes, is_some_str(nameres_val(n1)), SRes{Some{AlterTable{tbl, kind, maybe_str_or(nameres_val(n1), ""), maybe_str_or(nameres_val(n2), "")}}, nameres_rest(n2)}, SRes{None{}, nameres_rest(n1)})
    case "ENABLE":
      SRes{Some{AlterTable{tbl, "ENABLE_RLS", "", ""}}, r2}
    case "DISABLE":
      SRes{Some{AlterTable{tbl, "DISABLE_RLS", "", ""}}, r2}
    case _:
      SRes{Some{AlterTable{tbl, au, next_word(r2), ""}}, r2}

def alter_run(+toks: List<&2, Token>) -> SRes:
  +t1 = skip_word(skip_word(toks, "ALTER"), "TABLE")
  +nr = parse_name_r(t1)
  +r1 = nameres_rest(nr)
  Bool.pick(SRes, is_some_str(nameres_val(nr)), alter_action(maybe_str_or(nameres_val(nr), ""), String.to_upper(next_word(r1)), pe_drop1(r1)), SRes{None{}, r1})

def truncate_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(skip_word(toks, "TRUNCATE"), "TABLE"))
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{Truncate{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

def refresh_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(skip_word(skip_word(toks, "REFRESH"), "MATERIALIZED"), "VIEW"))
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{RefreshMatView{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

def savepoint_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(toks, "SAVEPOINT"))
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{Savepoint{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

def release_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(skip_word(toks, "RELEASE"), "SAVEPOINT"))
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{ReleaseSavepoint{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

def rollback_run(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(toks, "ROLLBACK")
  +is_to = peek_word(t0, "TO")
  +nr = parse_name_r(skip_word(skip_word(t0, "TO"), "SAVEPOINT"))
  +rb_to = Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{RollbackTo{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{Some{Rollback{}}, nameres_rest(nr)})
  Bool.pick(SRes, is_to, rb_to, SRes{Some{Rollback{}}, t0})

def grant_revoke_run(+toks: List<&2, Token>, +is_grant: Bool) -> SRes:
  +t0 = skip_word(skip_word(toks, "GRANT"), "REVOKE")
  +priv = String.to_upper(next_word(t0))
  +t_on = skip_to(t0, "ON")
  +target = next_word(skip_word(t_on, "TABLE"))
  +role = next_word(Bool.pick(List<&2, Token>, is_grant, skip_to(t0, "TO"), skip_to(t0, "FROM")))
  SRes{Some{Bool.pick(Stmt, is_grant, Grant{priv, target, role}, Revoke{priv, target, role})}, Nil{}}

def set_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(toks, "SET"))
  +r2 = skip_op(skip_word(nameres_rest(nr), "TO"), "=")
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{SetGuc{maybe_str_or(nameres_val(nr), ""), next_val_tok(r2)}}, r2}, SRes{None{}, nameres_rest(nr)})

def show_run(+toks: List<&2, Token>) -> SRes:
  +t0 = skip_word(toks, "SHOW")
  +w = next_word(t0)
  +is_ext = Bool.or(String.is_empty(w), String.eq(String.to_upper(w), "EXTENSIONS"))
  SRes{Some{Bool.pick(Stmt, is_ext, ShowExtensions{}, ShowGuc{w})}, t0}

def lock_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(skip_word(toks, "LOCK"), "TABLE"))
  +mode = next_word(skip_word(nameres_rest(nr), "IN"))
  SRes{Some{LockTable{maybe_str_or(nameres_val(nr), ""), Bool.pick(String, String.is_empty(mode), "ACCESS", mode)}}, nameres_rest(nr)}

def listen_run(+toks: List<&2, Token>, is_un: Bool) -> SRes:
  +t0 = skip_word(skip_word(toks, "LISTEN"), "UNLISTEN")
  +ch = next_word(t0)
  SRes{Some{Bool.pick(Stmt, is_un, Unlisten{ch}, Listen{ch})}, t0}

def notify_run(+toks: List<&2, Token>) -> SRes:
  +nr = parse_name_r(skip_word(toks, "NOTIFY"))
  +r2 = skip_op(nameres_rest(nr), ",")
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{Notify{maybe_str_or(nameres_val(nr), ""), next_quoted(r2)}}, r2}, SRes{None{}, nameres_rest(nr)})

def load_name_r(toks: List<&2, Token>) -> NameRes:
  match toks:
    case Con{Quoted{v}, t}:
      NameRes{Some{v}, t}
    case _:
      parse_name_r(toks)

def load_run(toks: List<&2, Token>) -> SRes:
  +nr = load_name_r(skip_to(toks, "EXTENSION"))
  Bool.pick(SRes, is_some_str(nameres_val(nr)), SRes{Some{LoadExtension{maybe_str_or(nameres_val(nr), "")}}, nameres_rest(nr)}, SRes{None{}, nameres_rest(nr)})

# Multi-CTE WITH parser.

def wrap_with(+nm: String, qr: SRes, br: SRes) -> SRes:
  match qr br:
    case SRes{Some{q}, _} SRes{Some{b}, rest}:
      SRes{Some{With{nm, q, b}}, rest}
    case _ SRes{_, rest}:
      SRes{None{}, rest}

def with_loop(+fuel: Nat, mode: Nat, flag: Bool, +toks: List<&2, Token>, +nm: String, qr: SRes) -> SRes:
  match fuel:
    case 0n:
      SRes{None{}, toks}
    case 1n+f:
      match mode:
        case 0n:
          +nr = parse_name_r(toks)
          +r2 = skip_word(nameres_rest(nr), "AS")
          +ok = Bool.and(is_some_str(nameres_val(nr)), peek_op(r2, "("))
          with_loop(f, 1n, ok, r2, maybe_str_or(nameres_val(nr), ""), SRes{None{}, Nil{}})
        case 1n:
          match flag:
            case False{}:
              SRes{None{}, toks}
            case True{}:
              +sp = take_inner(pe_drop1(toks), 0n, Nil{})
              +after = tp_b(sp)
              +q = select_start_r(tp_a(sp))
              with_loop(f, 2n, peek_op(after, ","), after, nm, q)
        case _:
          match flag:
            case True{}:
              wrap_with(nm, qr, with_loop(f, 0n, False{}, skip_op(toks, ","), "", SRes{None{}, Nil{}}))
            case False{}:
              wrap_with(nm, qr, select_start_r(toks))

def with_run(+toks: List<&2, Token>) -> SRes:
  with_loop(16n, 0n, False{}, skip_word(skip_word(toks, "WITH"), "RECURSIVE"), "", SRes{None{}, Nil{}})

def stmt_dispatch_basic(+toks: List<&2, Token>, upper: String) -> SRes:
  match upper:
    case "SELECT":
      select_start_r(toks)
    case "CREATE":
      create_stmt(toks)
    case "REPLACE":
      insert_run(toks, True{})
    case "INSERT":
      insert_run(toks, False{})
    case "UPDATE":
      update_run(toks)
    case "DELETE":
      delete_run(toks)
    case "DROP":
      drop_run(toks)
    case "ALTER":
      alter_run(toks)
    case "TRUNCATE":
      truncate_run(toks)
    case "REFRESH":
      refresh_run(toks)
    case "BEGIN":
      SRes{Some{Begin{}}, toks}
    case "COMMIT":
      SRes{Some{Commit{}}, toks}
    case "ROLLBACK":
      rollback_run(toks)
    case "SAVEPOINT":
      savepoint_run(toks)
    case "RELEASE":
      release_run(toks)
    case "GRANT":
      grant_revoke_run(toks, True{})
    case "REVOKE":
      grant_revoke_run(toks, False{})
    case "SET":
      set_run(toks)
    case "SHOW":
      show_run(toks)
    case "LOCK":
      lock_run(toks)
    case "LISTEN":
      listen_run(toks, False{})
    case "UNLISTEN":
      listen_run(toks, True{})
    case "NOTIFY":
      notify_run(toks)
    case "LOAD":
      load_run(toks)
    case "VACUUM":
      SRes{Some{Vacuum{}}, toks}
    case "WITH":
      with_run(toks)
    case _:
      SRes{None{}, toks}

def wrap_explain(sr: SRes) -> SRes:
  match sr:
    case SRes{Some{st}, r}:
      SRes{Some{Explain{st}}, r}
    case SRes{None{}, r}:
      SRes{None{}, r}

def parse_stmt_r(+toks: List<&2, Token>) -> SRes:
  match toks:
    case Con{Word{+v}, t}:
      +up = String.to_upper(v)
      +is_ex = String.eq(up, "EXPLAIN")
      +ex_src = skip_word(t, "ANALYZE")
      +ex_res = wrap_explain(stmt_dispatch_basic(ex_src, String.to_upper(next_word(ex_src))))
      Bool.pick(SRes, is_ex, ex_res, stmt_dispatch_basic(toks, up))
    case _:
      SRes{None{}, toks}

def parse_stmt(toks: List<&2, Token>) -> Maybe<&2, Stmt> & List<&2, Token>:
  sres_to_pair(parse_stmt_r(toks))

# Paren-depth-aware SetOp scanner (UNION / INTERSECT / EXCEPT).

def split_setop_mode(fuel: Nat, mode: Nat, hit: Bool, +toks: List<&2, Token>, +depth: Nat, +acc: List<&2, Token>, +v: String, +up: String) -> SetSplit:
  match fuel:
    case 0n:
      SetSplit{"", List.reverse(&2, Token, acc), Nil{}}
    case 1n+f:
      match mode:
        case 0n:
          match toks:
            case Nil{}:
              SetSplit{"", List.reverse(&2, Token, acc), Nil{}}
            case Con{Op{"("}, t}:
              split_setop_mode(f, 0n, False{}, t, Nat.add(depth, 1n), Con{Op{"("}, acc}, "", "")
            case Con{Op{")"}, t}:
              split_setop_mode(f, 0n, False{}, t, Nat.sub(depth, 1n), Con{Op{")"}, acc}, "", "")
            case Con{Word{+wv}, t}:
              +u = String.to_upper(wv)
              +h = Bool.and(Nat.is_eq(depth, 0n), Bool.or(String.eq(u, "UNION"), Bool.or(String.eq(u, "INTERSECT"), String.eq(u, "EXCEPT"))))
              split_setop_mode(f, 1n, h, t, depth, acc, wv, u)
            case h <> t:
              split_setop_mode(f, 0n, False{}, t, depth, h <> acc, "", "")
        case _:
          match hit:
            case True{}:
              SetSplit{up, List.reverse(&2, Token, acc), toks}
            case False{}:
              split_setop_mode(f, 0n, False{}, toks, depth, Con{Word{v}, acc}, "", "")

def split_setop_go(+toks: List<&2, Token>, +depth: Nat, +acc: List<&2, Token>) -> SetSplit:
  split_setop_mode(Nat.add(Nat.mul(List.length(&2, Token, toks), 2n), 2n), 0n, False{}, toks, depth, acc, "", "")

def wrap_setop(op: String, is_all: Bool, ml: Maybe<&2, Stmt>, mr: Maybe<&2, Stmt>) -> Maybe<&2, Stmt>:
  match ml mr:
    case Some{l} Some{r}:
      Some{SetOp{op, l, r, is_all}}
    case _ _:
      None{}

def parse_setop_chain(+fuel: Nat, mode: Nat, has: Bool, +toks: List<&2, Token>, +sp: SetSplit) -> Maybe<&2, Stmt>:
  match fuel:
    case 0n:
      sres_val(parse_stmt_r(toks))
    case 1n+f:
      match mode:
        case 0n:
          +s = split_setop_go(toks, 0n, Nil{})
          +h = Bool.not(String.is_empty(ss_op(s)))
          parse_setop_chain(f, 1n, h, toks, s)
        case _:
          match has:
            case False{}:
              sres_val(parse_stmt_r(toks))
            case True{}:
              +op = ss_op(sp)
              +rtoks = ss_right(sp)
              +ml = sres_val(parse_stmt_r(ss_left(sp)))
              +is_all = peek_word(rtoks, "ALL")
              +mr = parse_setop_chain(f, 0n, False{}, skip_word(rtoks, "ALL"), SetSplit{"", Nil{}, Nil{}})
              wrap_setop(op, is_all, ml, mr)

# Phase 2: resolve SubqueryToks / InSubqueryToks / ExistsToks into parsed Stmt AST nodes.
# Single unified def using mode (zero mutual recursion).
# mode: 0n=Expr, 1n=List<Expr>, 2n=List<OrderItem>, 3n=List<JoinSpec>, 4n=List<Assignment>, 5n=Stmt

type ResWrap is Data:
  RWE{e: Expr}
  RWEL{es: List<&2, Expr>}
  RWOL{os: List<&2, OrderItem>}
  RWJL{js: List<&2, JoinSpec>}
  RWAL{as: List<&2, Assignment>}
  RWS{s: Stmt}

def rw_e(w: ResWrap) -> Expr:
  match w:
    case RWE{e}:
      e
    case _:
      Lit{V.Null{}}

def rw_el(w: ResWrap) -> List<&2, Expr>:
  match w:
    case RWEL{es}:
      es
    case _:
      Nil{}

def rw_ol(w: ResWrap) -> List<&2, OrderItem>:
  match w:
    case RWOL{os}:
      os
    case _:
      Nil{}

def rw_jl(w: ResWrap) -> List<&2, JoinSpec>:
  match w:
    case RWJL{js}:
      js
    case _:
      Nil{}

def rw_al(w: ResWrap) -> List<&2, Assignment>:
  match w:
    case RWAL{as}:
      as
    case _:
      Nil{}

def rw_s(w: ResWrap) -> Stmt:
  match w:
    case RWS{s}:
      s
    case _:
      Begin{}

def empty_select() -> Stmt:
  Select{"", "", Nil{}, None{}, Nil{}, None{}, None{}, False{}, Nil{}, None{}, Nil{}}

def unwrap_parsed_stmt(m: Maybe<&2, Stmt>) -> Stmt:
  match m:
    case Some{s}:
      s
    case None{}:
      empty_select()

def res_go(+fuel: Nat, mode: Nat, e: Expr, es: List<&2, Expr>, os: List<&2, OrderItem>, js: List<&2, JoinSpec>, as: List<&2, Assignment>, +s: Stmt) -> ResWrap:
  match fuel:
    case 0n:
      RWS{s}
    case 1n+f:
      match mode:
        case 0n:
          match e:
            case Bin{op, l, r}:
              RWE{Bin{op, rw_e(res_go(f, 0n, l, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_e(res_go(f, 0n, r, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case Neg{x}:
              RWE{Neg{rw_e(res_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case Group{x}:
              RWE{Group{rw_e(res_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case Alias{nm, x}:
              RWE{Alias{nm, rw_e(res_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case Func{nm, a}:
              RWE{Func{nm, rw_e(res_go(f, 0n, a, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case Func2{nm, l, r}:
              RWE{Func2{nm, rw_e(res_go(f, 0n, l, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_e(res_go(f, 0n, r, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case FuncN{nm, xs}:
              RWE{FuncN{nm, rw_el(res_go(f, 1n, Lit{V.Null{}}, xs, Nil{}, Nil{}, Nil{}, s))}}
            case Between{x, lo, hi}:
              RWE{Between{rw_e(res_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_e(res_go(f, 0n, lo, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_e(res_go(f, 0n, hi, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case If{c, y, n}:
              RWE{If{rw_e(res_go(f, 0n, c, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_e(res_go(f, 0n, y, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_e(res_go(f, 0n, n, Nil{}, Nil{}, Nil{}, Nil{}, s))}}
            case InList{x, vs, neg}:
              RWE{InList{rw_e(res_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}, s)), rw_el(res_go(f, 1n, Lit{V.Null{}}, vs, Nil{}, Nil{}, Nil{}, s)), neg}}
            case InSubqueryToks{x, toks, neg}:
              +q0 = unwrap_parsed_stmt(parse_setop_chain(f, 0n, False{}, toks, SetSplit{"", Nil{}, Nil{}}))
              +q = rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, q0))
              RWE{InSubquery{rw_e(res_go(f, 0n, x, Nil{}, Nil{}, Nil{}, Nil{}, s)), q, neg}}
            case ExistsToks{toks, neg}:
              +q0 = unwrap_parsed_stmt(parse_setop_chain(f, 0n, False{}, toks, SetSplit{"", Nil{}, Nil{}}))
              +q = rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, q0))
              RWE{Exists{q, neg}}
            case SubqueryToks{toks}:
              +q0 = unwrap_parsed_stmt(parse_setop_chain(f, 0n, False{}, toks, SetSplit{"", Nil{}, Nil{}}))
              +q = rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, q0))
              RWE{Subquery{q}}
            case Window{nm, arg, part, ord}:
              match arg:
                case Some{a}:
                  +npart = rw_el(res_go(f, 1n, Lit{V.Null{}}, part, Nil{}, Nil{}, Nil{}, s))
                  +nord = rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, ord, Nil{}, Nil{}, s))
                  RWE{Window{nm, Some{rw_e(res_go(f, 0n, a, Nil{}, Nil{}, Nil{}, Nil{}, s))}, npart, nord}}
                case None{}:
                  +npart = rw_el(res_go(f, 1n, Lit{V.Null{}}, part, Nil{}, Nil{}, Nil{}, s))
                  +nord = rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, ord, Nil{}, Nil{}, s))
                  RWE{Window{nm, None{}, npart, nord}}
            case other:
              RWE{other}
        case 1n:
          match es:
            case Nil{}:
              RWEL{Nil{}}
            case h <> t:
              RWEL{rw_e(res_go(f, 0n, h, Nil{}, Nil{}, Nil{}, Nil{}, s)) <> rw_el(res_go(f, 1n, Lit{V.Null{}}, t, Nil{}, Nil{}, Nil{}, s))}
        case 2n:
          match os:
            case Nil{}:
              RWOL{Nil{}}
            case OrderItem{oe, d} <> t:
              RWOL{OrderItem{rw_e(res_go(f, 0n, oe, Nil{}, Nil{}, Nil{}, Nil{}, s)), d} <> rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, t, Nil{}, Nil{}, s))}
        case 3n:
          match js:
            case Nil{}:
              RWJL{Nil{}}
            case JoinSpec{k, tbl, al, c} <> t:
              match c:
                case Some{ce}:
                  +rest_j = rw_jl(res_go(f, 3n, Lit{V.Null{}}, Nil{}, Nil{}, t, Nil{}, s))
                  RWJL{JoinSpec{k, tbl, al, Some{rw_e(res_go(f, 0n, ce, Nil{}, Nil{}, Nil{}, Nil{}, s))}} <> rest_j}
                case None{}:
                  +rest_j = rw_jl(res_go(f, 3n, Lit{V.Null{}}, Nil{}, Nil{}, t, Nil{}, s))
                  RWJL{JoinSpec{k, tbl, al, None{}} <> rest_j}
        case 4n:
          match as:
            case Nil{}:
              RWAL{Nil{}}
            case Assignment{n, v} <> t:
              RWAL{Assignment{n, rw_e(res_go(f, 0n, v, Nil{}, Nil{}, Nil{}, Nil{}, s))} <> rw_al(res_go(f, 4n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, t, s))}
        case 5n:
          match s:
            case Select{tbl, al, cols, cond, ords, lim, off, dist, grps, hav, jns}:
              match cond hav:
                case Some{ce} Some{he}:
                  +rcols = rw_el(res_go(f, 1n, Lit{V.Null{}}, cols, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rords = rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, ords, Nil{}, Nil{}, empty_select()))
                  +rgrps = rw_el(res_go(f, 1n, Lit{V.Null{}}, grps, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rjns = rw_jl(res_go(f, 3n, Lit{V.Null{}}, Nil{}, Nil{}, jns, Nil{}, empty_select()))
                  RWS{Select{tbl, al, rcols, Some{rw_e(res_go(f, 0n, ce, Nil{}, Nil{}, Nil{}, Nil{}, empty_select()))}, rords, lim, off, dist, rgrps, Some{rw_e(res_go(f, 0n, he, Nil{}, Nil{}, Nil{}, Nil{}, empty_select()))}, rjns}}
                case Some{ce} None{}:
                  +rcols = rw_el(res_go(f, 1n, Lit{V.Null{}}, cols, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rords = rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, ords, Nil{}, Nil{}, empty_select()))
                  +rgrps = rw_el(res_go(f, 1n, Lit{V.Null{}}, grps, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rjns = rw_jl(res_go(f, 3n, Lit{V.Null{}}, Nil{}, Nil{}, jns, Nil{}, empty_select()))
                  RWS{Select{tbl, al, rcols, Some{rw_e(res_go(f, 0n, ce, Nil{}, Nil{}, Nil{}, Nil{}, empty_select()))}, rords, lim, off, dist, rgrps, None{}, rjns}}
                case None{} Some{he}:
                  +rcols = rw_el(res_go(f, 1n, Lit{V.Null{}}, cols, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rords = rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, ords, Nil{}, Nil{}, empty_select()))
                  +rgrps = rw_el(res_go(f, 1n, Lit{V.Null{}}, grps, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rjns = rw_jl(res_go(f, 3n, Lit{V.Null{}}, Nil{}, Nil{}, jns, Nil{}, empty_select()))
                  RWS{Select{tbl, al, rcols, None{}, rords, lim, off, dist, rgrps, Some{rw_e(res_go(f, 0n, he, Nil{}, Nil{}, Nil{}, Nil{}, empty_select()))}, rjns}}
                case None{} None{}:
                  +rcols = rw_el(res_go(f, 1n, Lit{V.Null{}}, cols, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rords = rw_ol(res_go(f, 2n, Lit{V.Null{}}, Nil{}, ords, Nil{}, Nil{}, empty_select()))
                  +rgrps = rw_el(res_go(f, 1n, Lit{V.Null{}}, grps, Nil{}, Nil{}, Nil{}, empty_select()))
                  +rjns = rw_jl(res_go(f, 3n, Lit{V.Null{}}, Nil{}, Nil{}, jns, Nil{}, empty_select()))
                  RWS{Select{tbl, al, rcols, None{}, rords, lim, off, dist, rgrps, None{}, rjns}}
            case Update{tbl, sets, cond}:
              match cond:
                case Some{ce}:
                  +rsets = rw_al(res_go(f, 4n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, sets, empty_select()))
                  RWS{Update{tbl, rsets, Some{rw_e(res_go(f, 0n, ce, Nil{}, Nil{}, Nil{}, Nil{}, empty_select()))}}}
                case None{}:
                  +rsets = rw_al(res_go(f, 4n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, sets, empty_select()))
                  RWS{Update{tbl, rsets, None{}}}
            case Delete{tbl, cond}:
              match cond:
                case Some{ce}:
                  RWS{Delete{tbl, Some{rw_e(res_go(f, 0n, ce, Nil{}, Nil{}, Nil{}, Nil{}, empty_select()))}}}
                case None{}:
                  RWS{Delete{tbl, None{}}}
            case CreateView{nm, q}:
              RWS{CreateView{nm, rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, q))}}
            case CreateMatView{nm, q}:
              RWS{CreateMatView{nm, rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, q))}}
            case Explain{st}:
              RWS{Explain{rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, st))}}
            case With{nm, q, b}:
              RWS{With{nm, rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, q)), rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, b))}}
            case SetOp{op, l, r, all}:
              RWS{SetOp{op, rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, l)), rw_s(res_go(f, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, r)), all}}
            case other:
              RWS{other}
        case _:
          RWS{s}

def resolve_maybe_stmt(m: Maybe<&2, Stmt>) -> Maybe<&2, Stmt>:
  match m:
    case Some{s}:
      Some{rw_s(res_go(32n, 5n, Lit{V.Null{}}, Nil{}, Nil{}, Nil{}, Nil{}, s))}
    case None{}:
      None{}

def parse_sql_tokens(+toks: List<&2, Token>) -> Maybe<&2, Stmt>:
  resolve_maybe_stmt(parse_setop_chain(16n, 0n, False{}, toks, SetSplit{"", Nil{}, Nil{}}))

def parse_sql(+sql: String) -> Maybe<&2, Stmt>:
  parse_sql_tokens(lex(sql))
