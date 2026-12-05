# BPlay

BPlay is an Android media player for local files and LAN shares, built
Bend-first: the core logic, verification and native stream effects live in
`core/`, and the Android app is a thin UI/OS shell. Playback never goes through
a child process or loopback HTTP for in-app calls.

```
Android shell                         native effects (core/effs/)
-------------                         ---------------------------
Compose screens                       stream_smb.c   async SMB2 pipeline + pool
AppViewModel / MpvController          stream_fd.c    bpfd://pread64 (SAF, no copy)
NativeSmbStream (JNI tokens)          stream_ftp.c   bpftp:// 64-bit REST
libmpv via MpvNative (JNI); BPlayEngine=            stream_dav.c   bpdav:// HTTP Range / TLS
                                      mpv_host.c     direct libmpv C API
                                      mpv_jni.c      MpvNative JNI
                                      host_abi.c     in-process engine ABI
```

`smb://` playback resolves the share once through the core, registers the
credentials under an opaque token, and hands mpv `bpsmb://<token>`. The native
stream uses 2–4 concurrent `smb2_pread_async()` reads with a completed-chunk
ring, a session/tree pool, a `cancel_fn` self-pipe, and a transparent 64 KiB
fallback. `bpsmb://` URLs contain no credentials.

Local `content://` files open as `bpfd://<detached-fd>` and are read with
`pread64`; nothing is copied into the cache. FTP/WebDAV play through
`bpftp://` / `bpdav://` with 64-bit offsets.

## Repository layout

| Path | Role |
| --- | --- |
| `android/` | Kotlin + Compose application (`minSdk 28`) |
| `core/` | Bend modules, tests and the legacy core entry (`main.bend`) |
| `core/effs/` | Portable C11 native effects |
| `LAWS.bend` | Architectural invariants and formal specs |
| `PROOF.bend` | Mechanical proofs (`bend PROOF.bend`) |
| `docs/` | Architecture, network playback notes, benchmarks, API |
| `build.ps1` | Unified build (proofs, cached effects, APK) |
| `tools/bench_stream.bend` | Headless benchmark driver |

The legacy core imports `../../networking/bnet/bnet_smb`; that checkout must be
next to this one (or provide equivalent modules and adjust the import paths).

## Requirements

- JDK 17+
- Android SDK (compile SDK 36) and NDK with clang
- Bend compiler (`bend`) on `PATH`
- `libsmb2` for `arm64-android` (vcpkg port) and mpv headers
- The shared Bend SMB library above

## Building

```powershell
# Debug APK, cached native core and effects
.\build.ps1

# Proofs + desktop smoke tests + debug APK
.\build.ps1 -Check

# Native effects only (fast C iteration)
.\build.ps1 -EffectsOnly -SkipAndroid -SkipProofs

# Faster -O0 Bend core
.\build.ps1 -FastCore
```

Environment overrides (all optional):

| Variable | Purpose |
| --- | --- |
| `ANDROID_HOME` / `ANDROID_SDK_ROOT` | Android SDK |
| `ANDROID_NDK_HOME` / `CLANG` | NDK toolchain |
| `VCPKG_ROOT` / `SMB2_ROOT` | libsmb2 for arm64-android |
| `MPV_INCLUDE_DIR` | mpv headers (`mpv/stream_cb.h`) |
| `MPV_ANDROID_AAR` | libmpv AAR (defaults to the Gradle cache) |

C effects are compiled to `_tmp/*.o` and cached by source+header hash; a C-only
edit relinks in seconds. Bend edits regenerate the generated C once.

`build_dev.ps1` and `build_native.ps1` remain as compatibility shims that call
`build.ps1`.

## Verification

```powershell
bend PROOF.bend --check-only   # must print ALL PROOFS CHECK
bend PROOF.bend                # runtime property suite
bend core/t_domain.bend        # storage model smoke test
bend core/t_uri.bend           # URI classification/join/parent
bend core/t_telemetry.bend     # bounded telemetry ring
```

## Configuration and credentials

Shares are added in the app UI. Network credentials stay in the core store and
in the native token table; playback URLs carry only an opaque token. Settings
backups omit passwords.

The legacy core still generates a per-install bearer token for its optional
HTTP API (DLNA casting and diagnostics). In-app calls do not use it.

## Known limitations / remaining migration

- Storage: the Bend core and Android settings/profiles now share `bplay.wal`
  (`core/db.bend` + `BendPrefs`/`bend_store.c`). Legacy TSV and
  SharedPreferences are imported once. `CoreProcess`/`CoreApi` still serve
  browse/shares until the in-process engine replaces the HTTP core.
- `PreviewPlayer` and `ExportWorker` still use the MPVLib AAR; the main player
  now uses the direct `MpvNative`/`mpv_host.c` host.
- HTTPS WebDAV uses Android's platform TLS through `TlsBridge`; a desktop host
  must provide its own `bp_tls_*` implementation.
- The benchmark table in `docs/BENCHMARKS.md` needs the device/NAS run to fill
  the VLC columns.
- ARM64 (`arm64-v8a`) is the only packaged native target.
