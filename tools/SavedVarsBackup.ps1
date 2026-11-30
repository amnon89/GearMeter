# SavedVarsBackup.ps1 - dot-sourced helper. Backs up GearMeter's SavedVariables (and the
# pre-0.29 UpgradeScout ones) from the WoW WTF folder before a deploy, and migrates them.
# Self-contained: does not use anything from DeployHistory.ps1 or deploy.ps1.
# Windows PowerShell 5.1.

$Script:SavedVarsKeep = 20

function SVBak-Sha256([string]$Path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::OpenRead($Path)
        try { $bytes = $sha.ComputeHash($fs) } finally { $fs.Dispose() }
    } finally { $sha.Dispose() }
    return (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function SVBak-FullDir([string]$Path) {
    $full = [System.IO.Path]::GetFullPath($Path)
    return $full.TrimEnd('\', '/')
}

# True if $Path is $Parent or lies inside it (full paths, case-insensitive).
function SVBak-IsInside([string]$Path, [string]$Parent) {
    $p = SVBak-FullDir $Path
    $q = SVBak-FullDir $Parent
    if ($p.Equals($q, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    return $p.StartsWith($q + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function SVBak-WriteUtf8NoBom([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function SVBak-SubDirs([string]$Dir) {
    return @(Get-ChildItem -LiteralPath $Dir -Directory -ErrorAction SilentlyContinue)
}

# Add <svDir>\<Addon>.lua and .lua.bak (files only) to $List.
function SVBak-CollectFrom([string]$SvDir, [string[]]$AddonName, $List) {
    if (-not (Test-Path -LiteralPath $SvDir -PathType Container)) { return }
    foreach ($f in @(Get-ChildItem -LiteralPath $SvDir -File -ErrorAction SilentlyContinue)) {
        if (@($AddonName | Where-Object { $f.Name -ieq "$_.lua" -or $f.Name -ieq "$_.lua.bak" }).Count) {
            [void]$List.Add($f.FullName)
        }
    }
}

# <root>\Interface\AddOns\<addon> -> <root>\WTF ; $null if the layout doesn't match. Pure path logic.
function Get-WtfDir([string]$Destination) {
    if ([string]::IsNullOrWhiteSpace($Destination)) { return $null }
    $dest = $Destination.TrimEnd('\', '/')
    $addons = Split-Path -Parent $dest
    if ([string]::IsNullOrEmpty($addons)) { return $null }
    if ((Split-Path -Leaf $addons) -ine 'AddOns') { return $null }
    $iface = Split-Path -Parent $addons
    if ([string]::IsNullOrEmpty($iface)) { return $null }
    if ((Split-Path -Leaf $iface) -ine 'Interface') { return $null }
    $root = Split-Path -Parent $iface
    if ([string]::IsNullOrEmpty($root)) { return $null }
    return (Join-Path $root 'WTF')
}

# Sorted full paths of the addon's SavedVariables files. Read-only.
function Get-SavedVarsFiles([string]$WtfDir, [string[]]$AddonName = @('GearMeter', 'UpgradeScout')) {
    if ([string]::IsNullOrWhiteSpace($WtfDir)) { return @() }
    $acctRoot = Join-Path $WtfDir 'Account'
    if (-not (Test-Path -LiteralPath $acctRoot -PathType Container)) { return @() }
    $list = New-Object System.Collections.ArrayList
    foreach ($acct in (SVBak-SubDirs $acctRoot)) {
        # Account\<A>\SavedVariables
        SVBak-CollectFrom (Join-Path $acct.FullName 'SavedVariables') $AddonName $list
        # Account\<A>\<Realm>\<Char>\SavedVariables
        foreach ($realm in (SVBak-SubDirs $acct.FullName)) {
            foreach ($char in (SVBak-SubDirs $realm.FullName)) {
                SVBak-CollectFrom (Join-Path $char.FullName 'SavedVariables') $AddonName $list
            }
        }
    }
    return @($list.ToArray() | Sort-Object)
}

function Get-SavedVarsBackups([string]$BackupRoot) {
    if ([string]::IsNullOrWhiteSpace($BackupRoot)) { return @() }
    if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) { return @() }
    $items = @()
    foreach ($d in (SVBak-SubDirs $BackupRoot)) {
        $mf = Join-Path $d.FullName 'manifest.json'
        if (-not (Test-Path -LiteralPath $mf -PathType Leaf)) { continue }
        $manifest = $null
        try { $manifest = [System.IO.File]::ReadAllText($mf) | ConvertFrom-Json } catch { $manifest = $null }
        $ts = ''
        if ($manifest -and $manifest.timestamp) { $ts = [string]$manifest.timestamp }
        $seq = 1
        if ($d.Name -match '^\d{8}-\d{6}-(\d+)_') { $seq = [int]$Matches[1] }
        $items += [pscustomobject]@{ Name = $d.Name; Path = $d.FullName; Manifest = $manifest; SortTs = $ts; SortSeq = $seq }
    }
    if ($items.Count -eq 0) { return @() }
    $sorted = @($items | Sort-Object -Property @{ Expression = 'SortTs'; Descending = $true },
                                               @{ Expression = 'SortSeq'; Descending = $true },
                                               @{ Expression = 'Name'; Descending = $true })
    return @($sorted | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Path = $_.Path; Manifest = $_.Manifest } })
}

function Backup-SavedVars([string]$WtfDir, [string]$BackupRoot, [string]$Reason = 'deploy', [string[]]$AddonName = @('GearMeter', 'UpgradeScout')) {
    if ([string]::IsNullOrWhiteSpace($BackupRoot)) { throw 'Backup-SavedVars: BackupRoot is empty.' }
    if (-not [string]::IsNullOrWhiteSpace($WtfDir) -and (SVBak-IsInside $BackupRoot $WtfDir)) {
        throw "Backup-SavedVars: BackupRoot '$BackupRoot' is inside the WTF folder '$WtfDir'."
    }
    if ([string]::IsNullOrWhiteSpace($WtfDir) -or -not (Test-Path -LiteralPath $WtfDir -PathType Container)) {
        return [pscustomobject]@{ Path = $null; Files = @(); WtfDir = $WtfDir; Message = 'No WTF folder found; nothing to back up.' }
    }
    $sources = @(Get-SavedVarsFiles $WtfDir $AddonName)
    if ($sources.Count -eq 0) {
        return [pscustomobject]@{ Path = $null; Files = @(); WtfDir = $WtfDir; Message = "No $($AddonName -join "/") SavedVariables files found under $WtfDir; nothing to back up." }
    }

    $safeReason = ($Reason -replace '[^A-Za-z0-9._-]', '-')
    if ([string]::IsNullOrEmpty($safeReason)) { $safeReason = 'deploy' }
    $now = Get-Date
    $stamp = $now.ToString('yyyyMMdd-HHmmss')
    if (-not (Test-Path -LiteralPath $BackupRoot -PathType Container)) {
        [void](New-Item -ItemType Directory -Path $BackupRoot -Force)
    }
    # Same-second clash: pick the next free number across every reason.
    $maxSeq = 0
    foreach ($d in (SVBak-SubDirs $BackupRoot)) {
        if ($d.Name -match ('^' + [regex]::Escape($stamp) + '(?:-(\d+))?_')) {
            $n = 1
            if ($Matches[1]) { $n = [int]$Matches[1] }
            if ($n -gt $maxSeq) { $maxSeq = $n }
        }
    }
    $folder = "${stamp}_$safeReason"
    if ($maxSeq -ge 1) { $folder = "$stamp-$($maxSeq + 1)_$safeReason" }
    $dest = Join-Path $BackupRoot $folder
    [void](New-Item -ItemType Directory -Path $dest -Force)

    $wtfFull = SVBak-FullDir $WtfDir
    $rels = @()
    $hashes = [ordered]@{}
    foreach ($src in $sources) {
        $rel = (SVBak-FullDir $src).Substring($wtfFull.Length).TrimStart('\')
        $target = Join-Path $dest $rel
        $tdir = Split-Path -Parent $target
        if (-not (Test-Path -LiteralPath $tdir -PathType Container)) { [void](New-Item -ItemType Directory -Path $tdir -Force) }
        Copy-Item -LiteralPath $src -Destination $target -Force
        $sSha = SVBak-Sha256 $src
        $cSha = SVBak-Sha256 $target
        if ($sSha -ne $cSha) { throw "Backup-SavedVars: copy of '$rel' does not match its source (sha256 mismatch)." }
        $hashes[$rel] = $cSha
        $rels += $rel
    }
    $manifest = [ordered]@{
        timestamp = $now.ToString('yyyy-MM-ddTHH:mm:ss')
        reason    = $Reason
        wtfDir    = $WtfDir
        files     = $hashes
    }
    SVBak-WriteUtf8NoBom (Join-Path $dest 'manifest.json') ($manifest | ConvertTo-Json -Depth 5)

    # Prune: keep the newest $Script:SavedVarsKeep backups; never touch other folders.
    $all = @(Get-SavedVarsBackups $BackupRoot)
    if ($all.Count -gt $Script:SavedVarsKeep) {
        foreach ($old in @($all | Select-Object -Skip $Script:SavedVarsKeep)) {
            Remove-Item -LiteralPath $old.Path -Recurse -Force
        }
    }

    return [pscustomobject]@{ Path = $dest; Files = $rels; WtfDir = $WtfDir; Message = "Backed up $($rels.Count) file(s) to $dest" }
}

# Rename migration (0.29, UpgradeScout -> GearMeter). The client only loads
# SavedVariables\<addon folder>.lua, so each UpgradeScout.lua / .lua.bak (account
# and per-character) is copied next to itself as GearMeter.lua / .lua.bak, ONLY
# when that GearMeter file does not exist. An existing GearMeter file is never
# touched, and the UpgradeScout original stays as a backup. GearMeter.toc lists
# UpgradeScoutDB, so the copied table is read and adopted on first load.
# Idempotent: a second run (or one after a WTF sync that already brought the
# GearMeter files) copies nothing. Returns one object per legacy file:
# { From; To; Action = 'copied' | 'would copy' | 'exists' }. Throws on a copy
# whose hash does not match its source (the bad copy is removed first).
function Invoke-SavedVarsMigration([string]$WtfDir, [switch]$DryRun) {
    $out = @()
    foreach ($src in @(Get-SavedVarsFiles $WtfDir @('UpgradeScout'))) {
        $leaf = Split-Path -Leaf $src
        $to = Join-Path (Split-Path -Parent $src) ('GearMeter' + $leaf.Substring('UpgradeScout'.Length))
        if (Test-Path -LiteralPath $to) {
            # Kept as is, but a much smaller GearMeter file than the old one usually means
            # the new addon wrote fresh defaults before the old data was copied over.
            $warn = $null
            $sLen = (Get-Item -LiteralPath $src).Length
            $tLen = (Get-Item -LiteralPath $to).Length
            if ($tLen * 2 -lt $sLen) {
                $warn = "$to ($tLen bytes) is much smaller than $src ($sLen bytes); if your settings did not carry over, close the game and copy the UpgradeScout file over it."
            }
            $out += [pscustomobject]@{ From = $src; To = $to; Action = 'exists'; Warning = $warn }
            continue
        }
        if ($DryRun) {
            $out += [pscustomobject]@{ From = $src; To = $to; Action = 'would copy' }
            continue
        }
        Copy-Item -LiteralPath $src -Destination $to
        if ((SVBak-Sha256 $src) -ne (SVBak-Sha256 $to)) {
            Remove-Item -LiteralPath $to -Force
            throw "Invoke-SavedVarsMigration: copy of '$src' does not match its source (sha256 mismatch)."
        }
        $out += [pscustomobject]@{ From = $src; To = $to; Action = 'copied' }
    }
    $out
}
