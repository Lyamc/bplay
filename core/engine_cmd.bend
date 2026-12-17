# In-process engine command handling (Phase 3.1).
#
# Commands are tab-separated, responses are JSON. The native loop feeds one
# command at a time through the `Engine.next` effect and writes the returned
# string to the UI callback. Keeping the handler pure-ish (only store IO) makes
# it testable without an Android runtime.
import Base
import ./store.bend as S
import ./db.bend as DB
import ./lrc.bend as L
import ./cruise.bend as CR
import ./subs.bend as SU
import ./metadata.bend as MD
import ./queue.bend as Q
import ./backup.bend as BK
import ./display.bend as DN
import ./browse.bend as Br
import ./thumbs.bend as TH
import ./telemetry.bend as T
import ./viz.bend as V
import ../vendor/networking/bnet/bnet_smb/util.bend as U

def ok_json() -> String:
  "{\"ok\":true}"

def err_json(msg: String) -> String:
  "{\"ok\":false,\"error\":" ++ U.json_str(msg) ++ "}"

def history_list(data: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Hist> <- S.load_hist(data)
    IO.pure(String, "{\"ok\":true,\"items\":[" ++ S.hist_json_list(xs) ++ "]}")

def put_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case uri <> title <> pos <> dur <> _:
      do IO<String>:
        t : Nat <- IO.now()
        S.append_hist(data, S.H{uri, title, pos, dur, Nat.show(t)})
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("history.put fields"))

def history_put(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    rest : String = String.drop(cmd, 12n)
    fields : List<&2, String> = String.split(rest, '\t')
    r : String <- put_fields(data, fields)
    IO.pure(String, r)

def delete_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case uri <> title <> _:
      do IO<String>:
        S.delete_hist(data, S.hist_key(uri, title))
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("history.delete fields"))

