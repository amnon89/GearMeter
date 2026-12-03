<#
.SYNOPSIS
  Rolls the live WoW Forever install of GearMeter back to a previously
  deployed version, from the backups tools/deploy.ps1 keeps.

.DESCRIPTION
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1 -List
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1 -DryRun
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/rollback.ps1 -To <backup folder name>

  Default: restores the most recent backup whose files differ from what is
  installed now. Before restoring, the currently installed files are backed up
  the same way deploy.ps1 does, so running the default again undoes the
  rollback.

  Restores only the shipped files (the .lua, the .toc and the icon), and
  verifies each by SHA-256 against the backup's manifest.json (never by size).
  Never touches the source repo or the SavedVariables. Unrelated to wowsync /
  wow-forever-sync.

  Exit codes: 0 = restored and verified, nothing to do, -List, or dry run
              1 = anything else (no history, unknown -To, corrupt backup,
                  write failure, hash mismatch).

.PARAMETER Destination
  Installed GearMeter folder (AddOns\GearMeter). Defaults to the live WoW
  Forever install.

.PARAMETER HistoryDir
  Deploy history folder. Defaults to %LOCALAPPDATA%\GearMeter\deploy-history.

.PARAMETER To
  Name of the backup folder to restore (see -List).

.PARAMETER List
  List available backups and exit.

.PARAMETER DryRun
  Show what would be backed up and restored, and write nothing.
#>
[CmdletBinding()]
param(
    [string]$Destination = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GearMeter',
    [string]$HistoryDir = (Join-Path $env:LOCALAPPDATA 'GearMeter\deploy-history'),
    [string]$To,
    [switch]$List,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'DeployHistory.ps1')

$RepoRoot = Split-Path -Parent $PSScriptRoot   # used only for the history-dir guard

function Fail([string]$Message) {
    Write-Host "ROLLBACK FAILED: $Message"
    exit 1
}

# --- guards ---------------------------------------------------------------
$guard = Test-DestinationGuard $Destination
if ($guard) { Fail $guard }

$guard = Test-HistoryGuard $HistoryDir $Destination $RepoRoot
if ($guard) { Fail $guard }

$AddOnsDir = Split-Path -Parent $Destination
# What is installed now.
$Cur = @{ $Script:AddonName = (Get-FileSetHashes $Destination $Script:AddonName) }
$curAddon = $Script:AddonName
$installedVersion = Get-TocVersion (Join-Path $Destination "$curAddon.toc")
if (-not $installedVersion) { $installedVersion = $(if ($Cur[$curAddon].Count) { '(unknown)' } else { '(nothing installed)' }) }

# A backup "is installed" when the addon folder holds exactly its files.
function Test-IsInstalled($Backup) {
    $a = Get-ManifestAddon $Backup.Manifest
    $h = $Cur[$a]
    $h -and $h.Count -and (Test-SameFileSet $h $Backup.Manifest.files $a)
}

$backups = @(Get-Backups $HistoryDir)

# --- list -----------------------------------------------------------------
if ($List) {
    Write-Host "GearMeter deploy history -- $HistoryDir"
    Write-Host "  installed now: $installedVersion"
    Write-Host ''
    if ($backups.Count -eq 0) {
        Write-Host '  (no backups)'
        exit 0
    }
    $rows = foreach ($b in $backups) {
        [pscustomobject]@{
            Backup    = $b.Name
            Addon     = Get-ManifestAddon $b.Manifest
            Version   = $b.Manifest.version
            Timestamp = $b.Manifest.timestamp
            Commit    = Format-Commit $b.Manifest
            Reason    = $b.Manifest.reason
            Note      = $(if (Test-IsInstalled $b) { '= installed' } else { '' })
        }
    }
    $rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
    exit 0
}

# --- choose the backup to restore ----------------------------------------
if ($backups.Count -eq 0) {
    Fail "no deploy history in '$HistoryDir'; there is nothing to roll back to. Nothing was changed."
}

if ($To) {
    $target = $backups | Where-Object { $_.Name -eq $To } | Select-Object -First 1
    if (-not $target) {
        Fail "no backup named '$To' in '$HistoryDir'. Run with -List to see the available backups. Nothing was changed."
    }
} else {
    # skip backups with no recorded .lua (incomplete; -To can still name one, and fails on it)
    $target = $backups | Where-Object { $_.Manifest.files -and $_.Manifest.files.("$(Get-ManifestAddon $_.Manifest).lua") -and -not (Test-IsInstalled $_) } | Select-Object -First 1
    if (-not $target) {
        Fail "every backup in '$HistoryDir' is identical to what is installed; nothing to roll back to. Nothing was changed."
    }
}
$m = $target.Manifest
$tAddon = Get-ManifestAddon $m
if ($tAddon -ne $Script:AddonName) {
    Fail "backup '$($target.Name)' is for an unknown addon '$tAddon'. Nothing was changed."
}
$tDest = $Destination
$tInstalled = $Cur[$tAddon]

