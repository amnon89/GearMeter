# Copies the launcher files to C:\agent\bin\launcher and verifies each by SHA-256 (never size/mtime).
# Run by hand (Amnon's step). Exit 1 on any MISMATCH.
param([string]$Dest = 'C:\agent\bin\launcher')
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$files = 'worker.py', 'policy.py', 'policy.json', 'empty-mcp.json'
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
$bad = 0
foreach ($f in $files) {
  Copy-Item -LiteralPath (Join-Path $src $f) -Destination (Join-Path $Dest $f) -Force
  $a = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $src $f)).Hash
  $b = (Get-FileHash -Algorithm SHA256 -LiteralPath (Join-Path $Dest $f)).Hash
  if ($a -eq $b) { "$f SHA-256 MATCH $a" } else { "$f SHA-256 MISMATCH src=$a dest=$b"; $bad++ }
}
exit ([int]($bad -gt 0))
