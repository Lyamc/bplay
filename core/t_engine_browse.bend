# Runtime test for core/engine_browse.bend without a network share.
import Base
import ./engine_browse.bend as B

def main() -> IO(Unit):
  do IO<Unit>:
    a : String <- B.handle("_tmp", "browse\tfile:///media/movie.mkv")
    IO.print("file=" ++ a)
    b : String <- B.handle("_tmp", "browse\tsmb://nosuch/a.mkv")
    IO.print("share=" ++ b)
