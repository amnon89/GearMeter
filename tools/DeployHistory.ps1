<#
  Shared helpers for tools/deploy.ps1 and tools/rollback.ps1. Dot-sourced;
  not meant to be run directly.

  Deploy history layout (default %LOCALAPPDATA%\GearMeter\deploy-history):

    <HistoryDir>\
      installed.json                       record of the build most recently
                                           installed by deploy/rollback: its
                                           hashes, version, repo commit, dirty
      <yyyyMMdd-HHmmss>_<version>\         one backup per overwrite
        GearMeter.lua                      (UpgradeScout.lua/.toc/icon in
        GearMeter.toc                       backups of the pre-0.29 addon)
        Media\GearMeter-icon.tga
        manifest.json                      addon = the folder it came from

  The addon was called UpgradeScout before 0.29. A backup records which addon
  folder it belongs to (manifest.addon; older backups have none and are told
  apart by their file names), so a rollback across the rename restores the
  right folder.

  A backup holds the files that were installed *before* a deploy/rollback
  overwrote them. Its commit/dirty fields come from installed.json, which was
  written when that build was installed -- so they describe the source the
  backed-up build was deployed from. If the installed files don't match
  installed.json (e.g. copied in by hand), commit/dirty are recorded as null.

  Windows PowerShell 5.1 notes: variables are case-insensitive (a local $l
  is the same as a param $L), and a function returning a one-element array
  returns the bare element -- callers wrap list results in @().
#>

$Script:AddonName       = 'GearMeter'
$Script:LegacyAddonName = 'UpgradeScout'   # the addon's name before the 0.29 rename
$Script:ShippedFiles = @('GearMeter.lua', 'GearMeter.toc', 'Media/GearMeter-icon.tga')

# Shipped files for an addon folder name (GearMeter, or the pre-rename UpgradeScout).
function Get-ShippedFilesFor([string]$Addon) {
    if ($Addon -eq $Script:LegacyAddonName) { return @('UpgradeScout.lua', 'UpgradeScout.toc', 'Media/UpgradeScout-icon.tga') }
    $Script:ShippedFiles
}

# Which addon a backup manifest belongs to: its addon field, else (backups made
# before the rename) UpgradeScout when it records UpgradeScout.lua.
function Get-ManifestAddon($Manifest) {
    if ($Manifest.addon) { return "$($Manifest.addon)" }
    if ($Manifest.files -and $Manifest.files.'UpgradeScout.lua') { return $Script:LegacyAddonName }
    $Script:AddonName
}

# The default state folder (deploy history, savedvars history, validation lock)
# moved from %LOCALAPPDATA%\UpgradeScout to %LOCALAPPDATA%\GearMeter. Moves it
# once, only when the new one does not exist. Returns a note, or $null.
function Move-LegacyStateDir([switch]$DryRun) {
    $old = Join-Path $env:LOCALAPPDATA $Script:LegacyAddonName
    $new = Join-Path $env:LOCALAPPDATA $Script:AddonName
    if (-not (Test-Path -LiteralPath $old -PathType Container)) { return $null }
    if (Test-Path -LiteralPath $new) {
        return "WARNING: both $old and $new exist; using $new. Backups and any lock in the old folder are not used (merge them by hand)."
    }
    if ($DryRun) { return "would move the deploy state folder $old -> $new" }
    Move-Item -LiteralPath $old -Destination $new
    "moved the deploy state folder $old -> $new"
}
$Script:HistoryKeep  = 10

