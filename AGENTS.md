# Working on BPlay

BPlay is a Bend-first application: the core, state machine, storage, networking
and stream orchestration live in pure Bend under `core/`, and the Android app is
a thin OS shell.

## Guidelines

- Run `bend guide` before authoring new Bend modules or C effects.
- Keep every pure module **total and `@unsafe`-free**. Check it with
  `bend <file> --check-only`.
- Keep architectural invariants and formal specs in `LAWS.bend`; add a matching
  mechanical proof in `PROOF.bend` for every law.
- Run `bend PROOF.bend --check-only` and `bend PROOF.bend` before every commit.
  Both must print `ALL PROOFS CHECK`.
- Parallelize independent pure Bend work with the parallel call notation
  (`a b = f(x) g(y)` / `!`): sorting, filtering, batch metadata/thumbnail
  scheduling, backup serialisation, pixel downscaling and visualizer frames.
- Keep native effects portable C11: no Android framework types in `core/effs/`.
  The only Android boundary is the thin Kotlin shell (surface, SAF FD, audio
  focus, notification).
- Never put credentials in URLs, UI state, logs or backups. Stream URLs carry an
  opaque token; secrets stay in the encrypted store.
- Keep tests assertion-based: use `core/testing.bend` helpers and fail with a
  non-zero exit code on mismatch.

## Verification

```powershell
bend PROOF.bend --check-only   # must print ALL PROOFS CHECK
bend PROOF.bend                # runtime property suite
.\build.ps1 -Check             # proofs + core tests + debug APK
```
