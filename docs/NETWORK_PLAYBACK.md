# Network playback

BPlay plays network media through native mpv stream effects rather than an
HTTP proxy. The notes below describe the current implementation and the
baseline measurements that motivated it.

## SMB: native, seekable stream

`smb://` media is resolved through the in-process Bend engine and handed to
mpv as an opaque `bpsmb://<token>` URL. `core/effs/stream_smb.c` registers the
protocol with `mpv_stream_cb_add_ro()` and services it from one long-lived
libsmb2 session/file handle:

- **Native SMB access** â€” libsmb2 runs in the player process; there is no HTTP
  layer between mpv and the file.
- **Seek is local** â€” `smb2_lseek()` changes an offset locally; no TCP packet
  or SMB CREATE is sent for a seek. mpv's demuxer owns the file pointer and
  parses index/cue structures locally.
- **Pipelined reads** â€” 2â€“4 concurrent `smb2_pread_async()` reads at 256 KiB
  (clamped to the negotiated server maximum) fill a completed-chunk ring. A
  failed large read falls back to 64 KiB and retries the same offset.
- **Cancellation** â€” `cancel_fn` sets a flag and wakes a self-pipe so close or
  seek abandons in-flight work immediately.
- **Session reuse** â€” sessions are pooled by host/share/credentials with an
  idle TTL and reconnect on error.
- **No credentials in URLs** â€” `bpsmb://` URLs carry an opaque token; the
  native token table holds credentials in memory. The Bend `smbinfo` JSON is
  parsed in `bplay_jni.c` and registered directly into the native table, so the
  saved password never crosses into Kotlin source. Token ownership is scoped:
  playback switches revoke only the active playback stream and its subtitle
  tokens, while cast/export/cover-art ephemeral tokens survive until released
  by their owner (and `LocalCastServer.stop()` closes the listener and all
  active client sockets).

Zero-copy: mpv's `stream_cb` read callback fills a caller-owned buffer. With
`--stream-buffer-size=262144`, the bridge passes that pointer to
`smb2_read()`/`smb2_pread_async()` directly; there is no intermediate copy in
`stream_smb.c`. The I/O runs on the stream's worker threads while the demuxer
thread waits on a condition variable.

Local SAF files use `bpfd://<fd>` over `pread64` (no cache copy), and
FTP/WebDAV use `bpftp://` / `bpdav://` with 64-bit offsets and HTTP Range
keep-alive.

## mpv buffering defaults

`MpvController.applyVideoSettings` sets:

- `cache=yes`, `cache-secs=15` (low-latency mode is the opt-out)
- demuxer cache â‰¤ 256 MiB forward and back
- `demuxer-readahead-secs` default 2
- `cache-pause=yes`, `cache-pause-wait=1` â€” playback waits for ~1 s of cache
  at start and after a seek
- `demuxer-cache-wait=no` â€” a seek does not wait for the cache to fill
- `audio-buffer=1.0` â€” covers short gaps
- seeks are keyframe (`absolute`), not exact, unless requested

## Baseline measurements

The numbers below were captured against an anonymised local SMB server
(`nas.example.com`, share `share`) on an Android arm64 device. They describe
the pre-async stop-and-wait path and are kept as the baseline for the current
implementation.

```
connect=0 (58 ms)
open ok size=45508323 (77 ms)
read256=262144 (58 ms)
lseek=20971520 (0 ms) cur=20971520
read_after_seek=262144 (60 ms)
total=205 ms
```

App-level log excerpt (43 MB MP4 over SMB):

```
mpv  [stream_callback] Opening bpsmb://...
bpsmb open nas.example.com://share/sample.mp4 size=45508323 chunk=262144
mpv  Opening done: bpsmb://...   (222 ms after open)
mpv  event: file-loaded          (291 ms after open)
```

Seek from ~6 MB to ~33 MB while playing:

```
[lavf] queuing seek to 511.221 -> seek done   (same millisecond)
[stream_callback] stream level seek from 6030493 to 33579777
[cplayer] first video frame after restart shown   (+74 ms)
[cplayer] playback restart complete @511.23       (+217 ms)
```

There was no second `bpsmb open` and no new SMB connection for the seek: the
seek was a local offset change on the existing file handle.

Zero-copy verification (first reads):

```
bpsmb read[1] nbytes=262144 cap=262144 mpv_buf=0xb4000070d214f000 -> smb2_read DIRECT
bpsmb smb2_read DIRECT buf=0xb4000070d214f000 len=262144 n=262144 (no intermediate buffer)
```

Local cue indexing (MKV, 985 MB, same stream):

```
bpsmb open ... size=984901258 chunk=262144 (zero-copy bridge)
[mkv] Seeking to 984887724 to read header element 0x1043a770.
[stream_callback] stream level seek from 262144 to 984887724
[mkv] Seeking to 984888425 to read header element 0x1c53bb6b.
[mkv] Parsing cues...
[stream_callback] stream level seek from 984901258 to 2071
[demux] Detected file format: Matroska
event: file-loaded
```

## Diagnosis notes

- `cache-pause-wait=1` controls startup latency: BPlay waits for roughly one
  second of cache before unpausing to avoid audio underruns on slow links.
- `cache_refresh=smooth` paces reads toward a target kB/s; bursty (default)
  does not sleep.
- A non-zero `bandwidth_kbps` cap below the stream bitrate will cause
  rebuffering, including near EOF.
- `keep-open=yes` holds the last frame; `eof-reached` triggers the configured
  end action. A near-end seek can look like EOF if it takes longer than the EOF
  guard on a slow link.
- Seek/stop cancellation latency is bounded by `cancel_fn`; stalled reads are
  abandoned without waiting for the SMB timeout.

## Profiling

On a connected Android device, filter stream and mpv logs with:

```powershell
adb logcat -d -s bplay bpsmb mpv | Select-Object -Last 80
```

`MpvController` exposes cache-speed, demuxer-cache-duration,
paused-for-cache, time-pos and eof-reached in diagnostics. The benchmark
methodology is in [`docs/BENCHMARKS.md`](BENCHMARKS.md).
