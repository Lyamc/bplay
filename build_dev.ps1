# Fast development build for bplay.
#
# The Bend compiler inlines every imported .bend module into one large C file
# (~4.6 MB). Recompiling that file with clang -O2 takes ~10 minutes, so this
# script hashes all core/SMB sources and only regenerates + recompiles the
# native library when one of them actually changes. Kotlin/Compose changes
# then go straight to Gradle, which is already incremental.
#
#   .\build_dev.ps1                 # debug APK with optimised (-O2) core
#   .\build_dev.ps1 -FastCore       # -O0 core, ~46 s compile but slow at runtime
#   .\build_dev.ps1 -ForceCore      # rebuild the core unconditionally
#
param(
    [switch]$FastCore,
    [switch]$ForceCore
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$env:PATH = "$env:USERPROFILE\.bun\bin;$env:PATH"

$tmp = Join-Path $root '_tmp'
New-Item -ItemType Directory -Force $tmp | Out-Null
$generated = Join-Path $tmp 'bpcore_android.c'
$so = Join-Path $root 'android\app\src\main\jniLibs\arm64-v8a\libbpcore.so'
$signature = Join-Path $tmp 'core_signature.txt'

$sources = @()
$sources += Get-ChildItem (Join-Path $root 'core') -Filter *.bend -File
$smb = Join-Path $root '..\..\networking\bnet\bnet_smb'
if (Test-Path $smb) {
    $sources += Get-ChildItem $smb -Filter *.bend -File -Recurse
}
$sourceText = ($sources | Sort-Object FullName | ForEach-Object {
    (Get-FileHash $_.FullName -Algorithm SHA256).Hash + ' ' + $_.FullName
}) -join "`n"
$sha = [System.Security.Cryptography.SHA256]::Create()
$hash = -join ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($sourceText)) | ForEach-Object {
    $_.ToString('x2')
})

$previous = if (Test-Path $signature) { (Get-Content $signature -Raw).Trim() } else { '' }
$needsCore = $ForceCore -or $previous -ne $hash -or -not (Test-Path $so)

if ($needsCore) {
    Write-Host "Core sources changed - rebuilding native library..."
    & bend (Join-Path $root 'core\main.bend') -o $generated
    if ($LASTEXITCODE -ne 0) { throw "Bend core generation failed" }
    python -c @"
p = r'$generated'
s = open(p, encoding='utf-8').read()
m = '#ifndef __APPLE__\n  if (p->code == 0) {\n    p->code = posix_spawn_file_actions_addclosefrom_np(&actions, 3);'
if m in s:
    s = s.replace(m, '#ifndef __APPLE__\n  if (p->code == 0) {\n    p->code = 0; /* shim */')
open(p, 'w', encoding='utf-8', newline='\n').write(s)
"@
    $opt = if ($FastCore) { '-O0' } else { '-O2' }
    # Resolve the NDK toolchain from the environment; override with CLANG if
    # your SDK layout differs.
    $sdk = $env:ANDROID_HOME
    if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
    if (-not $sdk) { throw "Set ANDROID_HOME (or ANDROID_SDK_ROOT) to your Android SDK" }
    $clang = $env:CLANG
    if (-not $clang) {
        $ndk = Get-ChildItem (Join-Path $sdk 'ndk') -Directory |
            Sort-Object Name -Descending | Select-Object -First 1
        if (-not $ndk) { throw "No NDK found under $sdk\ndk" }
        $clang = Join-Path $ndk.FullName 'toolchains\llvm\prebuilt\windows-x86_64\bin\clang.exe'
    }
    & $clang --target=aarch64-linux-android28 $opt -g0 -o $so $generated -lm
    if ($LASTEXITCODE -ne 0) { throw "clang failed" }
    Set-Content -Path $signature -Value $hash -NoNewline
    Write-Host "Native library rebuilt ($opt)."
} else {
    Write-Host "Core unchanged - reusing existing native library."
}

Push-Location (Join-Path $root 'android')
try {
    # Leave the Gradle daemon running: subsequent Kotlin-only builds are much
    # faster than starting a fresh daemon with --no-daemon every time.
    .\gradlew.bat assembleDebug
} finally {
    Pop-Location
}
