# BPlay architecture

BPlay is a LAN media player. The Android app is the UI and decoder. A
Bend-compiled native process (`bpcore`) is the share browser, credential
store, and ranged HTTP proxy in front of SMB2, FTP, and WebDAV.

```
  ┌─────────────────────────────────────────────────────────────┐
  │ Android process (app.bplay)                               │
  │                                                             │
  │  Compose screens ──► AppViewModel ──► CoreApi (loopback)    │
  │        │                   │                                │
  │        │                   ├── CoreProcess (libbpcore.so)   │
  │        │                   ├── AppPrefs / ProfileStore      │
  │        ▼                   ▼                                │
  │  SurfaceView ◄── MpvController (libmpv) ◄── PlayerHolder    │
  │                      ▲                                      │
  │                      └── PlaybackService (foreground)       │
  └──────────────────────┼──────────────────────────────────────┘
                         │ HTTP/1.1  127.0.0.1:<ephemeral>
                         │ GET /api/stream?uri=smb://<id>/…
                         ▼
  ┌─────────────────────────────────────────────────────────────┐
  │ bpcore  (Bend, shipped as jniLibs/arm64-v8a/libbpcore.so)   │
  │                                                             │
  │  httpd.bend  one task per TCP connection, Connection: close │
  │  api.bend    request parse, token, Range header             │
  │  store.bend  shares.tsv / history.tsv / playlist / config   │
  │  serve.bend  scheme dispatch + byte pump                    │
  │       ├── smb-lib SMB2 (NTLMv2, optional SMB1)              │
  │       ├── ftp.bend  PASV + REST/RETR                        │
  │       └── dav.bend  GET with Range, de-chunk                │
  └──────────────────────┬──────────────────────────────────────┘
                         │ SMB :445 / FTP :21 / HTTP :80
                         ▼
                    NAS / share host
```

## Repository layout

| Path | Role |
| --- | --- |
| `android/` | Kotlin + Compose app, `minSdk 28`, `applicationId app.bplay` |
| `android/app/src/main/java/app/bplay/` | UI, view-model, player, data clients |
| `android/app/src/main/jniLibs/arm64-v8a/libbpcore.so` | Core binary packaged as a native lib so Package Manager extracts it |
| `core/` | Bend sources for `bpcore` (`main.bend` entry, version `0.2.0`) |
| `../smb-lib/` | Shared Bend SMB2/SMB1, crypto, URI/range helpers |
| `docs/API.md` | HTTP contract the app and core share |
| `_bendviz/` | Standalone visualizer experiment, not on the playback path |

Local files are **not** streamed through the core. `file://` on `/api/stream`
returns 403. SAF `content://` items are copied into `cacheDir/local` and
opened by mpv as a real file (`LocalMedia`).

## Android process

### UI

`MainActivity` is a single-activity host. `AppViewModel.screen` selects one of:

- `HomeScreen` — shares, recents, now-playing card, live mini-player
- `LibraryScreen` — local / tagged library
- `BrowserScreen` — folder listing for a share URI
- `PlayerScreen` — full-screen SurfaceView + controls
- `SettingsScreen` — quality profiles, cache, shaders, live preview

Compose reads `StateFlow`s from the view-model and `MpvController.state`.
The same `MpvController` is reused when the surface moves (player ↔ home
card ↔ settings preview) via a deferred detach in `MpvController` so the
video output is not torn down during the handoff.

### AppViewModel

`AppViewModel` owns:

- `CoreProcess` / `CoreApi` lifecycle
- share CRUD, browse (stale-while-revalidate cache, 40 folders)
- playback queue, resume prompt, history, favourites
- quality profiles (`ProfileStore` + `QualityPresets`)
- subtitle sibling fetch (delayed 5s so it does not compete with first frame)
- DLNA cast (`CastController`)
- export (`ExportWorker`, a second libmpv instance in encode mode)

Playback start (`playCurrent`):

1. Resolve a URL. Network items become `http://127.0.0.1:<port>/api/stream?uri=…`.
2. `MpvController.setMedia(url, title, startAt)`.
3. No preflight probe — an extra SMB session delayed first frame. Failures
   are explained later by `probeStream` (`Range: bytes=0-0`) after mpv errors.
4. Apply remembered audio/sub track ids, delays, loop policy.
5. Start `PlaybackService` so the process survives background audio / PiP.

### Player

`PlayerHolder` is a process-wide singleton around `MpvController`.
`PlaybackService` is a `mediaPlayback` foreground service that keeps that
instance alive and publishes notification transport controls.

libmpv (`dev.jdtech.mpv:libmpv:1.0.0`) is configured in `MpvController.configure`:

| Option | Default intent |
| --- | --- |
| `vo=gpu`, `gpu-context=android` | GLES video |
| `ao=audiotrack,opensles` | Android audio |
| `hwdec` | from settings (`auto-safe` default) |
| `cache=yes`, `cache-secs=15` | always on except explicit low-latency |
| `demuxer-max-bytes` | `max(cacheMb, 256) MiB` |
| `demuxer-readahead-secs` | settings, default `2` |
| `cache-pause=yes`, `cache-pause-wait=1` | pause until ~1s is buffered |
| `demuxer-cache-wait=no` | do not block seeks until the cache is full |
| `audio-buffer=1.0` | ride out short network gaps |
| `keep-open=yes` | hold last frame at EOF |

