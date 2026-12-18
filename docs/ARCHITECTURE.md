# BPlay architecture

BPlay is a LAN media player with a Bend-first core and a thin Android shell.
The engine runs in-process inside the app; playback never goes through a child
process or loopback HTTP for in-app calls.

## Layers

```
+---------------------------------------------------------------------+
| Thin platform shell (Android Kotlin/Compose, Desktop C host)        |
|  - Surface / ANativeWindow, SAF FD acquisition, lifecycle           |
|  - renders coalesced UiSnapshot (<= 60 Hz)                          |
+---------------------------------+-----------------------------------+
                                  | in-process C ABI / JNI
                                  v
+---------------------------------------------------------------------+
| bplay engine (Bend + C effects)                                     |
|  storage (bdb) - policy modules - network browse - telemetry - viz  |
+---------------------------------+-----------------------------------+
                                  | Bend C effects (core/effs/)
                                  v
+---------------------------------------------------------------------+
| Portable native effects (C11, no Android framework types)           |
|  stream_smb.c   async pipelined SMB2, cancel_fn, session pool       |
|  stream_fd.c    bpfd:// over pread64/fstat64                        |
|  stream_ftp.c   seekable bpftp:// (64-bit REST, PASV/data poll)     |
|  stream_dav.c   seekable bpdav:// (HTTP Range, keep-alive)          |
|  mpv_host.c     direct libmpv C API, event thread, screenshot-raw   |
|  mpv_jni.c      MpvNative JNI (no MPVLib, no reflection)            |
|  tls_jni.c      Android platform TLS for HTTPS WebDAV               |
|  host_abi.c     bplay_init/dispatch/attach_window/open_fd/shutdown  |
|  io_buf.c       native byte buffer for bulk transfer                |
|  net_sys.c      getaddrinfo/TCP/UDP/multicast helpers               |
+---------------------------------------------------------------------+
```

## Pure Bend modules

The rules and state machines live in total, `@unsafe`-free Bend modules under
`core/`:

| Module | Responsibility |
| --- | --- |
| `domain.bend` | key/value storage model |
| `uri.bend`, `display.bend` | media classification, safe path joins, display names, episode tags |
| `browse.bend` | folder-first sorting, filtering, search |
| `library.bend` | network connection coalescing for mixed local/network libraries |
| `queue.bend` | playback queue and end-of-item actions |
| `subs.bend`, `lrc.bend` | subtitle ranking and timed lyrics parsing |
| `cruise.bend` | adaptive cache pacing |
| `metadata.bend` | SSRF-safe outbound URL policy |
| `thumbs.bend` | deterministic thumbnail keys and fit policy |
| `telemetry.bend` | bounded telemetry sample ring |
| `viz.bend` | pure band-to-bar policy and legacy synthetic fallback (UI uses the real Android visualizer tap) |
| `discovery.bend` | LAN host merge/sort |
| `backup.bend` | store export/import |
| `db.bend`, `store.bend`, `migrate.bend` | unified `bplay.wal` storage and one-time legacy import |
| `engine_cmd.bend` | storage, policy and display engine commands |
| `engine_browse.bend` | SMB/FTP/WebDAV browse, subtitles, share tests |
| `engine_loop.bend` | cooperative in-process command loop |

### Engine commands

The Android shell sends tab-separated commands to the in-process Bend engine
and receives JSON responses. UI-side rules are exposed as policy commands:

| Command | Module |
| --- | --- |
| `display.name\t<urlencoded>` | `core/display.bend` |
| `browse.order\t<mode>\t<query>\t...` | `core/browse.bend` |
| `thumb.names\t<uri>\t<title>` | `core/thumbs.bend` |
| `telemetry.push/read/clear` | `core/telemetry.bend` |
| `viz.pulse\t<tick>` | `core/viz.bend` |
| `discover` | `core/discovery.bend` |

## Engine ABI and command loop

`core/effs/bplay_engine.h` defines the in-process boundary:

```c
int bplay_init(const char *data_dir, const char *cache_dir, const BplayCallbacks *cb);
int bplay_dispatch(const char *cmd_json);
int bplay_attach_window(void *native_window, int w, int h);
int bplay_open_fd(int fd, const char *display_name, const char *kind);
int bplay_token_smb(...); int bplay_token_ftp(...); int bplay_token_dav(...);
void bplay_shutdown(void);
char *bplay_call(const char *cmd, int timeout_ms);
```

