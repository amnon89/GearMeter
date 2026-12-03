<#
.SYNOPSIS
  Tests the validation / post-merge / release modes, the validation lock and the
  SavedVariables backup of tools/deploy.ps1 in a throwaway sandbox.

.DESCRIPTION
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy_tests/deploy_modes.ps1

  Builds a fake git repo (branch main) holding copies of the five tools scripts,
  a fake game tree (Interface\AddOns\GearMeter + WTF\...\SavedVariables) and
  a fake state folder, all under %TEMP%. Every deploy call passes -Destination
  and -HistoryDir inside the sandbox and is refused otherwise; the lock and
  savedvars-history locations are the defaults derived from -HistoryDir. The real
  AddOns folder, deploy history, lock and savedvars history are only fingerprinted
  before and after. The sandbox is deleted at the end.

  Last line: "<pass>/<total> deploy-modes checks passed."; exit 0 if all passed.
#>
$ErrorActionPreference = 'Continue'

$ToolsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
foreach ($need in 'ValidationLock.ps1', 'SavedVarsBackup.ps1') {
    if (-not (Test-Path -LiteralPath (Join-Path $ToolsDir $need) -PathType Leaf)) {
        Write-Host "SKIP: $need missing (written by another worker)"
        Write-Host '0/0 deploy-modes checks passed.'
        exit 1
    }
}

$LiveDest    = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GearMeter'
$RealHistory = Join-Path $env:LOCALAPPDATA 'GearMeter\deploy-history'
$RealLock    = Join-Path $env:LOCALAPPDATA 'GearMeter\validation.lock'
$RealSvHist  = Join-Path $env:LOCALAPPDATA 'GearMeter\savedvars-history'

$Sandbox = Join-Path ([IO.Path]::GetTempPath()) ('gearmeter-modestest-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Repo    = Join-Path $Sandbox 'repo'
$Dest    = Join-Path $Sandbox 'game\Interface\AddOns\GearMeter'
$Wtf     = Join-Path $Sandbox 'game\WTF'
$SvFile  = Join-Path $Wtf 'Account\ACC\SavedVariables\GearMeter.lua'
$State   = Join-Path $Sandbox 'state'
$Hist    = Join-Path $State 'deploy-history'
$Lock    = Join-Path $State 'validation.lock'
$SvHist  = Join-Path $State 'savedvars-history'
$Dest2   = Join-Path $Sandbox 'game2\AddOns\GearMeter'
$State2  = Join-Path $Sandbox 'state2'
$Hist2   = Join-Path $State2 'deploy-history'
$Ver     = '0.26.9'

$Script:Pass = 0
$Script:Fail = 0
function Check([string]$Name, $Ok, [string]$Detail = '') {
    if ($Ok) { $Script:Pass++; Write-Host "  PASS  $Name" }
    else     { $Script:Fail++; Write-Host "  FAIL  $Name"; if ($Detail) { Write-Host "        $Detail" } }
}

function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() }

function Snapshot([string[]]$Dirs) {
    $lines = foreach ($d in $Dirs) {
        if (Test-Path -LiteralPath $d) {
            "DIR $d"
            Get-ChildItem -LiteralPath $d -Recurse -Force | Sort-Object FullName | ForEach-Object {
                if ($_.PSIsContainer) { "D $($_.FullName)" } else { "F $($_.FullName) $(Sha $_.FullName)" }
            }
        } else { "ABSENT $d" }
    }
    ($lines -join "`n")
}

function Assert-InSandbox([string]$p) {
    $full = [IO.Path]::GetFullPath($p)
    if (-not $full.StartsWith($Sandbox, [StringComparison]::OrdinalIgnoreCase)) {
        throw "refusing to run: '$p' is outside the sandbox '$Sandbox'"
    }
}

