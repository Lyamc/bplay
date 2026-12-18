param(
    [switch]$SkipBuild
)
# Runs instrumented Android smoke + export encoder tests on a connected device.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $SkipBuild) {
    & (Join-Path $root 'build.ps1') -FastCore -SkipProofs
    if ($LASTEXITCODE -ne 0) { throw 'Android debug build failed' }
}
$android = Join-Path $root 'android'
if (-not $env:ANDROID_HOME -and -not $env:ANDROID_SDK_ROOT) {
    $defaultSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
    if (Test-Path $defaultSdk) { $env:ANDROID_HOME = $defaultSdk }
}
Push-Location $android
try {
    $gradlew = if ($env:OS -eq 'Windows_NT') { '.\gradlew.bat' } else { './gradlew' }
    $oldErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    & $gradlew connectedComposeDebugAndroidTest --console=plain
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldErrorAction
    if ($code -ne 0) { throw 'Instrumented Android smoke tests failed' }
} finally {
    Pop-Location
}
Write-Host 'ANDROID SMOKE TESTS PASSED'