def history_delete(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    rest : String = String.drop(cmd, 15n)
    fields : List<&2, String> = String.split(rest, '\t')
    r : String <- delete_fields(data, fields)
    IO.pure(String, r)

def shares_list(data: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Share> <- S.load_shares_stable(data)
    IO.pure(String, "{\"ok\":true,\"shares\":[" ++ S.shares_json(xs) ++ "]}")

def pick_id(empty: Bool, given: String, fresh: String) -> String:
  match empty:
    case True{}:
      fresh
    case False{}:
      given

def share_fields(+data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case +id0 <> name <> scheme <> host <> share <> path <> user <> +pass0 <> domain <> host_name <> _:
      do IO<String>:
        t : Nat <- IO.now()
        +id : String = pick_id(String.eq(id0, ""), id0, "s" ++ Nat.show(t))
        old : List<&2, S.Share> <- S.load_shares(data)
        +pass : String = Bool.pick(String, String.eq(pass0, ""), S.pass_of_shares(old, id), pass0)
        S.append_share(data, S.S{id, name, scheme, host, share, path, user, pass, domain, host_name})
        IO.pure(String, "{\"ok\":true,\"id\":" ++ U.json_str(id) ++ "}")
    case _:
      IO.pure(String, err_json("shares.add fields"))

def share_add(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    rest : String = String.drop(cmd, 11n)
    r : String <- share_fields(data, String.split(rest, '\t'))
    IO.pure(String, r)

def share_delete(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    id : String = String.drop(cmd, 14n)
    S.delete_share(data, id)
    IO.pure(String, ok_json())

def playlist_list(data: String) -> IO(String):
  do IO<String>:
    xs : List<&2, S.Track> <- S.load_playlist(data)
    IO.pure(String, "{\"ok\":true,\"items\":[" ++ S.track_json_list(xs) ++ "]}")

def playlist_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case uri <> title <> dur <> _:
      do IO<String>:
        S.append_track(data, S.T{uri, title, dur})
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("playlist.add fields"))

def playlist_add(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    r : String <- playlist_fields(data, String.split(String.drop(cmd, 13n), '\t'))
    IO.pure(String, r)

def playlist_remove(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    idx : U32 = U.parse_u32(String.drop(cmd, 16n))
    S.drop_track_at(data, U32.to_nat(idx))
    IO.pure(String, ok_json())

def playlist_move_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case from <> to <> _:
      do IO<String>:
        S.move_track_at(data, U32.to_nat(U.parse_u32(from)), U32.to_nat(U.parse_u32(to)))
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("playlist.move fields"))

def playlist_move(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    r : String <- playlist_move_fields(data, String.split(String.drop(cmd, 14n), '\t'))
    IO.pure(String, r)

def playlist_clear(data: String) -> IO(String):
  do IO<String>:
    S.clear_playlist(data)
    IO.pure(String, ok_json())

def config_get(data: String) -> IO(String):
  do IO<String>:
    text : String <- S.cfg_text_at(data)
    IO.pure(String, "{\"ok\":true,\"config\":{" ++ S.cfg_json(String.split(text, '\n')) ++ "}}")

def config_set_fields(data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case key <> val <> _:
      do IO<String>:
        S.cfg_set(data, key, val)
        IO.pure(String, ok_json())
    case _:
      IO.pure(String, err_json("config.set fields"))

def config_set(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    r : String <- config_set_fields(data, String.split(String.drop(cmd, 11n), '\t'))
    IO.pure(String, r)

# ---------------------------------------------------------------- lrc.parse (core/lrc.bend)

def lrc_le(a: L.Lrc, b: L.Lrc) -> Bool:
  match a b:
    case L.Lrc{ma, _} L.Lrc{mb, _}:
      Nat.is_le(ma, mb)

def lrc_item_json(e: L.Lrc) -> String:
  match e:
    case L.Lrc{ms, text}:
      "{\"ms\":" ++ Nat.show(ms) ++ ",\"text\":" ++ U.json_str(String.trim(text)) ++ "}"

def lrc_list_json(xs: List<&2, L.Lrc>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      lrc_item_json(h)
    case h <> t:
      lrc_item_json(h) ++ "," ++ lrc_list_json(t)

def h_lrc_parse(+cmd: String) -> IO(String):
  +raw : String = S.dec(String.drop(cmd, 10n))
  +sorted : List<&2, L.Lrc> = List.sort(~L.Lrc, ~lrc_le, L.parse(raw))
  IO.pure(String, "{\"ok\":true,\"lines\":[" ++ lrc_list_json(sorted) ++ "]}")

# ---------------------------------------------------------------- cruise.step (core/cruise.bend)

def nat_of(s: String) -> Nat:
  U32.to_nat(U.parse_u32(s))

def cruise_integ_of(c: CR.Cruise) -> Nat:
  match c:
    case CR.C{_, _, integ, _}:
      Nat.min(120n, integ)

def cruise_integ(st: CR.Step) -> Nat:
  cruise_integ_of(CR.next(st))

def cruise_compute(buf_ms: Nat, tgt_ms: Nat, consume: Nat, integ: Nat, full_speed: Bool) -> IO(String):
  match full_speed:
    case True{}:
      IO.pure(String, "{\"ok\":true,\"pace\":32767,\"integral\":0}")
    case False{}:
      +buf_ds : Nat = Nat.div(buf_ms, 100n)
      +tgt_ds : Nat = Nat.max(5n, Nat.div(tgt_ms, 100n))
      +st : CR.Step = CR.step(CR.C{4n, 1n, Nat.min(120n, integ), 0n}, buf_ds, tgt_ds)
      +boost : Nat = Nat.mul(CR.rate(st), 4n)
      +pace : Nat = Nat.max(64n, Nat.min(32767n, Nat.add(consume, boost)))
      IO.pure(String, "{\"ok\":true,\"pace\":" ++ Nat.show(pace) ++ ",\"integral\":" ++ Nat.show(cruise_integ(st)) ++ "}")

def cruise_fields(fields: List<&2, String>) -> IO(String):
  match fields:
    case b <> t <> c <> ig <> _:
      +buf_ms : Nat = nat_of(b)
      +tgt_ms : Nat = nat_of(t)
      +consume : Nat = nat_of(c)
      +integ : Nat = nat_of(ig)
      +full : Bool = Bool.or(Nat.is_lt(consume, 32n), Nat.is_lt(buf_ms, 350n))
      cruise_compute(buf_ms, tgt_ms, consume, integ, full)
    case _:
      IO.pure(String, err_json("cruise.step fields"))

def h_cruise_step(+cmd: String) -> IO(String):
  cruise_fields(String.split(String.drop(cmd, 12n), '\t'))

# ---------------------------------------------------------------- url.check (core/metadata.bend)

def is_loopback_host(+h: String) -> Bool:
  +lo : String = String.to_lower(h)
  Bool.or(String.eq(lo, "localhost"),
    Bool.or(String.starts_with(lo, "127."),
      Bool.or(String.eq(lo, "::1"), String.eq(lo, "[::1]"))))

def is_any_addr(+h: String) -> Bool:
  Bool.or(String.eq(h, "0.0.0.0"), Bool.or(String.eq(h, "::"), String.eq(h, "[::]")))

def is_priv_v6(+h: String) -> Bool:
  +lo : String = String.to_lower(h)
  Bool.or(String.starts_with(lo, "fe80:"),
    Bool.or(String.starts_with(lo, "fc"), String.starts_with(lo, "fd")))

def url_reject(reason: String) -> IO(String):
  IO.pure(String, "{\"ok\":true,\"allowed\":false,\"reason\":" ++ U.json_str(reason) ++ "}")

def url_check_priv(deny_priv: Bool) -> IO(String):
  match deny_priv:
    case True{}:
      url_reject("Private network addresses are not allowed for this request")
    case False{}:
      IO.pure(String, "{\"ok\":true,\"allowed\":true}")

def url_check_any(any_a: Bool, deny_priv: Bool) -> IO(String):
  match any_a:
    case True{}:
      url_reject("Invalid destination address")
    case False{}:
      url_check_priv(deny_priv)

def url_check_loop(deny_loop: Bool, any_a: Bool, deny_priv: Bool) -> IO(String):
  match deny_loop:
    case True{}:
      url_reject("Loopback addresses are not allowed for this request")
    case False{}:
      url_check_any(any_a, deny_priv)

def url_check_policy(valid: Bool, deny_loop: Bool, any_a: Bool, deny_priv: Bool) -> IO(String):
  match valid:
    case False{}:
      url_reject("Only http(s) URLs with a valid host are allowed")
    case True{}:
      url_check_loop(deny_loop, any_a, deny_priv)

def url_check_parsed(u: MD.Url, +rip: String, allow_lan: Bool, allow_loop: Bool) -> IO(String):
  match u:
    case MD.U{+scheme, +host, _}:
      +s_lo : String = String.to_lower(scheme)
      +scheme_ok : Bool = Bool.or(String.eq(s_lo, "http"), String.eq(s_lo, "https"))
      +host_ok : Bool = Bool.not(String.is_empty(host))
      +loop : Bool = Bool.or(is_loopback_host(host), is_loopback_host(rip))
      +any_a : Bool = Bool.or(is_any_addr(host), is_any_addr(rip))
      +priv : Bool = Bool.or(MD.private_ip(host), Bool.or(MD.private_ip(rip), Bool.or(is_priv_v6(host), is_priv_v6(rip))))
      url_check_policy(
        Bool.and(scheme_ok, host_ok),
        Bool.and(loop, Bool.not(allow_loop)),
        any_a,
        Bool.and(priv, Bool.not(allow_lan)))

def url_check_fields(fields: List<&2, String>) -> IO(String):
  match fields:
    case url <> rip <> alan <> aloop <> _:
      url_check_parsed(MD.parse_url(url), rip, String.eq(alan, "1"), String.eq(aloop, "1"))
    case _:
      IO.pure(String, err_json("url.check fields"))

def h_url_check(+cmd: String) -> IO(String):
  url_check_fields(String.split(String.drop(cmd, 10n), '\t'))

# ---------------------------------------------------------------- subs.pick (core/subs.bend)

def short_lang(+lang: String) -> String:
  match lang:
    case "eng": "en"
    case "deu": "de"
    case "ger": "de"
    case "fra": "fr"
    case "fre": "fr"
    case "spa": "es"
    case "ita": "it"
    case "por": "pt"
    case "rus": "ru"
    case "jpn": "ja"
    case "kor": "ko"
    case "zho": "zh"
    case "chi": "zh"
    case "ara": "ar"
    case "nld": "nl"
    case "dut": "nl"
    case "pol": "pl"
    case "swe": "sv"
    case "tur": "tr"
    case "ukr": "uk"
    case "ces": "cs"
    case "cze": "cs"
    case "dan": "da"
    case "fin": "fi"
    case "ell": "el"
    case "gre": "el"
    case "heb": "he"
    case "hin": "hi"
    case "hun": "hu"
    case "nor": "no"
    case "ron": "ro"
    case "rum": "ro"
    case "tha": "th"
    case "vie": "vi"
    case _: lang

def sub_tag(+name: String, +lang: String, +short: String) -> String:
  +lo : String = String.to_lower(name)
  +dot_l : String = "." ++ lang ++ "."
  +dot_s : String = "." ++ short ++ "."
  Bool.pick(String, String.contains(lo, dot_l), lang,
    Bool.pick(String, String.contains(lo, dot_s), short,
      Bool.pick(String, String.contains(lo, lang), lang ++ "_sub", "")))

def tag_subs(names: List<&2, String>, +lang: String, +short: String, +acc: List<&2, SU.Sub>) -> List<&2, SU.Sub>:
  match names:
    case Nil{}:
      List.reverse(&2, SU.Sub, acc)
    case +n <> t:
      tag_subs(t, lang, short, SU.S{n, sub_tag(n, lang, short)} <> acc)

def picked_sub_json(m: Maybe<&2, SU.Sub>, +prefs: List<&2, String>) -> String:
  match m:
    case None{}:
      "{\"ok\":true,\"name\":\"\"}"
    case Some{SU.S{name, lang}}:
      Bool.pick(String, Nat.is_lt(SU.rank(lang, prefs), 1000n),
        "{\"ok\":true,\"name\":" ++ U.json_str(name) ++ "}",
        "{\"ok\":true,\"name\":\"\"}")

def subs_pick_go(+lang: String, names: List<&2, String>) -> IO(String):
  +lo : String = String.trim(String.to_lower(lang))
  +short : String = short_lang(lo)
  +prefs : List<&2, String> = [lo, short, lo ++ "_sub"]
  +tagged : List<&2, SU.Sub> = tag_subs(names, lo, short, Nil{})
  IO.pure(String, Bool.pick(String, String.is_empty(lo), "{\"ok\":true,\"name\":\"\"}", picked_sub_json(SU.best(tagged, prefs), prefs)))

def subs_pick_fields(fields: List<&2, String>) -> IO(String):
  match fields:
    case lang <> names:
      subs_pick_go(lang, names)
    case _:
      IO.pure(String, err_json("subs.pick fields"))

def h_subs_pick(+cmd: String) -> IO(String):
  subs_pick_fields(String.split(String.drop(cmd, 10n), '\t'))

# ---------------------------------------------------------------- queue.end (core/queue.bend)

def queue_end_eval(+mode: String, at_last: Bool) -> String:
  Bool.pick(String, String.eq(mode, "return"), "return",
    Bool.pick(String, String.eq(mode, "idle"), "idle",
      Q.end_action(Q.empty(), mode, at_last)))

def queue_end_fields(fields: List<&2, String>) -> IO(String):
  match fields:
    case mode <> last <> _:
      IO.pure(String, "{\"ok\":true,\"action\":" ++ U.json_str(queue_end_eval(mode, String.eq(last, "1"))) ++ "}")
    case _:
      IO.pure(String, err_json("queue.end fields"))

def h_queue_end(+cmd: String) -> IO(String):
  queue_end_fields(String.split(String.drop(cmd, 10n), '\t'))

# ---------------------------------------------------------------- display.name (core/display.bend)

def h_display_name(+cmd: String) -> IO(String):
  +raw : String = S.dec(String.drop(cmd, 13n))
  +name : String = DN.media_name(raw)
  +episode : String = DN.episode_tag(name)
  IO.pure(String,
    "{\"ok\":true,\"name\":" ++ U.json_str(name)
    ++ ",\"episode\":" ++ U.json_str(episode) ++ "}")

# ---------------------------------------------------------------- browse.order (core/browse.bend)

def browse_rows(xs: List<&2, String>, +acc: List<&2, Br.Entry>) -> List<&2, Br.Entry>:
  match xs:
    case name <> kind <> size <> mtime <> dir <> rest:
      +d : Bool = String.eq(dir, "1")
      browse_rows(rest, Br.E{name, d, nat_of(size), kind, nat_of(mtime)} <> acc)
    case _:
      List.reverse(&2, Br.Entry, acc)

def entry_name(e: Br.Entry) -> String:
  match e:
    case Br.E{name, _, _, _, _}:
      name

def names_text(xs: List<&2, Br.Entry>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      entry_name(h)
    case h <> t:
      entry_name(h) ++ "\t" ++ names_text(t)

def browse_order_fields(fields: List<&2, String>) -> IO(String):
  match fields:
    case mode <> query <> rows:
      +es : List<&2, Br.Entry> = Br.sort_entries(Br.filter(browse_rows(rows, Nil{}), query), mode)
      IO.pure(String, "{\"ok\":true,\"names\":" ++ U.json_str(names_text(es)) ++ "}")
    case _:
      IO.pure(String, err_json("browse.order fields"))

def h_browse_order(+cmd: String) -> IO(String):
  browse_order_fields(String.split(String.drop(cmd, 13n), '\t'))

# ---------------------------------------------------------------- thumb.names (core/thumbs.bend)

def thumb_names_fields(fields: List<&2, String>) -> IO(String):
  match fields:
    case +uri <> +title <> _:
      +primary : String = TH.primary_name(uri, title)
      +alias : String = TH.alias_name(uri, title)
      IO.pure(String,
        "{\"ok\":true,\"primary\":" ++ U.json_str(primary)
        ++ ",\"alias\":" ++ U.json_str(alias) ++ "}")
    case _:
      IO.pure(String, err_json("thumb.names fields"))

def h_thumb_names(+cmd: String) -> IO(String):
  thumb_names_fields(String.split(String.drop(cmd, 12n), '\t'))

# ---------------------------------------------------------------- telemetry.push (core/telemetry.bend)

def telemetry_path(data: String) -> String:
  String.append(String.append(data, "/"), "telemetry.ring")

def telemetry_fields(+data: String, fields: List<&2, String>) -> IO(String):
  match fields:
    case bw <> lat <> cache <> buff <> _:
      do IO<String>:
        ring0 : String <- S.read_file(telemetry_path(data))
        +ring1 : List<&2, T.Samp> = T.push_sample(T.parse_ring(ring0),
          T.sample(nat_of(bw), nat_of(lat), nat_of(cache), nat_of(buff)))
        z : Unit <- S.write_file(telemetry_path(data), T.ring_text(ring1))
        IO.pure(String, "{\"ok\":true,\"samples\":" ++ T.samps_json(ring1) ++ "}")
    case _:
      IO.pure(String, err_json("telemetry.push fields"))

def h_telemetry_push(+data: String, +cmd: String) -> IO(String):
  telemetry_fields(data, String.split(String.drop(cmd, 15n), '\t'))

def h_telemetry_read(+data: String) -> IO(String):
  do IO<String>:
    ring : String <- S.read_file(telemetry_path(data))
    IO.pure(String, "{\"ok\":true,\"samples\":" ++ T.samps_json(T.parse_ring(ring)) ++ "}")

def h_telemetry_clear(+data: String) -> IO(String):
  do IO<String>:
    z : Unit <- S.write_file(telemetry_path(data), "")
    IO.pure(String, ok_json())

# ---------------------------------------------------------------- viz.pulse (core/viz.bend)

def h_viz_pulse(+cmd: String) -> IO(String):
  +tick : Nat = nat_of(String.drop(cmd, 10n))
  IO.pure(String, "{\"ok\":true,\"level\":" ++ Nat.show(V.level255(tick)) ++ "}")

# ---------------------------------------------------------------- backup (core/backup.bend)

def put_sanitized_shares(+xs: List<&2, S.Share>, db: DB.Db) -> DB.Db:
  match xs:
    case Nil{}:
      db
    case +s <> t:
      match s:
        case S.S{+id, _, _, _, _, _, _, _, _, _}:
          put_sanitized_shares(t, DB.put(db, "shares", id, S.share_json(s)))

def h_backup_export(+data: String) -> IO(String):
  do IO<String>:
    db0 : DB.Db <- S.open_store(data)
    xs : List<&2, S.Share> <- S.load_shares(data)
    +clean : DB.Db = put_sanitized_shares(xs, DB.clear(db0, "shares"))
    IO.pure(String, "{\"ok\":true,\"records\":" ++ BK.export(clean) ++ "}")

def h_backup_import(data: String, +cmd: String) -> IO(String):
  do IO<String>:
    +payload : String = S.dec(String.drop(cmd, 14n))
    db0 : DB.Db <- S.open_store(data)
    +db1 : DB.Db = BK.import_json(db0, payload)
    z : Unit <- DB.save(db1)
    IO.pure(String, ok_json())

def route7(+data: String, +cmd: String, tp: Bool, tr: Bool, tc: Bool, vp: Bool) -> IO(String):
  match tp:
    case True{}:
      h_telemetry_push(data, cmd)
    case False{}:
      match tr:
        case True{}:
          h_telemetry_read(data)
        case False{}:
          match tc:
            case True{}:
              h_telemetry_clear(data)
            case False{}:
              match vp:
                case True{}:
                  h_viz_pulse(cmd)
                case False{}:
                  IO.pure(String, err_json("unknown command"))

def route6(data: String, +cmd: String, lp: Bool, cs: Bool, uc: Bool, sp: Bool, qe: Bool, be: Bool, bi: Bool, dn: Bool, bo: Bool, tn: Bool, tp: Bool, tr: Bool, tc: Bool, vp: Bool) -> IO(String):
  match lp:
    case True{}:
      h_lrc_parse(cmd)
    case False{}:
      match cs:
        case True{}:
          h_cruise_step(cmd)
        case False{}:
          match uc:
            case True{}:
              h_url_check(cmd)
            case False{}:
              match sp:
                case True{}:
                  h_subs_pick(cmd)
                case False{}:
                  match qe:
                    case True{}:
                      h_queue_end(cmd)
                    case False{}:
                      match be:
                        case True{}:
                          h_backup_export(data)
                        case False{}:
                          match bi:
                            case True{}:
                              h_backup_import(data, cmd)
                            case False{}:
                              match dn:
                                case True{}:
                                  h_display_name(cmd)
                                case False{}:
                                  match bo:
                                    case True{}:
                                      h_browse_order(cmd)
                                    case False{}:
                                      match tn:
                                        case True{}:
                                          h_thumb_names(cmd)
                                        case False{}:
                                          route7(data, cmd, tp, tr, tc, vp)

def route5(data: String, +cmd: String, cget: Bool, cset: Bool) -> IO(String):
  match cget:
    case True{}:
      config_get(data)
    case False{}:
      match cset:
        case True{}:
          config_set(data, cmd)
        case False{}:
          route6(data, cmd,
            String.starts_with(cmd, "lrc.parse\t"),
            String.starts_with(cmd, "cruise.step\t"),
            String.starts_with(cmd, "url.check\t"),
            String.starts_with(cmd, "subs.pick\t"),
            String.starts_with(cmd, "queue.end\t"),
            String.eq(cmd, "backup.export"),
            String.starts_with(cmd, "backup.import\t"),
            String.starts_with(cmd, "display.name\t"),
            String.starts_with(cmd, "browse.order\t"),
            String.starts_with(cmd, "thumb.names\t"),
            String.starts_with(cmd, "telemetry.push\t"),
            String.eq(cmd, "telemetry.read"),
            String.eq(cmd, "telemetry.clear"),
            String.starts_with(cmd, "viz.pulse\t"))

def route4(data: String, +cmd: String, sadd: Bool, sdel: Bool, padd: Bool, prem: Bool, pmove: Bool, pclear: Bool) -> IO(String):
  match sadd:
    case True{}:
      share_add(data, cmd)
    case False{}:
      match sdel:
        case True{}:
          share_delete(data, cmd)
        case False{}:
          match padd:
            case True{}:
              playlist_add(data, cmd)
            case False{}:
              match prem:
                case True{}:
                  playlist_remove(data, cmd)
                case False{}:
                  match pmove:
                    case True{}:
                      playlist_move(data, cmd)
                    case False{}:
                      match pclear:
                        case True{}:
                          playlist_clear(data)
                        case False{}:
                          route5(data, cmd,
                            String.eq(cmd, "config.get"),
                            String.starts_with(cmd, "config.set\t"))

def route2(data: String, +cmd: String, hput: Bool, hdel: Bool, hclear: Bool) -> IO(String):
  match hput:
    case True{}:
      history_put(data, cmd)
    case False{}:
      match hdel:
        case True{}:
          history_delete(data, cmd)
        case False{}:
          match hclear:
            case True{}:
              do IO<String>:
                S.clear_hist(data)
                IO.pure(String, ok_json())
            case False{}:
              route4(data, cmd,
                String.starts_with(cmd, "shares.add\t"),
                String.starts_with(cmd, "shares.delete\t"),
                String.starts_with(cmd, "playlist.add\t"),
                String.starts_with(cmd, "playlist.remove\t"),
                String.starts_with(cmd, "playlist.move\t"),
                String.eq(cmd, "playlist.clear"))

def route1(data: String, +cmd: String, ping: Bool, hlist: Bool, slist: Bool, plist: Bool) -> IO(String):
  match ping:
    case True{}:
      IO.pure(String, "{\"ok\":true,\"name\":\"bplay-engine\",\"version\":\"0.3.0\",\"proto\":2}")
    case False{}:
      match hlist:
        case True{}:
          history_list(data)
        case False{}:
          match slist:
            case True{}:
              shares_list(data)
            case False{}:
              match plist:
                case True{}:
                  playlist_list(data)
                case False{}:
                  route2(data, cmd,
                    String.starts_with(cmd, "history.put\t"),
                    String.starts_with(cmd, "history.delete\t"),
                    String.eq(cmd, "history.clear"))

def handle(data: String, +cmd: String) -> IO(String):
  route1(data, cmd,
    String.eq(cmd, "ping"),
    String.starts_with(cmd, "history.list"),
    String.starts_with(cmd, "shares.list"),
    String.starts_with(cmd, "playlist.list"))
