# check.ps1 — lint and unit tests. Run before every deploy.
#
# luacheck is passed an explicit file list rather than a directory: the Windows
# build of luacheck reports "Permission denied" when handed a directory path,
# checks nothing, and still needs its exit code read carefully - a silent
# zero-files-checked run that looks like a pass is worse than a loud failure.
#
# luacheck is also passed its config EXPLICITLY. It resolves .luacheckrc from
# the CALLER's working directory, not from the files being checked, so running
# this script from anywhere outside the repo silently dropped the config and
# reported all ~190 PZ globals as errors — same files, different answer,
# depending on where the caller happened to be standing.

$ErrorActionPreference = "Stop"
$root = $PSScriptRoot
$failed = $false

Write-Host "== luacheck ==" -ForegroundColor Cyan
$files = @(
    Get-ChildItem (Join-Path $root "42\media\lua\client\*.lua")
    Get-ChildItem (Join-Path $root "tests\*.lua")
) | ForEach-Object { $_.FullName }

if ($files.Count -eq 0) {
    Write-Host "No Lua files found - check the layout." -ForegroundColor Red
    exit 1
}

luacheck --config (Join-Path $root ".luacheckrc") @files
if ($LASTEXITCODE -ne 0) { $failed = $true }

Write-Host ""
Write-Host "== unit tests ==" -ForegroundColor Cyan
$lua = (Get-Command lua -ErrorAction SilentlyContinue)?.Source
if (-not $lua) { $lua = "C:\Program Files (x86)\Lua\5.1\lua.exe" }
if (-not (Test-Path $lua)) {
    Write-Host "lua5.1 not found - skipping tests (install it to run them)." -ForegroundColor Yellow
} else {
    Push-Location $root
    try {
        & $lua "tests/run.lua"
        if ($LASTEXITCODE -ne 0) { $failed = $true }

        Write-Host ""
        Write-Host "== load check ==" -ForegroundColor Cyan
        & $lua "tests/loadcheck.lua"
        if ($LASTEXITCODE -ne 0) { $failed = $true }
    } finally { Pop-Location }
}

if ($failed) {
    Write-Host "`nCHECKS FAILED" -ForegroundColor Red
    exit 1
}
Write-Host "`nAll checks passed." -ForegroundColor Green
exit 0
