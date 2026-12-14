# Builds workshop\thumbnail.jpg (the Steam Workshop icon) from workshop\thumbnail.html:
# Edge renders the page at 512x512, then Pillow saves it as a baseline JPEG with 4:2:0 color,
# which is what the Workshop accepts. Needs Microsoft Edge and Python 3 with Pillow.
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-thumbnail.ps1
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $PSScriptRoot
$page = Join-Path $root 'workshop\thumbnail.html'
$jpg = Join-Path $root 'workshop\thumbnail.jpg'
$work = Join-Path $env:TEMP 'codingmate-thumbnail'
$png = Join-Path $work 'thumbnail.png'

$edge = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $edge) { throw "Microsoft Edge wasn't found." }

if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory $work | Out-Null

# Its own profile folder, so the user's Edge profile is never touched.
$edgeArgs = @(
    '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
    '--force-device-scale-factor=1', '--window-size=512,512',
    "--user-data-dir=$work\edge-profile", "--screenshot=$png", ([Uri]$page).AbsoluteUri
)
# Edge writes notes to stderr, which Windows PowerShell 5.1 would treat as fatal under 'Stop'.
$ErrorActionPreference = 'Continue'
& $edge @edgeArgs 2>&1 | Out-Null
$ErrorActionPreference = 'Stop'
if (-not (Test-Path $png)) { throw "Edge didn't write $png." }

$save = @'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
if im.size != (512, 512):
    sys.exit(f"Edge rendered {im.size[0]}x{im.size[1]}, expected 512x512")
im.save(sys.argv[2], "JPEG", quality=92, subsampling=2, progressive=False, optimize=True)
'@
# From a file: Windows PowerShell 5.1 strips the double quotes out of a -c argument.
$py = Join-Path $work 'save.py'
Set-Content -Path $py -Value $save -Encoding ASCII
& python -I $py $png $jpg
if ($LASTEXITCODE -ne 0) { throw 'Saving the JPEG failed.' }

Remove-Item -Recurse -Force $work
Write-Host "Built $jpg"