# Backups from before a file was shipped (the icon) lack it: restore only what they recorded.
$must = @("$tAddon.lua", "$tAddon.toc")
$RFiles = @((Get-ShippedFilesFor $tAddon) | Where-Object { $m.files.$_ -or $_ -in $must })
# --- validate the backup before touching anything ------------------------
foreach ($f in $RFiles) {
    $want = $m.files.$f
    if (-not $want) { Fail "backup '$($target.Name)' has no recorded hash for $f (incomplete backup). Nothing was changed." }
    $p = Join-Path $target.Path $f
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { Fail "backup '$($target.Name)' is missing $f. Nothing was changed." }
    if ((Get-Sha256 $p) -ne $want) { Fail "backup copy of $f in '$($target.Name)' does not match its manifest by SHA-256 (corrupt backup). Nothing was changed." }
}

$mode = if ($DryRun) { 'DRY RUN (nothing will be written)' } else { 'RESTORE' }
Write-Host "GearMeter rollback -- $mode"
Write-Host "  destination: $tDest"
Write-Host "  history:     $HistoryDir"
Write-Host "  replacing installed version: $installedVersion"
Write-Host "  restoring version:           $($m.version)  (backup $($target.Name))"
Write-Host "  restored build's commit:     $(Format-Commit $m)"
if ($m.commit) { Write-Host "  restored build's full commit: $($m.commit)" }
Write-Host ''

if (Test-IsInstalled $target) {
    Write-Host "Installed files are already identical to backup '$($target.Name)'. Nothing to do; nothing was written."
    exit 0
}

# --- dry run --------------------------------------------------------------
if ($DryRun) {
    if ($tInstalled.Count) {
        Write-Host "  would back up installed $tAddon $installedVersion to $HistoryDir"
    } else {
        Write-Host "  nothing installed in $tDest; no backup of it would be made."
    }
    foreach ($f in $RFiles) {
        $cur = if ($tInstalled[$f]) { $tInstalled[$f] } else { '(not installed)' }
        Write-Host "  $f"
        Write-Host "    installed sha256: $cur"
        Write-Host "    restore sha256:   $($m.files.$f)"
        Write-Host ("    -> " + $(if ($cur -eq $m.files.$f) { 'identical' } else { 'would be replaced' }))
    }
    Write-Host ''
    Write-Host 'Dry run complete. No files were written.'
    exit 0
}

# --- back up what is installed (so this rollback can be reverted) --------
if ($tInstalled.Count) {
    try {
        $backupDir = Backup-Installed $tDest $HistoryDir 'rollback' $tAddon
    } catch {
        Fail "could not back up the installed files to '$HistoryDir' (nothing was overwritten): $($_.Exception.Message)"
    }
    Write-Host "  backed up installed $tAddon to $backupDir"
}
# --- restore --------------------------------------------------------------
try {
    if (-not (Test-Path -LiteralPath $tDest -PathType Container)) {
        New-Item -ItemType Directory -Path $tDest -Force | Out-Null
    }
    foreach ($f in $RFiles) {
        $null = New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $tDest $f))
        Copy-Item -LiteralPath (Join-Path $target.Path $f) -Destination (Join-Path $tDest $f) -Force
    }
} catch {
    Fail "could not write to '$tDest': $($_.Exception.Message)"
}

# --- verify against the manifest -----------------------------------------
$allOk = $true
foreach ($f in $RFiles) {
    $dstHash = Get-Sha256 (Join-Path $tDest $f)
    $ok = $dstHash -eq $m.files.$f
    if (-not $ok) { $allOk = $false }
    Write-Host "  $f"
    Write-Host "    manifest sha256:  $($m.files.$f)"
    Write-Host "    installed sha256: $dstHash"
    Write-Host ("    -> " + $(if ($ok) { 'MATCH' } else { 'MISMATCH' }))
}
Write-Host ''

if (-not $allOk) { Fail 'restored files do not match the backup manifest by SHA-256.' }

try {
    Write-InstalledRecord $HistoryDir (Get-FileSetHashes $tDest $tAddon) $m.version `
        $m.commit $m.dirty $m.shippedFilesDirty 'rollback' $target.Name
    foreach ($r in (Invoke-HistoryPrune $HistoryDir)) { Write-Host "  pruned old backup $r" }
} catch {
    Fail "restored and verified, but could not update deploy history in '$HistoryDir': $($_.Exception.Message)"
}

Write-Host "Rolled back $installedVersion -> $tAddon $($m.version) and verified by SHA-256."
Write-Host 'If WoW Forever is running, type /reload in game to load the restored version.'
exit 0
