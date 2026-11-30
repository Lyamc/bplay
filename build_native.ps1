# Build the native SMB stream bridge (libbpstream.so) for Android arm64.
#
# It registers a seekable `bpsmb://` protocol in libmpv via mpv_stream_cb_add_ro
# and serves it from one long-lived libsmb2 connection/fid. This removes the
# HTTP Range proxy from the SMB playback path: mpv gets a native file pointer,
# seeks are local, and reads are 256 KiB with async read-ahead.
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ndk = Join-Path $env:LOCALAPPDATA 'Android\Sdk\ndk\27.2.12479018'
$clang = Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin\clang.exe'
if (-not (Test-Path $clang)) { throw "NDK clang not found: $clang" }

$smbRoot = 'C:\Build\systems\vcpkg\installed\arm64-android'
$smbInc = Join-Path $smbRoot 'include'
$smbLib = Join-Path $smbRoot 'lib\libsmb2.a'
if (-not (Test-Path $smbLib)) { throw "libsmb2.a not found: $smbLib" }

$mpvInc = 'C:\Build\media\mpv\include'
if (-not (Test-Path (Join-Path $mpvInc 'mpv\stream_cb.h'))) {
    throw "mpv headers not found: $mpvInc"
}

# libmpv.so comes from the libmpv Android AAR used by the Gradle build.
$aar = Get-ChildItem "$env:USERPROFILE\.gradle\caches\modules-2\files-2.1\dev.jdtech.mpv\libmpv" `
    -Recurse -Filter '*.aar' | Sort-Object { $_.LastWriteTime } -Descending | Select-Object -First 1
if (-not $aar) { throw 'libmpv AAR not found in Gradle cache' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$tmp = Join-Path $env:TEMP 'bplay_aar_libmpv'
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Force $tmp | Out-Null
[IO.Compression.ZipFile]::ExtractToDirectory($aar.FullName, $tmp)
$mpvSo = Join-Path $tmp 'jni\arm64-v8a\libmpv.so'
if (-not (Test-Path $mpvSo)) { throw "libmpv.so missing in $($aar.FullName)" }

$outDir = Join-Path $root 'android\app\src\main\jniLibs\arm64-v8a'
New-Item -ItemType Directory -Force $outDir | Out-Null
$out = Join-Path $outDir 'libbpstream.so'

Write-Host "clang : $clang"
Write-Host "mpv   : $mpvSo"
Write-Host "smb2  : $smbLib"
Write-Host "out   : $out"

& $clang --target=aarch64-linux-android28 -march=armv8-a `
    -fPIC -shared -O2 -std=c11 -Wall -Wno-unused-parameter `
    "-I$mpvInc" "-I$smbInc" `
    (Join-Path $root 'android\native\bpstream.c') `
    "-L$tmp\jni\arm64-v8a" -lmpv $smbLib `
    -llog -lm -ldl -pthread `
    -o $out
if ($LASTEXITCODE -ne 0) { throw "clang failed with exit code $LASTEXITCODE" }

Get-Item $out | Select-Object FullName, Length
