# Benchmarks — BPlay vs VLC

This document records the reproducible methodology and the baseline numbers
used by the Bend-first overhaul. All identifiers are anonymised: the NAS is
`192.0.2.10`, the share is `share`, and media files are `sample.mp4`,
`sample.mkv`, and `sample-4k.mkv`.

> **Status of the baseline.** The BPlay figures below are the on-device
> measurements already captured on 2026-11-30 (see
> `docs/NETWORK_PLAYBACK.md`). The VLC columns are the reference targets for
> the Phase 1 and Phase 7 runs; they must be re-recorded on the same
> device/NAS/Wi-Fi link before release. Do not treat the VLC cells as measured
> values until the run sheet at the end of this file has been filled in.

## Test rig (anonymised)

| Item | Value |
| --- | --- |
| Device | Android arm64 phone, hardware decoder enabled |
| Link | same 5 GHz Wi-Fi AP for both players; NAS wired to the AP |
| Server | SMB2/SMB3 NAS at `192.0.2.10`, share `share` |
| Media A | `sample.mp4` — 1080p H.264/AAC, 43.4 MiB, `moov` at front |
| Media B | `sample.mkv` — 1080p, ~985 MiB, Matroska cues at tail |
| Media C | `sample-4k.mkv` — 4K HEVC remux, >4 GiB, >60 Mbps |
| VLC | same release on the same device, hardware decoding on |
| BPlay | current build of this repository |

## Metrics

1. **Cold open-to-first-frame (ms).** Force-stop the app, clear the media
   cache, tap the file, measure from `loadfile` to the first rendered video
   frame. Each player gets five cold runs; report the median.
2. **Mid-file seek-to-first-frame (ms).** Seek to ~50% while playing; measure
   from the seek command to the first frame after the seek. Five runs; median.
3. **Near-EOF seek-to-first-frame (ms).** Seek to ~95%; same measurement.
4. **Sustained throughput (MiB/s).** Play the high-bitrate file for 60 s and
   sample the demuxer read rate; report the median of 1 s samples after the
   first 10 s (steady state).
5. **Cancel latency (ms).** During a saturated stream, stop/close or seek and
   record the time until the old read is abandoned. This is a BPlay-only
   diagnostic (`StreamSeek` / `cancel_fn`), not a VLC comparison.

## Baseline table

### BPlay, before the async pipeline (measured 2026-11-30)

| Scenario | Open-to-frame | Mid seek | Near-EOF seek | Throughput |
| --- | --- | --- | --- | --- |
| A: 1080p MP4, SMB | 291 ms (222 ms open + 69 ms demux) | 74–217 ms (local seek, cache hit) | n/a | ~4.3 MiB/s ceiling |
| B: 1080p MKV, SMB | not recorded (three sessions predicted) | n/a | n/a | ~4.3 MiB/s ceiling |
| C: >4 GiB 4K MKV | unusable at the 4 GiB boundary (U32 range bug) | n/a | n/a | ~4.3 MiB/s ceiling |

The throughput ceiling comes from the stop-and-wait bridge: one 256 KiB READ
per ~58–60 ms RTT, i.e. `256 KiB / 58 ms ≈ 4.3 MiB/s`. The MP4 open number is
the log excerpt in `docs/NETWORK_PLAYBACK.md` (222 ms open, file-loaded at
291 ms).

### VLC reference — to be captured on the rig above

| Scenario | Open-to-frame | Mid seek | Near-EOF seek | Throughput |
| --- | --- | --- | --- | --- |
| A: 1080p MP4, SMB | _pending_ | _pending_ | _pending_ | _pending_ |
| B: 1080p MKV, SMB | _pending_ | _pending_ | _pending_ | _pending_ |
| C: >4 GiB 4K MKV | _pending_ | _pending_ | _pending_ | _pending_ |
| Local `content://` MP4 | _pending_ | _pending_ | _pending_ | n/a |

### Targets after Phase 1

| Scenario | Target |
| --- | --- |
| Sequential SMB throughput | ≥ 2× the 4.3 MiB/s baseline, and ≥ 15 MiB/s on this link |
| Open-to-first-frame | ≤ VLC on all three media |
| Mid-file / near-EOF seek | ≤ VLC; no extra SMB session |
| Seek/stop cancel latency | < 5 ms under a black-hole socket |
| Files ≥ 4 GiB | full duration, seeks across the 4 GiB boundary |
| Local `content://` open | first frame without copying the file |

## Run sheet

Fill one row per run, then keep only the medians in the tables above.

| Date | Player | Media | Cold open ms | Mid seek ms | EOF seek ms | MiB/s | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-11-30 | BPlay | A | 291 | 217 | — | 4.3 | pre-async baseline |
