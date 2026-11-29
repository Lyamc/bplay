# Bend audio visualizer experiments — no GLSL, no textures: every pixel is
# a pure Bend function shipped to the GPU with `!`.
#
# Keys: 1 bars, 2 radial, 3 wave, 4 plasma, 5 tunnel, Space freezes, Esc quits.
#
#   bend _bendviz/main.bend -o _bendviz/viz.exe && _bendviz\viz.exe
import Base

def W() -> U32: 1024
def H() -> U32: 512
def D() -> Nat: 9n   # 2^9 across; 1024/512 leaves 2x1 px at depth 9

# ---------------------------------------------------------------- F32 helpers
def V.c(x: F32) -> F32: x

def V.pick(c: Bool, a: F32, b: F32) -> F32:
  match c:
    case True{}: a
    case False{}: b

def V.min(+a: F32, +b: F32) -> F32:
  V.pick((a < b : F32), a, b)

def V.max(+a: F32, +b: F32) -> F32:
  V.pick((a < b : F32), b, a)

def V.sat(x: F32) -> F32:
  V.max(0.0, V.min(1.0, x))

def V.abs(x: F32) -> F32:
  F32.abs(x)

def V.fract(+x: F32) -> F32:
  (x - F32.floor(x) : F32)

def V.step(edge: F32, x: F32) -> F32:
  V.pick((x < edge : F32), 0.0, 1.0)

def V.cos(x: F32) -> F32:
  F32.cos(x)

def V.sin(x: F32) -> F32:
  F32.sin(x)

# Pack three 0..1 channels into an RGB U32.
def V.pack(+r: F32, +g: F32, +b: F32) -> U32:
  (+rr = F32.to_u32((255.0 * V.sat(r) : F32))
   +gg = F32.to_u32((255.0 * V.sat(g) : F32))
   +bb = F32.to_u32((255.0 * V.sat(b) : F32))
   U32.or(rr, U32.or(U32.shln(gg, 8n), U32.shln(bb, 16n))))

# Cosine palette (Inigo Quilez): a + b * cos(2pi (c t + d)).
def V.pal(+t: F32, +a: F32, +b: F32, +c: F32, +d: F32) -> F32:
  (a + b * V.cos((6.28318 * (c * t + d) : F32)) : F32)

def V.glow(+t: F32, inten: F32) -> U32:
  +i = V.sat(inten)
  V.pack((V.pal(t, 0.5, 0.5, 1.0, 0.0) * i : F32),
    (V.pal(t, 0.5, 0.5, 1.0, 0.33) * i : F32),
    (V.pal(t, 0.5, 0.5, 1.0, 0.67) * i : F32))

# ---------------------------------------------------------------- simulated audio
def beat(t: F32) -> F32:
  F32.pow(V.sat(V.sin((t * 2.2 : F32))), 8.0)

# One frequency band: layered sines with a beat accent.
def band(+t: F32, +i: F32) -> F32:
  +base = V.sin((t * (1.1 + i * 0.17) + i * 1.7 : F32))
  +hi = V.sin((t * (3.3 + i * 0.41) - i * 0.6 : F32))
  V.sat((0.18 + 0.5 * base * base + 0.22 * hi * hi + 0.35 * beat(t) : F32))

# ---------------------------------------------------------------- modes
# 0: mirrored spectrum bars with bright caps and a scrolling grid
def bars(+t: F32, +x: F32, +y: F32) -> U32:
  +nb = V.c(24.0)
  +bi = (F32.floor((x * nb : F32)) : F32)
  +cx = ((bi + 0.5) / nb : F32)
  +d = (V.abs((x - cx : F32)) : F32)
  +h = (band(t, bi) * 0.82 : F32)
  +inside = (V.max(0.0, (1.0 - d * nb * 0.42 : F32)) : F32)
  +body = (V.step((h - 0.01 : F32), y) * V.step(y, (h + 0.01 : F32)) * inside : F32)
  +cap = (V.max(0.0, (1.0 - V.abs((y - h : F32)) * 60.0 : F32)) * inside : F32)
  +mir = (V.step(0.5, y) * V.max(0.0, (1.0 - V.abs((y - (1.0 - h) : F32)) * 60.0 : F32)) * inside : F32)
  +grid = (V.max(0.0, (1.0 - V.abs(((V.fract((y * 8.0 + t * 0.2 : F32)) - 0.5) : F32)) * 18.0 : F32)) * 0.06 : F32)
  V.glow(((bi / nb) + t * 0.05 : F32), (body * 0.9 + cap + mir * 0.7 + grid : F32))

