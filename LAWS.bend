# bplay architectural laws. The human states them; PROOF.bend must prove each
# one with a def of the same name. Keep every law meaningful and every proof
# free of `@unsafe`/foreign code so `bend PROOF.bend --verdict` accepts it.

import Base
import ./core/domain.bend as D
import ./core/uri.bend as Uri
import ./core/display.bend as Disp
import ./core/lrc.bend as Lrc
import ./core/queue.bend as Q
import ./core/subs.bend as Subs
import ./core/cruise.bend as Cruise
import ./core/engine.bend as Engine
import ./core/metadata.bend as Meta
import ./core/thumbs.bend as Thumbs
import ./core/viz.bend as Viz
import ./core/browse.bend as Br
import ./core/telemetry.bend as Tele
import ./core/library.bend as Lib

# LIST: appending a list multiplies no rows, and list length is additive.
# This is the workhorse behind ordered queue/playlist/backup serialisation.
law len_append:
  for xs : List<&2, Nat>
  for ys : List<&2, Nat>
  {List.length(&2, Nat, List.append(&2, Nat, xs, ys)) == Nat.add(List.length(&2, Nat, xs), List.length(&2, Nat, ys)) : Nat}

# STORAGE: the key projection preserves the row count. A table exported as a
# key list therefore has exactly one entry per durable row; dedupe/merge code
# can rely on it.
law keys_length:
  for xs : List<&2, D.KV>
  {List.length(&2, Nat, D.keys(xs)) == D.rows(xs) : Nat}

# 64-BIT: an offset expressed as (lo, hi) U32 halves roundtrips through its
# representation. This is the shape behind `cap_win`, FTP/WebDAV REST and
# Content-Range support past the 4 GiB boundary.
law offset_roundtrip:
  for o : D.Offset
  {D.offset_of(D.offset_lo(o), D.offset_hi(o)) == o : D.Offset}

# URI: media classification is case-insensitive and covers the common kinds.
law kind_mkv:
  {Uri.kind_of("Movie.MKV", False{}) == Uri.KVideo{} : Uri.FileKind}

law kind_subtitle:
  {Uri.kind_of("show.en.ass", False{}) == Uri.KSubtitle{} : Uri.FileKind}

# URI: `..` is rejected by safe_join (traversal cannot escape the root).
law safe_join_rejects_parent:
  {Uri.safe_join("smb://h/share", "a/../etc") == None{} : Maybe<&2, String>}

# URI: parent drops exactly the final segment.
law parent_of:
  {Uri.parent("smb://h/share/a/b.mkv") == "smb://h/share/a" : String}

# DISPLAY: separators become spaces and the container extension is removed.
law humanize_name:
  {Disp.humanize("The_Show.S01E01.1080p.mkv") == "The Show S01E01 1080p" : String}

# DISPLAY: a percent-encoded stream URL yields the file name, UTF-8 included.
law media_name_decode:
  {Disp.media_name("smb://h/share/My%20Show.mkv") == "My Show.mkv" : String}

law media_name_utf8:
  {Disp.media_name("smb://h/share/Caf%C3%A9.mkv") == "Café.mkv" : String}

# DISPLAY: an SxxExx file name yields the canonical episode tag.
law episode_tag:
  {Disp.episode_tag("The_Show.S01E02.1080p.mkv") == "S01E02" : String}

# LRC: a hundredth-second timestamp maps to the right line.
law lrc_first:
  {Lrc.text_at(Lrc.parse("[00:01.50]first"), 1600n) == "first" : String}

# QUEUE: loop mode always repeats the current file.
law queue_loop:
  {Q.end_action(Q.empty(), "loop", True{}) == "repeat" : String}

# SUBS: a preferred language ranks before an unlisted one.
law subs_rank:
  {Nat.is_lt(Subs.rank("eng", ["eng", "de"]), Subs.rank("fr", ["eng", "de"])) == True{} : Bool}

