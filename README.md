# BPlay

BPlay is a Bend-first Android media player for local files and LAN shares
(SMB, FTP, and WebDAV). The in-process engine is split across three layers
with explicit responsibilities:

- **Bend core (`core/*.bend`)**: storage/WAL model and migrations, share
  metadata and credential lookup, URI/display/browse/queue/subtitle/lyrics/
  backup policy, and the cooperative command loop.
- **Portable C11 effects (`core/effs/`)**: SMB2/FTP/WebDAV stream protocols,
  fd streaming, the direct libmpv host/JNI, TLS bridge, token table and engine
  IPC bridge. Android framework types are kept out of the stream effects.
- **Kotlin/Compose Android shell**: screens, media playback orchestration,
  MediaCodec export, DLNA casting, Android audio effects/visualizer, SAF and
  foreground services. It calls the Bend engine in-process; playback does not
  use a child process or loopback HTTP.

The native build needs no sibling checkouts: libsmb2 and mpv headers are
vendored under `vendor/native/`, and the libmpv AAR is pinned through Gradle.

## Architecture

```
Android shell                         native effects (core/effs/)
-------------                         ---------------------------
Compose screens + SDF diagnostic      stream_smb.c   async SMB2 pipeline + pool
AppViewModel / MpvController          stream_fd.c    bpfd://pread64 (SAF, no copy)
AudioTap (session Visualizer)         stream_ftp.c   bpftp:// 64-bit REST
NativeSmbStream (JNI tokens)          stream_dav.c   bpdav:// HTTP Range / TLS
libmpv via MpvNative (JNI)            mpv_host.c     direct libmpv C API
BPlayEngine (in-process)              mpv_jni.c      MpvNative JNI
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
| `vendor/` | Vendored Bend dependencies (bnet_smb, bend-tls, bdb, bcrypto closure) |
| `build.ps1` | Unified build (proofs, cached effects, APK) |

### Vendored Bend libraries

The shared Bend libraries imported by `core/` are vendored under `vendor/`,
so the repository builds standalone with no sibling checkouts:

```
vendor/
  networking/bnet/bnet_smb/       SMB/FTP/WebDAV client modules (MIT)
  networking/bend-tls/src/        hashing/AEAD primitives used by bdb Crypto
  databases/bdb/                  bdb_storage, bdb_sql, bdb_value, bdb_engine (MIT-0)
  security/bcrypto/               cipher/hash primitives imported by bnet_smb crypto
```

See [`vendor/README.md`](vendor/README.md) for upstream provenance, license
notes and the exact included closure.

## Requirements

- JDK 17+
- Android SDK (compileSdk 36) and NDK with clang
- Bend compiler (`bend`) on `PATH`
- Python 3 (only for the optional local tools)

Native build inputs are vendored: `vendor/native/libsmb2/` contains the
arm64-android static library and headers, and `vendor/native/mpv/include/`
contains the mpv API headers. The libmpv AAR and Android JNI shared libraries
are resolved from the pinned Gradle dependency `dev.jdtech.mpv:libmpv:1.0.0`;
on a fresh machine `build.ps1` asks Gradle to resolve it before linking.
See `vendor/native/README.md` for provenance, licenses and checksums.

Environment overrides (all optional):

| Variable | Purpose |
| --- | --- |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | Android SDK |
| `ANDROID_NDK_HOME` / `CLANG` | NDK toolchain |
| `SMB2_ROOT` | Override vendored libsmb2 root |
| `MPV_INCLUDE_DIR` | Override vendored mpv headers |
| `MPV_ANDROID_AAR` | Override the Gradle-resolved libmpv AAR |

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

# Android instrumented smoke + export-encoder tests on a connected device
.\tools\android_smoke.ps1
```

GitHub Actions runs two jobs: Bend proofs/core tests on Ubuntu, and Android
JVM tests (including the Robolectric `SettingsSmokeTest` that opens every
Settings tab) plus Compose/SDF compilation and the Compose debug APK on
Windows. The instrumented `SettingsDeviceSmokeTest` and `ExportTranscoderTest`
run on-device via `tools/android_smoke.ps1`.

The native effects are compiled to `_tmp/*.o` and cached by source and header
hash; a C-only edit relinks quickly. Bend edits regenerate the generated C
once. `build_dev.ps1` and `build_native.ps1` are compatibility shims that call
`build.ps1`.

## Front-end flavors

The app is built from one source tree with two Gradle `shell` flavors:

- **Compose** (`compose`, default): `MainActivity` is the launcher and owns the
  Compose screens, the persistent mini player and playback.
