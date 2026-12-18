# BPlay modern build: Bend core + cached native effects + Android APK.
#
#   .\build.ps1                 # debug APK, cached native core
#   .\build.ps1 -FastCore       # -O0 core (fast compile, slow runtime)
#   .\build.ps1 -ForceCore      # rebuild the Bend core unconditionally
#   .\build.ps1 -Release        # release APK
#   .\build.ps1 -Check          # proofs + desktop tests + Compose debug APK
#   .\build.ps1 -Check -Sdf     # same for the SDF front-end flavor
#   .\build.ps1 -SkipAndroid    # native libraries only
#   .\build.ps1 -Sdf            # build the SDF flavor instead of Compose
#   .\build.ps1 -Verdict        # also recheck PROOF.bend with the proven kernel
#
# Environment (all optional; fallbacks are conventional install locations):
#   ANDROID_HOME / ANDROID_SDK_ROOT, ANDROID_NDK_HOME, CLANG,
#   VCPKG_ROOT / SMB2_ROOT, MPV_INCLUDE_DIR, MPV_ANDROID_AAR
param(
    [switch]$FastCore,
    [switch]$ForceCore,
    [switch]$Release,
    [switch]$Check,
    [switch]$SkipAndroid,
    [switch]$SkipProofs,
    [switch]$EffectsOnly,
    [switch]$NetworkTests,
    [switch]$NativeSmoke,
    [switch]$Sdf,
    [switch]$Verdict
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $root

function Get-HashText([string]$text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)) | ForEach-Object { $_.ToString('x2') })
}

function Get-FileHashText([string[]]$paths) {
    $lines = @()
    foreach ($p in ($paths | Sort-Object)) {
        if (Test-Path $p) {
            $lines += (Get-FileHash $p -Algorithm SHA256).Hash + ' ' + (Resolve-Path $p)
        }
    }
    Get-HashText ($lines -join "`n")
}

function Resolve-Toolchain {
    $sdk = $env:ANDROID_HOME
    if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
    if (-not $sdk) {
        $guess = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
        if (Test-Path $guess) { $sdk = $guess }
    }
    if (-not $sdk) { throw "Set ANDROID_HOME (or ANDROID_SDK_ROOT)" }
    $ndk = $env:ANDROID_NDK_HOME
    if (-not $ndk) {
        $ndkDir = Get-ChildItem (Join-Path $sdk 'ndk') -Directory -ErrorAction SilentlyContinue |
            Sort-Object Name -Descending | Select-Object -First 1
        if (-not $ndkDir) { throw "No NDK under $sdk\ndk; set ANDROID_NDK_HOME" }
        $ndk = $ndkDir.FullName
    }
    $isWin = ($env:OS -eq 'Windows_NT')
    $clang = $env:CLANG
    if (-not $clang) {
        $hostTag = if ($isWin) { 'windows-x86_64' } else { 'linux-x86_64' }
        $clangExe = if ($isWin) { 'clang.exe' } else { 'clang' }
        $clang = Join-Path (Join-Path (Join-Path $ndk 'toolchains') 'llvm') (Join-Path (Join-Path 'prebuilt' $hostTag) (Join-Path 'bin' $clangExe))
    }
    if (-not (Test-Path $clang)) { throw "clang not found: $clang" }

    $vendoredSmb = Join-Path $root 'vendor\native\libsmb2'
    $vcpkg = $env:VCPKG_ROOT
    $smbRoot = $env:SMB2_ROOT
    if (-not $smbRoot -and (Test-Path (Join-Path $vendoredSmb 'include\smb2\libsmb2.h'))) {
        $smbRoot = $vendoredSmb
    }
    if (-not $smbRoot) {
        $candidates = @()
        if ($vcpkg) { $candidates += (Join-Path $vcpkg 'installed\arm64-android') }
        $candidates += @((Join-Path $root '..\..\systems\vcpkg\installed\arm64-android'),
                         'C:\vcpkg\installed\arm64-android')
        foreach ($c in $candidates) {
            if (Test-Path (Join-Path $c 'include\smb2\libsmb2.h')) { $smbRoot = $c; break }
        }
    }
    if (-not $smbRoot) { throw "libsmb2 not found (vendor/native/libsmb2 missing); set SMB2_ROOT" }
    foreach ($p in @((Join-Path $smbRoot 'include\smb2\libsmb2.h'),
                     (Join-Path $smbRoot 'lib\libsmb2.a'))) {
        if (-not (Test-Path $p)) { throw "libsmb2 not found: $p; set SMB2_ROOT" }
    }
    $mpvInc = $env:MPV_INCLUDE_DIR
    if (-not $mpvInc) {
        $vendoredMpv = Join-Path $root 'vendor\native\mpv\include'
        if (Test-Path (Join-Path $vendoredMpv 'mpv\stream_cb.h')) {
            $mpvInc = $vendoredMpv
        } else {
            $mpvInc = Join-Path (Split-Path $root -Parent) 'mpv\include'
        }
    }
    if (-not (Test-Path (Join-Path $mpvInc 'mpv\stream_cb.h'))) {
        throw "mpv headers not found: $mpvInc; set MPV_INCLUDE_DIR"
    }
    if (-not $env:ANDROID_HOME -and -not $env:ANDROID_SDK_ROOT) { $env:ANDROID_HOME = $sdk }
    [pscustomobject]@{ Clang = $clang; SmbRoot = $smbRoot; MpvInc = $mpvInc; Sdk = $sdk }
}