# CRUISE: a lower buffer asks for a higher read rate.
law cruise_monotone:
  {Nat.is_gt(Cruise.rate(Cruise.step(Cruise.new(4n, 1n), 5n, 15n)),
             Cruise.rate(Cruise.step(Cruise.new(4n, 1n), 14n, 15n))) == True{} : Bool}

# ENGINE: toggle after pause resumes playback.
law engine_toggle:
  {Engine.paused(Engine.apply(Engine.apply(Engine.initial(), Engine.CPause{}), Engine.CToggle{})) == False{} : Bool}

# NETWORK: private/loopback metadata URLs are rejected, public HTTPS is allowed.
law metadata_ssrf:
  {Meta.allowed_uri("http://10.0.0.1/a") == False{} : Bool}

law metadata_public:
  {Meta.allowed_uri("https://example.com/a") == True{} : Bool}

# BROWSE: folders sort before files even when the file name sorts first.
law browse_dirs_first:
  {Br.first_name(Br.sort_entries(
     [Br.E{"a.mkv", False{}, 1n, "video", 0n},
      Br.E{"Zdir", True{}, 0n, "dir", 0n}], "name")) == "Zdir" : String}

# BROWSE: size mode is descending inside a group.
law browse_size_desc:
  {Br.first_name(Br.sort_entries(
     [Br.E{"small", False{}, 1n, "video", 0n},
      Br.E{"large", False{}, 9n, "video", 0n}], "size")) == "large" : String}

# TELEMETRY: samples are clamped to the graph's axes before they are stored.
law telemetry_clamp:
  {Tele.sample(99999n, 2000n, 400n, 200n) == Tele.S{20000n, 1000n, 300n, 100n} : Tele.Samp}

# TELEMETRY: the ring text form is stable and roundtrips.
law telemetry_ring_text:
  {Tele.ring_text([Tele.S{1200n, 40n, 15n, 60n}]) == "1200,40,15,60" : String}

# THUMBS: the history cache key is the same FNV-1a name Kotlin used.
law thumb_hash:
  {Thumbs.hash_key("smb://s1/a.mkv|A") == "81823088" : String}

# THUMBS: a 16:9 source fits a 480 box at 480x270.
law thumb_fit:
  {Thumbs.dim_w(Thumbs.fit(1920n, 1080n, 480n, 480n)) == 480n : Nat}

# VIZ: the synthetic level starts at 0.4 and peaks at 1.0.
law viz_level_low:
  {Viz.level255(0n) == 102n : Nat}

law viz_level_high:
  {Viz.level255(26n) == 255n : Nat}

# VIZ: half level fills half the bar (integer scaling).
law viz_bar:
  {Viz.bar(128n, 255n, 100n, "FF00FF") == Viz.R{50n, "FF00FF"} : Viz.Bar}

# STORAGE MODEL: writing a setting then reading it returns the value.
law setting_put_lookup:
  {D.lookup(7n, D.put(7n, 70n, [D.KV{1n, 10n}])) == 70n : Nat}

# STORAGE MODEL: updating one key leaves unrelated keys untouched.
law setting_update_keeps:
  {D.lookup(1n, D.put(2n, 99n, [D.KV{1n, 10n}])) == 10n : Nat}

# LIBRARY: multiple folders inside one network share collapse to a single connection.
law library_same_share_one_conn:
  {Lib.network_conn_count(["smb://s1/Movies/", "smb://s1/Anime/", "smb://s1/Docs/"]) == 1n : Nat}

# LIBRARY: local phone folders do not open any network connections.
law library_local_no_net_conn:
  {Lib.network_conn_count(["content://com.android.externalstorage.documents/tree/primary%3AMovies", "file:///sdcard/Music"]) == 0n : Nat}

# LIBRARY: mixed shares + local paths open one connection per distinct network share.
law library_mixed_shares_count:
  {Lib.network_conn_count(["smb://s1/Movies/", "content://tree/Phone", "smb://s1/Shows/", "ftp://f1/Music/", "smb://s1/Docs/"]) == 2n : Nat}
