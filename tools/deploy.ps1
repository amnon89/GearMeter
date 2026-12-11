<#
.SYNOPSIS
  Installs the working copy of GearMeter (GearMeter.lua, GearMeter.toc and the
  icon only) into the live WoW Forever AddOns folder and verifies it by SHA-256.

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
  already identical to what would be installed, no addon backup is made
  (nothing would be lost). See tools/DeployHistory.ps1 for the layout;
  tools/rollback.ps1 restores.

  Every installing deploy also copies the game's SavedVariables files for the
  addon (WTF\Account\...\SavedVariables\GearMeter.lua and its .lua.bak) into
  -SavedVarsHistoryDir BEFORE any game file is changed, even when the addon
  files are already identical. If that backup fails, nothing is overwritten.
  Restoring SavedVariables is manual (copy the files back with the game closed).

  Verification is by content hash, never size/mtime: two different .toc
  versions were once byte-identical in size (see docs/engineering.md, "Known footguns").

  -DryRun writes nothing: it reports the SavedVariables files it would back up
  and what would be replaced.

  Unrelated to wowsync / wow-forever-sync. Refuses any destination, history or saved-variables-history folder under a .wowsync folder.

  Exit codes: 0 = done (installed and verified, or dry run completed),
              1 = anything else (missing source, bad arguments, backup
                  failure, write failure, hash mismatch),
              2 = refused because WoWSync is behind the other machine
                  ("sync first", not broken).

.PARAMETER Destination
  Target addon folder. Defaults to the live WoW Forever install.

.PARAMETER HistoryDir
  Where deploy backups are kept. Defaults to
  %LOCALAPPDATA%\GearMeter\deploy-history. Must be outside the AddOns
  folder and outside this repo.

.PARAMETER DryRun
  Hash the source files and any already-installed files, report what would be
  backed up and copied, and write nothing (no backups).

.PARAMETER SavedVarsHistoryDir
  Where SavedVariables backups are kept. Default:
  <parent of HistoryDir>\savedvars-history. Must be outside the AddOns folder,
  the repo, HistoryDir and the WTF folder.

.PARAMETER WtfDir
  The game's WTF folder. Default: derived from -Destination
  (<root>\Interface\AddOns\GearMeter -> <root>\WTF). If it cannot be
  derived, no saved variables are backed up.
#>
[CmdletBinding()]
param(
    [string]$Destination = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GearMeter',
    [string]$HistoryDir = (Join-Path $env:LOCALAPPDATA 'GearMeter\deploy-history'),
    [switch]$DryRun,
    [string]$SavedVarsHistoryDir = '',
    [string]$WtfDir = ''
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'DeployHistory.ps1')
. (Join-Path $PSScriptRoot 'SavedVarsBackup.ps1')

# The complete list of shipped files. Nothing else is ever copied.
$Files = $Script:ShippedFiles

$RepoRoot = Split-Path -Parent $PSScriptRoot

function Fail([string]$Message) {
    Write-Host "DEPLOY FAILED: $Message"
    exit 1
}

# Exit 2: "wait" (WoWSync is behind the other machine; sync first).
function Refuse([string]$Message) {
    Write-Host "DEPLOY REFUSED: $Message"
    exit 2
}

# --- guards ---------------------------------------------------------------
$guard = Test-DestinationGuard $Destination
if ($guard) { Fail $guard }
$guard = Test-HistoryGuard $HistoryDir $Destination $RepoRoot
if ($guard) { Fail $guard }

$StateParent = Split-Path -Parent ([IO.Path]::GetFullPath($HistoryDir).TrimEnd('\', '/'))
if ([string]::IsNullOrWhiteSpace($SavedVarsHistoryDir)) { $SavedVarsHistoryDir = Join-Path $StateParent 'savedvars-history' }
if ([string]::IsNullOrWhiteSpace($WtfDir)) { $WtfDir = Get-WtfDir $Destination }

$addOnsDir = Split-Path -Parent $Destination
if (Test-WowsyncPath $SavedVarsHistoryDir) { Fail "saved variables history dir '$SavedVarsHistoryDir' is inside a wowsync folder/repo." }
if ($addOnsDir -and (Test-PathUnder $SavedVarsHistoryDir $addOnsDir)) { Fail "saved variables history dir '$SavedVarsHistoryDir' must be outside the AddOns folder '$addOnsDir'." }
if (Test-PathUnder $SavedVarsHistoryDir $RepoRoot) { Fail "saved variables history dir '$SavedVarsHistoryDir' must be outside the repo '$RepoRoot'." }
if (Test-PathUnder $SavedVarsHistoryDir $HistoryDir) { Fail "saved variables history dir '$SavedVarsHistoryDir' must not be inside the deploy history '$HistoryDir'." }
if ($WtfDir -and (Test-PathUnder $SavedVarsHistoryDir $WtfDir)) { Fail "saved variables history dir '$SavedVarsHistoryDir' must not be inside the WTF folder '$WtfDir'." }

# --- source files ---------------------------------------------------------
foreach ($f in $Files) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $f) -PathType Leaf)) {
        Fail "source file missing: $(Join-Path $RepoRoot $f)"
    }
}

$Version = Get-TocVersion (Join-Path $RepoRoot 'GearMeter.toc')
$srcHashes = Get-FileSetHashes $RepoRoot
$DeployVersion = if ($Version) { $Version } else { '(no ## Version line found)' }
$installHashes = $srcHashes
$ModeName = 'deploy' # recorded in backup manifests


$repoState = Get-RepoState $RepoRoot
# --- plan -----------------------------------------------------------------
$installedBefore = Get-BackupPlan $Destination
$needBackup = $installedBefore -and -not (Test-SameFileSet $installedBefore.Hashes $installHashes)

