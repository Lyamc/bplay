# Runtime test for core/subs.bend.
import Base
import ./subs.bend as S
import ./testing.bend as T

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
    z1 : Unit <- T.eq("best", show(S.best(subs(), prefs())), "movie.eng.srt [eng]")
    z2 : Unit <- T.true("sibling en", S.sibling("movie.en.srt", "movie.mkv"))
    z3 : Unit <- T.true("sibling other", Bool.not(S.sibling("other.en.srt", "movie.mkv")))
    IO.pure(Unit, Unit{})
