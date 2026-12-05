# Network playback performance

> **Current implementation (Phase 1).** SMB playback now runs through
> `core/effs/stream_smb.c`: 2–4 concurrent `smb2_pread_async()` reads into a
> completed-chunk ring, a session/tree pool, a `cancel_fn` self-pipe, and a
> transparent 64 KiB fallback. The stop-and-wait numbers below are the
> **pre-change baseline** kept for comparison; re-run
> `tools/bench_stream.bend` and record the results in `docs/BENCHMARKS.md`.
> Local SAF files use `bpfd://` (no cache copy); FTP/WebDAV use the native
> `bpftp://` / `bpdav://` effects. The legacy HTTP proxy remains only for
> browse/previews/diagnostics until Phases 3–4 land.

Evaluation of first load, seek, and near-EOF playback on the current
architecture (`docs/ARCHITECTURE.md`). Measurements were attempted with
`adb` against a device on the local network, but wireless debugging may
require pairing before a shell connection is accepted. The numbers below
are from the implemented path (core stream pump, mpv options, comments
that record earlier on-device failures). They are predictions of
wall-clock cost, not a universal benchmark.

To re-measure: enable Wireless debugging, `adb connect <device-ip>:<port>`,
then the script in [On-device protocol](#on-device-protocol).

## What the player actually does

### SMB: native, seekable stream

`smb://` media is no longer proxied through HTTP Range. `AppViewModel`
resolves the opaque URI once via `GET /api/smbinfo` and hands mpv a
`bpsmb://` URL. `core/effs/stream_smb.c` registers that protocol with
`mpv_stream_cb_add_ro()` and services it from **one long-lived libsmb2
context and file handle**:

- **Native SMB access** – libsmb2 (the same client VLC uses) runs in the
  player process; there is no HTTP layer between mpv and the file.
- **Seek = local lseek** – `smb2_lseek()` changes an offset locally; no TCP
  packet, HTTP request, or SMB CREATE is sent for a seek. mpv's demuxer owns
  the file pointer and parses Matroska cues locally.
- **256 KiB reads** – a worker thread pipelines 256 KiB READs into a read-ahead
  window (with a 64 KiB reconnect fallback for servers that FIN larger READs).
- **No metadata over the network per seek** – the demuxer reads headers/cues
  from the same seekable handle instead of issuing fresh ranges.

The HTTP proxy in `core/serve.bend` remains for FTP/WebDAV, previews and
preflight probes only. The analysis in the rest of this document describes
that legacy proxy path and is kept as a record of why the native path was
added.

Zero-copy: mpv's `stream_cb` read callback fills a **caller-owned** buffer.
Setting `--stream-buffer-size=262144` makes mpv call `fill_buffer()` with a
256 KiB buffer, and `stream_read_unbuffered()` writes straight into it. The
bridge passes that exact pointer to `smb2_read()`, so libsmb2 reads SMB data
directly into mpv's buffer — there is no private read-ahead window and no
`memcpy` in the bridge. The I/O runs on the bridge's worker thread, so the
demuxer thread only waits on a condition variable. (mpv still copies from
its own ring buffer into the lavf demuxer; that is internal to mpv.)

### Measured on device (2026-11-30)

Standalone arm64 libsmb2 test against the NAS, one session/fid:

```
connect=0 (58 ms)
open ok size=45508323 (77 ms)
read256=262144 (58 ms)
lseek=20971520 (0 ms) cur=20971520
read_after_seek=262144 (60 ms)
total=205 ms
```

App-level logcat (`bpsmb` bridge + mpv), 43 MB MP4 over SMB:

```
mpv  [stream_callback] Opening bpsmb://...
bpsmb open 192.0.2.10://share/sample.mp4 size=45508323 chunk=262144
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

No second `bpsmb open` and no new SMB connection were logged for the seek:
the seek was a local offset change on the existing file pointer.

Zero-copy verification (same logcat, first reads):
```
bpsmb read[1] nbytes=262144 cap=262144 mpv_buf=0xb4000070d214f000 -> smb2_read DIRECT
bpsmb smb2_read DIRECT buf=0xb4000070d214f000 len=262144 n=262144 (no intermediate buffer)
```
The pointer passed to mpv and the pointer written by libsmb2 are identical;
there is no `memcpy()` call in `stream_smb.c` (the word appears only in comments).

Local cue indexing (MKV, 985 MB, same native stream):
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
matroska/lavf seeks to the Cues element and parses it over the one local,
seekable handle — no HTTP Range request and no extra SMB connection.

Default mpv network buffer (`MpvController.applyVideoSettings`):

- `cache=yes`, `cache-secs=15` (low-latency mode is the only opt-out)
- demuxer cache ≥ 256 MiB both forward and back
- `demuxer-readahead-secs` default 2
- `cache-pause=yes`, `cache-pause-wait=1` — playback waits for ~1 s of
  cache at start and after a seek
- `demuxer-cache-wait=no` — a seek does **not** wait for the cache to fill
- `audio-buffer=1.0` — covers short gaps
- seeks are keyframe (`absolute`), not exact, unless the user asks

## First load

### Sequence (typical MKV over SMB)

```
mpv  GET Range: bytes=0-     →  core: SMB negotiate + NTLM + tree + create
                                 then 64 KiB reads of the header
mpv  GET Range: bytes=<end>- →  NEW TCP + NEW SMB session
                                 read cues / seek index at EOF
mpv  GET Range: bytes=<k>-   →  NEW session again, first cluster / resume
app  GET /api/subtitles      →  delayed 5 s (does not contend at t=0)
```

Each `GET` pays a full backend login. `httpd.bend` never keep-alives.
`serve.bend` `smb_stream` calls `B.smb_connect` on every request.

### Cost model (LAN SMB2)

Let:

- `H` = SMB handshake + tree + create (TCP + negotiate + session setup +
  tree connect + create). On a nearby NAS this is often 50–300 ms; on
  Wi‑Fi with NTLMv2 signing it is commonly 200–800 ms.
- `R` = one 64 KiB READ RTT. LAN 1–10 ms; congested Wi‑Fi 20–80 ms.
- Header / cues are small (tens to a few hundred KiB) so a handful of `R`.

Lower bound for first video frame:

```
3 × H  +  (header + cues + first GOP) / 64KiB  × R  +  cache-pause-wait
```

With `cache-pause-wait=1`, **startup cannot be under ~1 s** once the first
range is flowing, by design. The comments in `MpvController` record the
failure mode this avoids: starting on the first packet made the audio
device underrun on a slow SMB stream.

### What is already done well

- No competing `probeStream` before `loadfile`.
- Subtitle sibling listing waits 5 s.
- `cache-pause-wait=1` is a small target (not “fill 256 MiB”).
- Keyframe seek / resume avoids an extra exact range on open.

### What still hurts first load

1. **Three SMB logins for one MKV.** Keep-alive HTTP plus a cached SMB
   tree would collapse this to one handshake.
2. **64 KiB ceiling.** A 1 MiB header is 16 round trips. Harmless on
   wired gigabit; visible on Wi‑Fi.
3. **`Connection: close`** forces mpv to reopen for the EOF cue read
   even if the first response advertised the full size.

MP4 with `moov` at the front is cheaper (often one range). MKV/WebM with
cues at the tail pay the full three-session tax. That is the format
split users will feel.

## Seek

`seekTo` sends `seek <t> absolute` (keyframe). mpv closes the current
HTTP body and opens `Range: bytes=<offset>-`. The core:

1. Accepts a new TCP connection.
2. Re-reads `shares.tsv`, looks up the share.
3. `smb_connect` + `smb_tree` + `smb_create`.
4. Parses Range as **U32** start/end.
5. Sends `206` and pumps 64 KiB reads from that offset.

Then mpv waits until `cache-pause-wait` (~1 s) of demuxer cache exists
before unpausing (`paused-for-cache`).

### Expected feel

| Situation | Expected |
| --- | --- |
| Keyframe seek, cache still covering the target | near instant (no new HTTP) |
| Keyframe seek outside cache, LAN SMB | ~H + a few R + 1 s pause ≈ **1.2–2 s** |
| Exact seek (`seekMode=exact`) | extra range + decode, slower |
| Scrubbing the bar | each release is a new session; dragging should not seek every frame (the seek bar uses a single pointer loop) |

A 600 ms EOF guard was too short: a near-end seek reported `eof-reached`
and the end handler pause/play-thrashed. The guard is now **3 s** and
also checks mpv `seeking`.

`demuxer-cache-wait=no` is the right call here. Waiting for 256 MiB after
every seek on a 64 KiB pump would stall for tens of seconds.

## Playback near the end of a video

Three independent mechanisms stack here.

### 1. Empty cache + cache-pause

Once the remaining file is smaller than the readahead target, cache
duration falls toward 0. `cache-pause` then pauses whenever the buffer
drops below 1 s. The comments in `MpvController` describe the old
behaviour: a seek near EOF started with an empty cache and repeatedly
paused/unpaused while the network caught up.

With `cache-pause-wait=1` and `audio-buffer=1.0`, mid-file playback is
stable once 15 s (`cache-secs`) is filled. **The last few seconds cannot
prefill 15 s**, so the player is in the same state as a fresh seek:
small buffer, 64 KiB trickle, pause-for-cache if a READ stalls.

### 2. 32-bit Range and size

`smb-lib/net.bend`:

```
type Rng is Data:
  R{start: U32, end: U32, want: Bool}
```

`serve.bend` `resolve_end` uses **`size_lo` only**. SMB `Finfo` carries
`size_lo` and `size_hi`, and the Content-Range *total* is printed as a
u64, but the byte window actually streamed is `start..end` as U32.

Consequences:

- Files **≥ 4 GiB**: the served length wraps to `size_lo`. mpv’s
  duration/bitrate math is wrong. Playback “ends” at the 4 GiB
  boundary, which for a long movie is often the last act.
- Seeks whose byte offset does not fit in U32 (`parse_u32` on
  `bytes=N-`) do not land on the requested cluster.
- FTP and WebDAV sizes are U32 as well.

This is the strongest code-level explanation of “it falls over near the
end” on large rips. Sub-4 GiB files are not hit by this bug.

### 3. EOF signalling

`keep-open=yes` holds the last frame. `eof-reached` fires the view-model
end action (`auto` / `loop` / `ask` / `return`). Near-end seeks can
still look like EOF if they take longer than the 3 s guard (slow NAS,
SMB reconnect). That presents as a skip-to-next or an ended overlay
while the user was still scrubbing.

Closing the player socket **before** `smb_close` (`smb_fwd_done`) is
correct: `Connection: close` plus a client waiting on TCP EOF would
hang after the last byte. That hang would show up as a freeze on the
final GOP.

## Steady-state playback (middle of a file)

Once the first range is open, the same SMB session stays up and the
pump is 64 KiB reads with optional pacing.

Throughput ceiling ≈ `64 KiB / RTT`. Examples:

| Path RTT | Max pump |
| --- | --- |
| 2 ms (wired NAS) | ~32 MiB/s |
| 10 ms | ~6.4 MiB/s |
| 40 ms (busy Wi‑Fi) | ~1.6 MiB/s |

A ~8–15 Mbps 1080p stream needs ~1–2 MiB/s. Wired is fine. Wi‑Fi at
40 ms RTT is on the edge; 4K HEVC is over it unless RTTs stay low.
The 256 MiB demuxer cache then becomes a ~2 minute cushion at 15 Mbps,
which hides bursts, not a sustained deficit.

`cache_refresh=smooth` sleeps to a target kB/s (`cache_pace`). That
smooths the NAS, and it also caps catch-up after a stall. Bursty
(default, pace packed as 32767) does not sleep.

`bandwidth_kbps` is a hard sleep per chunk (`throttle_send`). A non-zero
cap below the encode bitrate **will** rebuffer, including near EOF.

## Ranked issues

| Rank | Issue | Hits |
| --- | --- | --- |
| 1 | New SMB/FTP/DAV session per HTTP range (`Connection: close`) | first load, every seek |
| 2 | HTTP Range and resolve_end are U32 / `size_lo` | end of files ≥ 4 GiB |
| 3 | 64 KiB SMB READ cap | all network throughput |
| 4 | `cache-pause-wait=1` with a draining cache | last seconds, post-seek |
| 5 | `eof-reached` vs long near-end seeks | last seconds + scrub |

## What a good next change looks like

None of these require a player rewrite:

1. **Keep the SMB tree across ranges** (or HTTP keep-alive + one SMB
   session per `uri`). First-load MKV drops from 3× handshake to 1×;
   seeks drop the 200–800 ms login.
2. **64-bit Range** (`start_lo/hi`, `end_lo/hi`, `resolve_end` on the
   full size). Unblocks >4 GiB and true EOF seeks.
3. Leave `cache-pause-wait` around 1 s; raising it makes startup and
   seeks worse. Raising `demuxer-readahead-secs` helps mid-file, not EOF.
4. Optional: larger SMB reads **up to `max_read`** from negotiate
   (often 1 MiB) instead of a hard 64 KiB. Must still split when the
   server rejects the size.

## On-device protocol

When ADB is attached:

```
adb = "adb"   # or the full path to platform-tools/adb on your machine

# Confirm package and core
& $adb shell pidof app.bplay
& $adb logcat -d -s bpcore:I mpv:I MPVLib:I bplay:D | Select-Object -Last 80

# During a play session, sample mpv-facing properties via logcat
# (MpvController already observes cache-speed, demuxer-cache-duration,
#  paused-for-cache, time-pos, eof-reached).

# Timing probes (on the phone, against the core port from CoreProcess logs)
# TTFB of first byte:
#   curl -o NUL -w "ttfb=%{time_starttransfer}\n" -H "Range: bytes=0-1023" \
#        http://127.0.0.1:$PORT/api/stream?uri=...
# EOF index read (MKV cues):
#   curl -o NUL -w "ttfb=%{time_starttransfer}\n" -H "Range: bytes=-65536" \
#        http://127.0.0.1:$PORT/api/stream?uri=...
```

Record for one title:

- t=0 `loadfile` → first `paused-for-cache=false` with `time-pos` advancing
  (first load)
- t(seek command) → `seeking=false` and `paused-for-cache=false` (seek)
- last 30 s: `demuxer-cache-duration`, `cache-speed`, `paused-for-cache`
  edges (near EOF)

Compare an MP4 (`moov` at front) with an MKV (cues at tail) on the same
share; the gap is the extra EOF range + extra SMB login.