Seeks default to keyframe (`absolute`, not `absolute+exact`) so a network
seek is one range request plus decode, not an extra exact-byte pass.
A 3s `seekGuardUntil` window ignores `eof-reached` so a near-end scrub is
not treated as “video finished”.

A second muted looping `PreviewPlayer` is used only in Settings.

### Data on device

| Store | Contents |
| --- | --- |
| `SharedPreferences` `bplay_prefs` | `Settings` (cache, hwdec, shaders, …) |
| `filesDir/core/` | core data dir + `media_token` (64 hex chars) |
| `filesDir/bin/bpcore` | executable copy if `libbpcore.so` is noexec |
| History thumbnails | JPEG frames captured from mpv |
| Profile JSON | user quality presets |

## Core process

`CoreProcess` picks a free TCP port, launches `libbpcore.so --port=N --data=…`,
and waits up to ~8s for `GET /api/ping`. Environment:

- `BPLAY_TOKEN` — bearer required off-loopback
- `BPLAY_LOCAL_IP` — subnet for NetBIOS discovery
- `BPLAY_ALLOW_SMB1` / `BPLAY_ALLOW_NTLMV1` — from settings
- bind address `0.0.0.0` (override `BPLAY_BIND`) so DLNA can pull `/api/stream`

The HTTP server (`httpd.bend` + `main.bend`) accepts in a fuel-bounded loop
and `IO.spawn`s one task per connection. Every response sets
`Connection: close`. There is no keep-alive and no connection pool to the
backend.

Authorization (`main.bend` `authorize`): loopback (`Host: 127.0.0.1`) or a
matching `X-BPlay-Token` / `?token=` gets the full API. Anyone else gets
403. Cast URLs include `token=` because renderers cannot set the header.

Persistence (`store.bend`) is TSV files rewritten per request. Tasks do not
share mutable Bend state; affine values plus file IO are the store.

### Stream path

`GET /api/stream?uri=…` (`serve.bend`):

1. Parse `smb://<share-id>/<path>` (or `ftp://`, `http://`).
2. Look up the share in `shares.tsv`. Path is joined with `safe_join`
   (rejects `..` / escape).
3. Open a **new** backend session:
   - SMB: `smb_connect` (negotiate, NTLMv2, tree connect) → `smb_create`
   - FTP: control login + `SIZE` + `REST`/`RETR` on a PASV data socket
   - WebDAV: `HEAD`/`size` then `GET` with `Range: bytes=<offset>-`
4. Parse `Range` (`smb-lib/net.bend` `Rng{start: U32, end: U32, want}`).
5. Reply `206` with `Content-Range` / `Accept-Ranges: bytes`.
6. Pump bytes. SMB reads are capped at **64 KiB** because Samba rejects
   larger `READ` with `STATUS_INVALID_PARAMETER` (treated as EOF).
7. Optional bandwidth cap (`bandwidth_kbps`) and soft pace (`cache_pace`).
8. Close the player socket, then close the backend file and session.

`HEAD` is supported for headers only. `/api/raw` is the same pump with no
Range (subtitles, nfo, images).

Browse, subtitle sibling listing, share test, and NetBIOS host discovery
share the same clients.

## Playback data path

```
NAS  --SMB2 64KiB reads-->  bpcore  --HTTP 206-->  libmpv demuxer cache
                                                     │
                                                     ▼
                                              hwdec / lavc  →  gpu VO
                                              audiotrack AO
```

mpv treats the core as a generic HTTP file. Typical MKV open:

1. `GET` with `Range: bytes=0-` to learn size and read the header.
2. A second `GET` near EOF for cues/index (new TCP + new SMB session).
3. A third `GET` at the first cluster / resume offset.

Each of those is a full core request because of `Connection: close`.

## Security model

- Per-install bearer token, owner-only file.
- Core `file://` streaming disabled (arbitrary local-file read).
- Path join rejects traversal.
- `NetworkSafety` allowlists outbound HTTP (metadata, shaders, DLNA).
- Cleartext is permitted (`network_security_config.xml`) because the core,
  DLNA, and LAN shares are HTTP. Trust anchors are system CAs; debug builds
  also trust user CAs.
- Passwords live in `shares.tsv` on device; they are never returned by
  `GET /api/shares` (`hasPass` only).

## Related surfaces

- **Cast:** SSDP discovery + AVTransport SOAP. The renderer fetches
  `http://<phone-lan-ip>:<port>/api/stream?uri=…&token=…`.
- **Export:** separate libmpv with `--o=` for trim/crop/transcode.
- **Shaders:** GLSL files in assets / user files, applied as mpv `glsl-shader`.
- **Visualizer:** `_bendviz` and `VisualizerShaderView` for audio-only display.

## Constraints that shape behaviour

These are load-bearing for playback performance (see
[`NETWORK_PLAYBACK.md`](NETWORK_PLAYBACK.md)):

1. HTTP `Connection: close` — every mpv range is a new backend login.
2. HTTP `Range` start/end and FTP/DAV sizes are `U32` — files ≥ 4 GiB and
   seeks past 4 GiB are not representable.
3. SMB payload is 64 KiB per round trip.
4. mpv cache-pause (~1 s) plus a 256 MiB demuxer cache are how the UI
   hides those round trips once playback is rolling.
5. First-load subtitle listing is deferred 5 s so it does not steal the
   first SMB session from the video stream.
