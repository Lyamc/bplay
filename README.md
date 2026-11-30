# BPlay

BPlay is an Android media player for local files and network shares. The
Kotlin/Compose app owns the UI and playback; a small native process written in
[Bend](https://bend-lang.org/) (`bpcore`) browses shares and stores app state.
SMB media is played **natively** in the app process through libsmb2; other
network schemes and previews still use the loopback HTTP proxy.

```
  Android app (app.bplay)                       bpcore (Bend)
  -------------------------                       -------------
  Compose screens                                 httpd.bend   HTTP/1.1, one task/connection
  AppViewModel                                    api.bend     request parse, token, Range
  CoreApi  <-- HTTP on 127.0.0.1:<ephemeral> --->  store.bend   shares/history/playlist/config
  MpvController (libmpv)                          serve.bend   FTP / WebDAV byte pump
  NativeSmbStream -> libbpstream.so               api/smbinfo  one-shot SMB credentials
  (libsmb2, one handle, local seek, 256 KiB reads)
  PlaybackService (foreground)
```

For `smb://` media the app resolves the opaque URI once with `GET /api/smbinfo`
and hands mpv a `bpsmb://` URL. `android/native/bpstream.c` registers that
protocol with `mpv_stream_cb_add_ro()`: mpv gets a real seekable file pointer,
seeks are local `smb2_lseek()` calls with no network round trip, and reads are
256 KiB pipelined by a read-ahead worker. MKV cues are parsed locally by the
demuxer instead of being fetched as HTTP ranges. FTP/WebDAV, previews and
preflight probes continue to use `/api/stream`.

Measured on device: a 43 MB SMB MP4 reaches `file-loaded` ~265 ms after the
native stream opens; a mid-file seek completes at the demuxer in the same
millisecond, shows the first frame after ~74 ms and finishes playback restart
in ~217 ms, with no new SMB connection. With `--stream-buffer-size=262144`,
libsmb2 writes 256 KiB reads **directly into mpv's buffer** (verified by
matching buffer pointers in logcat; the bridge contains no `memcpy`). MKV
Cues are parsed locally through the same handle: logcat shows matroska
seeking to `0x1c53bb6b` and "Parsing cues..." via stream-level seeks only.
See `docs/NETWORK_PLAYBACK.md`.

## Repository layout

| Path | Role |
| --- | --- |
| `android/` | Kotlin + Compose application (Gradle project, `minSdk 28`) |
| `android/app/src/main/java/app/bplay/` | UI, view-model, player and data clients |
| `core/` | Bend sources for `bpcore` (`main.bend` is the entry point) |
| `docs/API.md` | HTTP contract between the app and the core |
| `docs/ARCHITECTURE.md` | Design notes and data flow |
| `docs/NETWORK_PLAYBACK.md` | Startup/seek/EOF performance notes |
| `build_dev.ps1` | Development build helper (PowerShell, Windows host) |
| `_bendviz/` | Standalone Bend visualizer experiment; not on the playback path |

The core imports a shared Bend SMB library from `../../networking/bnet/bnet_smb`
relative to this directory. That repository must be checked out next to this
one for the core build to work (or provide the equivalent modules and adjust
the import paths).

## Requirements

- JDK 17+
- Android SDK (API 36 compile SDK) and NDK with a `clang` toolchain
- Android Gradle Plugin / Gradle wrapper (included)
- Bend compiler (`bend`) on `PATH`
- Python 3 (used by the build script for a generated-source patch)
- The shared Bend SMB library described above

