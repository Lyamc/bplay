# Runtime test for core/uri.bend.
import Base
import ./uri.bend as U
import ./testing.bend as T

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
    z1 : Unit <- T.eq("mkv", show_kind(U.kind_of("Movie.MKV", False{})), "video")
    z2 : Unit <- T.eq("dir", show_kind(U.kind_of("Movies", True{})), "dir")
    z3 : Unit <- T.eq("srt", show_kind(U.kind_of("show.en.ass", False{})), "subtitle")
    z4 : Unit <- T.eq("join", show_maybe(U.safe_join("smb://h/share", "a/b/c.mkv")), "smb://h/share/a/b/c.mkv")
    z5 : Unit <- T.eq("traversal", show_maybe(U.safe_join("smb://h/share", "a/../etc")), "<none>")
    z6 : Unit <- T.eq("parent", U.parent("smb://h/share/a/b.mkv"), "smb://h/share/a")
    z7 : Unit <- T.eq("remap", U.remap("smb://s1/a/b.mkv", "s1", "s2"), "smb://s2/a/b.mkv")
    IO.pure(Unit, Unit{})
