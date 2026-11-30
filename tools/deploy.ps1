<#
.SYNOPSIS
  Installs the working copy of GearMeter (GearMeter.lua, GearMeter.toc and the
  icon only) into the live WoW Forever AddOns folder and verifies it by SHA-256.

  Rename migration (the addon was UpgradeScout before 0.29), idempotent:
    - AddOns\UpgradeScout, if present, is moved into the deploy history as a
      backup (not deleted) so the old and new addon never load together;
      tools/rollback.ps1 can restore it.
    - Each WTF\Account\*\SavedVariables\UpgradeScout.lua(.bak) and
      WTF\Account\*\<realm>\<char>\SavedVariables\UpgradeScout.lua(.bak) is
      copied to GearMeter.lua(.bak) beside it, only if that file is absent;
      the original stays. Every migrated path is reported.
    - The default state folder %LOCALAPPDATA%\UpgradeScout moves to
      %LOCALAPPDATA%\GearMeter once (only when -HistoryDir is not given).
  A second run, or a run on the other machine after a WTF sync, changes nothing.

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
  addon (WTF\Account\...\SavedVariables\GearMeter.lua and UpgradeScout.lua, and their .lua.bak) into
  -SavedVarsHistoryDir BEFORE any game file is changed, even when the addon
  files are already identical. If that backup fails, nothing is overwritten.
  Restoring SavedVariables is manual (copy the files back with the game closed).

  Verification is by content hash, never size/mtime: two different .toc
  versions were once byte-identical in size (see CLAUDE.md, "Known footguns").

  Modes:
    plain       (no new flags) Install the working copy as before. Refused
                (exit 2) while a validation lock is held.
    validation  (-Task <id>) Install the working copy from a task branch (not
                main) with the .toc version stamped in the DEPLOYED copy only:
                <ver>-t<id> when <id> is all digits, else <ver>-<id>. The repo
                .toc is never written. Takes the validation lock for <id>
                (refreshing it when <id> already holds it); another task
                holding it -> exit 2.
    post-merge  (-PostMerge [-Task <id>]) Install the committed, unstamped
                build from a clean main, then release the lock held by <id>.
                No lock: deploys normally. Lock held by someone else, or
                held and no -Task given: exit 2.
    release     (-Release -Task <id>) Only release the lock held by <id>.
                Touches nothing in the game folder and makes no backups.

  -DryRun works with every mode and writes nothing: it reports the lock state,
  the stamped version and the SavedVariables files it would back up.

  Unrelated to wowsync / wow-forever-sync. Refuses any destination, history,
  lock or saved-variables-history folder under a .wowsync folder.

  Exit codes: 0 = done (installed and verified, dry run completed, or nothing
                  to release),
              1 = anything else (missing source, bad arguments, wrong branch,
                  backup failure, write failure, hash mismatch),
              2 = refused because the validation lock is held by another task
                  (or is unreadable). "Wait", not "broken".

.PARAMETER Destination
  Target addon folder. Defaults to the live WoW Forever install.

.PARAMETER HistoryDir
  Where deploy backups are kept. Defaults to
  %LOCALAPPDATA%\GearMeter\deploy-history. Must be outside the AddOns
  folder and outside this repo.

.PARAMETER DryRun
  Hash the source files and any already-installed files, report what would be
  backed up and copied, and write nothing (no lock, no backups).

.PARAMETER Task
  Validation task id (letters, digits, . _ -; max 40 chars; starts with a letter
  or digit). Selects validation mode; also names the lock to release/finish
  with -Release / -PostMerge.

.PARAMETER Release
  With -Task: release the validation lock held by that task and do nothing else.

.PARAMETER PostMerge
  Deploy the unstamped committed build from a clean main and release the
  validation lock (see Modes).

.PARAMETER LockPath
  Validation lock file. Default: <parent of HistoryDir>\validation.lock.
  Must be outside the AddOns folder and the repo.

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
    [string]$Task,
    [switch]$Release,
    [switch]$PostMerge,
    [string]$LockPath = '',
    [string]$SavedVarsHistoryDir = '',
    [string]$WtfDir = ''
)

