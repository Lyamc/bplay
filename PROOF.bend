# bplay proofs. Each def proves the law of the same name in LAWS.bend.
# MECHANICAL ONLY: no `@unsafe`, no foreign imports, no appeals to the runtime.

import Base
import ./core/domain.bend as D
import ./LAWS.bend as Laws

# len_append: induction on xs. Nil is the defining equation of Nat.add; the
# cons case rewrites the IH under the leading successor.
def Laws.len_append(xs, ys):
  match xs:
    case Nil{}:
      {==}
    case h <> t:
      %Laws.len_append(t, ys) : {1n+List.length(&2, Nat, List.append(&2, Nat, t, ys)) == 1n+_ : Nat}
      {==}

# keys_length: induction on the table; the head row contributes one key and
# one row in both cases.
def keys_length_at(xs: List<&2, D.KV>) -> {List.length(&2, Nat, D.keys(xs)) == D.rows(xs) : Nat}:
  match xs:
    case Nil{}:
      {==}
    case h <> t:
      match h:
        case D.KV{hk, hv}:
          %keys_length_at(t) : {1n+List.length(&2, Nat, D.keys(t)) == 1n+_ : Nat}
          {==}

def Laws.keys_length(xs):
  keys_length_at(xs)

# offset_roundtrip: every Offset is built from its own halves.
def Laws.offset_roundtrip(o):
  match o:
    case D.O{lo, hi}:
      {==}

# Ground URI laws: both sides compute to the same literal.
def Laws.kind_mkv():
  {==}

def Laws.kind_subtitle():
  {==}

def Laws.safe_join_rejects_parent():
  {==}

def Laws.parent_of():
  {==}

def Laws.humanize_name():
  {==}

def Laws.media_name_decode():
  {==}

def Laws.media_name_utf8():
  {==}

def Laws.episode_tag():
  {==}

def Laws.lrc_first():
  {==}

def Laws.queue_loop():
  {==}

def Laws.subs_rank():
  {==}

def Laws.cruise_monotone():
  {==}

def Laws.engine_toggle():
  {==}

def Laws.metadata_ssrf():
  {==}

def Laws.metadata_public():
  {==}

def Laws.telemetry_clamp():
  {==}

def Laws.telemetry_ring_text():
  {==}

def Laws.browse_dirs_first():
  {==}

def Laws.browse_size_desc():
  {==}

def Laws.thumb_hash():
  {==}

def Laws.thumb_fit():
  {==}

def Laws.viz_level_low():
  {==}

def Laws.viz_level_high():
  {==}

def Laws.viz_bar():
  {==}

def Laws.setting_put_lookup():
  {==}

def Laws.setting_update_keeps():
  {==}


def Laws.library_same_share_one_conn():
  {==}

def Laws.library_local_no_net_conn():
  {==}

def Laws.library_mixed_shares_count():
  {==}
