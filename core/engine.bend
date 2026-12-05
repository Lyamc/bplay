# In-process engine state machine (Phase 3.1).
#
# The native host (`core/effs/host_abi.c` + `mpv_jni.c`) sends typed commands and
# receives one coalesced UiSnapshot. This module is the pure reducer: no IO, no
# Android types, fully testable with `bend core/engine.bend --check-only`.
import Base
import ./queue.bend as Q

type AppState is Data:
  A{queue: Q.Queue, playing: Bool, paused: Bool, position: Nat, duration: Nat, volume: Nat}

type Cmd is Data:
  CPlay{}
  CPause{}
  CToggle{}
  CStop{}
  CSeek{n: Nat}
  CNext{}
  CPrev{}
  CVolume{v: Nat}

def initial() -> AppState:
  A{Q.empty(), False{}, True{}, 0n, 0n, 100n}

def clamp_vol(v: Nat) -> Nat:
  Nat.min(200n, v)


def apply_cmd(q: Q.Queue, playing: Bool, paused: Bool, pos: Nat, dur: Nat, vol: Nat, cmd: Cmd) -> AppState:
  match cmd:
    case CPlay{}:
      A{q, True{}, False{}, pos, dur, vol}
    case CPause{}:
      A{q, playing, True{}, pos, dur, vol}
    case CToggle{}:
      A{q, playing, Bool.not(paused), pos, dur, vol}
    case CStop{}:
      A{q, False{}, True{}, 0n, 0n, vol}
    case CSeek{n}:
      A{q, playing, paused, n, dur, vol}
    case CNext{}:
      A{Q.next(q), playing, paused, 0n, dur, vol}
    case CPrev{}:
      A{Q.prev(q), playing, paused, 0n, dur, vol}
    case CVolume{v}:
      A{q, playing, paused, pos, dur, clamp_vol(v)}
def apply(state: AppState, cmd: Cmd) -> AppState:
  match state:
    case A{q, playing, paused, pos, dur, vol}:
      apply_cmd(q, playing, paused, pos, dur, vol, cmd)
def playing(state: AppState) -> Bool:
  match state:
    case A{_, p, _, _, _, _}:
      p

def paused(state: AppState) -> Bool:
  match state:
    case A{_, _, p, _, _, _}:
      p

def volume(state: AppState) -> Nat:
  match state:
    case A{_, _, _, _, _, v}:
      v

def position(state: AppState) -> Nat:
  match state:
    case A{_, _, _, p, _, _}:
      p

def snapshot(state: AppState) -> String:
  match state:
    case A{q, p, pa, pos, dur, vol}:
      "{\"playing\":" ++ Bool.pick(String, p, "true", "false")
      ++ ",\"paused\":" ++ Bool.pick(String, pa, "true", "false")
      ++ ",\"position\":" ++ Nat.show(pos)
      ++ ",\"duration\":" ++ Nat.show(dur)
      ++ ",\"volume\":" ++ Nat.show(vol)
      ++ ",\"queue\":" ++ Nat.show(List.length(&2, Q.Media, Q.items_of(q))) ++ "}"