$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'DeployHistory.ps1')
. (Join-Path $PSScriptRoot 'ValidationLock.ps1')
. (Join-Path $PSScriptRoot 'SavedVarsBackup.ps1')

# The complete list of shipped files. Nothing else is ever copied.
$Files = $Script:ShippedFiles

$RepoRoot = Split-Path -Parent $PSScriptRoot

function Fail([string]$Message) {
    Write-Host "DEPLOY FAILED: $Message"
    exit 1
}

# Exit 2: the validation lock says "wait" (held by another task, or unreadable).
function Refuse([string]$Message) {
    Write-Host "DEPLOY REFUSED: $Message"
    exit 2
}

function Get-LockFileHash($Lock, [string]$Name) {
    if (-not $Lock -or -not $Lock.Files) { return $null }
    if ($Lock.Files -is [System.Collections.IDictionary]) { return $Lock.Files[$Name] }
    $Lock.Files.$Name
}

# Build the stamped .toc bytes in memory: only the value after "## Version:" on
# the first matching line changes; every other byte is kept. $null = no such line.
function Get-StampedTocBytes([string]$TocPath, [string]$NewVersion) {
    $enc  = New-Object System.Text.UTF8Encoding($false)
    $text = $enc.GetString([IO.File]::ReadAllBytes($TocPath))
    $m = [regex]::Match($text, '(?m)^(##\s*Version:\s*)(\S+)')
    if (-not $m.Success) { return $null }
    $g = $m.Groups[2]
    $stamped = $text.Substring(0, $g.Index) + $NewVersion + $text.Substring($g.Index + $g.Length)
    , $enc.GetBytes($stamped)
}

# --- arguments and mode ----------------------------------------------------
$HasTask = -not [string]::IsNullOrEmpty($Task)
if ($Release -and $PostMerge) { Fail '-Release and -PostMerge cannot be combined.' }
if ($Release -and -not $HasTask) { Fail '-Release needs -Task <id> (the task that holds the lock).' }
if ($HasTask -and -not (Test-ValidationTaskId $Task)) {
    Fail "invalid -Task '$Task': use letters, digits, '.', '_' or '-' (max 40 characters, starting with a letter or digit)."
}

$ModeName = if ($Release) { 'release' } elseif ($PostMerge) { 'post-merge' } elseif ($HasTask) { 'validation' } else { 'deploy' }

# --- guards ---------------------------------------------------------------
$guard = Test-DestinationGuard $Destination
if ($guard) { Fail $guard }
$guard = Test-HistoryGuard $HistoryDir $Destination $RepoRoot
if ($guard) { Fail $guard }

# --- rename: the default state folder moves once ----------------------------
# Only for the default -HistoryDir (an explicit one is the caller's choice).
# After argument checks and guards, but before the lock is read: the lock (and
# the history a rollback needs) must be read from wherever it lives, so the
# move has to come first, in every mode. A dry run moves nothing and reads the
# old folder instead. Both folders existing is reported, never merged.
$stateMoveNote = $null
if (-not $PSBoundParameters.ContainsKey('HistoryDir')) {
    try { $stateMoveNote = Move-LegacyStateDir -DryRun:$DryRun }
    catch { Fail "could not move the deploy state folder to %LOCALAPPDATA%\$($Script:AddonName): $($_.Exception.Message)" }
    if ($DryRun -and $stateMoveNote -like 'would move*') { $HistoryDir = Join-Path $env:LOCALAPPDATA "$($Script:LegacyAddonName)\deploy-history" }
}

