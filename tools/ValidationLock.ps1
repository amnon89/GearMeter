# ValidationLock.ps1 - dot-sourced helper: one validation task at a time owns
# the live-game install. Self-contained (no calls into DeployHistory.ps1 or
# deploy.ps1). Windows PowerShell 5.1. JSON is UTF-8 without BOM.
#
# Lock file: { task, branch, files: { "UpgradeScout.lua": sha, ... }, acquiredAt, updatedAt }
# Same-task rewrite is done with [IO.File]::WriteAllText (no temp file); a
# concurrent reader may then see a half-written file and report Corrupt, which
# callers treat as "refuse" - the safe direction.

$Script:ValidationLockDefaultPath = Join-Path $env:LOCALAPPDATA 'UpgradeScout\validation.lock'

# An UNREADABLE lock file (e.g. a deploy crashed between creating and writing it)
# whose last write is at least this old is stale and gets replaced automatically.
# A readable lock never expires: it is held for the whole Validation stage.
$Script:ValidationLockStaleSeconds = 300

function VLock-Utf8 { New-Object System.Text.UTF8Encoding($false) }

function VLock-FormatAge([double]$Seconds) {
    if ($Seconds -lt 90)    { return ('{0} sec' -f [int]$Seconds) }
    if ($Seconds -lt 5400)  { return ('{0} min' -f [int]($Seconds / 60)) }
    if ($Seconds -lt 129600) { return ('{0} h' -f [int]($Seconds / 3600)) }
    ('{0} days' -f [int]($Seconds / 86400))
}

function VLock-CorruptMessage($Lock) {
    "validation lock file at $($Lock.Path) is unreadable (last written $(VLock-FormatAge $Lock.FileAgeSeconds) ago). " +
    "Deploys replace it automatically once it is $(VLock-FormatAge $Script:ValidationLockStaleSeconds) old; or inspect it and delete it by hand"
}

function VLock-ToJson([string]$Task, [string]$Branch, $Hashes, [string]$AcquiredAt, [string]$UpdatedAt) {
    $files = [ordered]@{}
    if ($null -ne $Hashes) {
        if ($Hashes -is [System.Collections.IDictionary]) {
            foreach ($k in $Hashes.Keys) { $files[[string]$k] = [string]$Hashes[$k] }
        } else {
            foreach ($p in $Hashes.PSObject.Properties) { $files[[string]$p.Name] = [string]$p.Value }
        }
    }
    $obj = [ordered]@{
        task       = $Task
        branch     = $Branch
        files      = $files
        acquiredAt = $AcquiredAt
        updatedAt  = $UpdatedAt
    }
    $obj | ConvertTo-Json -Depth 5
}

function Test-ValidationTaskId([string]$Task) {
    if ([string]::IsNullOrEmpty($Task)) { return $false }
    return [bool]($Task -cmatch '^[A-Za-z0-9][A-Za-z0-9._-]{0,39}\z')
}

function Get-ValidationLock([string]$LockPath = $Script:ValidationLockDefaultPath) {
    if (-not (Test-Path -LiteralPath $LockPath -PathType Leaf)) { return $null }
    $fileAge = 0.0
    try { $fileAge = ((Get-Date).ToUniversalTime() - [IO.File]::GetLastWriteTimeUtc($LockPath)).TotalSeconds } catch { }
    $res = [pscustomobject]@{
        Task = $null; Branch = $null; Files = $null
        AcquiredAt = $null; UpdatedAt = $null; Path = $LockPath; Corrupt = $true
        # Stale only ever applies to an unreadable file; cleared below once it parses.
        FileAgeSeconds = $fileAge; HeldSeconds = $null; Stale = ($fileAge -ge $Script:ValidationLockStaleSeconds)
    }
    try {
        $text = [IO.File]::ReadAllText($LockPath, (VLock-Utf8))
        $j = $text | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $j -or -not ($j.PSObject.Properties.Name -contains 'task') -or [string]::IsNullOrWhiteSpace([string]$j.task)) {
            return $res
        }
        $res.Task       = [string]$j.task
        $res.Branch     = [string]$j.branch
        $res.Files      = $j.files
        $res.AcquiredAt = [string]$j.acquiredAt
        $res.UpdatedAt  = [string]$j.updatedAt
        $res.Corrupt    = $false
        $res.Stale      = $false
        try {
            $acq = [datetime]::Parse($res.AcquiredAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
            $res.HeldSeconds = ((Get-Date).ToUniversalTime() - $acq.ToUniversalTime()).TotalSeconds
        } catch { }
    } catch {
        $res.Task = $null
        $res.Corrupt = $true
    }
    if ($res.Corrupt) { $res.Stale = ($res.FileAgeSeconds -ge $Script:ValidationLockStaleSeconds) } else { $res.Stale = $false }
    return $res
}

