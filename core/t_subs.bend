# Runtime test for core/subs.bend.
import Base
import ./subs.bend as S

def show(m: Maybe<&2, S.Sub>) -> String:
  match m:
    case Some{S.S{name, lang}}:
      name ++ " [" ++ lang ++ "]"
    case None{}:
      "<none>"

def subs() -> List<&2, S.Sub>:
  [S.S{"movie.de.srt", "de"}, S.S{"movie.en.forced.srt", "en"}, S.S{"movie.eng.srt", "eng"}]

def prefs() -> List<&2, String>:
  ["eng", "en", "de"]

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print("best=" ++ show(S.best(subs(), prefs())))
    IO.print("sibling en=" ++ Bool.pick(String, S.sibling("movie.en.srt", "movie.mkv"), "yes", "no"))
    IO.print("sibling other=" ++ Bool.pick(String, S.sibling("other.en.srt", "movie.mkv"), "yes", "no"))