$StateParent = Split-Path -Parent ([IO.Path]::GetFullPath($HistoryDir).TrimEnd('\', '/'))
if ([string]::IsNullOrWhiteSpace($LockPath)) { $LockPath = Join-Path $StateParent 'validation.lock' }
if ([string]::IsNullOrWhiteSpace($SavedVarsHistoryDir)) { $SavedVarsHistoryDir = Join-Path $StateParent 'savedvars-history' }
if ([string]::IsNullOrWhiteSpace($WtfDir)) { $WtfDir = Get-WtfDir $Destination }

$addOnsDir = Split-Path -Parent $Destination
if (Test-WowsyncPath $LockPath) { Fail "lock file '$LockPath' is inside a wowsync folder/repo." }
if ($addOnsDir -and (Test-PathUnder $LockPath $addOnsDir)) { Fail "lock file '$LockPath' must be outside the AddOns folder '$addOnsDir'." }
if (Test-PathUnder $LockPath $RepoRoot) { Fail "lock file '$LockPath' must be outside the repo '$RepoRoot'." }

if (Test-WowsyncPath $SavedVarsHistoryDir) { Fail "saved variables history dir '$SavedVarsHistoryDir' is inside a wowsync folder/repo." }
if ($addOnsDir -and (Test-PathUnder $SavedVarsHistoryDir $addOnsDir)) { Fail "saved variables history dir '$SavedVarsHistoryDir' must be outside the AddOns folder '$addOnsDir'." }
if (Test-PathUnder $SavedVarsHistoryDir $RepoRoot) { Fail "saved variables history dir '$SavedVarsHistoryDir' must be outside the repo '$RepoRoot'." }
if (Test-PathUnder $SavedVarsHistoryDir $HistoryDir) { Fail "saved variables history dir '$SavedVarsHistoryDir' must not be inside the deploy history '$HistoryDir'." }
if ($WtfDir -and (Test-PathUnder $SavedVarsHistoryDir $WtfDir)) { Fail "saved variables history dir '$SavedVarsHistoryDir' must not be inside the WTF folder '$WtfDir'." }

# --- release mode: only the lock ------------------------------------------
if ($Release) {
    Write-Host "GearMeter deploy -- $(if ($DryRun) { 'DRY RUN (nothing will be written)' } else { 'RELEASE' })"
    Write-Host '  mode: release'
    Write-Host "  task: $Task"
    Write-Host "  lock: $LockPath"
    try {
        if ($DryRun) {
            $cur = Get-ValidationLock $LockPath
            if (-not $cur) { Write-Host '  no validation lock is held; nothing to release.' }
            elseif ($cur.Corrupt -and $cur.Stale) { Write-Host '  the lock file is unreadable and stale; a real run would remove it.' }
            elseif ($cur.Corrupt) { Write-Host '  the lock file is unreadable; a real run would be REFUSED (exit 2).' }
            elseif ($cur.Task -eq $Task) { Write-Host "  would release the lock held by $(Format-ValidationLockHolder $cur)." }
            else { Write-Host "  lock is held by $(Format-ValidationLockHolder $cur); a real run would be REFUSED (exit 2)." }
            Write-Host ''
            Write-Host 'Dry run complete. No files were written.'
            exit 0
        }
        $res = Remove-ValidationLock $Task $LockPath
    } catch {
        Fail "could not release the validation lock at '$LockPath': $($_.Exception.Message)"
    }
    if ($res.Released) {
        Write-Host "  $($res.Message)."
        exit 0
    }
    if (-not $res.WasHeld) {
        Write-Host '  no validation lock is held; nothing to release.'
        exit 0
    }
    Refuse "cannot release: $($res.Message)"
}

# --- source files ---------------------------------------------------------
foreach ($f in $Files) {
    if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot $f) -PathType Leaf)) {
        Fail "source file missing: $(Join-Path $RepoRoot $f)"
    }
}

$Version = Get-TocVersion (Join-Path $RepoRoot 'GearMeter.toc')
$srcHashes = Get-FileSetHashes $RepoRoot

