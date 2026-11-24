<#
  Tests tools/ValidationLock.ps1 in a throwaway sandbox under %TEMP%.
  Never touches the real %LOCALAPPDATA%\UpgradeScout\validation.lock (fingerprinted
  before and after). Last line: "<pass>/<total> validation-lock checks passed."
#>
$ErrorActionPreference = 'Continue'
$Helper   = Join-Path $PSScriptRoot '..\ValidationLock.ps1'
$RealLock = Join-Path $env:LOCALAPPDATA 'UpgradeScout\validation.lock'

$Script:Pass = 0
$Script:Total = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    $Script:Total++
    if ($Ok) { $Script:Pass++; Write-Host "  PASS  $Name" }
    else     { Write-Host "  FAIL  $Name"; if ($Detail) { Write-Host "        $Detail" } }
}
function Fingerprint([string]$p) {
    if (Test-Path -LiteralPath $p) { 'present ' + (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash } else { 'absent' }
}
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }

$before  = Fingerprint $RealLock
$Sandbox = Join-Path ([IO.Path]::GetTempPath()) ('upgradescout-locktest-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
[void](New-Item -ItemType Directory -Path $Sandbox -Force)

try {
    . $Helper
    $hashes = @{ 'UpgradeScout.lua' = ('a' * 64); 'UpgradeScout.toc' = ('b' * 64) }
    $hashes2 = [pscustomobject]@{ 'UpgradeScout.lua' = ('c' * 64); 'UpgradeScout.toc' = ('d' * 64) }

    # --- task ids
    Check 'id: simple valid'        (Test-ValidationTaskId 't7')
    Check 'id: dots/dashes valid'   (Test-ValidationTaskId 'fix-1.2_x')
    Check 'id: 40 chars valid'      (Test-ValidationTaskId ('a' * 40))
    Check 'id: 41 chars invalid'    (-not (Test-ValidationTaskId ('a' * 41)))
    Check 'id: empty invalid'       (-not (Test-ValidationTaskId ''))
    Check 'id: space invalid'       (-not (Test-ValidationTaskId 'a b'))
    Check 'id: path-ish invalid'    (-not (Test-ValidationTaskId '..\x'))
    Check 'id: leading dot invalid' (-not (Test-ValidationTaskId '.x'))

    # --- missing / create (parent folder missing)
    $lp = Join-Path $Sandbox 'sub\dir\validation.lock'
    Check 'get: missing file -> $null' ($null -eq (Get-ValidationLock -LockPath $lp))
    $r = Request-ValidationLock -Task 't7' -Branch 'task/t7' -Hashes $hashes -LockPath $lp
    Check 'request: acquired+new' ($r.Acquired -eq $true -and $r.New -eq $true)
    Check 'request: parent folder created, file exists' (Test-Path -LiteralPath $lp -PathType Leaf)
    $raw = [IO.File]::ReadAllBytes($lp)
    Check 'file: no BOM' (-not ($raw.Length -ge 3 -and $raw[0] -eq 0xEF -and $raw[1] -eq 0xBB))
    $j = [Text.Encoding]::UTF8.GetString($raw) | ConvertFrom-Json
    Check 'file: JSON fields' ($j.task -eq 't7' -and $j.branch -eq 'task/t7' -and $j.acquiredAt -and $j.updatedAt)
    Check 'file: hashes stored' ($j.files.'UpgradeScout.lua' -eq ('a' * 64) -and $j.files.'UpgradeScout.toc' -eq ('b' * 64))
    $g = Get-ValidationLock -LockPath $lp
    Check 'get: parsed' ($g.Task -eq 't7' -and $g.Branch -eq 'task/t7' -and -not $g.Corrupt -and $g.Path -eq $lp -and $g.Files.'UpgradeScout.lua' -eq ('a' * 64))
    Check 'format holder' ((Format-ValidationLockHolder $g) -match ("^task 't7' \(branch 'task/t7', since " + [regex]::Escape($g.AcquiredAt) + ', held for \d+ sec\)$')) (Format-ValidationLockHolder $g)

    # --- same task re-request
    Start-Sleep -Milliseconds 30
    $r = Request-ValidationLock -Task 't7' -Branch 'task/t7b' -Hashes $hashes2 -LockPath $lp
    $g2 = Get-ValidationLock -LockPath $lp
    Check 'same task: acquired, not new' ($r.Acquired -eq $true -and $r.New -eq $false)
    Check 'same task: acquiredAt kept' ($g2.AcquiredAt -eq $g.AcquiredAt)
    Check 'same task: branch/files/updatedAt updated' ($g2.Branch -eq 'task/t7b' -and $g2.Files.'UpgradeScout.lua' -eq ('c' * 64) -and $g2.UpdatedAt -ne $g.UpdatedAt)
    $r = Request-ValidationLock -Task 'T7' -Branch 'task/t7' -Hashes $hashes -LockPath $lp
    $g3 = Get-ValidationLock -LockPath $lp
    Check 'same task other case: re-enters' ($r.Acquired -eq $true -and $r.New -eq $false -and $g3.Task -eq 't7')

    # --- other task
    $shaBefore = Sha $lp
    $r = Request-ValidationLock -Task 'other' -Branch 'task/other' -Hashes $hashes2 -LockPath $lp
    Check 'other task: refused' ($r.Acquired -eq $false -and $r.New -eq $false)
    Check 'other task: file byte-identical' ((Sha $lp) -eq $shaBefore)
    Check 'other task: message names holder task and branch' ($r.Message -like "*'t7'*" -and $r.Message -like "*'task/t7'*") $r.Message
    Check 'other task: Holder is the lock' ($r.Holder.Task -eq 't7')
    $r = Remove-ValidationLock -Task 'other' -LockPath $lp
    Check 'remove by other: refused, WasHeld' ($r.Released -eq $false -and $r.WasHeld -eq $true -and $r.Message -like "*'t7'*")
    Check 'remove by other: file unchanged' ((Sha $lp) -eq $shaBefore)

    # --- invalid id
    $lpInv = Join-Path $Sandbox 'inv\validation.lock'
    $threw = $false
    try { [void](Request-ValidationLock -Task '..\x' -Branch 'b' -Hashes $hashes -LockPath $lpInv) } catch { $threw = $true }
    Check 'request invalid id: throws' $threw
    Check 'request invalid id: creates nothing' (-not (Test-Path -LiteralPath $lpInv) -and -not (Test-Path -LiteralPath (Split-Path $lpInv)))

    # --- remove by holder
    $r = Remove-ValidationLock -Task 't7' -LockPath $lp
    Check 'remove by holder: released' ($r.Released -eq $true -and $r.WasHeld -eq $true)
    Check 'remove by holder: file gone' (-not (Test-Path -LiteralPath $lp))
    $r = Remove-ValidationLock -Task 't7' -LockPath $lp
    Check 'remove when none' ($r.Released -eq $false -and $r.WasHeld -eq $false)

    # --- corrupt: garbage and empty
    foreach ($case in @(@{ N = 'garbage'; Bytes = [Text.Encoding]::ASCII.GetBytes('this is { not json') }, @{ N = 'empty'; Bytes = [byte[]]@() })) {
        $cp = Join-Path $Sandbox "corrupt-$($case.N).lock"
        [IO.File]::WriteAllBytes($cp, $case.Bytes)
        $cs = Sha $cp
        $g = Get-ValidationLock -LockPath $cp
        Check "corrupt/$($case.N): get Corrupt, Task null" ($g.Corrupt -eq $true -and $null -eq $g.Task)
        $r = Request-ValidationLock -Task 'x1' -Branch 'b' -Hashes $hashes -LockPath $cp
        Check "corrupt/$($case.N): request refused by hand" ($r.Acquired -eq $false -and $r.Message -like '*by hand*' -and $r.Message -like "*$cp*") $r.Message
        $r = Remove-ValidationLock -Task 'x1' -LockPath $cp
        Check "corrupt/$($case.N): remove refused" ($r.Released -eq $false -and $r.WasHeld -eq $true -and $r.Message -like '*by hand*')
        Check "corrupt/$($case.N): file untouched" ((Sha $cp) -eq $cs)
    }
    # --- stale: an unreadable file >= 5 min old is replaced; a readable one never expires
    Check 'stale: threshold is 300 seconds' ($Script:ValidationLockStaleSeconds -eq 300)
    $old = (Get-Date).AddMinutes(-6)
    foreach ($case in @(@{ N = 'garbage'; Bytes = [Text.Encoding]::ASCII.GetBytes('half {') }, @{ N = 'empty'; Bytes = [byte[]]@() })) {
        $sp = Join-Path $Sandbox "stale-$($case.N).lock"
        [IO.File]::WriteAllBytes($sp, $case.Bytes); [IO.File]::SetLastWriteTime($sp, $old)
        $g = Get-ValidationLock -LockPath $sp
        Check "stale/$($case.N): get Corrupt and Stale" ($g.Corrupt -and $g.Stale)
        $r = Request-ValidationLock -Task 's1' -Branch 'task/s1' -Hashes $hashes -LockPath $sp
        Check "stale/$($case.N): request replaces it" ($r.Acquired -and $r.New -and (Get-ValidationLock -LockPath $sp).Task -eq 's1') $r.Message
        [IO.File]::WriteAllBytes($sp, $case.Bytes); [IO.File]::SetLastWriteTime($sp, $old)
        $r = Remove-ValidationLock -Task 'anyone' -LockPath $sp
        Check "stale/$($case.N): remove deletes it" ($r.Released -and -not (Test-Path -LiteralPath $sp)) $r.Message
    }
    $fp = Join-Path $Sandbox 'fresh-corrupt.lock'
    [IO.File]::WriteAllBytes($fp, [byte[]]@()); [IO.File]::SetLastWriteTime($fp, (Get-Date).AddMinutes(-4))
    Check 'stale: 4-min-old unreadable file is not stale' (-not (Get-ValidationLock -LockPath $fp).Stale)
    $r = Request-ValidationLock -Task 's1' -Branch 'b' -Hashes $hashes -LockPath $fp
    Check 'stale: 4-min-old unreadable file still refused, message gives age and auto-replace' ($r.Acquired -eq $false -and $r.Message -match 'last written 4 min ago' -and $r.Message -match 'replace it automatically' -and (Test-Path -LiteralPath $fp)) $r.Message
    $op = Join-Path $Sandbox 'old-readable.lock'
    $null = Request-ValidationLock -Task 'old1' -Branch 'task/old1' -Hashes $hashes -LockPath $op
    $j = Get-Content -LiteralPath $op -Raw | ConvertFrom-Json
    $j.acquiredAt = (Get-Date).AddDays(-3).ToString('o')
    [IO.File]::WriteAllText($op, ($j | ConvertTo-Json -Depth 5)); [IO.File]::SetLastWriteTime($op, (Get-Date).AddDays(-3))
    $os = Sha $op
    $g = Get-ValidationLock -LockPath $op
    Check 'stale: 3-day-old readable lock is not stale' (-not $g.Corrupt -and -not $g.Stale)
    $r = Request-ValidationLock -Task 'other' -Branch 'b' -Hashes $hashes -LockPath $op
    Check 'stale: 3-day-old readable lock still refuses another task, says held for 3 days' ($r.Acquired -eq $false -and $r.Message -match 'held for 3 days' -and (Sha $op) -eq $os) $r.Message
    Check 'stale: Clear-StaleValidationLock leaves a readable lock alone' ($null -eq (Clear-StaleValidationLock -LockPath $op) -and (Sha $op) -eq $os)

    $np = Join-Path $Sandbox 'notask.lock'
    [IO.File]::WriteAllText($np, '{"branch":"x"}')
    Check 'corrupt: JSON without task' ((Get-ValidationLock -LockPath $np).Corrupt -eq $true)

    # --- concurrency
    $cl   = Join-Path $Sandbox 'conc\validation.lock'
    $go   = Join-Path $Sandbox 'go'
    $child = Join-Path $Sandbox 'child.ps1'
    $childText = @'
param([string]$Helper, [string]$LockPath, [string]$Task, [string]$Go, [string]$Out)
. $Helper
$deadline = (Get-Date).AddSeconds(60)
while (-not (Test-Path -LiteralPath $Go) -and (Get-Date) -lt $deadline) { }
try {
    $r = Request-ValidationLock -Task $Task -Branch "task/$Task" -Hashes @{ 'UpgradeScout.lua' = 'aa' } -LockPath $LockPath
    [IO.File]::WriteAllText($Out, [string]$r.Acquired)
} catch { [IO.File]::WriteAllText($Out, 'ERROR ' + $_) }
'@
    [IO.File]::WriteAllText($child, $childText)
    $procs = @()
    $helperFull = (Resolve-Path -LiteralPath $Helper).Path
    1..6 | ForEach-Object {
        $t = "c$_"
        $out = Join-Path $Sandbox "res-$t.txt"
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $child, '-Helper', $helperFull, '-LockPath', $cl, '-Task', $t, '-Go', $go, '-Out', $out)
        $procs += Start-Process -FilePath 'powershell' -ArgumentList $argList -PassThru -WindowStyle Hidden
    }
    Start-Sleep -Seconds 3   # let every child load the helper and reach the spin-wait
    [IO.File]::WriteAllText($go, 'go')
    foreach ($p in $procs) { [void]$p.WaitForExit(90000) }
    $results = @{}
    1..6 | ForEach-Object {
        $f = Join-Path $Sandbox "res-c$_.txt"
        $results["c$_"] = if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } else { 'MISSING' }
    }
    $winners = @($results.Keys | Where-Object { $results[$_] -eq 'True' })
    $detail = ($results.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ' '
    Check 'concurrency: all children reported' (@($results.Values | Where-Object { $_ -ne 'True' -and $_ -ne 'False' }).Count -eq 0) $detail
    Check 'concurrency: exactly one acquired' ($winners.Count -eq 1) $detail
    $cg = Get-ValidationLock -LockPath $cl
    Check 'concurrency: lock names the winner' ($winners.Count -eq 1 -and $cg -and -not $cg.Corrupt -and $cg.Task -eq $winners[0]) $detail
}
finally {
    if (Test-Path -LiteralPath $Sandbox) { Remove-Item -LiteralPath $Sandbox -Recurse -Force -ErrorAction SilentlyContinue }
}

$after = Fingerprint $RealLock
Check 'real lock path untouched' ($before -eq $after) "$before -> $after"
Check 'sandbox removed' (-not (Test-Path -LiteralPath $Sandbox))

Write-Host "$($Script:Pass)/$($Script:Total) validation-lock checks passed."
if ($Script:Pass -eq $Script:Total) { exit 0 } else { exit 1 }
