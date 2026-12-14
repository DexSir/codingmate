# Shared by the other scripts (dot-source it): finds Garry's Mod's "garrysmod" folder.
# Order: the -GmodDir the script was given, then CODINGMATE_GMOD_DIR, then every Steam library.
function Find-GmodDir([string]$GmodDir) {
    if (-not $GmodDir) { $GmodDir = $env:CODINGMATE_GMOD_DIR }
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
        throw "Couldn't find Garry's Mod. Pass -GmodDir '...\GarrysMod\garrysmod' or set CODINGMATE_GMOD_DIR."
    }
    return (Resolve-Path $GmodDir).Path
}