# 1: radial spectrum around a pulsing core
def radial(+t: F32, +x: F32, +y: F32) -> U32:
  +dx = (x - 0.5 : F32)
  +dy = (y - 0.5 : F32)
  +r = (F32.sqrt((dx * dx + dy * dy : F32)) : F32)
  +ang = (F32.atan2(dy, dx) / 6.28318 + 0.5 : F32)
  +nb = V.c(32.0)
  +bi = (F32.floor((ang * nb : F32)) : F32)
  +h = (0.10 + band(t, bi) * 0.32 : F32)
  +edge = (0.12 + beat(t) * 0.03 : F32)
  +on = (V.step(edge, r) * V.step(r, (edge + h : F32)) : F32)
  +core = (V.max(0.0, (1.0 - r * 9.0 : F32)) : F32)
  +ring = (V.max(0.0, (1.0 - V.abs((r - edge - h : F32)) * 70.0 : F32)) : F32)
  V.glow((ang + t * 0.07 : F32), (on * 0.85 + core * (0.5 + beat(t)) + ring * 0.8 : F32))

# 2: waveform ribbon with a soft trail and a moving scan line
def wave(+t: F32, +x: F32, +y: F32) -> U32:
  +w = ((0.18 * V.sin((x * 9.0 + t * 3.0 : F32)) + 0.12 * V.sin((x * 21.0 - t * 2.2 : F32)) + 0.07 * V.sin((x * 47.0 + t * 5.1 : F32)) * (0.5 + beat(t)) : F32))
  +cy = (0.5 + w : F32)
  +d = (V.abs((y - cy : F32)) : F32)
  +line = (V.max(0.0, (1.0 - d * 90.0 : F32)) : F32)
  +trail = (V.max(0.0, (1.0 - d * 12.0 : F32)) * 0.28 : F32)
  +scan = (V.max(0.0, (1.0 - V.abs(((V.fract((x - t * 0.15 : F32)) - 0.5) : F32)) * 16.0 : F32)) * 0.15 : F32)
  V.glow((x * 0.6 + t * 0.05 : F32), (line + trail + scan : F32))

# 3: plasma interference with an audio-driven ripple
def plasma(+t: F32, +x: F32, +y: F32) -> U32:
  +px = (x * 6.0 : F32)
  +py = (y * 3.0 : F32)
  +v = ((V.sin((px + t : F32)) + V.sin((py - t * 0.7 : F32)) + V.sin((px + py + t * 0.5 : F32)) + V.sin((F32.sqrt((px * px + py * py : F32)) - t * 2.0 - beat(t) * 2.0 : F32)) : F32))
  +k = (v * 0.125 + t * 0.03 : F32)
  +inten = (0.35 + 0.35 * V.sin((v * 0.7 : F32)) + beat(t) * 0.25 : F32)
  V.glow(k, inten)

# 4: tunnel rings whose travel speed follows the beat
def tunnel(+t: F32, +x: F32, +y: F32) -> U32:
  +dx = ((x - 0.5) * 2.0 : F32)
  +dy = ((y - 0.5) * 2.0 : F32)
  +r = (F32.sqrt((dx * dx + dy * dy : F32)) : F32)
  +travel = (t * (1.0 + beat(t) * 1.5) : F32)
  +phase = (V.fract((r * 3.0 - travel * 0.6 : F32)) : F32)
  +ring = (F32.pow((1.0 - phase : F32), 6.0) : F32)
  +centre = (V.max(0.0, (1.0 - r * 2.2 : F32)) : F32)
  V.glow((r * 0.4 + t * 0.04 : F32),
    (ring * 0.9 + centre * (0.3 + beat(t) * 0.5) : F32))

# A dark blue/violet backdrop with a soft central glow and subtle scanlines,
# so the scene never reads as a flat black rectangle.
def background(+t: F32, +x: F32, +y: F32) -> U32:
  +dx = (x - 0.5 : F32)
  +dy = (y - 0.5 : F32)
  +r = F32.sqrt((dx * dx + dy * dy : F32))
  +halo = V.max(0.0, (1.0 - r * 1.8 : F32))
  +scan = ((0.5 + 0.5 * V.sin((y * 900.0 : F32))) * 0.025 : F32)
  +b = (0.02 + halo * (0.10 + beat(t) * 0.16) + scan : F32)
  V.pack((b * 0.35 : F32), (b * 0.22 : F32), (b : F32))

# 5: procedural starfield — a flat per-pixel field, no scene data. The guide's
#    favourite case: one short loop per pixel, no tree walk, no atomics.
def starfield(+t: F32, +x: F32, +y: F32) -> U32:
  +dx = (x - 0.5 : F32)
  +dy = (y - 0.5 : F32)
  +r = F32.sqrt((dx * dx + dy * dy : F32))
  +a = F32.atan2(dy, dx)
  +speed = (t * (0.6 + beat(t) * 1.4) : F32)
  +swirl = (a / 6.28318 + 0.5 + r * 1.5 - speed * 0.05 : F32)
  +cell = V.fract((swirl * 24.0 : F32))
  +ring = V.fract((r * 9.0 - speed * 0.9 : F32))
  +spark = (V.max(0.0, (1.0 - cell * 26.0 : F32)) * V.max(0.0, (1.0 - ring * 22.0 : F32)) : F32)
  +twinkle = (0.6 + 0.4 * V.sin((t * 8.0 + a * 9.0 : F32)) : F32)
  V.glow((swirl + t * 0.03 : F32), (spark * twinkle * (3.5 + beat(t) * 3.0) : F32))