$banner = if ($DryRun) { 'DRY RUN (nothing will be written)' } else { 'INSTALL' }
Write-Host "GearMeter deploy -- $banner"
Write-Host "  source:       $RepoRoot"
Write-Host "  destination:  $Destination"
Write-Host "  history:      $HistoryDir"
Write-Host "  .toc version: $DeployVersion"
if ($installedBefore) {
    $iv = if ($installedBefore.Version) { $installedBefore.Version } else { '(unknown)' }
    Write-Host "  replacing installed version: $iv"
}
Write-Host ''

# --- dry run --------------------------------------------------------------
if ($DryRun) {
    $destExists = Test-Path -LiteralPath $Destination -PathType Container
    if (-not $destExists) { Write-Host "  destination folder does not exist; would be created." }
    if ($WtfDir) {
        $svFiles = @(Get-SavedVarsFiles $WtfDir)
        if ($svFiles.Count -gt 0) {
            Write-Host "  saved variables: would back up $($svFiles.Count) file(s) to $SavedVarsHistoryDir"
            foreach ($sf in $svFiles) { Write-Host "    $sf" }
        } else {
            Write-Host "  saved variables: no files found under $WtfDir; nothing would be backed up."
        }
    } else {
        Write-Host '  saved variables: WTF folder not derivable from the destination; none backed up'
    }
    if ($needBackup) {
        Write-Host "  would back up installed version $($installedBefore.Version) to $HistoryDir"
    } elseif ($installedBefore) {
        Write-Host '  installed files are identical to what would be installed; no backup would be made.'
    } else {
        Write-Host '  nothing installed; no backup would be made.'
    }
    foreach ($f in $Files) {
        $dst = Join-Path $Destination $f
        $srcHash = $installHashes[$f]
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

# --- WoWSync guard --------------------------------------------------------
# WoWSync (scheduled task) git-syncs the whole game folder, AddOns included,
# between machines. If the other machine is ahead, the next sync pulls ITS copy
# of GearMeter over this deploy (it did on 2026-12-05: deploy verified, then the
# old build came back). Refuse while behind; syncing first makes the deploy stick.
$wsGit = Join-Path $env:USERPROFILE '.wowsync\repo.git'
if (Test-Path -LiteralPath $wsGit) {
    $prevEap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        & git "--git-dir=$wsGit" fetch --quiet origin main 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $behind = [int]((& git "--git-dir=$wsGit" rev-list --count 'main..origin/main' 2>$null) -join '')
            if ($behind -gt 0) {
                $ErrorActionPreference = $prevEap
                Refuse "WoWSync is $behind commit(s) behind the other machine; it would pull its older GearMeter over this deploy. Run '& `"$($Destination)\..\..\..\.wowsync\wowsync.ps1`" sync' (or quit the game at character select so it pulls), then deploy again."
            }
        } else { Write-Host '  wowsync: could not fetch; skipping the behind-check' }
    } catch { Write-Host "  wowsync: check failed ($($_.Exception.Message)); skipping" }
    $ErrorActionPreference = $prevEap
}

# --- back up saved variables (before any game file changes) ---------------
if ($WtfDir) {
    try {
        $sv = Backup-SavedVars $WtfDir $SavedVarsHistoryDir $ModeName
    } catch {
        Fail "could not back up the saved variables to '$SavedVarsHistoryDir' (nothing was overwritten): $($_.Exception.Message)"
    }
    if ($sv.Path) { Write-Host "  saved variables: backed up $(@($sv.Files).Count) file(s) to $($sv.Path)" }
    else { Write-Host "  saved variables: $($sv.Message)" }
} else {
    Write-Host '  saved variables: WTF folder not derivable from the destination; none backed up'
}

# --- back up what is installed -------------------------------------------
if ($needBackup) {
    try {
        $backupDir = Backup-Installed $Destination $HistoryDir $ModeName
    } catch {
        Fail "could not back up the installed files to '$HistoryDir' (nothing was overwritten): $($_.Exception.Message)"
    }
    Write-Host "  backed up installed version $($installedBefore.Version) to $backupDir"
} elseif ($installedBefore) {
    Write-Host '  installed files are identical to what is being installed; no backup made.'
}

# --- install --------------------------------------------------------------
try {
    if (-not (Test-Path -LiteralPath $Destination -PathType Container)) {
        New-Item -ItemType Directory -Path $Destination -Force | Out-Null
        Write-Host "  created $Destination"
    }
    foreach ($f in $Files) {
        $dst = Join-Path $Destination $f
        $null = New-Item -ItemType Directory -Force (Split-Path -Parent $dst)
        Copy-Item -LiteralPath (Join-Path $RepoRoot $f) -Destination $dst -Force
    }
} catch {
    Fail "could not write to '$Destination': $($_.Exception.Message)"
}

# --- verify by content hash ----------------------------------------------
$allOk = $true
foreach ($f in $Files) {
    $srcHash = $installHashes[$f]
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
    Write-InstalledRecord $HistoryDir (Get-FileSetHashes $Destination) $DeployVersion `
        $repoState.commit $repoState.dirty $repoState.shippedFilesDirty 'deploy' $null
    foreach ($r in (Invoke-HistoryPrune $HistoryDir)) { Write-Host "  pruned old backup $r" }
} catch {
    Fail "installed and verified, but could not update deploy history in '$HistoryDir': $($_.Exception.Message)"
}

Write-Host "Installed GearMeter $DeployVersion and verified by SHA-256."
Write-Host 'If WoW Forever is running, type /reload in game to load the new version.'
exit 0
