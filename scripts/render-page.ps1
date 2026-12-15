# Shared by build-page-images.ps1 and build-thumbnail.ps1: renders one HTML page to a PNG
# with Edge headless and checks the result. Dot-source it.

function Find-Edge {
    $edge = @(
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $edge) { throw "Microsoft Edge wasn't found." }
    $edge
}

# A fresh work folder under %TEMP%. It also holds Edge's own profile, so the user's Edge
# profile is never touched.
function New-RenderWork([string]$Name) {
    $work = Join-Path $env:TEMP $Name
    if (Test-Path $work) { Remove-Item -Recurse -Force $work }
    New-Item -ItemType Directory $work | Out-Null
    $work
}

# Renders $Page to $Png at $Width x $Height. Throws if Edge doesn't write the file, the size
# is wrong, or the page is still magenta: kit.css covers a page in magenta until kit.js has
# seen every web font it names loaded, so a render with fallback letters is never accepted.
function Invoke-PageRender([string]$Page, [string]$Png, [int]$Width, [int]$Height, [string]$Work) {
    $edge = Find-Edge
    $name = Split-Path -Leaf $Page
    $edgeArgs = @(
        '--headless=new', '--disable-gpu', '--hide-scrollbars', '--no-first-run',
        '--force-device-scale-factor=1', "--window-size=$Width,$Height",
        # Lets the web fonts arrive before the screenshot is taken.
        '--virtual-time-budget=15000',
        "--user-data-dir=`"$Work\edge-profile`"", "--screenshot=`"$Png`"", ([Uri]$Page).AbsoluteUri
    ) -join ' '

    # Headless Edge now and then hangs instead of exiting: stop that one process and try again.
    for ($try = 1; $try -le 3; $try++) {
        if (Test-Path $Png) { Remove-Item -Force $Png }
        $p = Start-Process -FilePath $edge -ArgumentList $edgeArgs -PassThru -WindowStyle Hidden
        if (-not $p.WaitForExit(60000)) {
            & taskkill.exe /PID $p.Id /T /F 2>&1 | Out-Null
            Start-Sleep -Seconds 1
        }
        if (Test-Path $Png) { break }
    }
    if (-not (Test-Path $Png)) { throw "Edge didn't render $name (3 tries)." }

    $check = @'
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert("RGB")
w, h = int(sys.argv[2]), int(sys.argv[3])
if im.size != (w, h):
    sys.exit(f"rendered {im.size[0]}x{im.size[1]}, expected {w}x{h}")
magenta = (255, 0, 255)
if all(im.getpixel(p) == magenta for p in [(0, 0), (w - 1, h - 1), (w // 2, h // 2), (w // 3, h // 4)]):
    sys.exit("a web font didn't load (or kit.js didn't run)")
'@
    # From a file: Windows PowerShell 5.1 strips the double quotes out of a -c argument.
    $py = Join-Path $Work 'check.py'
    Set-Content -Path $py -Value $check -Encoding ASCII
    $ErrorActionPreference = 'Continue'
    $out = & python -I $py $Png $Width $Height 2>&1 | ForEach-Object { "$_" }
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($code -ne 0) { throw "${name}: $out" }
}
