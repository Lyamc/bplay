# Runtime smoke test for core/uri.bend.
import Base
import ./uri.bend as U

def show_kind(k: U.FileKind) -> String:
  match k:
    case U.KDir{}: "dir"
    case U.KVideo{}: "video"
    case U.KAudio{}: "audio"
    case U.KImage{}: "image"
    case U.KSubtitle{}: "subtitle"
    case U.KOther{}: "other"

def show_maybe(m: Maybe<&2, String>) -> String:
  match m:
    case Some{s}: s
    case None{}: "<none>"

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("mkv = " ++ show_kind(U.kind_of("Movie.MKV", False{})))
    IO.print("dir = " ++ show_kind(U.kind_of("Movies", True{})))
    IO.print("srt = " ++ show_kind(U.kind_of("show.en.ass", False{})))
    IO.print("join = " ++ show_maybe(U.safe_join("smb://h/share", "a/b/c.mkv")))
    IO.print("join traversal = " ++ show_maybe(U.safe_join("smb://h/share", "a/../etc")))
    IO.print("parent = " ++ U.parent("smb://h/share/a/b.mkv"))
    IO.print("remap = " ++ U.remap("smb://s1/a/b.mkv", "s1", "s2"))
