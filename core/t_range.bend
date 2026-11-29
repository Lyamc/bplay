# Drives the shipped 64-bit Range parser, resolve_range, chunk_len, and
# hold_take (session reuse ledger). Do not copy those defs here.
import Base
import ../../../networking/bnet/bnet_smb/util.bend as U
import ../../../networking/bnet/bnet_smb/net.bend as N

def bshow(b: Bool) -> String:
  Bool.pick(String, b, "true", "false")

def show_win_go(+label: String, slo: U32, shi: U32, elo: U32, ehi: U32, n: U32 & U32) -> String:
  (nlo, nhi) = n
  label ++ " start=" ++ U.u64_show(slo, shi) ++ " end=" ++ U.u64_show(elo, ehi) ++ " len=" ++ U.u64_show(nlo, nhi)

def show_win_len(+label: String, w: N.Win, n: U32 & U32) -> String:
  match w:
    case N.W{slo, shi, elo, ehi}:
      show_win_go(label, slo, shi, elo, ehi, n)

def show_win(+label: String, +w: N.Win) -> String:
  show_win_len(label, w, N.win_len(w))

def hold_show(p: N.Hold & Bool, +tag: String) -> N.Hold & String:
  (+h, r) = p
  (h, tag ++ " reuse=" ++ bshow(r) ++ " opens=" ++ U32.show(N.hold_opens(h)))

def hold_print(p: N.Hold & String) -> IO(N.Hold):
  (h, line) = p
  do IO<N.Hold>:
    IO.print(line)
    return h

def hold_done(h: N.Hold) -> Unit:
  match h:
    case N.Hold{k, n}:
      Bool.pick(Unit, Bool.or(String.is_empty(k), U32.is_eq(n, 0)), Unit{}, Unit{})

def main() -> IO(Unit):
  do IO<Unit>:
    +size_lo : U32 = 1073741824
    +size_hi : U32 = 1
    IO.print(show_win("open", N.resolve_range(N.head_rng("Range: bytes=0-\r\n"), size_lo, size_hi)))
    IO.print(show_win("past4g", N.resolve_range(N.head_rng("Range: bytes=4294967296-4294967807\r\n"), size_lo, size_hi)))
    IO.print(show_win("suffix", N.resolve_range(N.head_rng("Range: bytes=-1024\r\n"), size_lo, size_hi)))
    IO.print("chunk_big " ++ U32.show(N.chunk_len(1000000, 0, 1048576)))
    IO.print("chunk_cap " ++ U32.show(N.chunk_len(0, 1, 1048576)))
    IO.print("chunk_rem " ++ U32.show(N.chunk_len(1000, 0, 1048576)))
    IO.print("chunk_oldcap " ++ U32.show(N.chunk_len(200000, 0, 65536)))
    h1 : N.Hold <- hold_print(hold_show(N.hold_take(N.hold_empty(), "nas|media|u|d"), "hold1"))
    h2 : N.Hold <- hold_print(hold_show(N.hold_take(h1, "nas|media|u|d"), "hold2"))
    h3 : N.Hold <- hold_print(hold_show(N.hold_take(h2, "other"), "hold3"))
    IO.pure(Unit, hold_done(h3))
