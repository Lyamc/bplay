# Unit tests for arbitrary Unicode, emoji, special-character, and missing/wrong
# extension filenames across UTF-16LE (SMB2 wire), URI encoding/decoding,
# safe_join, entry creation, and display names.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ./display.bend as D
import ./testing.bend as T

def chks(name: String, +got: String, +want: String) -> IO(Unit):
  T.eq(name, got, want)

def uri_path(u: N.Uri) -> String:
  match u:
    case N.U{_, _, path}:
      path

def entry_uri(e: N.Entry) -> String:
  match e:
    case N.E{_, uri, _, _, _, _, _}:
      uri

def roundtrip_name(+label: String, +name: String) -> IO(Unit):
  do IO<Unit>:
    chks(label ++ " utf16", U.decode_utf16le(U.utf16le(name)), name)
    +e : N.Entry = N.mk_entry_at(name, False{}, 100, 0, "smb://s1/Test", 0)
    +parsed : String = uri_path(N.parse_uri(entry_uri(e)))
    +joined : String = U.safe_join("", parsed)
    chks(label ++ " uri+join", joined, "Test/" ++ name)

def main() -> IO(Unit):
  do IO<Unit>:
    roundtrip_name("chinese", "测试视频 漂流武士 第一集.mkv")
    roundtrip_name("japanese", "ドリフターズ 第01話 テスト動画.mkv")
    roundtrip_name("korean", "드리프터즈 테스트 01화.mkv")
    roundtrip_name("emoji", "🎬🔥🇯🇵 Drifters 🚀✨.mkv")
    roundtrip_name("noext-jp-emoji", "無拡張子テスト 🎥")
    roundtrip_name("noext-ascii", "Drifters (2016) - S01E01 Fight Song")
    roundtrip_name("dquote", "Drifters (2016) - S01E01 - \"Fight Song\".mkv")
    roundtrip_name("squote", "Drifters (2016) - S01E01 - 'Fight Song'.mkv")
    roundtrip_name("fullwidth-q", "Drifters (2016) - S01E01 ＂Fight Song＂.mkv")
    roundtrip_name("special-uri", "100% #1 ?a=b&c=d + [test] (v2) ; $50.mkv")
    roundtrip_name("spaces", "  spaced name  .mkv")
    roundtrip_name("wrong-jpg", "wrong_ext_image.jpg")
    roundtrip_name("wrong-txt", "wrong_ext_text.txt")
    roundtrip_name("wrong-mp3", "wrong_ext_audio.mp3")
    roundtrip_name("dots", "dot.in.middle.but.not.ext")
    roundtrip_name("trailing-dot", "trailing_dot.")
    chks("ext dotless mkv", N.ext_of("mkv"), "")
    chks("ext noext", N.ext_of("Drifters (2016) - S01E01 Fight Song"), "")
    chks("ext trailing dot", N.ext_of("trailing_dot."), "")
    chks("ext mp4", N.ext_of("Drifters.mp4"), "mp4")
    z1 : Unit <- T.contains("reject dotdot", U.safe_join("root", "a/../b"), "PATH_REJECTED__")
    z2 : Unit <- T.contains("reject spaced dotdot", U.safe_join("root", " .. "), "PATH_REJECTED__")
    z3 : Unit <- T.contains("reject backslash", U.safe_join("root", "a\\b"), "PATH_REJECTED__")
    chks("display special", D.media_name("100% #1 ?a=b&c=d + [test] (v2) ; $50.mkv"), "100% #1 ?a=b&c=d + [test] (v2) ; $50.mkv")
    chks("display emoji", D.media_name("🎬🔥🇯🇵 Drifters 🚀✨.mkv"), "🎬🔥🇯🇵 Drifters 🚀✨.mkv")
    chks("media_base unicode", N.media_base("smb://s1/Test/" ++ U.url_encode_seg("测试视频.mkv")), "测试视频")
