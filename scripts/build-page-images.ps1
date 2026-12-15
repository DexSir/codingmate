# Builds the Workshop page's pictures: renders every workshop\page\*.html with Edge to a PNG
# next to it, at the size the page declares in <meta name="size" content="1260x420">.
# Stops with an error if Edge fails, a size is wrong, a web font didn't load or a PNG is over
# 400 KB. A picture is only replaced once its new render passed every check.
# Needs Microsoft Edge, Python 3 with Pillow, and a web connection (Google Fonts).
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build-page-images.ps1 [-Only banner]
param([string]$Only)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'render-page.ps1')

$root = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $root 'workshop\page'
$maxBytes = 400KB
$work = New-RenderWork 'codingmate-page-images'

$pages = @(Get-ChildItem -Path $dir -Filter '*.html' -File | Sort-Object Name)
if ($Only) { $pages = @($pages | Where-Object { $_.BaseName -eq $Only }) }
if ($pages.Count -eq 0) { throw "No pages to build in $dir." }

foreach ($page in $pages) {
    $html = Get-Content -Raw -Encoding UTF8 $page.FullName
    if ($html -notmatch '<meta\s+name="size"\s+content="(\d+)x(\d+)"') {
        throw "$($page.Name) doesn't declare its size (<meta name=""size"" content=""1260x420"">)."
    }
    $w = [int]$Matches[1]; $h = [int]$Matches[2]
    $tmp = Join-Path $work ($page.BaseName + '.png')
    Invoke-PageRender -Page $page.FullName -Png $tmp -Width $w -Height $h -Work $work
    $bytes = (Get-Item $tmp).Length
    if ($bytes -gt $maxBytes) { throw "$($page.BaseName).png is $([math]::Round($bytes / 1KB)) KB, over the 400 KB limit." }
    $png = Join-Path $dir ($page.BaseName + '.png')
    Copy-Item -Force $tmp $png
    Write-Host ("Built {0}  {1}x{2}  {3} KB" -f $png, $w, $h, [math]::Round($bytes / 1KB))
}

Remove-Item -Recurse -Force $work
