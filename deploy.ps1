# deploy.ps1 — copy the mod into the Project Zomboid mods directory.
#
# Usage:  .\deploy.ps1            # copy
#         .\deploy.ps1 -Check     # lint + tests first, refuse to copy on failure
#
# What gets copied:
#   mod.info   — the B41-style root manifest, so the mod is listed either way
#   42\        — the Build 42 payload (its own mod.info plus media\lua\client)
#   common\    — shared assets (empty for now; present so the layout is right)
#
# What is NOT copied: tests\, .luacheckrc, deploy.ps1, README.md — dev-only
# files that PZ has no use for and that would just sit in the game directory.
#
# The destination is REPLACED, not merged. That is deliberate: a stale
# VitalsReadout_*.lua left behind by a rename would still be loaded by the game
# (PZ loads every .lua it finds in the folder), and debugging a mod that is half
# one version and half another is a genuinely bad afternoon.

[CmdletBinding()]
param(
    [switch]$Check
)

$ErrorActionPreference = "Stop"

$SrcDir  = $PSScriptRoot
$DestDir = Join-Path $env:USERPROFILE "Zomboid\mods\vitals_readout"

if ($Check) {
    Write-Host "Running checks before deploy..." -ForegroundColor Cyan
    & (Join-Path $SrcDir "check.ps1")
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Checks failed - not deploying." -ForegroundColor Red
        exit 1
    }
}

if ((Resolve-Path $SrcDir).Path -eq (Resolve-Path -ErrorAction SilentlyContinue $DestDir).Path) {
    Write-Host "Source and destination are the same directory - nothing to copy."
    exit 0
}

Write-Host "Source : $SrcDir"
Write-Host "Dest   : $DestDir"

# Remove only the payload subtrees, never the whole mod folder: PZ writes
# nothing in there today, but blowing away a directory the game owns on every
# deploy is a habit that eventually costs something.
foreach ($sub in @("42", "common")) {
    $p = Join-Path $DestDir $sub
    if (Test-Path $p) { Remove-Item -Recurse -Force $p }
}
if (-not (Test-Path $DestDir)) {
    New-Item -ItemType Directory -Force -Path $DestDir | Out-Null
}

Copy-Item -Recurse -Force (Join-Path $SrcDir "42") $DestDir
$common = Join-Path $SrcDir "common"
if (Test-Path $common) { Copy-Item -Recurse -Force $common $DestDir }
Copy-Item -Force (Join-Path $SrcDir "mod.info") $DestDir
$poster = Join-Path $SrcDir "poster.png"
if (Test-Path $poster) { Copy-Item -Force $poster $DestDir }

$count = (Get-ChildItem -Recurse -File $DestDir | Measure-Object).Count
Write-Host "Deploy complete -> $DestDir ($count files)" -ForegroundColor Green
Write-Host "Enable it in-game under Mods, then press F7." -ForegroundColor Green