function Format-ValidationLockHolder($Lock) {
    $held = if ($null -ne $Lock.HeldSeconds) { ", held for $(VLock-FormatAge $Lock.HeldSeconds)" } else { '' }
    "task '$($Lock.Task)' (branch '$($Lock.Branch)', since $($Lock.AcquiredAt)$held)"
}

# Delete the lock file if it is unreadable AND stale. Returns the removed lock
# object, or $null if there was nothing stale (no file, readable, or too new).
function Clear-StaleValidationLock([string]$LockPath = $Script:ValidationLockDefaultPath) {
    $lock = Get-ValidationLock $LockPath
    if ($null -eq $lock -or -not $lock.Corrupt -or -not $lock.Stale) { return $null }
    Remove-Item -LiteralPath $LockPath -Force
    $lock
}

function Request-ValidationLock([string]$Task, [string]$Branch, $Hashes, [string]$LockPath = $Script:ValidationLockDefaultPath) {
    if (-not (Test-ValidationTaskId $Task)) { throw "invalid validation task id '$Task' (allowed: letters, digits, . _ - ; 1-40 chars; must start with a letter or digit)" }
    $now = (Get-Date).ToString('o')
    $null = Clear-StaleValidationLock $LockPath   # crashed writer's leftover: replace it

    if (-not (Test-Path -LiteralPath $LockPath)) {
        $parent = Split-Path -Parent $LockPath
        if ($parent -and -not (Test-Path -LiteralPath $parent)) {
            [void](New-Item -ItemType Directory -Path $parent -Force)
        }
        $fs = $null
        try {
            $fs = [IO.File]::Open($LockPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
        } catch [System.IO.IOException] {
            if (-not (Test-Path -LiteralPath $LockPath)) { throw }
            $fs = $null   # appeared meanwhile: fall through to the "exists" cases
        }
        if ($null -ne $fs) {
            try {
                $bytes = (VLock-Utf8).GetBytes((VLock-ToJson $Task $Branch $Hashes $now $now))
                $fs.Write($bytes, 0, $bytes.Length)
            } finally { $fs.Dispose() }
            $lock = Get-ValidationLock $LockPath
            return [pscustomobject]@{ Acquired = $true; New = $true; Holder = $lock; Message = "validation lock acquired by task '$Task'" }
        }
    }

    $lock = Get-ValidationLock $LockPath
    if ($null -eq $lock) {
        # Vanished between the checks (holder released); try once more.
        return Request-ValidationLock $Task $Branch $Hashes $LockPath
    }
    if ($lock.Corrupt) {
        return [pscustomobject]@{
            Acquired = $false; New = $false; Holder = $lock
            Message  = (VLock-CorruptMessage $lock)
        }
    }
    if ([string]::Equals($lock.Task, $Task, [StringComparison]::OrdinalIgnoreCase)) {
        $json = VLock-ToJson $lock.Task $Branch $Hashes $lock.AcquiredAt $now
        [IO.File]::WriteAllText($LockPath, $json, (VLock-Utf8))
        $lock = Get-ValidationLock $LockPath
        return [pscustomobject]@{ Acquired = $true; New = $false; Holder = $lock; Message = "validation lock re-entered by task '$($lock.Task)'" }
    }
    return [pscustomobject]@{
        Acquired = $false; New = $false; Holder = $lock
        Message  = "validation lock is held by $(Format-ValidationLockHolder $lock)"
    }
}

function Remove-ValidationLock([string]$Task, [string]$LockPath = $Script:ValidationLockDefaultPath) {
    $stale = Clear-StaleValidationLock $LockPath
    if ($stale) {
        return [pscustomobject]@{ Released = $true; WasHeld = $true; Holder = $stale; Message = "removed a stale unreadable validation lock file (last written $(VLock-FormatAge $stale.FileAgeSeconds) ago)" }
    }
    $lock = Get-ValidationLock $LockPath
    if ($null -eq $lock) {
        return [pscustomobject]@{ Released = $false; WasHeld = $false; Holder = $null; Message = 'no validation lock is held' }
    }
    if ($lock.Corrupt) {
        return [pscustomobject]@{
            Released = $false; WasHeld = $true; Holder = $lock
            Message  = (VLock-CorruptMessage $lock)
        }
    }
    if ([string]::Equals($lock.Task, $Task, [StringComparison]::OrdinalIgnoreCase)) {
        Remove-Item -LiteralPath $LockPath -Force
        return [pscustomobject]@{ Released = $true; WasHeld = $true; Holder = $lock; Message = "validation lock released by task '$Task'" }
    }
    return [pscustomobject]@{
        Released = $false; WasHeld = $true; Holder = $lock
        Message  = "validation lock is held by $(Format-ValidationLockHolder $lock); not released by task '$Task'"
    }
}
