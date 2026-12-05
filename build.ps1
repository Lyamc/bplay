# BPlay modern build: Bend core + cached native effects + Android APK.
#
#   .\build.ps1                 # debug APK, cached native core
#   .\build.ps1 -FastCore       # -O0 core (fast compile, slow runtime)
#   .\build.ps1 -ForceCore      # rebuild the Bend core unconditionally
#   .\build.ps1 -Release        # release APK
#   .\build.ps1 -Check          # proofs + desktop tests + assembleDebug
#   .\build.ps1 -SkipAndroid    # native libraries only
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
    [switch]$NetworkTests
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
    $clang = $env:CLANG
    if (-not $clang) {
        $clang = Join-Path $ndk 'toolchains\llvm\prebuilt\windows-x86_64\bin\clang.exe'
    }
    if (-not (Test-Path $clang)) { throw "clang not found: $clang" }

    $vcpkg = $env:VCPKG_ROOT
    $smbRoot = $env:SMB2_ROOT
    if (-not $smbRoot) {
        $candidates = @()
        if ($vcpkg) { $candidates += (Join-Path $vcpkg 'installed\arm64-android') }
        $candidates += @((Join-Path $root '..\..\systems\vcpkg\installed\arm64-android'),
                         'C:\vcpkg\installed\arm64-android')
        foreach ($c in $candidates) {
            if (Test-Path (Join-Path $c 'include\smb2\libsmb2.h')) { $smbRoot = $c; break }
        }
    }
    if (-not $smbRoot) { throw "libsmb2 not found; set VCPKG_ROOT or SMB2_ROOT" }
    foreach ($p in @((Join-Path $smbRoot 'include\smb2\libsmb2.h'),
                     (Join-Path $smbRoot 'lib\libsmb2.a'))) {
        if (-not (Test-Path $p)) { throw "libsmb2 not found: $p; set VCPKG_ROOT or SMB2_ROOT" }
    }
    $mpvInc = $env:MPV_INCLUDE_DIR
    if (-not $mpvInc) { $mpvInc = Join-Path (Split-Path $root -Parent) 'mpv\include' }
    if (-not (Test-Path (Join-Path $mpvInc 'mpv\stream_cb.h'))) {
        throw "mpv headers not found: $mpvInc; set MPV_INCLUDE_DIR"
    }
    [pscustomobject]@{ Clang = $clang; SmbRoot = $smbRoot; MpvInc = $mpvInc }
}

function Invoke-Proofs {
    Write-Host '== proofs: check-only'
    & bend PROOF.bend --check-only
    if ($LASTEXITCODE -ne 0) { throw 'PROOF.bend --check-only failed' }
    Write-Host '== proofs: kernel/run'
    & bend PROOF.bend
    if ($LASTEXITCODE -ne 0) { throw 'PROOF.bend failed' }
}