# Current branch ('HEAD' = detached, error = not a git repo: both mean no branch).
$Branch = $null
do {
    $ErrorActionPreference = 'Continue'
    try {
        $b = (& git -C $RepoRoot rev-parse --abbrev-ref HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and $b) { $Branch = "$b".Trim() }
    } catch { }
    $ErrorActionPreference = 'Stop'
} while ($false)
if ($Branch -eq 'HEAD' -or [string]::IsNullOrWhiteSpace($Branch)) { $Branch = $null }

# What will be installed: the stamped .toc is built in memory from the source bytes.
$DeployVersion = $Version
$stampedToc = $null
$installHashes = [ordered]@{}
foreach ($k in $srcHashes.Keys) { $installHashes[$k] = $srcHashes[$k] }

if ($ModeName -eq 'validation') {
    if (-not $Branch) { Fail 'validation deploys need a branch checked out (detached HEAD or no git repo).' }
    if ($Branch -eq 'main') { Fail "validation deploys (-Task) are for task branches; the current branch is 'main'. Use -PostMerge after merging." }
    if (-not $Version) { Fail 'cannot stamp the version: no "## Version:" line found in GearMeter.toc.' }
    $suffix = if ($Task -match '^\d+$') { "t$Task" } else { $Task }
    $DeployVersion = "$Version-$suffix"
    $stampedToc = Get-StampedTocBytes (Join-Path $RepoRoot 'GearMeter.toc') $DeployVersion
    if ($null -eq $stampedToc) { Fail 'cannot stamp the version: no "## Version:" line found in GearMeter.toc.' }
    $sha = [Security.Cryptography.SHA256]::Create()
    $installHashes['GearMeter.toc'] = (($sha.ComputeHash($stampedToc) | ForEach-Object { $_.ToString('x2') }) -join '')
    $sha.Dispose()
}
if (-not $DeployVersion) { $DeployVersion = '(no ## Version line found)' }

if ($ModeName -eq 'post-merge') {
    if ($Branch -ne 'main') {
        $bn = if ($Branch) { "'$Branch'" } else { '(none)' }
        Fail "-PostMerge must run from 'main' (current branch: $bn)."
    }
}
$repoState = Get-RepoState $RepoRoot
if ($ModeName -eq 'post-merge' -and $repoState.shippedFilesDirty -ne $false) {
    Fail 'GearMeter.lua / GearMeter.toc have uncommitted changes (or git state is unavailable); -PostMerge deploys the committed build from a clean main.'
}

# --- lock check -----------------------------------------------------------
$staleNote = $null
try {
    if ($DryRun) {
        $lock = Get-ValidationLock $LockPath
        if ($lock -and $lock.Corrupt -and $lock.Stale) {
            $staleNote = "would remove a stale unreadable lock file (last written $(VLock-FormatAge $lock.FileAgeSeconds) ago)"
            $lock = $null
        }
    } else {
        $cleared = Clear-StaleValidationLock $LockPath
        if ($cleared) { $staleNote = "removed a stale unreadable lock file (last written $(VLock-FormatAge $cleared.FileAgeSeconds) ago)" }
        $lock = Get-ValidationLock $LockPath
    }
} catch { Fail "could not read the validation lock at '$LockPath': $($_.Exception.Message)" }
$refusal = $null
if ($lock) {
    if ($lock.Corrupt) {
        $refusal = "$(VLock-CorruptMessage $lock)."
    } else {
        $holder = Format-ValidationLockHolder $lock
        switch ($ModeName) {
            'deploy'     { $refusal = "validation lock is held by $holder. Finish it with -PostMerge -Task $($lock.Task) or -Release -Task $($lock.Task)." }
            'validation' { if ($lock.Task -ne $Task) { $refusal = "validation lock is held by $holder; task '$Task' must wait. (Finish it with -PostMerge -Task $($lock.Task) or -Release -Task $($lock.Task).)" } }
            'post-merge' {
                if (-not $HasTask) { $refusal = "validation lock is held by $holder. Run -PostMerge -Task $($lock.Task) to finish it." }
                elseif ($lock.Task -ne $Task) { $refusal = "validation lock is held by $holder, not by task '$Task'." }
            }
        }
    }
}

