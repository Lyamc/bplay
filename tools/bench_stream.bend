# Headless stream benchmark driver.
#
#   bend tools/bench_stream.bend <url> [frames]
#
# Runs a desktop mpv with the BPlay protocols available (link the native effects
# into that mpv or use the desktop runner), asks it to decode N frames with no
# audio/video output, and reports wall-clock elapsed time plus the final
# `cache-speed` / `time-pos` status line. Run it once per media class and record
# the numbers in docs/BENCHMARKS.md. The same command works against a local
# `bpfd://` file, `bpsmb://<token>`, `bpftp://<token>` or `bpdav://<token>`.

import Base

def usage() -> IO(Unit):
  IO.print("usage: bend tools/bench_stream.bend <url> [frames]")

def keep_line(acc: String, h: String, is_bench: Bool) -> String:
  match is_bench:
    case True{}:
      h
    case False{}:
      acc

def last_bench_go(lines: List<&2, String>, acc: String) -> String:
  match lines:
    case Nil{}:
      acc
    case +h <> t:
      last_bench_go(t, keep_line(acc, h, String.starts_with(h, "bench")))

def last_bench_line(lines: List<&2, String>) -> String:
  last_bench_go(lines, "")

def choose(a: String, b: String, pick_a: Bool) -> String:
  match pick_a:
    case True{}:
      a
    case False{}:
      b

def summarize(+elapsed_ms: Nat, +frames: Nat, out: String, err: String) -> IO(Unit):
  do IO<Unit>:
    line : String = last_bench_line(String.lines(err))
    IO.print("stdout_lines=" ++ Nat.show(List.length(&2, String, String.lines(out))))
    IO.print("elapsed_ms=" ++ Nat.show(elapsed_ms))
    IO.print("frames=" ++ Nat.show(frames))
    IO.print("fps_x1000=" ++ Nat.show(Nat.div(Nat.mul(frames, 1000n), Nat.add(elapsed_ms, 1n))))
    IO.print("status=" ++ line)

def run_finish(elapsed_ms: Nat, frames: Nat, r: Result<&1, &1, U32 & String, U32 & (String & String)>) -> IO(Unit):
  match r:
    case Done{payload}:
      (code, streams) = payload
      (out, err) = streams
      do IO<Unit>:
        IO.print("exit=" ++ Nat.show(U32.to_nat(code)))
        summarize(elapsed_ms, frames, out, err)
    case Fail{e}:
      (code, msg) = e
      do IO<Unit>:
        IO.print("mpv failed: " ++ U32.show(code) ++ " " ++ msg)
        IO.print("Build/link mpv with core/effs and put it on PATH.")

def run(url: String, +frames: Nat) -> IO(Unit):
  do IO<Unit>:
    args : List<String> = [
      "--no-config", "--no-video", "--no-audio", "--vo=null", "--ao=null",
      "--frames=" ++ Nat.show(frames),
      "--term-status-msg=bench ${cache-speed} ${time-pos}",
      url
    ]
    t0 : Nat <- IO.now()
    r : Result<&1, &1, U32 & String, U32 & (String & String)> <- Process.run("mpv", args, "", 1048576, 300000)
    t1 : Nat <- IO.now()
    run_finish(Nat.sub(t1, t0), frames, r)

def frames_parse(m: Maybe<&2, Nat>) -> Nat:
  match m:
    case Some{n}:
      n
    case None{}:
      300n

def frames_of(more: List<&1, String>) -> Nat:
  match more:
    case Nil{}:
      300n
    case f <> _:
      frames_parse(Nat.read(f))

def main_rest(rest: List<&1, String>) -> IO(Unit):
  match rest:
    case Nil{}:
      usage()
    case url <> more:
      run(url, frames_of(more))

def main_args(args: List<&1, String>) -> IO(Unit):
  match args:
    case Nil{}:
      usage()
    case _ <> rest:
      main_rest(rest)

def main() -> IO(Unit):
  do IO<Unit>:
    args : List<String> <- IO.args()
    main_args(args)