function Invoke-DesktopTests {
    # Default suite: pure/local tests that run on the JS runtime. Native-only
    # tests (foreign effects, live NAS) need an explicit flag.
    $names = @('t_chan', 't_domain', 't_uri', 't_display', 't_lrc',
               't_telemetry', 't_range', 't_db', 't_backup', 't_queue',
               't_subs', 't_cruise', 't_browse', 't_engine', 't_store_db', 't_migrate', 't_wal_format', 't_engine_cmd', 't_metadata', 't_thumbs', 't_discovery', 't_viz')
    if ($NetworkTests) {
        $names += @('t_smb', 't_smb1', 't_ftp', 't_dav', 't_store')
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

if ($Check -and -not $SkipProofs) { Invoke-Proofs }

$tmp = Join-Path $root '_tmp'
$outDir = Join-Path $root 'android\app\src\main\jniLibs\arm64-v8a'
New-Item -ItemType Directory -Force $tmp, $outDir | Out-Null
$tc = Resolve-Toolchain

$common = @(
    '--target=aarch64-linux-android28', '-march=armv8-a', '-fPIC', '-std=c11',
    '-Wall', '-Wno-unused-parameter', '-Wno-logical-op-parentheses', '-DBPLAY_HAVE_TLS',
    "-I$($tc.MpvInc)",
    "-I$(Join-Path $tc.SmbRoot 'include')", "-I$(Join-Path $root 'core\effs')"
)
$opt = if ($FastCore) { '-O0' } else { '-O2' }

# ---------------------------------------------------------------- Bend core
$coreSources = @()
$coreSources += Get-ChildItem (Join-Path $root 'core') -Filter *.bend -File | Select-Object -ExpandProperty FullName
$smb = Join-Path $root '..\..\networking\bnet\bnet_smb'
if (Test-Path $smb) { $coreSources += Get-ChildItem $smb -Filter *.bend -File -Recurse | Select-Object -ExpandProperty FullName }
$coreHash = Get-FileHashText $coreSources
$coreSig = Join-Path $tmp 'core_signature_v2.txt'
$coreSo = Join-Path $outDir 'libbpcore.so'
$generated = Join-Path $tmp 'bpcore_android.c'
$needCore = -not $EffectsOnly -and ($ForceCore -or -not (Test-Path $coreSo) -or -not (Test-Path $coreSig) -or ((Get-Content $coreSig -Raw).Trim() -ne $coreHash))

if ($needCore) {
    Write-Host 'Core sources changed - regenerating Bend C...'
    & bend (Join-Path $root 'core\main.bend') -o $generated
    if ($LASTEXITCODE -ne 0) { throw 'Bend core generation failed' }

    # Bend 2.0.40 may emit a symbol newer than the Android NDK API provides.
    # Patch only if present; the preferred path is Bend's native Android target.
    $text = [IO.File]::ReadAllText($generated)
    $needle = "#ifndef __APPLE__`n  if (p->code == 0) {`n    p->code = posix_spawn_file_actions_addclosefrom_np(&actions, 3);"
    if ($text.Contains($needle)) {
        Write-Host 'Applying posix_spawn compatibility shim.'
        $text = $text.Replace($needle, "#ifndef __APPLE__`n  if (p->code == 0) {`n    p->code = 0; /* shim */")
        [IO.File]::WriteAllText($generated, $text)
    }

    & $tc.Clang @common '-w' $opt '-g0' '-o' $coreSo $generated '-lm'
    if ($LASTEXITCODE -ne 0) { throw 'clang failed for Bend core' }
    Set-Content -Path $coreSig -Value $coreHash -NoNewline
    Write-Host "Core rebuilt ($opt)."
} else {
    Write-Host 'Core unchanged - reusing libbpcore.so.'
}

# ------------------------------------------------------- Bend engine command loop
$engineC = Join-Path $tmp 'bplay_engine_main.c'
$engineObj = Join-Path $tmp 'engine_main.o'
$engineSig = Join-Path $tmp 'engine_signature.txt'
$engineHash = Get-HashText ($coreHash + '|engine_loop')
$prevEngine = if (Test-Path $engineSig) { (Get-Content $engineSig -Raw).Trim() } else { '' }
if ($ForceCore -or $prevEngine -ne $engineHash -or -not (Test-Path $engineObj)) {
    Write-Host 'Regenerating Bend engine loop...'
    & bend (Join-Path $root 'core\engine_loop.bend') -o $engineC
    if ($LASTEXITCODE -ne 0) { throw 'Bend engine loop generation failed' }
    & $tc.Clang @common '-w' '-Dmain=bend_engine_main' $opt '-g0' '-c' $engineC '-o' $engineObj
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
    $hash = Get-FileHashText (@($src) + $headerSources + @((Join-Path $tmp 'core_signature_v2.txt')))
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
if (-not $aar) {
    $aar = Get-ChildItem "$env:USERPROFILE\.gradle\caches\modules-2\files-2.1\dev.jdtech.mpv\libmpv" `
        -Recurse -Filter '*.aar' -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($aar) { $aar = $aar.FullName }
}
$tmpAar = Join-Path $tmp 'aar_libmpv'
if ($aar -and (Test-Path $aar)) {
    if (Test-Path $tmpAar) { Remove-Item $tmpAar -Recurse -Force }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory($aar, $tmpAar)
}
$libMpvDir = if (Test-Path (Join-Path $tmpAar 'jni\arm64-v8a')) { Join-Path $tmpAar 'jni\arm64-v8a' } else { $null }
$libMpv = if ($libMpvDir) { Join-Path $libMpvDir 'libmpv.so' } else { $null }

$engineSo = Join-Path $outDir 'libbplay_engine.so'
$linkInputs = @($objs) + @($engineObj) + @((Join-Path $tc.SmbRoot 'lib\libsmb2.a'))
$linkArgs = @($common) + @('-shared', '-o', $engineSo) + $linkInputs
if ($libMpv) { $linkArgs += @("-L$libMpvDir", '-lmpv') }
$linkArgs += @('-llog', '-lm', '-ldl', '-pthread')
& $tc.Clang @linkArgs
if ($LASTEXITCODE -ne 0) { throw 'clang failed linking libbplay_engine.so' }

# Keep the old library name working while the Kotlin shell migrates.
$legacy = Join-Path $outDir 'libbpstream.so'
Copy-Item $engineSo $legacy -Force
Write-Host "Linked $engineSo"

if ($Check -and -not $SkipProofs) {
    # Proofs already ran; run tests before the APK step.
    Invoke-DesktopTests
}

if ($SkipAndroid) { return }

Push-Location (Join-Path $root 'android')
try {
    $task = if ($Release) { 'assembleRelease' } else { 'assembleDebug' }
    Write-Host "== gradle $task"
    .\gradlew.bat $task
    if ($LASTEXITCODE -ne 0) { throw "gradle $task failed" }
} finally {
    Pop-Location
}