MPV/snapshot commands execute on the engine thread; `on_snapshot` receives one
coalesced JSON snapshot at most every 16 ms and only when state changes.

The Bend command loop (`core/effs/engine_ipc.c` + `core/engine_loop.bend`)
tags every request with a 64-bit id and matches replies by id. A timed-out
caller is removed from the queue or cancelled so a late reply is discarded
instead of going to another caller. `Engine.next` is cooperative: it parks the
loop fiber on a host wake pipe while waiting for commands, which lets the IO
scheduler run spawned network fibers. Network commands (`browse`, `subtitles`,
`smbinfo`, `shares.test`, `discover`, `probe`, `read.text`) run on spawned
fibers with a preloaded share list; storage and policy commands stay on the
loop thread. Storage commands and the Android settings writer take a shared
cross-writer `flock` on `bplay.wal.lock`.

## Stream protocols

### `bpsmb://<token>`

`core/effs/stream_smb.c` registers an mpv stream callback and resolves an
opaque token to the share credentials in an in-memory table:

- 2–4 concurrent `smb2_pread_async()` reads at 256 KiB (clamped to the
  negotiated read size), driven by a `poll()` loop;
- a completed-chunk ring so sequential reads return without waiting for a new
  RTT;
- `cancel_fn` sets a flag and writes a self-pipe; close/seek abandons in-flight
  work immediately;
- a failed large read shrinks to 64 KiB, reopens the file and retries the same
  offset;
- sessions are pooled by `(host, port, share, user, domain, pass)` with a 60 s
  idle TTL and reconnect-on-error;
- URLs contain only the token; credentials are never placed in the URL and are
  revoked when playback stops.

### `bpfd://<fd>`

`core/effs/stream_fd.c` reads a detached `ParcelFileDescriptor` with `pread64`
and reports size via `fstat64`. SAF files are never copied into the cache.

### `bpftp://<token>` / `bpdav://<token>`

`stream_ftp.c` keeps one control connection and opens the data socket lazily;
`REST <uint64>` supports seeks past 4 GiB. `stream_dav.c` keeps an HTTP/1.1
connection alive, sends 64-bit `Range` requests, handles 206/200 and chunked
responses, and coalesces seeks until the next read. HTTPS uses the platform
TLS bridge (`TlsBridge.kt` -> `tls_jni.c`) with the system trust store and
hostname verification; desktop builds can provide the same `bp_tls_*` API with
OpenSSL or mbedTLS.

## Persistence

One `bdb` database (`bplay.wal`) holds `shares`, `history`, `playlist`,
`favourites`, `settings`, `profiles`, `media_prefs`, `thumbs` and `telemetry`.
The engine and `BendPrefs` (`core/effs/bend_store.c`) share a WAL writer lock
and reload from disk after another writer changes the file.

Share passwords are encrypted with `bdb_engine/Crypto.bend`
(ChaCha20-Poly1305) using a per-install random key stored in `bplay.key` in the
app's private data directory. Legacy plaintext share rows are read
transparently and rewritten encrypted on the next save.

## Audio tap and visualizers

`MpvController` generates an audio session id in `AudioTap` and passes it to
libmpv as `--audiotrack-session-id`, so the `audiotrack` AO's AudioTrack belongs
to a session unique to BPlay. When a visualizer is enabled, `AudioTap` attaches
`android.media.audiofx.Visualizer` to that session on a private Looper thread
and publishes 20 Hz analysis frames: 32 log-spaced FFT bands (40 Hz–16 kHz),
bass/mid/treble aggregates, an RMS level and a 64-point waveform. Android's
Visualizer API requires `RECORD_AUDIO`; the permission is requested only when a
visualizer is active and the tap captures BPlay's playback session, never the
microphone.

Compose `MusicDisplay` renders the bands/waveform/spectrogram/meter from
`AudioTap.frame`; `VisualizerShaderView` supplies the real `u_level`, `u_bass`,
`u_mid`, `u_treble`, `u_bands[32]` uniforms, reports shader compile/link errors
instead of failing silently, and accepts a rendered lyric bitmap through
`u_lyric`/`u_lyric_alpha` when GPU lyric compositing is enabled. `core/viz.bend`
remains as a pure policy/legacy fallback and is still covered by tests.

