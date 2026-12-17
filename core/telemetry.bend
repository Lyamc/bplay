# Structured telemetry ring buffer (Phase 6.1).
#
# Replaces the fragmented logcat / CoreProcess.logs / stream_trace.log /
# smb_read_cap.txt paths with one bounded, typed in-memory history that the
# engine can export on demand. Pure and total: the native effects call
# `push` through the engine, never the other way round.
import Base

type Field is Data:
  F{k: String, v: String}

type Ev is Data:
  Ev{name: String, fields: List<&2, Field>}

type Ring is Data:
  Ring{events: List<&2, Ev>, cap: Nat}

def new_ring(cap: Nat) -> Ring:
  Ring{Nil{}, cap}

def field(k: String, v: String) -> Field:
  F{k, v}

def ev(name: String, fields: List<&2, Field>) -> Ev:
  Ev{name, fields}

def drop_step(h: Ev, t: List<&2, Ev>, r: List<&2, Ev>, zero: Bool) -> List<&2, Ev>:
  match zero:
    case True{}:
      h <> t
    case False{}:
      r

def drop(+xs: List<&2, Ev>, +n: Nat) -> List<&2, Ev>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      drop_step(h, t, drop(t, Nat.sub(n, 1n)), Nat.is_eq(n, 0n))

def keep_step(xs: List<&2, Ev>, diff: Nat, ok: Bool) -> List<&2, Ev>:
  match ok:
    case True{}:
      xs
    case False{}:
      drop(xs, diff)

def keep_last(+xs: List<&2, Ev>, +n: Nat) -> List<&2, Ev>:
  +len : Nat = List.length(&2, Ev, xs)
  keep_step(xs, Nat.sub(len, n), Nat.is_le(len, n))

def push(ring: Ring, e: Ev) -> Ring:
  match ring:
    case Ring{+events, +cap}:
      Ring{keep_last(List.append(&2, Ev, events, [e]), cap), cap}

def length(ring: Ring) -> Nat:
  match ring:
    case Ring{events, _}:
      List.length(&2, Ev, events)

# ---------------------------------------------------------------- sample ring
#
# NetworkStatsGraph keeps the last 60 samples (500 ms cadence). The engine owns
# that ring so the policy (clamping + cap) is the same on every host.

type Samp is Data:
  S{bw: Nat, lat: Nat, cache: Nat, buff: Nat}

def clamp_n(n: Nat, lo: Nat, hi: Nat) -> Nat:
  Nat.max(lo, Nat.min(hi, n))

def sample(+bw: Nat, +lat: Nat, +cache: Nat, +buff: Nat) -> Samp:
  S{clamp_n(bw, 0n, 20000n), clamp_n(lat, 0n, 1000n),
    clamp_n(cache, 0n, 300n), clamp_n(buff, 0n, 100n)}

def sdrop_step(h: Samp, t: List<&2, Samp>, r: List<&2, Samp>, zero: Bool) -> List<&2, Samp>:
  match zero:
    case True{}:
      h <> t
    case False{}:
      r

def sdrop(+xs: List<&2, Samp>, +n: Nat) -> List<&2, Samp>:
  match xs:
    case Nil{}:
      Nil{}
    case h <> t:
      sdrop_step(h, t, sdrop(t, Nat.sub(n, 1n)), Nat.is_eq(n, 0n))

def skeep_go(+xs: List<&2, Samp>, +n: Nat, +len: Nat, fits: Bool) -> List<&2, Samp>:
  match fits:
    case True{}:
      xs
    case False{}:
      sdrop(xs, Nat.sub(len, n))

def skeep_last(+xs: List<&2, Samp>, +n: Nat) -> List<&2, Samp>:
  +len : Nat = List.length(&2, Samp, xs)
  skeep_go(xs, n, len, Nat.is_le(len, n))

def push_sample(xs: List<&2, Samp>, s: Samp) -> List<&2, Samp>:
  skeep_last(List.append(&2, Samp, xs, [s]), 60n)

def nat_or(s: String) -> Nat:
  Maybe.default(&2, Nat, Nat.read(s), 0n)

