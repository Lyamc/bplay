# Runtime test for the 64-bit Range parser and session reuse ledger.
import Base
import ../vendor/networking/bnet/bnet_smb/util.bend as U
import ../vendor/networking/bnet/bnet_smb/net.bend as N
import ./testing.bend as T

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

def hold_step(p: N.Hold & String, +name: String, +want: String) -> IO(N.Hold):
  (h, line) = p
  do IO<N.Hold>:
    z : Unit <- T.eq(name, line, want)
    return h

def main() -> IO(Unit):
  do IO<Unit>:
    +size_lo : U32 = 1073741824
    +size_hi : U32 = 1
    z1 : Unit <- T.eq("open", show_win("open", N.resolve_range(N.head_rng("Range: bytes=0-\r\n"), size_lo, size_hi)), "open start=0 end=5368709119 len=5368709120")
    z2 : Unit <- T.eq("past4g", show_win("past4g", N.resolve_range(N.head_rng("Range: bytes=4294967296-4294967807\r\n"), size_lo, size_hi)), "past4g start=4294967296 end=4294967807 len=512")
    z3 : Unit <- T.eq("suffix", show_win("suffix", N.resolve_range(N.head_rng("Range: bytes=-1024\r\n"), size_lo, size_hi)), "suffix start=5368708096 end=5368709119 len=1024")
    z4 : Unit <- T.eq("chunk_big", U32.show(N.chunk_len(1000000, 0, 1048576)), "1000000")
    z5 : Unit <- T.eq("chunk_cap", U32.show(N.chunk_len(0, 1, 1048576)), "1048576")
    z6 : Unit <- T.eq("chunk_rem", U32.show(N.chunk_len(1000, 0, 1048576)), "1000")
    z7 : Unit <- T.eq("chunk_oldcap", U32.show(N.chunk_len(200000, 0, 65536)), "65536")
    h1 : N.Hold <- hold_step(hold_show(N.hold_take(N.hold_empty(), "nas|media|u|d"), "hold1"), "hold1", "hold1 reuse=false opens=1")
    h2 : N.Hold <- hold_step(hold_show(N.hold_take(h1, "nas|media|u|d"), "hold2"), "hold2", "hold2 reuse=true opens=1")
    h3 : N.Hold <- hold_step(hold_show(N.hold_take(h2, "other"), "hold3"), "hold3", "hold3 reuse=false opens=2")
    IO.pure(Unit, Unit{})