- **SDF** (`sdf`, selected with `build.ps1 -Sdf`): deliberately a focused
  *diagnostic shell*, not a second full front end. `SdfActivity` hosts a
  smaller raymarched OpenGL ES 3.0 SDF surface (`BPlaySdfView`) driven by the
  same real `AudioTap`, shows live FPS/GL/engine/audio diagnostics, and hands
  off to `MainActivity` for browsing, playback and settings. Incoming media
  intents are forwarded to the shared Compose shell, so there is no duplicated
  screen/action/browse logic to keep in sync.

Both flavors use application id `app.bplay`, so installing one over the other
keeps the same settings, shares, history and player tokens. Both activity
classes are packaged; only the launcher and VIEW/SEND intent filters live in
`android/app/src/<flavor>/AndroidManifest.xml`. The foreground-notification
tap target is always `MainActivity`.

### Real audio visualizers

Music visualizers use `AudioTap`, which gives mpv's `audiotrack` audio output a
known session id (`--audiotrack-session-id`) and attaches Android's
`android.media.audiofx.Visualizer` to that exact session. At up to 20 Hz it
feeds real 32-band log-spaced FFT bands, bass/mid/treble levels, an RMS output
level and a 64-point waveform to the Compose bar/wave/spectrogram/meter modes,
the custom GLSL visualizer (`u_level`, `u_bass`, `u_mid`, `u_treble`,
`u_bands[32]`, optional `u_lyric` texture) and the SDF diagnostic scene. No
synthetic playback animation is used while playing. Android requires the
`RECORD_AUDIO` permission for the Visualizer API even for a session-scoped
effect; BPlay requests it when a visualizer is enabled and never records
microphone audio.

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
bend core/t_viz.bend           # pure band-to-bar policy (legacy synthetic fallback)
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
- Both the main player and `PreviewPlayer` use the direct `MpvNative` C host;
  the Gradle `dev.jdtech.mpv:libmpv` AAR supplies the prebuilt libmpv/libav
  native binaries only (no Java MPVLib API is used).
- Export defaults to stream copy with Android `MediaExtractor`/`MediaMuxer` and
  optional keyframe-accurate trim. Optional re-encode uses Android `MediaCodec`
  (H.264, or HEVC when no H.264 encoder accepts the frame, plus AAC-LC audio)
  and supports stored-pixel cropping; the bundled libmpv's libavcodec is built
  with `--disable-muxers --disable-encoders --disable-filters`, so mpv's own
  encoding/crop filters are not used. Local/SAF, direct HTTP(S), and
  SMB/FTP/WebDAV share sources are all accepted (network shares use the native
  stream token table and a seekable `MediaDataSource`). Exports run in a
  `dataSync` foreground service with a progress/cancel notification so they
  survive the Activity going to the background, and failures are logged under
  the `BPlayExport` tag with the failing stage and source scheme (no paths or
  credentials).
- Audio effects (3-band equalizer, dynamics compressor, stereo widening and
  headphone spatialization) use Android's `AudioEffect` framework on mpv's
  AudioTrack session rather than libavfilter. Sound output still takes effect
  only after the device's effect engine attaches to the playback session.
- Saved share credentials are resolved and registered inside the native
  library for stream use: the Bend `smbinfo` reply is parsed in JNI and only
  the opaque `bpsmb://`/`bpftp://`/`bpdav://` URL crosses back to Kotlin (the
  Share form's add/test commands still necessarily submit the user-typed
  credential to the engine store). Token ownership
  is split into playback, subtitle and ephemeral (cast/export/cover-art)
  scopes, so changing playback does not revoke a cast or export in progress.
- `LocalCastServer` serves each request on a bounded worker pool, tracks
  active client sockets, and closes the listener, active sockets and pool when
  stopped, ending in-progress renderer transfers immediately.
- Cover art reads embedded artwork for local/content, direct HTTP(S), and
  SMB/FTP/WebDAV audio (network shares are bridged through an opaque native
  token and a temporary loopback HTTP URL).
- Casting supports direct unauthenticated HTTP(S) URLs, local files/content,
  and SMB/FTP/authenticated WebDAV through the native stream tokens and a
  temporary LAN HTTP server.
- Native SMB playback is SMB2/SMB3 only; the SMB1 fallback remains available
  only in the legacy `core/main.bend` desktop server.
- HTTPS WebDAV uses Android's platform TLS through `TlsBridge`; a desktop host
  must provide its own `bp_tls_*` implementation.
- The legacy `core/main.bend` HTTP server and its modules are kept for
  compatibility tests and desktop experiments; the app does not launch it.
- The benchmark tables in `docs/BENCHMARKS.md` still need the full VLC reference
  run on the documented test rig.
- ARM64 (`arm64-v8a`) is the only packaged native target.

## License

MIT — see [`LICENSE`](LICENSE).
