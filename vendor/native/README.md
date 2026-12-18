# Vendored native build inputs

These files make the Android native build hermetic with respect to external
checkouts. They are pinned copies from the toolchain used to build BPlay.

| Path | Source | Notes |
| --- | --- | --- |
| `libsmb2/include/smb2/*.h` | libsmb2 6.2 (via vcpkg arm64-android) | Public C headers used by `core/effs/stream_smb.c` and `libsmb2-raw.h`. |
| `libsmb2/lib/libsmb2.a` | vcpkg arm64-android release build | Prebuilt Android arm64 static library; sha256 in `SHA256SUMS`. |
| `libsmb2/COPYING`, `LICENCE-LGPL-2.1.txt` | libsmb2 upstream | libsmb2 is LGPL-2.1; review relinking/distribution obligations before shipping binaries. |
| `mpv/include/mpv/*.h` | mpv source headers (`client.h`, `render.h`, `render_gl.h`, `stream_cb.h`) | Compile-time API headers only; the runtime `libmpv.so` and FFmpeg shared libraries come from the pinned Gradle dependency `dev.jdtech.mpv:libmpv:1.0.0`. |
| `mpv/LICENSE.GPL`, `LICENSE.LGPL` | mpv upstream | Upstream license texts for the mpv headers and runtime libraries. |

`build.ps1` defaults to these vendored directories (`vendor/native/libsmb2`
and `vendor/native/mpv/include`) when `SMB2_ROOT` / `MPV_INCLUDE_DIR` are not
set. The libmpv AAR is resolved through Gradle's pinned dependency; if it is
not in the Gradle cache yet, `build.ps1` invokes the Gradle task
`:app:printLibMpvAar` to resolve and download it. `MPV_ANDROID_AAR` can still
override the path for offline builds.

Verify the pinned files with:

```powershell
Get-Content vendor/native/SHA256SUMS | ForEach-Object {
    $h, $p = $_ -split '  ', 2
    (Get-FileHash $p -Algorithm SHA256).Hash.ToLower() -eq $h
} | Where-Object { -not $_ }
```
