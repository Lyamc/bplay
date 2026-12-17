# Runtime tests for core/library.bend (network connection coalescing & local detection).
import Base
import ./library.bend as Lib
import ./testing.bend as T

def main() -> IO(Unit):
  do IO<Unit>:
    +same : Nat = Lib.network_conn_count(["smb://s1/Movies/", "smb://s1/Anime/", "smb://s1/Docs/"])
    +mixed : Nat = Lib.network_conn_count([
      "smb://s1/Movies/",
      "content://com.android.externalstorage.documents/tree/primary%3AMovies",
      "smb://s1/Shows/",
      "ftp://f1/Music/",
      "smb://s1/Docs/",
    ])
    +loc : Nat = Lib.local_folder_count([
      "smb://s1/Movies/",
      "content://com.android.externalstorage.documents/tree/primary%3AMovies",
      "file:///sdcard/Music",
    ])
    z1 : Unit <- T.eq("same", Nat.show(same), "1")
    z2 : Unit <- T.eq("mixed", Nat.show(mixed), "2")
    z3 : Unit <- T.eq("loc", Nat.show(loc), "2")
    IO.pure(Unit, Unit{})
