# Packs addon\ into workshop\codingmate.gma with GMod's own gmad.exe, ready for the Workshop.
# addon\addon.json sets the title, type, tags and what to leave out (the in-game self-tests).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-workshop.ps1 [-GmodDir ...]
param([string]$GmodDir)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'gmod-dir.ps1')

$root = Split-Path -Parent $PSScriptRoot
$gmad = Join-Path (Split-Path -Parent (Find-GmodDir $GmodDir)) 'bin\gmad.exe'
if (-not (Test-Path $gmad)) { throw "Can't find $gmad" }
$out = Join-Path $root 'workshop\codingmate.gma'
if (Test-Path $out) { Remove-Item $out }

$ErrorActionPreference = 'Continue'
& $gmad create -folder (Join-Path $root 'addon') -out $out -quiet 2>&1 | ForEach-Object { "$_" } | Out-Host
$code = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
if ($code -ne 0 -or -not (Test-Path $out)) { throw "gmad failed (exit code $code)." }
Write-Host "Built $out"
