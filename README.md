# BPlay

BPlay is a Bend-first Android media player for local files and LAN shares
(SMB, FTP, and WebDAV). The core logic, state, storage, networking and stream
effects live under `core/`; the Android application is a thin Kotlin/Compose
shell around an in-process native engine. Playback does not use a child
process or loopback HTTP.

## Architecture

```
Android shell                         native effects (core/effs/)
-------------                         ---------------------------
Compose screens / SDF shell           stream_smb.c   async SMB2 pipeline + pool
AppViewModel / MpvController          stream_fd.c    bpfd://pread64 (SAF, no copy)
NativeSmbStream (JNI tokens)          stream_ftp.c   bpftp:// 64-bit REST
libmpv via MpvNative (JNI)            stream_dav.c   bpdav:// HTTP Range / TLS
BPlayEngine (in-process)              mpv_host.c     direct libmpv C API
                                      mpv_jni.c      MpvNative JNI
                                      host_abi.c     in-process engine ABI
```

`smb://` playback resolves the share through the core, registers credentials
under an opaque token, and hands mpv `bpsmb://<token>`. The native stream uses
2–4 concurrent `smb2_pread_async()` reads with a completed-chunk ring, a
session/tree pool, a `cancel_fn` self-pipe, and a transparent 64 KiB fallback.
`bpsmb://` URLs contain no credentials.

Local `content://` files open as `bpfd://<detached-fd>` and are read with
`pread64`; nothing is copied into the cache. FTP/WebDAV playback uses
`bpftp://` and `bpdav://` with 64-bit offsets.

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for the complete design.

## Repository layout

| Path | Role |
| --- | --- |
| `android/` | Kotlin + Compose application (`minSdk 28`) |
| `core/` | Bend modules, tests and the reference `main.bend` entry |
| `core/effs/` | Portable C11 native effects |
| `desktop/` | Headless desktop runner for the in-process engine |
| `_bendviz/` | Standalone Bend GPU visualizer experiment |
| `LAWS.bend` | Architectural invariants and formal specs |
| `PROOF.bend` | Mechanical proofs for `LAWS.bend` |
| `docs/` | Architecture, API, playback and benchmark notes |
| `tools/` | Engine smoke/benchmark helpers and regression tests |
| `build.ps1` | Unified build (proofs, cached effects, APK) |

### External Bend libraries

The Bend modules import shared libraries that are not vendored in this
repository. A complete workspace uses this layout (the relative paths in
`core/` are fixed to it):

```
<workspace>/
  media/bplay/                    this repository
  networking/bnet/bnet_smb/       SMB/FTP/WebDAV client modules
  networking/bend-tls/            hashing/AEAD primitives used by bdb Crypto
  databases/bdb/                  bdb_storage, bdb_sql, bdb_value, bdb_engine
```

If you keep those libraries elsewhere, either mirror the layout above or
adjust the relative `import` paths in `core/`.

## Requirements

- JDK 17+
- Android SDK (compileSdk 36) and NDK with clang
- Bend compiler (`bend`) on `PATH`
- `libsmb2` for `arm64-android` (vcpkg port or your own build) and mpv headers
- Python 3 (only for the optional local tools)
- The external Bend libraries listed above

Environment overrides (all optional):

| Variable | Purpose |
| --- | --- |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | Android SDK |
| `ANDROID_NDK_HOME` / `CLANG` | NDK toolchain |
| `VCPKG_ROOT` / `SMB2_ROOT` | libsmb2 for arm64-android |
| `MPV_INCLUDE_DIR` | mpv headers (`mpv/stream_cb.h`) |
| `MPV_ANDROID_AAR` | libmpv AAR (defaults to the Gradle cache) |

## Building

```powershell
# Debug APK (Compose flavor), cached native core and effects
.\build.ps1

# Proofs + core tests + debug APK
.\build.ps1 -Check

# Same for the SDF flavor
.\build.ps1 -Check -Sdf

# Native effects only (fast C iteration)
.\build.ps1 -EffectsOnly -SkipAndroid -SkipProofs

# Faster -O0 Bend core
.\build.ps1 -FastCore
```

