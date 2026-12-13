# Copies the LiveChip addon into Garry's Mod (garrysmod/addons/livechip).
# Usage: powershell -File scripts/install-addon.ps1 [-GmodDir "...\GarrysMod\garrysmod"]
param([string]$GmodDir)

if (-not $GmodDir) { $GmodDir = $env:LIVECHIP_GMOD_DIR }
if (-not $GmodDir) {
    $steam = (Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
    $libraries = @()
    if ($steam) {
        $libraries += $steam
        $vdf = Join-Path $steam "steamapps\libraryfolders.vdf"
        if (Test-Path $vdf) {
            foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s+"([^"]+)"')) {
                $libraries += $m.Groups[1].Value.Replace('\\', '\')
            }
        }
    }
    $libraries += "C:\Program Files (x86)\Steam"
    foreach ($lib in $libraries) {
        $candidate = Join-Path $lib "steamapps\common\GarrysMod\garrysmod"
        if (Test-Path $candidate) { $GmodDir = $candidate; break }
    }
}
if (-not $GmodDir -or -not (Test-Path $GmodDir)) {
    Write-Error "Couldn't find Garry's Mod. Pass -GmodDir '...\GarrysMod\garrysmod' or set LIVECHIP_GMOD_DIR."
    exit 1
}

$src = Join-Path $PSScriptRoot "..\addon"
$dst = Join-Path $GmodDir "addons\livechip"
robocopy $src $dst /MIR /NJH /NJS /NDL /NFL /NP | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Error "robocopy failed with code $LASTEXITCODE"; exit 1 }
Write-Host "Installed LiveChip addon to $dst"
exit 0