# Run a copied tool from the fake repo; always passes -Destination/-HistoryDir.
function Run([string]$Tool, [string[]]$Extra = @(), [string]$D = $Dest, [string]$H = $Hist) {
    Assert-InSandbox $D; Assert-InSandbox $H
    $path = Join-Path $Repo "tools\$Tool"
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $path -Destination $D -HistoryDir $H @Extra 2>&1 | Out-String
    [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
}
function Deploy([string[]]$Extra = @()) { Run 'deploy.ps1' $Extra }

function Invoke-RepoGit([string[]]$GitArgs) { & git -C $Repo -c user.name=test -c user.email=test@example.invalid -c core.autocrlf=false @GitArgs 2>&1 | Out-Null }
function Commit([string]$Msg) { Invoke-RepoGit @('add', '-A'); Invoke-RepoGit @('commit', '-q', '-m', $Msg) }
function Branch { (& git -C $Repo rev-parse --abbrev-ref HEAD 2>$null | Out-String).Trim() }

function Set-Toc([string]$Version) {
    [IO.File]::WriteAllText((Join-Path $Repo 'GearMeter.toc'), "## Interface: 11200`r`n## Title: GearMeter`r`n## Version: $Version`r`nGearMeter.lua`r`n")
}
function Set-Lua([string]$Tag) {
    [IO.File]::WriteAllText((Join-Path $Repo 'GearMeter.lua'), "-- fake GearMeter build $Tag`r`nlocal US = {}`r`n")
}
function RepoSha([string]$f) { Sha (Join-Path $Repo $f) }
function DestSha([string]$f, [string]$D = $Dest) { $p = Join-Path $D $f; if (Test-Path -LiteralPath $p) { Sha $p } else { $null } }
function MatchCount([string]$s) { ([regex]::Matches($s, '-> MATCH')).Count }
function ReadJson([string]$p) { if (Test-Path -LiteralPath $p) { Get-Content -LiteralPath $p -Raw | ConvertFrom-Json } else { $null } }
function SvCount { if (-not (Test-Path -LiteralPath $SvHist)) { return 0 }; @(Get-ChildItem -LiteralPath $SvHist -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') }).Count }
function Installed { ReadJson (Join-Path $Hist 'installed.json') }

$liveBefore = Snapshot @($LiveDest, $RealHistory, $RealLock, $RealSvHist)

New-Item -ItemType Directory -Path (Join-Path $Repo 'tools') -Force | Out-Null
foreach ($t in 'deploy.ps1', 'rollback.ps1', 'DeployHistory.ps1', 'ValidationLock.ps1', 'SavedVarsBackup.ps1') {
    Copy-Item -LiteralPath (Join-Path $ToolsDir $t) -Destination (Join-Path $Repo "tools\$t")
}
New-Item -ItemType Directory -Path (Join-Path $Repo 'Media') -Force | Out-Null
[IO.File]::WriteAllBytes((Join-Path $Repo 'Media\GearMeter-icon.tga'), [byte[]](0..63))   # shipped since the icon card
[IO.File]::WriteAllBytes((Join-Path $Repo 'Media\GearMeter-minimap.tga'), [byte[]](64..127))
New-Item -ItemType Directory -Path (Split-Path -Parent $SvFile) -Force | Out-Null
[IO.File]::WriteAllText($SvFile, "GearMeterDB = { fake = true }`r`n")
New-Item -ItemType Directory -Path $State -Force | Out-Null
Invoke-RepoGit @('init', '-q')
Invoke-RepoGit @('symbolic-ref', 'HEAD', 'refs/heads/main')
Write-Host "Sandbox: $Sandbox"
Write-Host ''

try {
    # ---------------------------------------------------------------------
    Write-Host 'plain deploy on main: saved variables are backed up every time'
    Set-Toc $Ver; Set-Lua 'base'; Commit 'base'
    Check 'sandbox repo is on main' ((Branch) -eq 'main') (Branch)
    $r = Deploy
    Check 'plain deploy exits 0' ($r.Code -eq 0) $r.Out
    Check 'plain deploy output has mode and branch lines' ($r.Out -match '(?m)^\s*mode: deploy' -and $r.Out -match '(?m)^\s*branch: main') $r.Out
    Check 'plain deploy installed the source by hash' ((DestSha 'GearMeter.lua') -eq (RepoSha 'GearMeter.lua') -and (DestSha 'GearMeter.toc') -eq (RepoSha 'GearMeter.toc'))
    Check 'plain deploy made a savedvars backup at the default location' ((SvCount) -eq 1) $r.Out
    $bk = @(Get-ChildItem -LiteralPath $SvHist -Directory)[0]
    $bkFile = if ($bk) { Join-Path $bk.FullName 'Account\ACC\SavedVariables\GearMeter.lua' } else { '' }
    Check 'savedvars backup mirrors the WTF file with a matching hash' ($bkFile -and (Test-Path $bkFile) -and (Sha $bkFile) -eq (Sha $SvFile)) $bkFile
    Check 'savedvars backup has a manifest' ($bk -and (Test-Path (Join-Path $bk.FullName 'manifest.json')))
    Check 'plain deploy: no lock created' (-not (Test-Path $Lock))
    $r = Deploy
    Check 'plain deploy of identical files exits 0' ($r.Code -eq 0) $r.Out
    Check 'plain deploy of identical files still makes a savedvars backup' ((SvCount) -eq 2) "count=$(SvCount)"

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'savedvars backup failure / not derivable'
    $snapDest = Snapshot @($Dest)
    $r = Deploy @('-SavedVarsHistoryDir', (Join-Path $Wtf 'sv-backups'))
    Check 'savedvars history inside the WTF folder exits 1' ($r.Code -eq 1) $r.Out
    Check '... and leaves the destination unchanged' ((Snapshot @($Dest)) -eq $snapDest)
    Check '... and creates nothing in the WTF folder' (-not (Test-Path (Join-Path $Wtf 'sv-backups')))
    $r = Deploy @('-SavedVarsHistoryDir', (Join-Path $Dest 'sv'))
    Check 'savedvars history inside AddOns exits 1' ($r.Code -eq 1) $r.Out
    $r = Deploy @('-SavedVarsHistoryDir', (Join-Path $Hist 'sv'))
    Check 'savedvars history inside the deploy history exits 1' ($r.Code -eq 1) $r.Out
    $r = Deploy @('-LockPath', (Join-Path $Repo 'x.lock'))
    Check 'lock inside the repo exits 1' ($r.Code -eq 1) $r.Out
    $r = Deploy @('-LockPath', (Join-Path $Sandbox 'game\Interface\AddOns\x.lock'))
    Check 'lock inside AddOns exits 1' ($r.Code -eq 1) $r.Out
    $r = Run 'deploy.ps1' @() $Dest2 $Hist2
    Check 'destination without Interface\AddOns parent deploys' ($r.Code -eq 0 -and (DestSha 'GearMeter.lua' $Dest2) -eq (RepoSha 'GearMeter.lua')) $r.Out
    Check '... and prints the "not derivable" line' ($r.Out -match 'saved variables: WTF folder not derivable from the destination; none backed up') $r.Out
    Check '... and makes no savedvars history' (-not (Test-Path (Join-Path $State2 'savedvars-history')))

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'validation mode (-Task 12 on task/t12)'
    Invoke-RepoGit @('checkout', '-q', '-b', 'task/t12')
    Set-Lua 'task12-a'
    $srcTocBefore = RepoSha 'GearMeter.toc'
    $srcTocBytesBefore = [IO.File]::ReadAllBytes((Join-Path $Repo 'GearMeter.toc'))
    $sv0 = SvCount
    $r = Deploy @('-Task', '12')
    Check 'on branch task/t12' ((Branch) -eq 'task/t12')
    Check '-Task 12 exits 0' ($r.Code -eq 0) $r.Out
    $depToc = [IO.File]::ReadAllBytes((Join-Path $Dest 'GearMeter.toc'))
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $depText = $utf8.GetString($depToc)
    Check 'deployed .toc has ## Version: <ver>-t12' ($depText -match "(?m)^## Version: $([regex]::Escape($Ver))-t12\r?$") $depText
    Check 'repo .toc is unchanged (hash)' ((RepoSha 'GearMeter.toc') -eq $srcTocBefore)
    Check 'repo .toc is unchanged (bytes)' (([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $Repo 'GearMeter.toc')))) -eq [Convert]::ToBase64String($srcTocBytesBefore))
    Check 'deployed .lua equals the source' ((DestSha 'GearMeter.lua') -eq (RepoSha 'GearMeter.lua'))
    $undone = $depText.Replace("$Ver-t12", $Ver)
    Check 'every .toc byte except the version value matches the source (CRLF kept)' ($undone -eq $utf8.GetString($srcTocBytesBefore))
    Check 'output has 3 MATCH lines' ((MatchCount $r.Out) -eq 3) $r.Out
    Check 'output says the stamp is the deployed copy only' ($r.Out -match 'deployed copy only') $r.Out
    Check 'output has mode and branch lines' ($r.Out -match '(?m)^\s*mode: validation' -and $r.Out -match '(?m)^\s*branch: task/t12') $r.Out
    Check 'lock file exists at the default path' (Test-Path $Lock)
    $lk = ReadJson $Lock
    Check 'lock: task 12, branch task/t12' ($lk.task -eq '12' -and $lk.branch -eq 'task/t12') ($lk | ConvertTo-Json)
    Check 'lock: files are the SOURCE hashes (unstamped .toc)' ($lk.files.'GearMeter.lua' -eq (RepoSha 'GearMeter.lua') -and $lk.files.'GearMeter.toc' -eq $srcTocBefore) ($lk | ConvertTo-Json)
    $inst = Installed
    Check 'installed.json: stamped version, via = validation' ($inst.version -eq "$Ver-t12" -and $inst.via -eq 'validation') ($inst | ConvertTo-Json)
    Check 'installed.json: hashes are the deployed files' ($inst.files.'GearMeter.toc' -eq (DestSha 'GearMeter.toc'))
    Check 'validation deploy made a savedvars backup' ((SvCount) -eq ($sv0 + 1)) "before=$sv0 after=$(SvCount)"
    $acq1 = $lk.acquiredAt

    $r = Run 'deploy.ps1' @('-Task', 'abc') $Dest2 $Hist2
    $t2 = if (Test-Path "$Dest2\GearMeter.toc") { Get-Content "$Dest2\GearMeter.toc" -Raw } else { '' }
    Check '-Task abc exits 0 and stamps <ver>-abc' ($r.Code -eq 0 -and $t2 -match "(?m)^## Version: $([regex]::Escape($Ver))-abc\r?$") $r.Out
    Check '-Task abc used the lock next to its own history dir' ((Test-Path (Join-Path $State2 'validation.lock')) -and (ReadJson (Join-Path $State2 'validation.lock')).task -eq 'abc')

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 're-deploy of the same task after changing the source'
    Start-Sleep -Milliseconds 1100
    Set-Lua 'task12-b'
    $r = Deploy @('-Task', '12')
    Check 're-deploy -Task 12 exits 0' ($r.Code -eq 0) $r.Out
    $lk = ReadJson $Lock
    Check 'lock has the new lua hash' ($lk.files.'GearMeter.lua' -eq (RepoSha 'GearMeter.lua'))
    Check 'lock kept acquiredAt' ($lk.acquiredAt -eq $acq1) "was=$acq1 now=$($lk.acquiredAt)"
    Check 're-deploy installed the new lua' ((DestSha 'GearMeter.lua') -eq (RepoSha 'GearMeter.lua'))

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'lock held by 12: other task, plain deploy'
    $snap = Snapshot @($Dest, $Lock, $SvHist, $Hist)
    $r = Deploy @('-Task', '13')
    Check '-Task 13 while 12 holds exits 2' ($r.Code -eq 2) $r.Out
    Check '... names task 12 and its branch' ($r.Out -match "task '12'" -and $r.Out -match 'task/t12') $r.Out
    Check '... destination, lock, histories unchanged (no new savedvars backup)' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)
    $r = Deploy
    Check 'plain deploy while the lock is held exits 2' ($r.Code -eq 2) $r.Out
    Check '... names the holder' ($r.Out -match "task '12'") $r.Out
    Check '... says how to finish' ($r.Out -match '-PostMerge -Task 12' -and $r.Out -match '-Release -Task 12') $r.Out
    Check '... destination, lock, histories unchanged' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host '-DryRun'
    $snapAll = Snapshot @($Dest, $State, $Wtf)
    $r = Deploy @('-DryRun', '-Task', '13')
    Check '-DryRun -Task 13 exits 0' ($r.Code -eq 0) $r.Out
    Check '... reports the holder' ($r.Out -match "task '12'" -and $r.Out -match 'task/t12') $r.Out
    Check '... writes nothing' ((Snapshot @($Dest, $State, $Wtf)) -eq $snapAll)
    $r = Deploy @('-DryRun', '-Task', '12')
    Check '-DryRun -Task 12 exits 0' ($r.Code -eq 0) $r.Out
    Check '... shows the stamped version' ($r.Out -match "$([regex]::Escape($Ver))-t12") $r.Out
    Check '... shows the savedvars file it would back up' ($r.Out -match 'would back up 1 file' -and $r.Out -match 'SavedVariables\\GearMeter\.lua') $r.Out
    Check '... writes nothing' ((Snapshot @($Dest, $State, $Wtf)) -eq $snapAll)
    $r = Deploy @('-DryRun')
    Check 'plain -DryRun while locked exits 0, reports the holder, writes nothing' ($r.Code -eq 0 -and $r.Out -match "task '12'" -and (Snapshot @($Dest, $State, $Wtf)) -eq $snapAll) $r.Out

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host '-Release and argument errors'
    $snap = Snapshot @($Dest, $Lock, $SvHist, $Hist)
    $r = Deploy @('-Release', '-Task', '13')
    Check '-Release -Task 13 while 12 holds exits 2' ($r.Code -eq 2) $r.Out
    Check '... lock unchanged' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)
    $r = Deploy @('-Release'); Check '-Release alone exits 1' ($r.Code -eq 1) $r.Out
    $r = Deploy @('-Release', '-PostMerge', '-Task', '12'); Check '-Release -PostMerge -Task 12 exits 1' ($r.Code -eq 1) $r.Out
    $r = Deploy @('-Task', 'bad id'); Check "-Task 'bad id' exits 1" ($r.Code -eq 1) $r.Out
    Check '... none of these changed anything' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)
    $r = Deploy @('-Release', '-DryRun', '-Task', '12')
    Check '-Release -DryRun -Task 12 exits 0 and keeps the lock' ($r.Code -eq 0 -and (Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap) $r.Out
    $destBefore = Snapshot @($Dest)
    $r = Deploy @('-Release', '-Task', '12')
    Check '-Release -Task 12 exits 0' ($r.Code -eq 0) $r.Out
    Check '... lock is gone' (-not (Test-Path $Lock))
    Check '... destination unchanged, no savedvars backup, no addon backup' ((Snapshot @($Dest)) -eq $destBefore -and (SvCount) -eq 4)
    $r = Deploy @('-Release', '-Task', '12')
    Check '-Release -Task 12 again exits 0 and says nothing is held' ($r.Code -eq 0 -and $r.Out -match 'nothing to release') $r.Out

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'validation from main is refused'
    Invoke-RepoGit @('checkout', '-q', 'main')
    $snap = Snapshot @($Dest, $State)
    $r = Deploy @('-Task', '12')
    Check 'validation from main exits 1' ((Branch) -eq 'main' -and $r.Code -eq 1) $r.Out
    Check '... changed nothing' ((Snapshot @($Dest, $State)) -eq $snap)
    Invoke-RepoGit @('checkout', '-q', 'task/t12')

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'corrupt lock file'
    [IO.File]::WriteAllText($Lock, 'this is not json {{{')
    $snap = Snapshot @($Dest, $Lock, $SvHist, $Hist)
    $r = Deploy @('-Task', '12')
    Check 'corrupt lock: -Task 12 exits 2 and mentions deleting by hand' ($r.Code -eq 2 -and $r.Out -match 'by hand') $r.Out
    $r = Deploy
    Check 'corrupt lock: plain deploy exits 2 and mentions deleting by hand' ($r.Code -eq 2 -and $r.Out -match 'by hand') $r.Out
    Check 'corrupt lock: nothing changed' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)

    # same file, but last written 6 minutes ago: stale, replaced automatically
    [IO.File]::SetLastWriteTime($Lock, (Get-Date).AddMinutes(-6))
    $snap = Snapshot @($Dest, $Lock, $SvHist, $Hist)
    $r = Deploy @('-DryRun', '-Task', '12')
    Check 'stale corrupt lock: -DryRun says it would remove it, exits 0, writes nothing' ($r.Code -eq 0 -and $r.Out -match 'would remove a stale unreadable lock' -and (Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap) $r.Out
    $r = Deploy @('-Task', '12')
    Check 'stale corrupt lock: -Task 12 removes it, exits 0, and takes the lock' ($r.Code -eq 0 -and $r.Out -match 'removed a stale unreadable lock' -and (ReadJson $Lock).task -eq '12') $r.Out
    Remove-Item -LiteralPath $Lock -Force

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'post-merge'
    $r = Deploy @('-Task', '12')
    Check 'validation 12 again exits 0' ($r.Code -eq 0 -and (Test-Path $Lock)) $r.Out
    $stampedLua = DestSha 'GearMeter.lua'; $stampedToc = DestSha 'GearMeter.toc'
    $validatedLuaHash = (ReadJson $Lock).files.'GearMeter.lua'
    Commit 'task 12 work'
    Invoke-RepoGit @('checkout', '-q', 'main')
    Invoke-RepoGit @('merge', '-q', '--ff-only', 'task/t12')
    Set-Toc '0.26.10'; Set-Lua 'main-after-merge'; Commit 'bump on main'
    Check 'main is clean and committed' ((Branch) -eq 'main' -and -not (& git -C $Repo status --porcelain 2>$null | Out-String).Trim())

    $snap = Snapshot @($Dest, $Lock, $SvHist, $Hist)
    $r = Deploy @('-PostMerge')
    Check '-PostMerge (no -Task) while a lock is held exits 2' ($r.Code -eq 2 -and $r.Out -match "task '12'") $r.Out
    $r = Deploy @('-PostMerge', '-Task', '13')
    Check '-PostMerge -Task 13 while 12 holds exits 2' ($r.Code -eq 2) $r.Out
    Check '... changed nothing' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)
    Invoke-RepoGit @('checkout', '-q', 'task/t12')
    $r = Deploy @('-PostMerge', '-Task', '12')
    Check '-PostMerge -Task 12 from a task branch exits 1' ($r.Code -eq 1) $r.Out
    Invoke-RepoGit @('checkout', '-q', 'main')
    Add-Content -LiteralPath (Join-Path $Repo 'GearMeter.lua') -Value '-- uncommitted'
    $r = Deploy @('-PostMerge', '-Task', '12')
    Check '-PostMerge with uncommitted GearMeter.lua on main exits 1' ($r.Code -eq 1) $r.Out
    Check '... destination and lock unchanged' ((Snapshot @($Dest, $Lock, $SvHist, $Hist)) -eq $snap)
    Invoke-RepoGit @('checkout', '-q', '--', '.')

    $sv0 = SvCount
    $r = Deploy @('-PostMerge', '-Task', '12')
    Check '-PostMerge -Task 12 on clean main exits 0' ($r.Code -eq 0) $r.Out
    Check '... deployed the unstamped committed version (dest == source by hash)' ((DestSha 'GearMeter.lua') -eq (RepoSha 'GearMeter.lua') -and (DestSha 'GearMeter.toc') -eq (RepoSha 'GearMeter.toc'))
    Check '... .toc version is 0.26.10 (no stamp)' ((Get-Content "$Dest\GearMeter.toc" -Raw) -match '(?m)^## Version: 0\.26\.10\r?$')
    $inst = Installed
    Check '... installed.json via = post-merge' ($inst.via -eq 'post-merge' -and $inst.version -eq '0.26.10') ($inst | ConvertTo-Json)
    Check '... lock removed' (-not (Test-Path $Lock))
    Check '... output has 3 MATCH lines and the validated-vs-main note' ((MatchCount $r.Out) -eq 3 -and $r.Out -match '(?m)^\s*note:' -and $r.Out -match [regex]::Escape($validatedLuaHash)) $r.Out
    Check '... made a savedvars backup' ((SvCount) -eq ($sv0 + 1))
    $r = Deploy @('-PostMerge')
    Check '-PostMerge with no lock exits 0' ($r.Code -eq 0 -and $r.Out -notmatch '(?m)^\s*note:') $r.Out

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'rollback restores the stamped validation build'
    $r = Run 'rollback.ps1'
    Check 'rollback.ps1 exits 0' ($r.Code -eq 0) $r.Out
    Check 'rollback restored the stamped validation build by hash' ((DestSha 'GearMeter.lua') -eq $stampedLua -and (DestSha 'GearMeter.toc') -eq $stampedToc)
    Check '... its .toc says <ver>-t12' ((Get-Content "$Dest\GearMeter.toc" -Raw) -match "## Version: $([regex]::Escape($Ver))-t12")
}
finally {
    Write-Host ''
    Check 'live AddOns folder, real deploy history, lock and savedvars history untouched' ((Snapshot @($LiveDest, $RealHistory, $RealLock, $RealSvHist)) -eq $liveBefore)
    Remove-Item -LiteralPath $Sandbox -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$($Script:Pass)/$($Script:Pass + $Script:Fail) deploy-modes checks passed."
if ($Script:Fail -eq 0) { exit 0 } else { exit 1 }
