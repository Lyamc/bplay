# BPlay architecture

BPlay is a LAN media player with a Bend-first core and a thin Android shell.
This document describes the target architecture and marks which parts are
already wired in this tree versus still on the migration path.

## Target architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│ Thin platform shell (Android Kotlin/NativeActivity, Desktop host)   │
│  • ANativeWindow / Surface, SAF FD acquisition, lifecycle           │
│  • renders a coalesced UiSnapshot (≤60 Hz)                          │
└───────────────────────────────┬─────────────────────────────────────┘
                                │ in-process C ABI / JNI (no child process,
                                │ no loopback HTTP)
                                ▼
┌─────────────────────────────────────────────────────────────────────┐
│ bplay engine (Bend + effects)                                       │
│  domain reducer, storage (bdb), network control plane, stream       │
│  coordinator, telemetry ring, visualizer; on-demand cast HTTP server │
└───────────────────────────────┬─────────────────────────────────────┘
                                │ Bend C effects (core/effs/)
                                ▼
┌─────────────────────────────────────────────────────────────────────┐
│ Portable native effects (C11, no Android framework types)           │
│  stream_smb.c   async pipelined SMB2, cancel_fn, session pool       │
│  stream_fd.c    bpfd:// over pread64/fstat64                         │
│  stream_ftp.c   seekable bpftp:// (64-bit REST, PASV/data poll)      │
│  stream_dav.c   seekable bpdav:// (HTTP Range, keep-alive)           │
│  mpv_host.c     direct libmpv C API, event thread, screenshot-raw    │
│  mpv_jni.c      MpvNative JNI (no MPVLib, no reflection)             │
│  tls_jni.c      Android platform TLS for HTTPS WebDAV                │
│  host_abi.c     bplay_init/dispatch/attach_window/open_fd/shutdown   │
│  io_buf.c       native byte buffer for bulk transfer                 │
│  net_sys.c      getaddrinfo/TCP/UDP/multicast helpers                │
└─────────────────────────────────────────────────────────────────────┘
```

## Current migration state

| Area | State in this tree | Next step |
| --- | --- | --- |
| SMB playback | **Wired.** `libbplay_engine.so` registers `bpsmb://`; opaque tokens; async pipelined reads; `cancel_fn`; session pool | benchmark on device against VLC |
| Local SAF files | **Wired.** `bpfd://<detached fd>`; no cache copy | none |
| FTP / WebDAV playback | **Wired through the native effects** for `ftp://`, `ftps://`, `http(s)://` media; HTTPS uses Android's platform TLS via `TlsBridge` | supply `bp_tls_*` on desktop |
| mpv host | **Wired for the main player.** `MpvController` uses `MpvNative` + `mpv_host.c`; no reflection or MPVLib wrapper | move PreviewPlayer/ExportWorker to the same host |
| Storage | **Core + Android settings are in `bplay.wal`.** `store.bend` uses `core/db.bend`; `AppPrefs`/`ProfileStore` use `BendPrefs`, which appends the same bdb WAL records from JNI. Legacy SharedPreferences are imported once | remove `CoreProcess`/`CoreApi` once browse/history requests move in-process |
| Business logic | `engine_cmd.bend` handles `ping`, shares/history/playlist CRUD; `engine_browse.bend` is linked and handles SMB browse (FTP/DAV fall back to CoreApi); `engine_loop.bend` + `engine_ipc.c` run in-process; `BPlayEngine` JNI calls it | validate on a debug device, link browse, then delete `CoreApi`/`CoreProcess` |
| Telemetry | pure `core/telemetry.bend` ring + proof/test; live Settings HUD reads it | feed native stream events into the ring |
| UI shell | Compose + `PlaybackService` | Phase 5 thin shell |

## Native stream protocols

### `bpsmb://<token>`

`core/effs/stream_smb.c` is a drop-in replacement for the former
`android/native/bpstream.c` (now removed):