function Invoke-Proofs {
    Write-Host '== proofs: check-only'
    & bend PROOF.bend --check-only
    if ($LASTEXITCODE -ne 0) { throw 'PROOF.bend --check-only failed' }
    Write-Host '== proofs: kernel/run'
    & bend PROOF.bend
    if ($LASTEXITCODE -ne 0) { throw 'PROOF.bend failed' }
    if ($Verdict) {
        Write-Host '== proofs: verdict (proven kernel)'
        & bend PROOF.bend --verdict
        if ($LASTEXITCODE -ne 0) { throw 'PROOF.bend --verdict failed' }
    }
}

function Invoke-DesktopTests {
    # Default suite: pure/local tests that run on the JS runtime. Native-only
    # tests (foreign effects, live NAS) need an explicit flag.
    $names = @('t_chan', 't_domain', 't_uri', 't_display', 't_lrc',
               't_telemetry', 't_range', 't_db', 't_backup', 't_queue',
               't_subs', 't_cruise', 't_browse', 't_engine', 't_store_db',
               't_migrate', 't_wal_format', 't_engine_cmd', 't_engine_browse',
               't_metadata', 't_thumbs', 't_discovery', 't_viz', 't_library',
               't_filenames', 't_utf8', 't_util', 't_crypto', 't_store')
    if ($NetworkTests) {
        $names += @('t_smb', 't_smb1', 't_ftp', 't_dav', 't_creds')
    }
    $tests = Get-ChildItem core -Filter 't_*.bend' -File |
        Where-Object { $names -contains $_.BaseName } | Sort-Object Name
    if ($tests.Count -eq 0) { Write-Host 'No core tests found.'; return }
    foreach ($t in $tests) {
        Write-Host "== test: $($t.Name)"
        & bend $t.FullName
        if ($LASTEXITCODE -ne 0) { throw "test failed: $($t.Name)" }
    }
}