# --- plan -----------------------------------------------------------------
$installedBefore = Get-BackupPlan $Destination
$needBackup = $installedBefore -and -not (Test-SameFileSet $installedBefore.Hashes $installHashes)

$banner = if ($DryRun) { 'DRY RUN (nothing will be written)' } else { 'INSTALL' }
Write-Host "GearMeter deploy -- $banner"
Write-Host "  mode: $ModeName$(if ($HasTask) { " (task '$Task')" })"
Write-Host "  branch: $(if ($Branch) { $Branch } else { '(none)' })"
Write-Host "  source:       $RepoRoot"
Write-Host "  destination:  $Destination"
Write-Host "  history:      $HistoryDir"
if ($stampedToc) {
    Write-Host "  .toc version: $DeployVersion (stamped in the deployed copy only; the repo .toc stays $Version)"
} else {
    Write-Host "  .toc version: $DeployVersion"
}
if ($installedBefore) {
    $iv = if ($installedBefore.Version) { $installedBefore.Version } else { '(unknown)' }
    Write-Host "  replacing installed version: $iv"
}
if ($stateMoveNote) { Write-Host "  state folder: $stateMoveNote" }
$LegacyDest = if ($addOnsDir) { Join-Path $addOnsDir $Script:LegacyAddonName } else { $null }
# Only a folder that still holds UpgradeScout's shipped files is an install to move
# (one without them cannot load, and would make an empty, unrestorable backup).
$hasLegacy = $LegacyDest -and (Test-Path -LiteralPath $LegacyDest -PathType Container) -and
    ((Get-FileSetHashes $LegacyDest $Script:LegacyAddonName).Count -gt 0)
if ($staleNote) { Write-Host "  validation lock: $staleNote" }
if (-not $lock) { Write-Host '  validation lock: none held' }
elseif ($lock.Corrupt) { Write-Host "  validation lock: UNREADABLE file at $LockPath" }
else { Write-Host "  validation lock: held by $(Format-ValidationLockHolder $lock)" }
if ($ModeName -eq 'post-merge' -and $lock -and -not $lock.Corrupt -and $lock.Task -eq $Task) {
    $lockLua = Get-LockFileHash $lock 'GearMeter.lua'
    if ($lockLua -and $lockLua -ne $srcHashes['GearMeter.lua']) {
        Write-Host "  note: main's GearMeter.lua differs from the one validated under task '$Task' (lock hash $lockLua)."
    }
}
Write-Host ''