- 2–4 concurrent `smb2_pread_async()` READs at 256 KiB (clamped to the
  negotiated `smb2_get_max_read_size`, 64 KiB–512 KiB), driven by a `poll()`
  loop;
- a completed-chunk ring, so a sequential read returns without waiting for a
  new RTT;
- `cancel_fn` sets `cancelled` and writes a self-pipe; close/seek abandons
  in-flight work immediately;
- a failed large READ shrinks to 64 KiB, reopens the fid and retries the same
  offset instead of returning `-EIO`;
- sessions are pooled by `(host, port, share, user, domain, pass)` with a 60 s
  idle TTL and reconnect-on-error;
- the URL is opaque: `bpsmb://<token>`. Credentials are registered through
  `bpsmb_token_add()` / `NativeSmbStream.addToken()` and revoked on stop.

### `bpfd://<fd>`

`core/effs/stream_fd.c` reads a detached `ParcelFileDescriptor` with `pread64`
and reports size via `fstat64`. The SAF path (`LocalMedia.openFd`) no longer
copies multi-GB files into the cache.

### `bpftp://<token>` / `bpdav://<token>`

`stream_ftp.c` keeps one control connection and opens the data socket lazily;
`REST <uint64>` supports seeks past 4 GiB. `stream_dav.c` keeps an HTTP/1.1
connection alive, sends `Range: bytes=<64-bit>-`, handles 206/200 and chunked
responses, and coalesces seeks until the next read. HTTPS uses the platform
TLS bridge (`TlsBridge.kt` -> `tls_jni.c`) with the system trust store and
`endpointIdentificationAlgorithm = "HTTPS"`; desktop builds can provide the
same `bp_tls_*` API with OpenSSL/mbedTLS.

## Engine ABI

`core/effs/bplay_engine.h` defines the stable in-process boundary:

```c
int bplay_init(const char *data_dir, const char *cache_dir, const BplayCallbacks *cb);
int bplay_dispatch(const char *cmd_json);
int bplay_attach_window(void *native_window, int w, int h);
int bplay_open_fd(int fd, const char *display_name, const char *kind);
int bplay_token_smb(...); int bplay_token_ftp(...); int bplay_token_dav(...);
void bplay_shutdown(void);
```

Commands execute on the engine thread; `on_snapshot` receives one coalesced
JSON snapshot at most every 16 ms and only when state changes. This removes
the 29-property `main.post` storm from `MpvController`.

## Persistence

The target store is one `bdb` database (`bplay.wal` / `bplay.dat`): `shares`,
`history`, `playlist`, `favourites`, `settings`, `profiles`, `media_prefs`,
`thumbs`, with credentials encrypted by `bdb_engine/Crypto.bend`. Until
Phase 2 lands, the Bend core still uses the legacy TSV files and Kotlin still
uses `SharedPreferences`; the new `core/domain.bend` put/lookup model and its
proofs are the storage contract the migration targets.

## Verification

```powershell
bend PROOF.bend --check-only     # ALL PROOFS CHECK
bend PROOF.bend                  # runtime law suite
bend core/t_domain.bend          # domain smoke test
bend core/t_uri.bend             # URI smoke test
bend core/t_telemetry.bend       # telemetry ring smoke test
.\build.ps1 -EffectsOnly -SkipAndroid -SkipProofs   # compile/link effects
```

`core/domain.bend`, `core/uri.bend` and `core/telemetry.bend` are pure and
`@unsafe`-free; `bend <file> --check-only` passes for each.

## Security model

- No credentials in playback URLs, UI state, logs or backups; URLs carry an
  opaque token that is revoked on stop.
- Passwords are only in the core store (until bdb AEAD encryption lands) and
  cross the native token table in memory.
- Path joins reject `..` (`core/uri.bend` + `serve.bend`).
- Local `file://` streaming stays disabled in the core; SAF files use the
  detached-fd protocol.
