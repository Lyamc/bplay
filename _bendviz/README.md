# Bend GPU visualizer experiment

A standalone experiment: an audio visualizer written entirely in Bend, with no
GLSL, no textures, and no external graphics library. Every pixel is a pure
Bend function; `!` ships the fork tree to the GPU.

```bash
bend _bendviz/main.bend -o viz
./viz
```

## Controls

| Key | Mode |
| --- | --- |
| 1 | Spectrum bars (mirrored, scrolling grid) |
| 2 | Radial spectrum around a pulsing core |
| 3 | Waveform ribbon with trail and scan line |
| 4 | Plasma interference with an audio-driven ripple |
| 5 | Concentric tunnel rings (beat accelerates travel) |
| 6 | Procedural swirl starfield |
| 7 | Spiral galaxy arms |
| Space | Freeze / unfreeze time |
| Esc / Close | Quit |

## What this demonstrates

- **No GLSL.** Bend's "shaders" are regular functions. `draw!` (the `!` bang)
  ships a quadtree of work to the GPU (16,384 lanes). Every tile computes its
  own pixels in a flat loop.
- **`Image` quadtree.** `Pix{color}` paints a square; `Qua{tl,tr,bl,br}` splits
  one in four. Depth 9 covers 1024×512 with 2×1 px leaves.
- **Procedural fields are a natural fit.** The starfield mode needs no scene
  data at all: one short loop per pixel, no tree walk, no atomics.
- **Simulated audio.** `beat(t)` and `band(t,i)` are layered sines with a sharp
  beat envelope. The intended next step is to feed real audio band values from
  the host into the same pure function.

## Bend notes

- Every arithmetic operator needs a type annotation: `(a + b : F32)`, not
  `a + b`. Bare operators default to `Nat`.
- A bare float literal can't be bound alone (`+x = 24.0`); wrap it in a typed
  expression or pass it to a helper (`+x = V.c(24.0)`).
- `match` must head a def body; it can't be assigned inside a `+` binding.
- `match` scrutinees must be parameters or fields, not locals bound after a
  match. Use `case 1n++e:` to mark a pattern binder used more than once.
- U32 pattern literals are `case 49:`, Nat ones are `case 49n:`.
- `U32.to_f32` converts integers to floats; `F32.to_u32` packs back.
- `App.run(~S, ~App{view, tick}, title, w, h, initial)` is the whole event loop.

## Possible next steps

- Feed real audio bands: expose a foreign effect (`effs/audio.c`) or write
  band values into a shared file/JSON the Bend frame reads.
- Render into the player: generate a C library (`bend -o lib.c`) with a
  `render_frame(time, bands, width, height) -> RGBA` entry point and call it
  from `VisualizerShaderView`.
- Tune parallelism: compare tile depth 8 vs 10 and fork widths, and measure
  CPU vs GPU paths.