The Gradle build pulls `libmpv` from Maven (`dev.jdtech.mpv:libmpv`). The
native SMB bridge additionally needs `mpv/client.h` + `mpv/stream_cb.h` from a
local mpv checkout and C `libsmb2` built for `arm64-android` (a vcpkg port is
available); see [Native SMB bridge](#native-smb-bridge).

## Building

Set `ANDROID_HOME` (or `ANDROID_SDK_ROOT`) to your Android SDK, then from the
repository root:

```powershell
# Optimised (-O2) native core + debug APK
.\build_dev.ps1

# Faster -O0 core (compiles quickly, slower at runtime)
.\build_dev.ps1 -FastCore

# Force a native-core rebuild even if sources are unchanged
.\build_dev.ps1 -ForceCore
```

The script hashes the Bend sources and only regenerates/recompiles
`libbpcore.so` when they change; Kotlin changes go through Gradle's incremental
build. Debug APK output:

```
android/app/build/outputs/apk/debug/app-debug.apk
```

To install on a connected device:

```powershell
adb install -r android\app\build\outputs\apk\debug\app-debug.apk
```

If your SDK layout differs, set `CLANG` to the full path of the NDK `clang`
executable. Create `android/local.properties` with `sdk.dir=<path to SDK>` if
Android Studio/Gradle cannot discover the SDK (this file is gitignored).

### Native SMB bridge

`smb://` playback is served by `libbpstream.so`, built from
`android/native/bpstream.c`. It registers `bpsmb://` in libmpv and uses one
libsmb2 connection/fid with local seeks and 256 KiB read-ahead. Build and
install it before the Gradle step:

```powershell
# Requires: NDK 27, mpv headers at C:\Build\media\mpv\include,
#           libsmb2 at C:\Build\systems\vcpkg\installed\arm64-android
vcpkg install libsmb2:arm64-android --triplet arm64-android
.\build_native.ps1
```

The script writes `android/app/src/main/jniLibs/arm64-v8a/libbpstream.so`
(gitignored, like `libbpcore.so`). `build_dev.ps1` then packages it into the
APK. Without it the app still builds, but SMB playback falls back to the HTTP
proxy path via the `runCatching` guards.

## Configuration and credentials

Shares are added in the app UI. The core stores share definitions, history and
playlist data in its own data directory. Passwords are stored separately from
the share list and are never included in settings backups.

The core generates a per-install bearer token on first launch. Loopback
requests from the app are allowed automatically; LAN clients must present the
token (`X-BPlay-Token` header or `token` query parameter) when using the
streaming endpoints. See `docs/API.md`.

## Security notes

- Do not commit real share passwords, tokens or device data. Runtime files
  (`*.tsv`, `media_token`, `config.tsv`) and local properties are gitignored.
- The debug APK isSigned with the default debug key and is not for release.
- `core/t_*.bend` files are standalone smoke tests with placeholder hosts and
  credentials; supply your own values locally before running them.

## Known limitations

- ARM64 (`arm64-v8a`) is the only packaged native core target.
- The core streams one 64 KiB SMB READ at a time; some NAS servers close the
  session on larger READs. Each HTTP range is capped to keep the stream alive.
- Stream responses use HTTP keep-alive. The SMB session **and open file
  handle** stay alive across ranges, so a seek on the same file only needs a
  new byte window — no new login or `CREATE` (the same design as VLC's
  local `smb2_lseek`). Measured locally: a seek to byte 526,700,000 on an
  already-open connection took 1.4 ms to first byte, 26 ms total, with
  **zero new TCP connections**.
- Large ranges are split into concurrent windows, each fetched over its own
  SMB session and written to the client in order; the original session and
  file handle are then handed to the keep-alive loop. `config.tsv` key
  `parallel_ranges` controls the window count: unset/0 defaults to 2, `1`
  forces a single session, `4`/`8` are also supported. With an -O2 core on
  a Wi-Fi NAS link, a 4 MiB range averaged 2.81 s with fresh sessions,
  1.02 s with 2 parallel workers, and 0.96 s with 4.
- WebDAV over HTTPS is not implemented yet.
- Files with very large embedded attachments (e.g. tens of MB of subtitle
  fonts) take proportionally longer to open over a slow network.

See `docs/NETWORK_PLAYBACK.md` for the rationale behind the buffering and
range settings.
