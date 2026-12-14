# Copies the CodingMate addon into Garry's Mod (garrysmod/addons/codingmate).
# Usage: powershell -File scripts/install-addon.ps1 [-GmodDir "...\GarrysMod\garrysmod"]
param([string]$GmodDir)
. (Join-Path $PSScriptRoot 'gmod-dir.ps1')

try { $GmodDir = Find-GmodDir $GmodDir } catch { Write-Error $_; exit 1 }

$src = Join-Path $PSScriptRoot "..\addon"
$dst = Join-Path $GmodDir "addons\codingmate"
robocopy $src $dst /MIR /NJH /NJS /NDL /NFL /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed with code $LASTEXITCODE"; exit 1 }
Write-Host "Installed CodingMate addon to $dst"
exit 0