function Invoke-NativeSmoke {
    # Phase 3.5: run the real engine loop as a native desktop binary - no
    # Android, no APK, no device. See tools/native_smoke.ps1.
    $smoke = Join-Path $root 'tools\native_smoke.ps1'
    $data = Join-Path $tmp 'smoke_data'
    if (Test-Path $data) { Remove-Item $data -Recurse -Force }

    Write-Host '== native smoke: engine loop & pure Bend domain commands'
    & $smoke -DataDir $data -Commands @(
        'ping', 'shares.list', 'history.list', 'playlist.list',
        "config.set`tcache_refresh`t1", 'config.get',
        "browse`tfile:///media/a.mkv",
        "lrc.parse`t%5B00%3A01.50%5Dhello",
        "cruise.step`t5000`t15000`t500`t0",
        "url.check`thttp://10.0.0.1/a`t10.0.0.1`t0`t0",
        "subs.pick`teng`tmovie.fr.srt`tmovie.en.srt",
        "queue.end`tloop`t1",
        "display.name`tsmb%3A%2F%2Fh%2Fshare%2FMy%20Show.S01E02.mkv",
        "browse.order`tsize`t`tb.mkv`tvideo`t200`t30`t0`tFolder`tdir`t0`t20`t1`ta.mp3`taudio`t50`t10`t0",
        "thumb.names`tsmb://s1/a.mkv`tA",
        'telemetry.clear',
        "telemetry.push`t1200`t40`t15`t60",
        'telemetry.read',
        "viz.pulse`t26",
        'backup.export') `
        -Expect @('"ok":true', '"ok":true', '"ok":true', '"ok":true', '"ok":true', '"cache_refresh":"1"', '"ok":false', '"ms":1500', '"pace":', '"allowed":false', '"name":"movie.en.srt"', '"action":"repeat"', '"episode":"S01E02"', '"names":"Folder\u0009b.mkv\u0009a.mp3"', '"primary":"81823088.jpg"', '"ok":true', '"bw":1200', '"bw":1200', '"level":255', '"records":[')
    if ($LASTEXITCODE -ne 0) { throw 'native smoke: loop commands failed' }

    Write-Host '== native smoke: SMB / FTP / WebDAV share seeding, smbinfo & traversal guard'
    & $smoke -DataDir $data -Commands @(
        "shares.add`ts1`tLocalSMB`tsmb`t127.0.0.1:1`tshare`tmovies`tuser`tsecret`t`tlocalhost",
        "shares.add`tf1`tLocalFTP`tftp`t127.0.0.1:1`t`tpub`tuser`tsecret`t`tlocalhost",
        "shares.add`td1`tLocalDAV`thttp`t127.0.0.1:1`t`tdav`tuser`tsecret`t`tlocalhost",
        "smbinfo`tsmb://s1/clip.mkv",
        "smbinfo`tftp://f1/clip.mp4",
        "smbinfo`thttp://d1/clip.mkv",
        "smbinfo`tsmb://s1/../../etc/passwd") `
        -Expect @('"id":"s1"', '"id":"f1"', '"id":"d1"', '"path":"movies/clip.mkv"', '"scheme":"ftp"', '"scheme":"http"', '"path not allowed"')
    if ($LASTEXITCODE -ne 0) { throw 'native smoke: share seeding/smbinfo failed' }

    Write-Host '== native smoke: engine browse reaches SMB, FTP, WebDAV & shares.test'
    & $smoke -DataDir $data -Commands @(
        "browse`tsmb://s1/x",
        "browse`tftp://f1/x",
        "browse`thttp://d1/x",
        "shares.test`tgopher`t127.0.0.1`t`t`t`t`t") `
        -Expect @('!unknown share', '!unsupported scheme', '!unsupported scheme', '"unsupported scheme: gopher"')
    if ($LASTEXITCODE -ne 0) { throw 'native smoke: SMB/FTP/DAV browse dispatch failed' }
}

if ($Check -and -not $SkipProofs) { Invoke-Proofs }

$tmp = Join-Path $root '_tmp'
$outDir = Join-Path $root 'android\app\src\main\jniLibs\arm64-v8a'
New-Item -ItemType Directory -Force $tmp, $outDir | Out-Null
$tc = Resolve-Toolchain
Write-Host "Toolchain: clang=$($tc.Clang)"
Write-Host "  libsmb2: $($tc.SmbRoot)"
Write-Host "  mpv headers: $($tc.MpvInc)"

$common = @(
    '--target=aarch64-linux-android28', '-march=armv8-a', '-fPIC', '-std=c11',
    '-Wall', '-Wno-unused-parameter', '-Wno-logical-op-parentheses', '-DBPLAY_HAVE_TLS',
    "-I$($tc.MpvInc)",
    "-I$(Join-Path $tc.SmbRoot 'include')", "-I$(Join-Path $root 'core\effs')"
)
$opt = if ($FastCore) { '-O0' } else { '-O2' }
# Match Bend's own Android target (-O1 for generated Bend C avoids multi-minute
# clang -O2 blowup on the reducer while C media effects stay at -O2).
$bendOpt = if ($FastCore) { '-O0' } else { '-O1' }

# ---------------------------------------------------------------- Bend core
# The engine signature covers runtime modules and their sibling Bend library
# dependencies, but not the core/t_*.bend test modules (editing a test should
# not trigger a multi-minute optimized engine C rebuild).
$coreSources = @()
$coreSources += Get-ChildItem (Join-Path $root 'core') -Filter *.bend -File |
    Where-Object { $_.Name -notlike 't_*.bend' } | Select-Object -ExpandProperty FullName
$vendor = Join-Path $root 'vendor'
if (Test-Path $vendor) {
    $nativeVendor = [IO.Path]::GetFullPath((Join-Path $vendor 'native'))
    $coreSources += Get-ChildItem $vendor -File -Recurse |
        Where-Object {
            $_.Extension -in @('.bend', '.c', '.h', '.js') -and
            -not $_.FullName.StartsWith($nativeVendor, [StringComparison]::OrdinalIgnoreCase)
        } |
        Select-Object -ExpandProperty FullName
}
$coreHash = Get-FileHashText $coreSources

# ------------------------------------------------------- Bend engine command loop
$engineC = Join-Path $tmp 'bplay_engine_main.c'
$engineObj = Join-Path $tmp 'engine_main.o'
$engineSig = Join-Path $tmp 'engine_signature.txt'
$engineEffectSources = @('engine_next.c', 'engine_emit.c', 'engine_lock.c', 'engine_unlock.c') |
    ForEach-Object { Join-Path $root "core\effs\$_" }
$engineHash = Get-HashText ($coreHash + '|engine_loop|' + $bendOpt + '|' + (Get-FileHashText $engineEffectSources))
$prevEngine = if (Test-Path $engineSig) { (Get-Content $engineSig -Raw).Trim() } else { '' }
if ($ForceCore -or $prevEngine -ne $engineHash -or -not (Test-Path $engineObj)) {
    Write-Host 'Regenerating Bend engine loop...'
    & bend (Join-Path $root 'core\engine_loop.bend') -o $engineC
    if ($LASTEXITCODE -ne 0) { throw 'Bend engine loop generation failed' }
    & $tc.Clang @common '-w' '-Dmain=bend_engine_main' $bendOpt '-g0' '-c' $engineC '-o' $engineObj
    if ($LASTEXITCODE -ne 0) { throw 'clang failed for Bend engine loop' }
    Set-Content -Path $engineSig -Value $engineHash -NoNewline
} else {
    Write-Host 'Engine loop unchanged - reusing engine_main.o.'
}

# ------------------------------------------------------------ C effects (.o)
$effectNames = @('stream_smb', 'stream_fd', 'stream_ftp', 'stream_dav',
                 'stream_tokens', 'net_sys', 'io_buf', 'mpv_host', 'host_abi',
                 'bplay_jni', 'mpv_jni', 'tls_jni', 'bend_store', 'engine_jni', 'engine_ipc')
$objs = @()
foreach ($name in $effectNames) {
    $src = Join-Path $root "core\effs\$name.c"
    $obj = Join-Path $tmp "$name.o"
    $headerSources = @(Get-ChildItem (Join-Path $root 'core\effs') -Filter *.h -File | Select-Object -ExpandProperty FullName)
    $hash = Get-HashText ((Get-FileHashText (@($src) + $headerSources)) + '|' + $coreHash)
    $sigFile = Join-Path $tmp "$name.sig"
    $prev = if (Test-Path $sigFile) { (Get-Content $sigFile -Raw).Trim() } else { '' }
    if ($ForceCore -or $prev -ne $hash -or -not (Test-Path $obj)) {
        Write-Host "  cc $name.c"
        & $tc.Clang @common $opt '-c' $src '-o' $obj
        if ($LASTEXITCODE -ne 0) { throw "clang failed: $name.c" }
        Set-Content -Path $sigFile -Value $hash -NoNewline
    }
    $objs += $obj
}

# --------------------------------------------------------------- link .so
# libmpv.so comes from the Android AAR in the Gradle cache.
$aar = $env:MPV_ANDROID_AAR
if (-not $aar -or -not (Test-Path $aar)) {
    $gradleHome = $env:GRADLE_USER_HOME
    if (-not $gradleHome) {
        $homeDir = if ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }
        if ($homeDir) { $gradleHome = Join-Path $homeDir '.gradle' }
    }
    if ($gradleHome) {
        $mpvCache = Join-Path (Join-Path (Join-Path $gradleHome 'caches') 'modules-2') (Join-Path 'files-2.1' (Join-Path 'dev.jdtech.mpv' 'libmpv'))
        $cached = Get-ChildItem $mpvCache -Recurse -Filter '*.aar' -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($cached) { $aar = $cached.FullName }
    }
}
if (-not $aar -or -not (Test-Path $aar)) {
    # Clean checkout: let Gradle resolve the pinned AAR, then link against it.
    $gradlew = if ($env:OS -eq 'Windows_NT') { Join-Path $root 'android\gradlew.bat' } else { Join-Path $root 'android\gradlew' }
    if (Test-Path $gradlew) {
        Write-Host 'Resolving pinned libmpv AAR through Gradle...'
        Push-Location (Join-Path $root 'android')
        try {
            $resolved = & $gradlew -q :app:printLibMpvAar 2>&1 |
                Where-Object { "$_" -like 'LIBMPV_AAR=*' } | Select-Object -Last 1
            if ($resolved) { $aar = "$resolved".Substring('LIBMPV_AAR='.Length).Trim() }
        } finally {
            Pop-Location
        }
    }
}
if (-not $aar -or -not (Test-Path $aar)) {
    throw 'libmpv AAR not found; run Gradle once or set MPV_ANDROID_AAR'
}
$tmpAar = Join-Path $tmp 'aar_libmpv'
if (Test-Path $tmpAar) { Remove-Item $tmpAar -Recurse -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::ExtractToDirectory($aar, $tmpAar)
$libMpvDir = Join-Path $tmpAar 'jni\arm64-v8a'
$libMpv = Join-Path $libMpvDir 'libmpv.so'
if (-not (Test-Path $libMpv)) { throw "libmpv.so missing from AAR: $aar" }

$engineSo = Join-Path $outDir 'libbplay_engine.so'
$linkInputs = @($objs) + @($engineObj) + @((Join-Path $tc.SmbRoot 'lib\libsmb2.a'))
$linkArgs = @($common) + @('-shared', '-o', $engineSo) + $linkInputs
$linkArgs += @("-L$libMpvDir", '-lmpv')
$linkArgs += @('-llog', '-lm', '-ldl', '-pthread')
& $tc.Clang @linkArgs
if ($LASTEXITCODE -ne 0) { throw 'clang failed linking libbplay_engine.so' }

Write-Host "Linked $engineSo"

if ($Check -and -not $SkipProofs) {
    # Proofs already ran; run tests before the APK step.
    Invoke-DesktopTests
}

if ($NativeSmoke) { Invoke-NativeSmoke }

if ($SkipAndroid) { return }

Push-Location (Join-Path $root 'android')
try {
    if (-not $env:ANDROID_HOME -and -not $env:ANDROID_SDK_ROOT) {
        $defSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
        if (Test-Path $defSdk) { $env:ANDROID_HOME = $defSdk }
    }
    $flavor = if ($Sdf) { 'Sdf' } else { 'Compose' }
    $build = if ($Release) { 'Release' } else { 'Debug' }
    $task = "assemble${flavor}${build}"
    Write-Host "== gradle $task"
    .\gradlew.bat $task
    if ($LASTEXITCODE -ne 0) { throw "gradle $task failed" }
} finally {
    Pop-Location
}