function Get-Sha256([string]$Path) {
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Get-TocVersion([string]$TocPath) {
    if (-not (Test-Path -LiteralPath $TocPath -PathType Leaf)) { return $null }
    $m = [regex]::Match((Get-Content -LiteralPath $TocPath -Raw), '(?m)^##\s*Version:\s*(\S+)')
    if ($m.Success) { $m.Groups[1].Value } else { $null }
}

function Write-JsonFile([string]$Path, $Object) {
    $json = $Object | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($Path, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Read-JsonFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
    try { Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json } catch { $null }
}

function Test-PathUnder([string]$Child, [string]$Parent) {
    $c = [IO.Path]::GetFullPath($Child).TrimEnd('\', '/') + '\'
    $p = [IO.Path]::GetFullPath($Parent).TrimEnd('\', '/') + '\'
    $c.StartsWith($p, [StringComparison]::OrdinalIgnoreCase)
}

function Test-WowsyncPath([string]$Path) {
    ($Path -match '(^|[\\/])\.wowsync([\\/]|$)') -or ($Path -match 'wow-forever-sync')
}

# Returns an error string, or $null if the destination is acceptable.
function Test-DestinationGuard([string]$Destination) {
    if (Test-WowsyncPath $Destination) {
        return "destination '$Destination' is inside a wowsync folder/repo. This script never touches wowsync."
    }
    if ((Split-Path -Leaf $Destination) -ne $Script:AddonName) {
        return "destination '$Destination' must be a folder named '$($Script:AddonName)'."
    }
    $null
}

# Returns an error string, or $null if the history dir is acceptable.
function Test-HistoryGuard([string]$HistoryDir, [string]$Destination, [string]$RepoRoot) {
    if ([string]::IsNullOrWhiteSpace($HistoryDir)) { return 'history dir is empty.' }
    if (Test-WowsyncPath $HistoryDir) {
        return "history dir '$HistoryDir' is inside a wowsync folder/repo."
    }
    $addOns = Split-Path -Parent $Destination
    if ($addOns -and (Test-PathUnder $HistoryDir $addOns)) {
        return "history dir '$HistoryDir' must be outside the AddOns folder '$addOns'."
    }
    if ($RepoRoot -and (Test-PathUnder $HistoryDir $RepoRoot)) {
        return "history dir '$HistoryDir' must be outside the repo '$RepoRoot'."
    }
    $null
}

# Hashes of the shipped files currently in $Dir: ordered name -> sha (missing files omitted).
function Get-FileSetHashes([string]$Dir, [string]$Addon = $Script:AddonName) {
    $h = [ordered]@{}
    foreach ($f in (Get-ShippedFilesFor $Addon)) {
        $p = Join-Path $Dir $f
        if (Test-Path -LiteralPath $p -PathType Leaf) { $h[$f] = Get-Sha256 $p }
    }
    $h
}

function Test-SameFileSet($Left, $Right, [string]$Addon = $Script:AddonName) {
    foreach ($f in (Get-ShippedFilesFor $Addon)) {
        $l = if ($Left -is [System.Collections.IDictionary]) { $Left[$f] } else { $Left.$f }
        $r = if ($Right -is [System.Collections.IDictionary]) { $Right[$f] } else { $Right.$f }
        if (-not $l -or -not $r -or $l -ne $r) { return $false }
    }
    $true
}

# Repo provenance for the build about to be installed from $RepoRoot.
function Get-RepoState([string]$RepoRoot) {
    $state = [ordered]@{ commit = $null; dirty = $null; shippedFilesDirty = $null }
    # Windows PowerShell turns redirected native stderr into error records;
    # don't let a git warning abort the deploy.
    $ErrorActionPreference = 'Continue'
    try {
        $commit = (& git -C $RepoRoot rev-parse HEAD 2>$null)
        if ($LASTEXITCODE -eq 0 -and $commit) {
            $state.commit = "$commit".Trim()
            $all = @(& git -C $RepoRoot status --porcelain 2>$null)
            $state.dirty = ($all.Count -gt 0)
            $shipped = @(& git -C $RepoRoot status --porcelain -- @($Script:ShippedFiles) 2>$null)
            $state.shippedFilesDirty = ($shipped.Count -gt 0)
        }
    } catch { }
    $state
}

# All backups (folders with a readable manifest.json), newest first.
# Wrap calls in @(): a single backup comes back as a bare object.
function Get-Backups([string]$HistoryDir) {
    if (-not (Test-Path -LiteralPath $HistoryDir -PathType Container)) { return @() }
    $list = foreach ($d in Get-ChildItem -LiteralPath $HistoryDir -Directory) {
        $m = Read-JsonFile (Join-Path $d.FullName 'manifest.json')
        if ($m) { [pscustomobject]@{ Name = $d.Name; Path = $d.FullName; Manifest = $m } }
    }
    @($list | Sort-Object -Property @{ Expression = { "$($_.Manifest.timestamp)" }; Descending = $true },
                                    @{ Expression = { $_.Name }; Descending = $true })
}

function Get-SafeName([string]$s) {
    if (-not $s) { return 'unknown' }
    ($s -replace '[^A-Za-z0-9._-]', '_')
}

# Describe what Backup-Installed would do, without writing. Returns $null if nothing is installed.
function Get-BackupPlan([string]$Destination, [string]$Addon = $Script:AddonName) {
    $hashes = Get-FileSetHashes $Destination $Addon
    if ($hashes.Count -eq 0) { return $null }
    [pscustomobject]@{
        Version = Get-TocVersion (Join-Path $Destination "$Addon.toc")
        Hashes  = $hashes
        Addon   = $Addon
    }
}

# Copy the currently installed shipped files into a new backup folder and
# write its manifest. Returns the backup folder path, or $null if nothing is
# installed. Throws on any failure (caller must not overwrite in that case).
function Backup-Installed([string]$Destination, [string]$HistoryDir, [string]$Reason, [string]$Addon = $Script:AddonName) {
    $plan = Get-BackupPlan $Destination $Addon
    if (-not $plan) { return $null }

    $now   = Get-Date
    $stamp = $now.ToString('yyyyMMdd-HHmmss')
    $ver   = Get-SafeName $plan.Version
    if (-not (Test-Path -LiteralPath $HistoryDir)) { New-Item -ItemType Directory -Path $HistoryDir -Force | Out-Null }
    $dir = Join-Path $HistoryDir ('{0}_{1}' -f $stamp, $ver)
    $n = 2
    while (Test-Path -LiteralPath $dir) {   # two backups in the same second
        $dir = Join-Path $HistoryDir ('{0}-{1}_{2}' -f $stamp, $n, $ver)
        $n++
    }
    New-Item -ItemType Directory -Path $dir | Out-Null

    foreach ($f in $plan.Hashes.Keys) {
        $null = New-Item -ItemType Directory -Force (Split-Path -Parent (Join-Path $dir $f))
        Copy-Item -LiteralPath (Join-Path $Destination $f) -Destination (Join-Path $dir $f)
        $copied = Get-Sha256 (Join-Path $dir $f)
        if ($copied -ne $plan.Hashes[$f]) { throw "backup copy of $f does not match the installed file by SHA-256." }
    }

    # Provenance: only trust installed.json if it describes exactly these files.
    $rec = Read-JsonFile (Join-Path $HistoryDir 'installed.json')
    $known = $rec -and $rec.files -and (Test-SameFileSet $plan.Hashes $rec.files $Addon)

    $manifest = [ordered]@{
        addon             = $Addon
        version           = $plan.Version
        timestamp         = $now.ToString('o')
        reason            = $Reason
        files             = $plan.Hashes
        commit            = $(if ($known) { $rec.commit } else { $null })
        dirty             = $(if ($known) { $rec.dirty } else { $null })
        shippedFilesDirty = $(if ($known) { $rec.shippedFilesDirty } else { $null })
        deployedAt        = $(if ($known) { $rec.deployedAt } else { $null })
        provenance        = $(if ($known) { 'recorded at install time' } else { 'unknown (installed files do not match the last recorded deploy)' })
    }
    Write-JsonFile (Join-Path $dir 'manifest.json') $manifest
    $dir
}

# Pre-rename install: move the whole AddOns\UpgradeScout folder into a new
# backup under $HistoryDir (manifest addon = UpgradeScout, so rollback can put
# it back), so the old and new addon never load together. Copy, verify the
# shipped files by SHA-256, then delete the original; on any failure the
# original stays and this throws. Returns the backup path, or $null when there
# is no such folder.
function Move-LegacyAddon([string]$LegacyDest, [string]$HistoryDir, [string]$Reason) {
    if (-not (Test-Path -LiteralPath $LegacyDest -PathType Container)) { return $null }
    $addon = $Script:LegacyAddonName
    $plan = Get-BackupPlan $LegacyDest $addon
    if (-not $plan) { throw "'$LegacyDest' holds none of the $addon addon files; not moved." }
    $hashes = $plan.Hashes
    $ver = $plan.Version

    $now   = Get-Date
    $stamp = $now.ToString('yyyyMMdd-HHmmss')
    $safe  = Get-SafeName $ver
    if (-not (Test-Path -LiteralPath $HistoryDir)) { New-Item -ItemType Directory -Path $HistoryDir -Force | Out-Null }
    $dir = Join-Path $HistoryDir ('{0}_{1}' -f $stamp, $safe)
    $n = 2
    while (Test-Path -LiteralPath $dir) {
        $dir = Join-Path $HistoryDir ('{0}-{1}_{2}' -f $stamp, $n, $safe)
        $n++
    }
    Copy-Item -LiteralPath $LegacyDest -Destination $dir -Recurse
    foreach ($f in $hashes.Keys) {
        if ((Get-Sha256 (Join-Path $dir $f)) -ne $hashes[$f]) {
            Remove-Item -LiteralPath $dir -Recurse -Force
            throw "backup copy of $addon\$f does not match the installed file by SHA-256."
        }
    }
    $rec = Read-JsonFile (Join-Path $HistoryDir 'installed.json')
    $known = $rec -and $rec.files -and (Test-SameFileSet $hashes $rec.files $addon)
    Write-JsonFile (Join-Path $dir 'manifest.json') ([ordered]@{
        addon             = $addon
        version           = $ver
        timestamp         = $now.ToString('o')
        reason            = $Reason
        files             = $hashes
        commit            = $(if ($known) { $rec.commit } else { $null })
        dirty             = $(if ($known) { $rec.dirty } else { $null })
        shippedFilesDirty = $(if ($known) { $rec.shippedFilesDirty } else { $null })
        deployedAt        = $(if ($known) { $rec.deployedAt } else { $null })
        provenance        = $(if ($known) { 'recorded at install time' } else { 'unknown (installed files do not match the last recorded deploy)' })
        movedFrom         = $LegacyDest
    })
    Remove-Item -LiteralPath $LegacyDest -Recurse -Force
    $dir
}

# Record what is now installed, so a later backup of it knows its provenance.
function Write-InstalledRecord([string]$HistoryDir, $Hashes, [string]$Version, $Commit, $Dirty, $ShippedDirty, [string]$Via, [string]$RestoredFrom) {
    if (-not (Test-Path -LiteralPath $HistoryDir)) { New-Item -ItemType Directory -Path $HistoryDir -Force | Out-Null }
    Write-JsonFile (Join-Path $HistoryDir 'installed.json') ([ordered]@{
        version           = $Version
        files             = $Hashes
        commit            = $Commit
        dirty             = $Dirty
        shippedFilesDirty = $ShippedDirty
        deployedAt        = (Get-Date).ToString('o')
        via               = $Via
        restoredFrom      = $RestoredFrom
    })
}

# Delete all but the newest $HistoryKeep backups. Only touches folders that
# have a manifest.json directly under $HistoryDir. Returns removed names.
function Invoke-HistoryPrune([string]$HistoryDir) {
    $removed = @()
    $all = @(Get-Backups $HistoryDir)
    if ($all.Count -le $Script:HistoryKeep) { return $removed }
    $root = (Get-Item -LiteralPath $HistoryDir).FullName.TrimEnd('\')
    foreach ($b in $all[$Script:HistoryKeep..($all.Count - 1)]) {
        if ((Split-Path -Parent $b.Path) -ne $root) { continue }
        Remove-Item -LiteralPath $b.Path -Recurse -Force
        $removed += $b.Name
    }
    $removed
}

function Format-Commit($Manifest) {
    if (-not $Manifest.commit) { return 'unknown' }
    $full = "$($Manifest.commit)"
    $c = $full.Substring(0, [Math]::Min(12, $full.Length))
    if ($Manifest.dirty -eq $true) {
        if ($Manifest.shippedFilesDirty -eq $true) { "$c (dirty, incl. shipped files)" } else { "$c (dirty)" }
    } else { $c }
}
