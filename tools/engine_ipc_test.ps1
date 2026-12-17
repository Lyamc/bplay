# Regression test for core/effs/engine_ipc.c: timed-out requests are cancelled,
# queued timeouts are discarded, and out-of-order concurrent replies are
# matched by request tag. Compiles engine_ipc.c against a small Windows shim.
param([string]$Clang = '')
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$proj = Split-Path -Parent $root
if (-not $Clang) {
    $onPath = Get-Command clang -ErrorAction SilentlyContinue
    if ($onPath) { $Clang = $onPath.Source }
}
if (-not $Clang) {
    foreach ($c in @('C:\Program Files\LLVM\bin\clang.exe')) {
        if (Test-Path $c) { $Clang = $c; break }
    }
}
if (-not $Clang) { throw 'host clang not found; pass -Clang <path>' }
$inc = Join-Path $root 'engine_ipc_test'
$out = Join-Path $proj '_tmp\engine_ipc_test.exe'
& $Clang --target=x86_64-pc-windows-msvc -std=c11 -O0 -Wno-deprecated-declarations `
    -I $inc -include (Join-Path $inc 'ipc_shim.h') `
    (Join-Path $inc 'test.c') (Join-Path $proj 'core\effs\engine_ipc.c') `
    -lws2_32 -o $out
if ($LASTEXITCODE -ne 0) { throw 'clang failed' }
& $out
if ($LASTEXITCODE -ne 0) { throw 'engine IPC test failed' }

