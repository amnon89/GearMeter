<#
.SYNOPSIS
  Installs the working copy of UpgradeScout (UpgradeScout.lua + UpgradeScout.toc
  only) into the live WoW Forever AddOns folder and verifies it by SHA-256.

.DESCRIPTION
  This is the ONLY place that writes the addon into the game folder (apart
  from tools/rollback.ps1, which restores an earlier deploy). The /deploy
  OpenCode command runs the test suite first and then calls this script; it
  can also be run by hand:

    powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1 -DryRun
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy.ps1

  It does not run the tests itself -- run `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tests/run_all.py` first.

  Before overwriting, the currently installed files are copied into a new
  backup folder under -HistoryDir with a manifest.json (version, SHA-256s,
  timestamp, and the repo commit/dirty state recorded when that build was
  deployed). The newest 10 backups are kept. If the installed files are
  already identical to the source, no backup is made (nothing would be lost).
  See tools/DeployHistory.ps1 for the layout; tools/rollback.ps1 restores.

  Verification is by content hash, never size/mtime: two different .toc
  versions were once byte-identical in size (see CLAUDE.md, "Known footguns").

  Unrelated to wowsync / wow-forever-sync. Refuses any destination or history
  folder under a .wowsync folder.

  Exit codes: 0 = installed and verified (or dry run completed),
              1 = anything else (missing source, backup failure, write
                  failure, hash mismatch).

.PARAMETER Destination
  Target addon folder. Defaults to the live WoW Forever install.

.PARAMETER HistoryDir
  Where deploy backups are kept. Defaults to
  %LOCALAPPDATA%\UpgradeScout\deploy-history. Must be outside the AddOns
  folder and outside this repo.

.PARAMETER DryRun
  Hash the source files and any already-installed files, report what would be
  backed up and copied, and write nothing.
#>
[CmdletBinding()]
param(
    [string]$Destination = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\UpgradeScout',
    [string]$HistoryDir = (Join-Path $env:LOCALAPPDATA 'UpgradeScout\deploy-history'),
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'DeployHistory.ps1')

# The complete list of shipped files. Nothing else is ever copied.
$Files = $Script:ShippedFiles

$RepoRoot = Split-Path -Parent $PSScriptRoot

function Fail([string]$Message) {
    Write-Host "DEPLOY FAILED: $Message"
    exit 1
}

# --- guards ---------------------------------------------------------------
$guard = Test-DestinationGuard $Destination
if ($guard) { Fail $guard }
$guard = Test-HistoryGuard $HistoryDir $Destination $RepoRoot
if ($guard) { Fail $guard }

foreach ($f in $Files) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $f) -PathType Leaf)) {
        Fail "source file missing: $(Join-Path $RepoRoot $f)"
    }
}

$Version = Get-TocVersion (Join-Path $RepoRoot 'UpgradeScout.toc')
if (-not $Version) { $Version = '(no ## Version line found)' }

$srcHashes = Get-FileSetHashes $RepoRoot
$installedBefore = Get-BackupPlan $Destination
$needBackup = $installedBefore -and -not (Test-SameFileSet $installedBefore.Hashes $srcHashes)

$mode = if ($DryRun) { 'DRY RUN (nothing will be written)' } else { 'INSTALL' }
Write-Host "UpgradeScout deploy -- $mode"
Write-Host "  source:       $RepoRoot"
Write-Host "  destination:  $Destination"
Write-Host "  history:      $HistoryDir"
Write-Host "  .toc version: $Version"
if ($installedBefore) {
    $iv = if ($installedBefore.Version) { $installedBefore.Version } else { '(unknown)' }
    Write-Host "  replacing installed version: $iv"
}
Write-Host ''

# --- dry run --------------------------------------------------------------
if ($DryRun) {
    $destExists = Test-Path -LiteralPath $Destination -PathType Container
    if (-not $destExists) { Write-Host "  destination folder does not exist; would be created." }
    if ($needBackup) {
        Write-Host "  would back up installed version $($installedBefore.Version) to $HistoryDir"
    } elseif ($installedBefore) {
        Write-Host '  installed files are identical to the source; no backup would be made.'
    } else {
        Write-Host '  nothing installed; no backup would be made.'
    }
    foreach ($f in $Files) {
        $src = Join-Path $RepoRoot $f
        $dst = Join-Path $Destination $f
        $srcHash = Get-Sha256 $src
        if (Test-Path -LiteralPath $dst -PathType Leaf) {
            $dstHash = Get-Sha256 $dst
            $status = if ($srcHash -eq $dstHash) { 'identical, would overwrite with same content' } else { 'DIFFERS, would be replaced' }
        } else {
            $dstHash = '(not installed)'
            $status = 'would be copied'
        }
        Write-Host "  $f"
        Write-Host "    source sha256:    $srcHash"
        Write-Host "    installed sha256: $dstHash"
        Write-Host "    -> $status"
    }
    Write-Host ''
    Write-Host 'Dry run complete. No files were written.'
    exit 0
}

# --- back up what is installed -------------------------------------------
# Record the provenance of the build being installed now (before any write),
# so it reflects the tree the files are copied from.
$repoState = Get-RepoState $RepoRoot

if ($needBackup) {
    try {
        $backupDir = Backup-Installed $Destination $HistoryDir 'deploy'
    } catch {
        Fail "could not back up the installed files to '$HistoryDir' (nothing was overwritten): $($_.Exception.Message)"
    }
    Write-Host "  backed up installed version $($installedBefore.Version) to $backupDir"
} elseif ($installedBefore) {
    Write-Host '  installed files are identical to the source; no backup made.'
}

# --- install --------------------------------------------------------------
try {
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
        Write-Host "  created $Destination"
    }
    foreach ($f in $Files) {
        Copy-Item -LiteralPath (Join-Path $RepoRoot $f) -Destination (Join-Path $Destination $f) -Force
    }
} catch {
    Fail "could not write to '$Destination': $($_.Exception.Message)"
}

# --- verify by content hash ----------------------------------------------
$allOk = $true
foreach ($f in $Files) {
    $srcHash = Get-Sha256 (Join-Path $RepoRoot $f)
    $dstHash = Get-Sha256 (Join-Path $Destination $f)
    $ok = $srcHash -eq $dstHash
    if (-not $ok) { $allOk = $false }
    Write-Host "  $f"
    Write-Host "    source sha256:    $srcHash"
    Write-Host "    installed sha256: $dstHash"
    Write-Host ("    -> " + $(if ($ok) { 'MATCH' } else { 'MISMATCH' }))
}
Write-Host ''

if (-not $allOk) { Fail 'installed files do not match the source by SHA-256.' }

# --- record provenance, prune history -------------------------------------
try {
    Write-InstalledRecord $HistoryDir (Get-FileSetHashes $Destination) $Version `
        $repoState.commit $repoState.dirty $repoState.shippedFilesDirty 'deploy' $null
    foreach ($r in (Invoke-HistoryPrune $HistoryDir)) { Write-Host "  pruned old backup $r" }
} catch {
    Fail "installed and verified, but could not update deploy history in '$HistoryDir': $($_.Exception.Message)"
}

Write-Host "Installed UpgradeScout $Version and verified by SHA-256."
Write-Host 'If WoW Forever is running, type /reload in game to load the new version.'
exit 0