# 6: spiral galaxy — two logarithmic arms, audio-brightened core
def spiral(+t: F32, +x: F32, +y: F32) -> U32:
  +dx = (x - 0.5 : F32)
  +dy = (y - 0.5 : F32)
  +r = F32.sqrt((dx * dx + dy * dy : F32))
  +a = F32.atan2(dy, dx)
  +rot = (a - t * 0.35 + r * 3.0 : F32)
  +arms = V.max(0.0, (1.0 - V.abs(V.sin((rot * 2.0 : F32))) * 6.0 : F32))
  +falloff = V.max(0.0, (1.0 - r * 1.7 : F32))
  +core = F32.pow((V.max(0.0, (1.0 - r * 5.0 : F32)) : F32), 2.0)
  V.glow((r * 0.5 + t * 0.02 : F32), (arms * falloff * (1.8 + beat(t) * 2.0) + core * 2.2 : F32))

def art(mode: U32, t: F32, x: F32, y: F32) -> U32:
  match mode:
    case 0: bars(t, x, y)
    case 1: radial(t, x, y)
    case 2: wave(t, x, y)
    case 3: plasma(t, x, y)
    case 4: tunnel(t, x, y)
    case 5: starfield(t, x, y)
    case _: spiral(t, x, y)

def shade(+t: F32, mode: U32, +x: F32, +y: F32) -> U32:
  +base = background(t, x, y)
  +art = art(mode, t, x, y)
  # Additive blend, then a touch of bloom by lifting the brightest pixels.
  +br = (U32.to_f32(U32.shrn(base, 16n)) / 255.0 : F32)
  +bg = (U32.to_f32(U32.shrn(U32.and(base, 65280), 8n)) / 255.0 : F32)
  +bb = (U32.to_f32(U32.and(base, 255)) / 255.0 : F32)
  +ar = (U32.to_f32(U32.shrn(art, 16n)) / 255.0 : F32)
  +ag = (U32.to_f32(U32.shrn(U32.and(art, 65280), 8n)) / 255.0 : F32)
  +ab = (U32.to_f32(U32.and(art, 255)) / 255.0 : F32)
  V.pack((br + ar : F32), (bg + ag : F32), (bb + ab : F32))

# ---------------------------------------------------------------- image tree
def pixel(t: F32, mode: U32, x: U32, y: U32) -> U32:
  +fx = (U32.to_f32(x) / U32.to_f32(W()) : F32)
  +fy = (U32.to_f32(y) / U32.to_f32(H()) : F32)
  shade(t, mode, fx, fy)

def draw(+t: F32, +mode: U32, d: Nat, +x0: U32, +y0: U32) -> Image:
  match d:
    case 0n:
      Pix{pixel(t, mode, x0, y0)}
    case 1n++e:
      +h = U32.shln(1, e)
      +x1 = (x0 + h : U32)
      +y1 = (y0 + h : U32)
      tl tr bl br = draw(t, mode, e, x0, y0) draw(t, mode, e, x1, y0)
        draw(t, mode, e, x0, y1) draw(t, mode, e, x1, y1)
      Qua{tl, tr, bl, br}

def frame(t: F32, mode: U32) -> Image:
  draw!(t, mode, D(), 0, 0)

# ---------------------------------------------------------------- app loop
type S is Data:
  S{mode: U32, t: F32, frozen: Bool}

def view(s: S) -> S & Image:
  match s:
    case S{+mode, +t, True{}}:
      (S{mode, t, True{}}, frame(t, mode))
    case S{+mode, t, False{}}:
      +nt = (t + 0.016 : F32)
      (S{mode, nt, False{}}, frame(nt, mode))

def key_set(mode: U32, t: F32, frozen: Bool, code: U32) -> Maybe<S>:
  match code:
    case 49: Some{S{0, t, frozen}}
    case 50: Some{S{1, t, frozen}}
    case 51: Some{S{2, t, frozen}}
    case 52: Some{S{3, t, frozen}}
    case 53: Some{S{4, t, frozen}}
    case 54: Some{S{5, t, frozen}}
    case 55: Some{S{6, t, frozen}}
    case _: Some{S{mode, t, frozen}}

def key(e: Event, s: S) -> Maybe<S>:
  match e:
    case Close{}: None{}
    case Key{27, True{}}: None{}
    case Key{32, True{}}:
      match s:
        case S{mode, t, frozen}: Some{S{mode, t, Bool.not(frozen)}}
    case Key{code, True{}}:
      match s:
        case S{mode, t, frozen}: key_set(mode, t, frozen, code)
    case _: Some{s}

def events(es: List<Event>, s: S) -> Maybe<S>:
  match es:
    case []: Some{s}
    case e <> rest:
      Maybe.bind(&1, S, S, key(e, s), r => events(rest, r))

def tick(es: List<Event>, s: S) -> IO(Maybe<S>):
  IO.pure(Maybe<S>, events(es, s))

def main() -> IO(Unit):
  App.run(~S, ~App{view, tick}, "Bend Visualizer", W(), H(), S{0, 0.0, False{}})
