# One-time, idempotent import of the legacy TSV files into `bplay.wal`.
# Runs before the HTTP server starts; the marker in the settings table makes it
# a no-op on later launches. The old files are left in place, so the data remains
# recoverable even after the WAL takes over.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ./store.bend as S

def legacy(data: String, name: String) -> String:
  U.join_path(data, name)

def import_shares(+data: String) -> IO(Unit):
  do IO<Unit>:
    text : String <- S.read_file(legacy(data, "shares.tsv"))
    xs : List<&2, S.Share> = S.parse_share_lines(String.split(text, '\n'))
    S.save_shares(data, xs)

def import_hist(+data: String) -> IO(Unit):
  do IO<Unit>:
    text : String <- S.read_file(legacy(data, "history.tsv"))
    xs : List<&2, S.Hist> = S.parse_hist_lines(String.split(text, '\n'))
    S.save_hist(data, xs)

def import_playlist(+data: String) -> IO(Unit):
  do IO<Unit>:
    text : String <- S.read_file(legacy(data, "playlist.tsv"))
    xs : List<&2, S.Track> = S.parse_track_lines(String.split(text, '\n'))
    S.save_playlist(data, xs)

def mark(data: String) -> IO(Unit):
  S.cfg_set(data, "db_migrated", "1")

def migrate_done(done: String, +data: String, empty: Bool) -> IO(Unit):
  match empty:
    case True{}:
      do IO<Unit>:
        z0 : Unit <- import_shares(data)
        z1 : Unit <- import_hist(data)
        z2 : Unit <- import_playlist(data)
        z3 : Unit <- mark(data)
        IO.print("migrated legacy TSV data into bplay.wal")
    case False{}:
      IO.pure(Unit, Unit{})

def migrate(+data: String) -> IO(Unit):
  do IO<Unit>:
    done : String <- S.cfg_get_db(data, "db_migrated")
    done2 : String <- S.cfg_get_db(data, "db_migrated")
    migrate_done(done, data, String.is_empty(done2))
