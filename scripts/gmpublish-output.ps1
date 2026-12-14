# Reads gmpublish.exe's output. Dot-sourced by publish-workshop.ps1.

# The new Workshop item's id from a "create" run, or $null if it isn't there.
# Only gmpublish's own success line counts: Steam's DLL prints the uploader's SteamID64
# ("Caching Steam ID:  7656...") before it, so a looser match would save the wrong number.
function Get-NewWorkshopId([string]$Output) {
    $m = [regex]::Match($Output, 'Success! Your new item ID is (\d+)!')
    if ($m.Success) { return $m.Groups[1].Value }
    return $null
}
