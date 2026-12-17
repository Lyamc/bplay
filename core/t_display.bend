# Runtime test for core/display.bend.
import Base
import ./display.bend as D
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    z1 : Unit <- T.eq("humanize", D.humanize("The_Show.S01E01.1080p.mkv"), "The Show S01E01 1080p")
    z2 : Unit <- T.eq("no ext", D.humanize("no_extension"), "no extension")
    z3 : Unit <- T.eq("title", D.title_of("smb://h/share/Movies/Some-Movie_2024.mp4"), "Some Movie 2024")
    z4 : Unit <- T.eq("name", D.media_name("smb://h/share/My%20Show.mkv"), "My Show.mkv")
    z5 : Unit <- T.eq("name url", D.media_name("/tmp/player?uri=smb%3A%2F%2Fh%2Fshare%2FCaf%C3%A9.mkv"), "Café.mkv")
    z6 : Unit <- T.eq("name twice", D.media_name("smb://h/share/a%2520b.mkv"), "a b.mkv")
    z7 : Unit <- T.eq("percent", D.percent_decode("Season%201%20-%20Caf%C3%A9"), "Season 1 - Café")
    z8 : Unit <- T.eq("episode", D.episode_tag("The_Show.S01E02.1080p.mkv"), "S01E02")
    z9 : Unit <- T.eq("episode lower", D.episode_tag("show s2e10"), "S2E10")
    z10 : Unit <- T.eq("episode none", D.episode_tag("movie.2024.mkv"), "")
    IO.pure(Unit, Unit{})
