# Copies the launcher files to C:\agent\bin\launcher and verifies each by SHA-256 (never size/mtime).
# Run by hand (Amnon's step). Exit 1 on any MISMATCH.
param([string]$Dest = 'C:\agent\bin\launcher', [string]$BinDest = 'C:\agent\bin')
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$files = 'worker.py', 'policy.py', 'policy.json', 'empty-mcp.json'
# Wrapper scripts go to C:\agent\bin itself (not the launcher subfolder).
$binFiles = 'run-poller.ps1', 'verify.ps1'
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
New-Item -ItemType Directory -Force -Path $BinDest | Out-Null
$bad = 0
$jobs = @(foreach ($f in $files) { ,@($f, $Dest) }) + @(foreach ($f in $binFiles) { ,@($f, $BinDest) })
foreach ($j in $jobs) {
  $f = $j[0]; $d = $j[1]
  Copy-Item -LiteralPath (Join-Path $src $f) -Destination (Join-Path $d $f) -Force
  $a = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $src $f)).Hash
  $b = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $d $f)).Hash
  if ($a -eq $b) { "$f SHA-256 MATCH $a" } else { "$f SHA-256 MISMATCH src=$a dest=$b"; $bad++ }
}
exit ([int]($bad -gt 0))
