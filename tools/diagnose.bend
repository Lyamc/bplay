# Desktop diagnostic inspector (Phase 6.2).
#
#   bend tools/diagnose.bend <url> [seconds]
#
# Prints the parsed URI plan (scheme/kind/parent) and then runs a headless mpv
# for a few seconds, sampling cache-speed / demuxer-cache-duration / hwdec in
# the status line. Pair the output with Settings > Export Diagnostics (the Bend
# telemetry ring) for a full timing breakdown.
import Base
import ../core/uri.bend as U

def kind_name(k: U.FileKind) -> String:
  match k:
    case U.KDir{}: "dir"
    case U.KVideo{}: "video"
    case U.KAudio{}: "audio"
    case U.KImage{}: "image"
    case U.KSubtitle{}: "subtitle"
    case U.KOther{}: "other"

def show(m: Maybe<&2, String>) -> String:
  match m:
    case Some{s}: s
    case None{}: "<none>"

def plan(+url: String) -> IO(Unit):
  do IO<Unit>:
    IO.print("url=" ++ url)
    IO.print("scheme=" ++ String.take(url, 8n))
    IO.print("kind=" ++ kind_name(U.kind_of(url, False{})))
    IO.print("parent=" ++ U.parent(url))
    IO.print("joined=" ++ show(U.safe_join("root", "a/b/c")))

def pick_sec(m: Maybe<&2, Nat>) -> Nat:
  match m:
    case Some{n}: n
    case None{}: 5n

def seconds_of(more: List<&1, String>) -> Nat:
  match more:
    case Nil{}:
      5n
    case s <> _:
      pick_sec(Nat.read(s))

def last_go(xs: List<&2, String>, +acc: String) -> String:
  match xs:
    case Nil{}:
      acc
    case h <> t:
      last_go(t, h)

def last_line(xs: List<&2, String>) -> String:
  last_go(xs, "")

def report(r: Result<&1, &1, U32 & String, U32 & (String & String)>) -> IO(Unit):
  match r:
    case Done{payload}:
      (code, streams) = payload
      (out, err) = streams
      do IO<Unit>:
        IO.print("exit=" ++ Nat.show(U32.to_nat(code)))
        IO.print("stdout:")
        IO.print(out)
        IO.print("stderr-tail:")
        IO.print(last_line(String.lines(err)))
    case Fail{e}:
      (code, msg) = e
      do IO<Unit>:
        IO.print("mpv failed: " ++ U32.show(code) ++ " " ++ msg)
        IO.print("put a desktop mpv with the BPlay stream effects on PATH")

def run(+url: String, secs: Nat) -> IO(Unit):
  do IO<Unit>:
    plan(url)
    args : List<String> = [
      "--no-config", "--no-video", "--no-audio", "--vo=null", "--ao=null",
      "--length=" ++ Nat.show(secs),
      "--term-status-msg=diag time=${time-pos} speed=${cache-speed} cache=${demuxer-cache-duration} hw=${hwdec-current}",
      url
    ]
    t0 : Nat <- IO.now()
    r : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("mpv", args, "", 1048576, 300000)
    t1 : Nat <- IO.now()
    IO.print("elapsed_ms=" ++ Nat.show(Nat.sub(t1, t0)))
    report(r)

def main_rest(rest: List<&1, String>) -> IO(Unit):
  match rest:
    case Nil{}:
      IO.print("usage: bend tools/diagnose.bend <url> [seconds]")
    case url <> more:
      run(url, seconds_of(more))

def main_args(args: List<&1, String>) -> IO(Unit):
  match args:
    case Nil{}:
      IO.print("usage: bend tools/diagnose.bend <url> [seconds]")
    case _ <> rest:
      main_rest(rest)

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    main_args(args)
