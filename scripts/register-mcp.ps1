# Registers the CodingMate MCP server with Claude Code (user scope), so every new Claude
# session can use it. Run it from where the CodingMate files will stay: the registration
# points at this folder's mcp\src\index.ts.
#   powershell -NoProfile -ExecutionPolicy Bypass -File scripts\register-mcp.ps1
$ErrorActionPreference = 'Stop'

# Windows PowerShell 5.1 turns anything a native program writes to stderr into an error,
# which 'Stop' would make fatal (claude and npm both write notes there). So native calls
# run under 'Continue' and are judged by their exit code alone.
function Invoke-Native([scriptblock]$Block, [switch]$Quiet) {
    $ErrorActionPreference = 'Continue'
    if ($Quiet) { & $Block *> $null } else { & $Block 2>&1 | ForEach-Object { "$_" } | Out-Host }
    return $LASTEXITCODE
}

$root = Split-Path -Parent $PSScriptRoot
$mcpDir = Join-Path $root 'mcp'
$entry = Join-Path $mcpDir 'src\index.ts'
if (-not (Test-Path $entry)) { throw "Can't find $entry" }

# Node runs the TypeScript directly (type stripping): Node 22.18+ or 23.6+.
$nodeVersion = (& node --version) -replace '^v', ''
$parts = $nodeVersion.Split('.') | ForEach-Object { [int]$_ }
$okNode = ($parts[0] -ge 24) -or ($parts[0] -eq 23 -and $parts[1] -ge 6) -or ($parts[0] -eq 22 -and $parts[1] -ge 18)
if (-not $okNode) { throw "CodingMate needs Node 22.18+ or 23.6+ (found $nodeVersion)." }

if (-not (Test-Path (Join-Path $mcpDir 'node_modules'))) {
    Write-Host 'Installing the MCP server''s packages...'
    if ((Invoke-Native { npm --prefix $mcpDir install --no-fund --no-audit }) -ne 0) { throw 'npm install failed.' }
}

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
    throw "The 'claude' command isn't on PATH. Install Claude Code, or add this server by hand: node `"$entry`""
}

# Re-registering replaces an older entry (for example after moving the folder).
if ((Invoke-Native -Quiet { claude mcp get codingmate }) -eq 0) {
    [void](Invoke-Native -Quiet { claude mcp remove codingmate --scope user })
}

if ((Invoke-Native { claude mcp add codingmate --scope user -- node "$entry" }) -ne 0) { throw 'claude mcp add failed.' }
Write-Host "Registered CodingMate -> node $entry"
Write-Host 'Open a NEW Claude session to use it.'