Audio effects use the same mpv AudioTrack session id through Android's
`AudioEffect` framework (`Equalizer`, `DynamicsProcessing`, `Virtualizer`) in
`AudioEffects.kt`, because the bundled libmpv's libavfilter is built without
filters. Equalizer bands are interpolated from the bass/mid/treble settings;
dynamics maps the selected compression mode to a compressor curve; stereo
widening/binaural map to the platform Virtualizer.

## Clip export and casting

`ExportWorker` defaults to Android `MediaExtractor` + `MediaMuxer` stream copy
of selected audio/video tracks into an MP4 with optional trim (video starts on
the next sync frame at/after the requested start; timestamps are rebased to
zero). When re-encode is enabled, `MediaTranscoder` decodes video and audio
with `MediaCodec`, copies cropped video frames through flexible YUV `Image`
buffers, encodes H.264 (falling back to HEVC) and AAC-LC, and combines the
temporary encoded tracks into the final MP4. Network-share sources are opened
through a seekable `MediaDataSource` backed by `NativeSmbStream` stream handles
with a 512 KiB read-ahead window (token released when export closes), so
credentials never enter a URL, no local HTTP server is needed, and sequential
extractor reads do not reset the native stream pipeline. Output is written to a
cache file and then copied into the SAF destination URI. The bundled
libavcodec is decoder-only (`--disable-muxers --disable-encoders
--disable-filters`), so mpv encoding/crop is not used.

`LocalCastServer` exposes local file/content media and opaque native stream
tokens (`bpsmb://`/`bpftp://`/`bpdav://`) through an ephemeral, random-path HTTP
server with Range support. `NativeSmbStream.openStream/read/seek/size/close`
reuse the existing stream callback implementations without an mpv handle; the
same loopback-only server path lets cover art read embedded pictures from LAN
share audio. Direct unauthenticated HTTP(S) cast items are passed straight to
the renderer. Selected renderer UDN is persisted in settings.

## UI shells

The Android app is built from one source tree with two Gradle `shell` flavors:

- **Compose** (`compose`, default): `MainActivity` is the launcher and owns the
  Compose screens, persistent mini player, player controls and settings.
- **SDF** (`sdf`): deliberately a focused diagnostic shell, not a second full
  front end. `SdfActivity` hosts a compact raymarched OpenGL ES 3.0 surface
  (`app/bplay/sdf/BPlaySdfView.java`) driven by the shared `AudioTap`, displays
  live FPS/GL/engine/audio diagnostics from the shared `AppViewModel`, and
  forwards media intents/open-app actions to `MainActivity`. Browsing,
  queue/playback UI and settings are maintained only in the Compose shell.

Both flavors use application id `app.bplay`, and `PlayerHolder` keeps one
libmpv instance per process. The Android shell is split into focused files
(`SettingsScreen` + tab files/common options, `PlayerScreen` + `PlayerControls`,
`AppViewModel` + `ShaderManager`/`PlayerSettingsController`).

## Verification

```powershell
bend PROOF.bend --check-only     # ALL PROOFS CHECK
bend PROOF.bend                  # runtime law suite
bend PROOF.bend --verdict        # proven-kernel recheck when bendtt is installed
.\build.ps1 -Check               # proofs + local tests + Compose debug APK
.\build.ps1 -Check -Sdf          # proofs + local tests + SDF debug APK
.\build.ps1 -NativeSmoke         # desktop engine-loop smoke test
```

Every local test module uses `core/testing.bend` assertions and exits non-zero
on mismatch. `core/domain.bend`, `core/uri.bend`, `core/telemetry.bend` and
the other pure policy modules are `@unsafe`-free.

## Security model

- No credentials in playback URLs, UI state, logs or backups; URLs carry an
  opaque token revoked on stop.
- Share passwords are encrypted at rest in `bplay.wal`; the key lives in the
  app-private `files/core/bplay.key` protected by the Android sandbox. Secrets
  cross the native token table in memory only.
- Cleartext HTTP remains enabled for LAN WebDAV/DLNA and local media; HTTPS
  uses system trust anchors only.
- Path joins reject `..` and backslash traversal (`core/uri.bend`,
  `core/engine_browse.bend`).
- Local `file://` streaming stays disabled in the core; SAF files use the
  detached-fd protocol.
- The audio visualizer uses a session-scoped Visualizer effect on BPlay's own
  AudioTrack session (generated via `AudioManager.generateAudioSessionId()`) and
  does not record microphone input.
