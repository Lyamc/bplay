# Deprecated: use .\build.ps1 (see AGENTS.md). Kept as a compatibility shim.
#
#   .\build_dev.ps1                 # debug APK, optimised (-O2) core
#   .\build_dev.ps1 -FastCore       # -O0 core
#   .\build_dev.ps1 -ForceCore      # rebuild the Bend core unconditionally
param(
    [switch]$FastCore,
    [switch]$ForceCore
)

$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'build.ps1') -FastCore:$FastCore -ForceCore:$ForceCore
exit $LASTEXITCODE