def parse_samp(parts: List<&2, String>) -> Samp:
  match parts:
    case bw <> lat <> cache <> buff <> _:
      sample(nat_or(bw), nat_or(lat), nat_or(cache), nat_or(buff))
    case _:
      sample(0n, 0n, 0n, 0n)

def parse_chunk_add(+h: String, +acc: List<&2, Samp>, empty: Bool) -> List<&2, Samp>:
  match empty:
    case True{}:
      acc
    case False{}:
      parse_samp(String.split(h, ',')) <> acc

def parse_samps(+chunks: List<&2, String>, +acc: List<&2, Samp>) -> List<&2, Samp>:
  match chunks:
    case Nil{}:
      List.reverse(&2, Samp, acc)
    case h <> t:
      parse_samps(t, parse_chunk_add(h, acc, String.is_empty(h)))

def parse_ring(text: String) -> List<&2, Samp>:
  parse_samps(String.split(text, ';'), Nil{})

def samp_text(s: Samp) -> String:
  match s:
    case S{bw, lat, cache, buff}:
      Nat.show(bw) ++ "," ++ Nat.show(lat) ++ ","
      ++ Nat.show(cache) ++ "," ++ Nat.show(buff)

def ring_go(+xs: List<&2, Samp>, +acc: String, first: Bool) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      pre : String = Bool.pick(String, first, "", ";")
      ring_go(t, acc ++ pre ++ samp_text(h), False{})

def ring_text(xs: List<&2, Samp>) -> String:
  ring_go(xs, "", True{})

def samp_json(s: Samp) -> String:
  match s:
    case S{bw, lat, cache, buff}:
      "{\"bw\":" ++ Nat.show(bw) ++ ",\"lat\":" ++ Nat.show(lat)
      ++ ",\"cache\":" ++ Nat.show(cache) ++ ",\"buff\":" ++ Nat.show(buff) ++ "}"

def samps_go(+xs: List<&2, Samp>, +acc: String, first: Bool) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      pre : String = Bool.pick(String, first, "", ",")
      samps_go(t, acc ++ pre ++ samp_json(h), False{})

def samps_json(xs: List<&2, Samp>) -> String:
  "[" ++ samps_go(xs, "", True{}) ++ "]"

# ---------------------------------------------------------------- JSON

def esc_back(c: Char, back: Bool) -> String:
  match back:
    case True{}:
      "\\\\"
    case False{}:
      String.from_list([c])

def esc_normal(c: Char, quote: Bool, back: Bool) -> String:
  match quote:
    case True{}:
      "\\\""
    case False{}:
      esc_back(c, back)

def esc_put(+c: Char, control: Bool) -> String:
  match control:
    case True{}:
      String.from_list([Char.from_u32(32)])
    case False{}:
      esc_normal(c, Char.is_eq(c, '"'), Char.is_eq(c, '\\'))

def esc_go(+xs: List<&2, Char>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      esc_go(t, acc ++ esc_put(h, U32.is_lt(Char.to_u32(h), 32)))

def esc(s: String) -> String:
  esc_go(String.to_list(s), "")

def field_json(f: Field) -> String:
  match f:
    case F{k, v}:
      "{\"k\":\"" ++ esc(k) ++ "\",\"v\":\"" ++ esc(v) ++ "\"}"

def fields_go(+xs: List<&2, Field>, +acc: String, first: Bool) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      pre : String = Bool.pick(String, first, "", ",")
      fields_go(t, acc ++ pre ++ field_json(h), False{})

def fields_json(xs: List<&2, Field>) -> String:
  fields_go(xs, "", True{})

def ev_json(e: Ev) -> String:
  match e:
    case Ev{name, fields}:
      "{\"event\":\"" ++ esc(name) ++ "\",\"fields\":[" ++ fields_json(fields) ++ "]}"

def events_go(+xs: List<&2, Ev>, +acc: String, first: Bool) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      pre : String = Bool.pick(String, first, "", ",")
      events_go(t, acc ++ pre ++ ev_json(h), False{})

def to_json(ring: Ring) -> String:
  match ring:
    case Ring{events, _}:
      "[" ++ events_go(events, "", True{}) ++ "]"
