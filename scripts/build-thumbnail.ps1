# Builds workshop\thumbnail.jpg (the Steam Workshop icon) from workshop\thumbnail.html:
# Edge renders the page at 512x512, then Pillow saves it as a baseline JPEG with 4:2:0 color,
# which is what the Workshop accepts. Stops with an error if Edge fails or a web font didn't
# load. Needs Microsoft Edge, Python 3 with Pillow, and a web connection (Google Fonts).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-thumbnail.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'render-page.ps1')

$root = Split-Path -Parent $PSScriptRoot
$page = Join-Path $root 'workshop\thumbnail.html'
$jpg = Join-Path $root 'workshop\thumbnail.jpg'
$work = New-RenderWork 'codingmate-thumbnail'
$png = Join-Path $work 'thumbnail.png'

Invoke-PageRender -Page $page -Png $png -Width 512 -Height 512 -Work $work

$save = @'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
im.save(sys.argv[2], "JPEG", quality=92, subsampling=2, progressive=False, optimize=True)
'@
# From a file: Windows PowerShell 5.1 strips the double quotes out of a -c argument.
$py = Join-Path $work 'save.py'
Set-Content -Path $py -Value $save -Encoding ASCII
& python -I $py $png $jpg
if ($LASTEXITCODE -ne 0) { throw 'Saving the JPEG failed.' }

Remove-Item -Recurse -Force $work
Write-Host "Built $jpg"
