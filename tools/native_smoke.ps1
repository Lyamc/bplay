# Native engine smoke test (Phase 3.5): run the in-process engine loop on the
# desktop, with no Android, no APK and no device.
#
#   .\tools\native_smoke.ps1
#   .\tools\native_smoke.ps1 -Module core\engine_loop.bend -Commands @('ping','history.list')
param(
    [string]$Module = 'core\engine_loop.bend',
    [string[]]$Commands = @('ping', 'shares.list', 'history.list', 'playlist.list', "browse`tfile:///media/a.mkv", '__quit'),
    [string[]]$Expect = @(),
    [string]$DataDir = '',
    [string]$OutDir = '_tmp'
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root
New-Item -ItemType Directory -Force $OutDir | Out-Null

function Resolve-Clang {
    if ($env:CLANG -and (Test-Path $env:CLANG)) { return $env:CLANG }
    # Prefer a host clang on PATH; the NDK clang has no Windows SDK headers.
    $onPath = Get-Command clang -ErrorAction SilentlyContinue
    if ($onPath) { return $onPath.Source }
    $candidates = @(
        (Join-Path $env:ProgramFiles 'LLVM\bin\clang.exe'),
        'C:\Program Files\LLVM\bin\clang.exe'
    )
    $sdk = $env:ANDROID_HOME; if (-not $sdk) { $sdk = $env:ANDROID_SDK_ROOT }
    if (-not $sdk) { $sdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
    if (Test-Path (Join-Path $sdk 'ndk')) {
        $ndk = Get-ChildItem (Join-Path $sdk 'ndk') -Directory |
            Sort-Object Name -Descending | Select-Object -First 1
        if ($ndk) {
            $candidates += Join-Path $ndk.FullName 'toolchains\llvm\prebuilt\windows-x86_64\bin\clang.exe'
        }
    }
    foreach ($c in $candidates) { if (Test-Path $c) { return $c } }
    throw 'clang not found; set CLANG'
}

$clang = Resolve-Clang
$name = [IO.Path]::GetFileNameWithoutExtension($Module)
$gen = Join-Path $OutDir "$name.native.c"
$exe = Join-Path $OutDir "$name.native.exe"

Write-Host "== native smoke: $Module"
$stub = Join-Path $root 'tools\native_smoke\engine_stub.c'
$sigFile = Join-Path $OutDir "$name.smoke.sig"
$deps = @($Module, $stub)
$deps += Get-ChildItem (Join-Path $root 'core') -Filter *.bend -File |
    Where-Object { $_.Name -notlike 't_*.bend' } | Select-Object -ExpandProperty FullName
foreach ($rel in @('..\networking\bnet\bnet_smb', '..\networking\bend-tls', '..\databases\bdb')) {
    $dep = Join-Path $root $rel
    if (Test-Path $dep) { $deps += Get-ChildItem $dep -Filter *.bend -File -Recurse | Select-Object -ExpandProperty FullName }
}
$deps += Get-ChildItem (Join-Path $root 'core\effs') -Filter *.c -File | Select-Object -ExpandProperty FullName
$lines = @($deps | Sort-Object | ForEach-Object { (Get-FileHash $_ -Algorithm SHA256).Hash + ' ' + $_ })
$sigHash = -join ([System.Security.Cryptography.SHA256]::Create().ComputeHash(
    [Text.Encoding]::UTF8.GetBytes(($lines -join "`n") + "`n" + $clang)) | ForEach-Object { $_.ToString('x2') })
$prevSig = if (Test-Path $sigFile) { (Get-Content $sigFile -Raw).Trim() } else { '' }
if ($prevSig -eq $sigHash -and (Test-Path $exe)) {
    Write-Host 'native smoke binary up to date - reusing it.'
} else {
    & bend $Module -o $gen
    if ($LASTEXITCODE -ne 0) { throw "bend failed to generate C for $Module" }

    Get-Content $stub | Add-Content $gen

    & $clang -std=c11 -O0 $gen '-Wl,/STACK:268435456' -o $exe 2>&1 |
        Where-Object { $_ -notmatch 'warning:' } | Select-Object -Last 10
    if ($LASTEXITCODE -ne 0) { throw 'clang failed for native smoke binary' }
    Set-Content -Path $sigFile -Value $sigHash -NoNewline
}

$cmdFile = Join-Path $OutDir "$name.commands.txt"
Set-Content -Path $cmdFile -Value ($Commands -join "`n") -NoNewline
if (-not $DataDir) { $DataDir = Join-Path $OutDir 'smoke_data' }
New-Item -ItemType Directory -Force $DataDir | Out-Null

$oldCmds = $env:BPLAY_SMOKE_CMDS
$oldData = $env:BPLAY_DATA
$env:BPLAY_SMOKE_CMDS = (Resolve-Path $cmdFile).Path
$env:BPLAY_DATA = (Resolve-Path $DataDir).Path
try {
    $out = & $exe 2>&1
} finally {
    $env:BPLAY_SMOKE_CMDS = $oldCmds
    $env:BPLAY_DATA = $oldData
}
$code = $LASTEXITCODE
$out | ForEach-Object { Write-Host $_ }
if ($code -ne 0) { throw "native smoke exited $code" }

$replies = @($out | Where-Object { $_ -like 'REPLY *' })
if ($replies.Count -ne $Commands.Count) {
    throw "expected $($Commands.Count) replies, got $($replies.Count)"
}
if ($Expect.Count -gt 0) {
    if ($Expect.Count -ne $replies.Count) { throw '-Expect count must match -Commands count' }
    for ($i = 0; $i -lt $replies.Count; $i++) {
        $want = $Expect[$i]
        if ($want.StartsWith('!')) {
            $bad = $want.Substring(1)
            if ($replies[$i].Contains($bad)) { throw "reply $($i + 1) must not contain '$bad': $($replies[$i])" }
        } elseif (-not $replies[$i].Contains($want)) {
            throw "reply $($i + 1) missing '$want': $($replies[$i])"
        }
    }
} elseif (-not ($replies[0] -like 'REPLY *"ok":true*')) {
    throw "first reply was not ok: $($replies[0])"
}
Write-Host "== native smoke: $($replies.Count) replies OK"