The native effects are compiled to `_tmp/*.o` and cached by source and header
hash; a C-only edit relinks quickly. Bend edits regenerate the generated C
once. `build_dev.ps1` and `build_native.ps1` are compatibility shims that call
`build.ps1`.

## Front-end flavors

The app is built from one source tree with two Gradle `shell` flavors:

- **Compose** (`compose`, default): `MainActivity` is the launcher and owns the
  Compose screens, the persistent mini player and playback.
- **SDF** (`sdf`, selected with `build.ps1 -Sdf`): `SdfActivity` is the
  launcher and renders the SDF scene through
  `app/bplay/sdf/BPlaySdfView.java` against the same engine, `bplay.wal`
  settings and process-wide player. Playback is handed to the Compose player
  through `MainActivity.ACTION_PLAY_URI`, so there is still one libmpv instance.

Both flavors use application id `app.bplay`, so installing one over the other
keeps the same settings, shares, history and player tokens. Both activity
classes are packaged; only the launcher and VIEW/SEND intent filters live in
`android/app/src/<flavor>/AndroidManifest.xml`. The foreground-notification
tap target follows the flavor through `BuildConfig.SHELL`.

## Verification

```powershell
bend PROOF.bend --check-only   # must print ALL PROOFS CHECK
bend PROOF.bend                # runtime property suite
.\build.ps1 -Check             # proofs + core tests + Compose debug APK
.\build.ps1 -Check -Sdf        # proofs + core tests + SDF debug APK
.\build.ps1 -Check -Verdict    # also recheck with the proven kernel (needs bendtt)
.\build.ps1 -NativeSmoke       # desktop engine-loop smoke test
.\tools\engine_ipc_test.ps1    # request timeout/ordering regression test

bend core/t_domain.bend        # storage model
bend core/t_uri.bend           # URI classification/join/parent
bend core/t_display.bend       # percent-decoded names + SxxExx tags
bend core/t_browse.bend        # folder-first ordering, search, size/date
bend core/t_thumbs.bend        # FNV thumbnail keys and fit policy
bend core/t_telemetry.bend     # bounded telemetry ring
bend core/t_viz.bend           # synthetic visualizer level
```

Every local test module uses `core/testing.bend` assertions and exits non-zero
on the first mismatch. The default suite includes `t_filenames`, `t_utf8`,
`t_util` and `t_crypto` in addition to the model, store and engine tests.
Network tests (`t_smb`, `t_smb1`, `t_ftp`, `t_dav`, `t_creds`) run only with
`-NetworkTests`.

## Configuration and credentials

Shares are added in the app UI. Network credentials stay in the core store and
in the native token table; playback URLs carry only an opaque token. Settings
backups omit passwords. Share passwords are encrypted at rest in `bplay.wal`
with a per-install key in `files/core/bplay.key`, protected by the Android
application sandbox.

## Limitations

- Storage: the Bend engine and Android settings/profiles share `bplay.wal`
  (`core/db.bend` + `BendPrefs`/`bend_store.c`). Legacy TSV and SharedPreferences
  are imported once and left in place as recovery files. Legacy plaintext
  share rows are accepted and rewritten encrypted on the next save.
- `PreviewPlayer` and `ExportWorker` still use the MPVLib AAR; the main player
  uses the direct `MpvNative`/`mpv_host.c` host.
- HTTPS WebDAV uses Android's platform TLS through `TlsBridge`; a desktop host
  must provide its own `bp_tls_*` implementation.
- The legacy `core/main.bend` HTTP server and its modules are kept for
  compatibility tests and desktop experiments; the app does not launch it.
- The benchmark tables in `docs/BENCHMARKS.md` still need the full VLC reference
  run on the documented test rig.
- ARM64 (`arm64-v8a`) is the only packaged native target.

## License

MIT — see [`LICENSE`](LICENSE).
