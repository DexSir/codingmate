# Uploads CodingMate to the Steam Workshop with GMod's own gmpublish.exe, as the Steam user
# who is signed in (Steam must be running). It builds the .gma first.
#   First upload:  creates the item and saves its id in workshop\workshop-id.txt.
#   Later uploads: updates that item, with -Changes "what changed" as the change note. The
#                  thumbnail stays as it is: scripts\set-workshop-preview.py changes it.
#   -DryRun prints the gmpublish command and uploads nothing.
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\publish-workshop.ps1 [-Changes "..."] [-DryRun]
param([string]$Changes = '', [switch]$DryRun, [string]$GmodDir)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'gmod-dir.ps1')
. (Join-Path $PSScriptRoot 'gmpublish-output.ps1')

$root = Split-Path -Parent $PSScriptRoot
$gmpublish = Join-Path (Split-Path -Parent (Find-GmodDir $GmodDir)) 'bin\gmpublish.exe'
if (-not (Test-Path $gmpublish)) { throw "Can't find $gmpublish" }
$gma = Join-Path $root 'workshop\codingmate.gma'
$icon = Join-Path $root 'workshop\thumbnail.jpg'
$idFile = Join-Path $root 'workshop\workshop-id.txt'
if (-not $id -and -not (Test-Path $icon)) { throw "Can't find $icon. Run scripts\build-thumbnail.py first." }

& (Join-Path $PSScriptRoot 'build-workshop.ps1') -GmodDir $GmodDir

$id = if (Test-Path $idFile) { (Get-Content $idFile -Raw).Trim() } else { '' }
if ($id -and $id -notmatch '^\d+$') { throw "$idFile should hold only the Workshop item id, not '$id'." }
$gmArgs = if ($id) {
    # No -icon: the item has the moving thumbnail, and gmpublish would put the still one back.
    @('update', '-id', $id, '-addon', $gma) + $(if ($Changes) { @('-changes', $Changes) } else { @() })
} else {
    @('create', '-icon', $icon, '-addon', $gma)
}

if ($DryRun) {
    Write-Host "Would run: `"$gmpublish`" $($gmArgs -join ' ')"
    exit 0
}

# gmpublish ends with "Press any key to continue", so it gets an Enter on its input.
$ErrorActionPreference = 'Continue'
$output = "`n" | & $gmpublish @gmArgs 2>&1 | ForEach-Object { "$_" }
$code = $LASTEXITCODE
$ErrorActionPreference = 'Stop'
$output | Out-Host
if ($code -ne 0) { throw "gmpublish failed (exit code $code)." }

if (-not $id) {
    $text = $output -join "`n"
    $newId = Get-NewWorkshopId $text
    if (-not $newId) {
        if ($text -notmatch 'Success!') {
            throw "gmpublish didn't report a successful upload (see its output above). Nothing was saved."
        }
        throw "Uploaded, but the new item's id wasn't in gmpublish's output. Find it on your Workshop page and save it in $idFile."
    }
    Set-Content -Path $idFile -Value $newId -Encoding ASCII
    Write-Host "Saved Workshop id $newId in $idFile"
}