# --- dry run --------------------------------------------------------------
if ($DryRun) {
    if ($refusal) { Write-Host "  a real run would be REFUSED (exit 2): $refusal" }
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
    if ($WtfDir) {
        foreach ($mg in @(Invoke-SavedVarsMigration $WtfDir -DryRun)) {
            if ($mg.Action -eq 'exists') { Write-Host "  saved variables: $($mg.To) exists; would leave it (not migrated)" }
            else { Write-Host "  saved variables: would migrate $($mg.From) -> $($mg.To)" }
        }
    }
    if ($hasLegacy) { Write-Host "  old addon folder: would move $LegacyDest into $HistoryDir as a backup" }
    if ($needBackup) {
        Write-Host "  would back up installed version $($installedBefore.Version) to $HistoryDir"
    } elseif ($installedBefore) {
        Write-Host '  installed files are identical to what would be installed; no backup would be made.'
    } else {
        Write-Host '  nothing installed; no backup would be made.'
    }
    if ($ModeName -eq 'validation' -and -not $refusal) {
        Write-Host "  would $(if ($lock) { 'refresh' } else { 'take' }) the validation lock for task '$Task'."
    }
    if ($ModeName -eq 'post-merge' -and $lock -and -not $refusal) {
        Write-Host "  would release the validation lock held by task '$Task' after verification."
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

if ($refusal) { Refuse $refusal }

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

# --- take / refresh the validation lock (validation mode only) ------------
if ($ModeName -eq 'validation') {
    try {
        $req = Request-ValidationLock $Task $Branch $srcHashes $LockPath
    } catch {
        Fail "could not take the validation lock at '$LockPath' (nothing was installed): $($_.Exception.Message)"
    }
    if (-not $req.Acquired) { Refuse "$($req.Message) (nothing was installed)" }
    Write-Host "  validation lock: $(if ($req.New) { 'taken' } else { 'refreshed' }) for task '$Task' ($LockPath)"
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
        if ($stampedToc -and $f -eq 'GearMeter.toc') {
            [IO.File]::WriteAllBytes($dst, $stampedToc)
        } else {
            Copy-Item -LiteralPath (Join-Path $RepoRoot $f) -Destination $dst -Force
        }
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

# --- rename migration (only after GearMeter is installed and verified) -----
# A failed install leaves the old addon and its data exactly as they were.
# Before Write-InstalledRecord: Move-LegacyAddon reads installed.json for the
# old build's provenance. SavedVariables first: copy UpgradeScout.lua(.bak) ->
# GearMeter.lua(.bak) where absent.
$renamed = $false
if ($WtfDir) {
    try { $migrated = @(Invoke-SavedVarsMigration $WtfDir) }
    catch { Fail "installed and verified, but could not migrate the saved variables (AddOns\$($Script:LegacyAddonName) left in place): $($_.Exception.Message)" }
    foreach ($mg in $migrated) {
        if ($mg.Action -eq 'exists') { Write-Host "  saved variables: $($mg.To) exists; left as is (not migrated)" }
        else { Write-Host "  saved variables: migrated $($mg.From) -> $($mg.To)"; $renamed = $true }
        if ($mg.Warning) { Write-Host "  WARNING: $($mg.Warning)" }
    }
}
# Then the old addon folder: moved into the history, never deleted outright.
if ($hasLegacy) {
    try { $legacyBackup = Move-LegacyAddon $LegacyDest $HistoryDir $ModeName }
    catch { Fail "installed and verified, but could not move the old addon folder '$LegacyDest' to the deploy history; remove it before starting the game (both addons would load): $($_.Exception.Message)" }
    Write-Host "  old addon folder: moved $LegacyDest -> $legacyBackup"
    $renamed = $true
} elseif ($LegacyDest -and (Test-Path -LiteralPath $LegacyDest -PathType Container)) {
    Write-Host "  old addon folder: $LegacyDest holds no UpgradeScout addon files (cannot load); left as is"
}

# --- record provenance, prune history -------------------------------------
$via = switch ($ModeName) { 'validation' { 'validation' } 'post-merge' { 'post-merge' } default { 'deploy' } }
try {
    Write-InstalledRecord $HistoryDir (Get-FileSetHashes $Destination) $DeployVersion `
        $repoState.commit $repoState.dirty $repoState.shippedFilesDirty $via $null
    foreach ($r in (Invoke-HistoryPrune $HistoryDir)) { Write-Host "  pruned old backup $r" }
} catch {
    Fail "installed and verified, but could not update deploy history in '$HistoryDir': $($_.Exception.Message)"
}

# --- post-merge: release the lock after verification ----------------------
if ($ModeName -eq 'post-merge' -and $lock) {
    try {
        $rel = Remove-ValidationLock $Task $LockPath
    } catch {
        Fail "installed and verified, but could not release the validation lock at '$LockPath': $($_.Exception.Message)"
    }
    if (-not $rel.Released) { Fail "installed and verified, but the validation lock was not released: $($rel.Message)" }
    Write-Host "  released the validation lock held by task '$Task'."
}

Write-Host "Installed GearMeter $DeployVersion and verified by SHA-256."
if ($renamed) {
    Write-Host 'The addon folder is new (UpgradeScout -> GearMeter): quit WoW Forever completely and start it again; /reload does not pick up a new addon folder.'
} else {
    Write-Host 'If WoW Forever is running, type /reload in game to load the new version.'
}
exit 0
