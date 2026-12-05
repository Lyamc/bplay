# Deprecated: use .\build.ps1 -EffectsOnly for the native stream library.
#
# The old bpstream bridge is replaced by core/effs/{stream_smb,stream_fd,
# stream_ftp,stream_dav,mpv_host}.c, linked into libbplay_engine.so.
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'build.ps1') -EffectsOnly -SkipAndroid -SkipProofs
exit $LASTEXITCODE
