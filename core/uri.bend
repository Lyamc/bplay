# Pure URI helpers: path joining with traversal rejection, parent computation,
# extension classification and share-ID remapping. Replaces Kotlin string
# slicing in AppViewModel and `kindForName`.
import Base

type FileKind is Data:
  KDir{}
  KVideo{}
  KAudio{}
  KImage{}
  KSubtitle{}
  KOther{}

def last(xs: List<&2, String>) -> String:
  match xs:
    case Nil{}:
      ""
    case h <> Nil{}:
      h
    case _ <> t:
      last(t)

def has_dot_step(+name: String, has: Bool) -> String:
  match has:
    case True{}:
      String.to_lower(last(String.split(name, '.')))
    case False{}:
      ""

def ext_of(+name: String) -> String:
  has_dot_step(name, String.contains(name, "."))

def elem_case(r: Bool, eq: Bool) -> Bool:
  match eq:
    case True{}:
      True{}
    case False{}:
      r

def elem(+e: String, xs: List<&2, String>) -> Bool:
  match xs:
    case Nil{}:
      False{}
    case h <> t:
      elem_case(elem(e, t), String.eq(e, h))

def one_of(+e: String, xs: List<&2, String>) -> Bool:
  elem(e, xs)

def kind_bools(video: Bool, audio: Bool, image: Bool, sub: Bool) -> FileKind:
  match video:
    case True{}:
      KVideo{}
    case False{}:
      match audio:
        case True{}:
          KAudio{}
        case False{}:
          match image:
            case True{}:
              KImage{}
            case False{}:
              match sub:
                case True{}:
                  KSubtitle{}
                case False{}:
                  KOther{}

def kind_by_ext(+e: String) -> FileKind:
  kind_bools(
    one_of(e, ["mkv", "mp4", "m4v", "avi", "mov", "webm", "ts", "m2ts", "wmv", "flv", "mpg", "mpeg", "ogv"]),
    one_of(e, ["mp3", "flac", "aac", "m4a", "ogg", "opus", "wav", "wma", "alac", "ape", "dsf"]),
    one_of(e, ["jpg", "jpeg", "png", "webp", "gif", "bmp", "avif"]),
    one_of(e, ["srt", "ass", "ssa", "vtt", "sub", "lrc"]),
  )

def kind_of(name: String, is_dir: Bool) -> FileKind:
  match is_dir:
    case True{}:
      KDir{}
    case False{}:
      kind_by_ext(ext_of(name))

# ---------------------------------------------------------------- safe join

def join_one(root: String, seg: String, empty: Bool) -> String:
  match empty:
    case True{}:
      root
    case False{}:
      String.append(String.append(root, "/"), seg)

def join_case(r: Maybe<&2, String>, up: Bool) -> Maybe<&2, String>:
  match up:
    case True{}:
      None{}
    case False{}:
      r

def join_acc(root: String, segs: List<&2, String>, acc: String) -> Maybe<&2, String>:
  match segs:
    case Nil{}:
      Some{acc}
    case +seg <> t:
      join_case(join_acc(root, t, join_one(acc, seg, String.eq(seg, ""))), String.eq(seg, ".."))

def join_go(+root: String, segs: List<&2, String>) -> Maybe<&2, String>:
  join_acc(root, segs, root)

def safe_join(root: String, rel: String) -> Maybe<&2, String>:
  join_go(root, String.split(rel, '/'))

# ---------------------------------------------------------------- parent

def init(xs: List<&2, String>) -> List<&2, String>:
  match xs:
    case Nil{}:
      Nil{}
    case _ <> Nil{}:
      Nil{}
    case h <> t:
      h <> init(t)

def parent(uri: String) -> String:
  segs : List<&2, String> = String.split(String.trim_end(uri), '/')
  String.join(init(segs), "/")

# Re-key a share URI after the share id changes (import / repair).
def remap_pick(seg: String, new_id: String, is_old: Bool) -> String:
  match is_old:
    case True{}:
      new_id
    case False{}:
      seg

def remap_go(+segs: List<&2, String>, +old_id: String, +new_id: String) -> List<&2, String>:
  match segs:
    case Nil{}:
      Nil{}
    case +h <> t:
      remap_pick(h, new_id, String.eq(h, old_id)) <> remap_go(t, old_id, new_id)

def remap(uri: String, old_id: String, new_id: String) -> String:
  String.join(remap_go(String.split(uri, '/'), old_id, new_id), "/")
