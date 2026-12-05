# Runtime smoke test for core/display.bend.
import Base
import ./display.bend as D

def main() -> IO(Unit):
  do IO<Unit>:
    IO.print(D.humanize("The_Show.S01E01.1080p.mkv"))
    IO.print(D.humanize("no_extension"))
    IO.print(D.title_of("smb://h/share/Movies/Some-Movie_2024.mp4"))
