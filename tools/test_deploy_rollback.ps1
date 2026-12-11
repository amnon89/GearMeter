<#
.SYNOPSIS
  Tests tools/deploy.ps1 + tools/rollback.ps1 against a throwaway sandbox.

.DESCRIPTION
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/test_deploy_rollback.ps1

  Everything happens under a fresh folder in %TEMP%: a fake repo (a git repo
  holding copies of the three tools/*.ps1 scripts and fake GearMeter.lua/
  .toc builds), a fake AddOns\GearMeter destination, and a fake history
  dir. Every script call passes -Destination and -HistoryDir explicitly and
  is refused unless both are inside the sandbox. The live AddOns folder and
  the real deploy history are only read (hashed) before and after, to prove
  they were not touched. The sandbox is deleted at the end.

  Exit code: 0 if every check passed, 1 otherwise.
#>
$ErrorActionPreference = 'Continue'

$LiveDest    = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GearMeter'
$RealHistory = Join-Path $env:LOCALAPPDATA 'GearMeter\deploy-history'
$RealSvHist  = Join-Path $env:LOCALAPPDATA 'GearMeter\savedvars-history'

$Sandbox = Join-Path ([IO.Path]::GetTempPath()) ('gearmeter-deploytest-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Repo    = Join-Path $Sandbox 'repo'
$Dest    = Join-Path $Sandbox 'AddOns\GearMeter'
$Hist    = Join-Path $Sandbox 'history'

$Script:Pass = 0
$Script:Fail = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    if ($Ok) { $Script:Pass++; Write-Host "  PASS  $Name" }
    else     { $Script:Fail++; Write-Host "  FAIL  $Name"; if ($Detail) { Write-Host "        $Detail" } }
}

function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() }

# Order-independent fingerprint of every file under the given folders.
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

# Run a copied script from the fake repo. Always passes -Destination/-HistoryDir.
function Run([string]$Tool, [string]$D, [string]$H, [string[]]$Extra = @()) {
    Assert-InSandbox $D; Assert-InSandbox $H
    $path = Join-Path $Repo "tools\$Tool"
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $path -Destination $D -HistoryDir $H @Extra 2>&1 | Out-String
    [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
}

function Invoke-RepoGit([string[]]$GitArgs) { & git -C $Repo -c user.name=test -c user.email=test@example.invalid -c core.autocrlf=false @GitArgs 2>&1 | Out-Null }

# Write a fake build into the fake repo. Returns its hashes.
function Set-Build([string]$Version, [switch]$Commit) {
    $toc = "## Interface: 11200`n## Title: GearMeter`n## Version: $Version`nGearMeter.lua`n"
    $lua = "-- fake GearMeter build $Version`nlocal US = {}`n"
    [IO.File]::WriteAllText((Join-Path $Repo 'GearMeter.toc'), $toc)
    [IO.File]::WriteAllText((Join-Path $Repo 'GearMeter.lua'), $lua)
    if ($Commit) { Invoke-RepoGit @('add', '-A'); Invoke-RepoGit @('commit', '-q', '-m', "build $Version") }
    @{ lua = Sha (Join-Path $Repo 'GearMeter.lua'); toc = Sha (Join-Path $Repo 'GearMeter.toc') }
}
function Head { (& git -C $Repo rev-parse HEAD 2>$null | Out-String).Trim() }

function DestHashes([string]$D) {
    @{ lua = $(if (Test-Path "$D\GearMeter.lua") { Sha "$D\GearMeter.lua" }); toc = $(if (Test-Path "$D\GearMeter.toc") { Sha "$D\GearMeter.toc" }) }
}
function SameBuild($a, $b) { $a.lua -and $a.lua -eq $b.lua -and $a.toc -eq $b.toc }

function Backups([string]$H) {
    if (-not (Test-Path $H)) { return @() }
    @(Get-ChildItem -LiteralPath $H -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') } | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; Path = $_.FullName; M = (Get-Content (Join-Path $_.FullName 'manifest.json') -Raw | ConvertFrom-Json) }
    } | Sort-Object { $_.M.timestamp } -Descending)
}
function MatchCount([string]$s) { ([regex]::Matches($s, '-> MATCH')).Count }

# --- untouchable state, fingerprinted before ------------------------------
$liveBefore = Snapshot @($LiveDest, $RealHistory, $RealSvHist)

# --- sandbox --------------------------------------------------------------
New-Item -ItemType Directory -Path (Join-Path $Repo 'tools') -Force | Out-Null
foreach ($t in 'deploy.ps1', 'rollback.ps1', 'DeployHistory.ps1', 'SavedVarsBackup.ps1') {
    $srcTool = Join-Path $PSScriptRoot $t
    if (Test-Path -LiteralPath $srcTool -PathType Leaf) {
        Copy-Item -LiteralPath $srcTool -Destination (Join-Path $Repo "tools\$t")
    }
}
New-Item -ItemType Directory -Path (Join-Path $Repo 'Media') -Force | Out-Null
[IO.File]::WriteAllBytes((Join-Path $Repo 'Media\GearMeter-icon.tga'), [byte[]](0..63))   # shipped since the icon card
[IO.File]::WriteAllBytes((Join-Path $Repo 'Media\GearMeter-minimap.tga'), [byte[]](64..127))
foreach ($m in 'upgrade', 'keep', 'keep-green') { [IO.File]::WriteAllBytes((Join-Path $Repo "Media\GearMeter-$m.tga"), [byte[]](128..191)) }
Invoke-RepoGit @('init', '-q')
Write-Host "Sandbox: $Sandbox"
Write-Host ''

try {
    # ---------------------------------------------------------------------
    Write-Host 'deploy v1 -> deploy v2 -> rollback restores v1'
    $v1 = Set-Build '1.0.0' -Commit; $c1 = Head
    $r = Run 'deploy.ps1' $Dest $Hist
    Check 'deploy v1 exits 0' ($r.Code -eq 0) $r.Out
    Check 'deploy v1 installed v1 by hash' (SameBuild (DestHashes $Dest) $v1)
    Check 'first deploy makes no backup (nothing was installed)' ((Backups $Hist).Count -eq 0)

    $r = Run 'deploy.ps1' $Dest $Hist
    Check 'redeploying identical build makes no backup' ($r.Code -eq 0 -and (Backups $Hist).Count -eq 0) $r.Out

    $v2 = Set-Build '1.0.1' -Commit; $c2 = Head
    $r = Run 'deploy.ps1' $Dest $Hist
    Check 'deploy v2 exits 0' ($r.Code -eq 0) $r.Out
    Check 'deploy v2 installed v2 by hash' (SameBuild (DestHashes $Dest) $v2)
    $b = @(Backups $Hist)
    Check 'deploy v2 made exactly one backup' ($b.Count -eq 1)
    $bm = $b[0].M
    Check 'backup folder is named <yyyyMMdd-HHmmss>_1.0.0' ($b[0].Name -match '^\d{8}-\d{6}_1\.0\.0$') $b[0].Name
    Check 'backup manifest: version 1.0.0' ($bm.version -eq '1.0.0')
    Check 'backup manifest: hashes are v1' ($bm.files.'GearMeter.lua' -eq $v1.lua -and $bm.files.'GearMeter.toc' -eq $v1.toc)
    Check 'backup files on disk are v1' ((Sha "$($b[0].Path)\GearMeter.lua") -eq $v1.lua -and (Sha "$($b[0].Path)\GearMeter.toc") -eq $v1.toc)
    Check 'backup manifest: commit is the one v1 was deployed from' ($bm.commit -eq $c1 -and $c1) "manifest=$($bm.commit) c1=$c1"
    Check 'backup manifest: dirty = false' ($bm.dirty -eq $false)
    Check 'backup manifest: has a timestamp' ([bool]$bm.timestamp)
    $v1Backup = $b[0].Name

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host '-DryRun writes nothing'
    $null = Set-Build '1.0.2'   # uncommitted, differs from installed
    $snap = Snapshot @($Dest, $Hist)
    $r = Run 'deploy.ps1' $Dest $Hist @('-DryRun')
    Check 'deploy -DryRun exits 0' ($r.Code -eq 0) $r.Out
    Check 'deploy -DryRun says it would back up 1.0.1' ($r.Out -match 'would back up installed version 1\.0\.1')
    Check 'deploy -DryRun changed no file in destination or history' ((Snapshot @($Dest, $Hist)) -eq $snap)
    $r = Run 'rollback.ps1' $Dest $Hist @('-DryRun')
    Check 'rollback -DryRun exits 0' ($r.Code -eq 0) $r.Out
    Check 'rollback -DryRun names 1.0.1 -> 1.0.0' ($r.Out -match 'replacing installed version: 1\.0\.1' -and $r.Out -match 'restoring version:\s+1\.0\.0')
    Check 'rollback -DryRun changed no file in destination or history' ((Snapshot @($Dest, $Hist)) -eq $snap)
    $r = Run 'rollback.ps1' $Dest $Hist @('-List')
    Check 'rollback -List exits 0 and lists the v1 backup' ($r.Code -eq 0 -and $r.Out -match [regex]::Escape($v1Backup)) $r.Out
    Check 'rollback -List changed nothing' ((Snapshot @($Dest, $Hist)) -eq $snap)
    Invoke-RepoGit @('checkout', '-q', '--', '.')   # back to committed v2 source

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'rollback'
    $r = Run 'rollback.ps1' $Dest $Hist
    Check 'rollback exits 0' ($r.Code -eq 0) $r.Out
    Check 'rollback restored v1 by hash' (SameBuild (DestHashes $Dest) $v1)
    Check 'rollback reports a MATCH for every shipped file, no MISMATCH' ((MatchCount $r.Out) -ge 3 -and $r.Out -notmatch 'MISMATCH') $r.Out
    Check 'rollback reports the restored commit' ($r.Out -match [regex]::Escape($c1))
    $b = @(Backups $Hist)
    Check 'rollback backed up the replaced v2 first' ($b.Count -eq 2 -and $b[0].M.version -eq '1.0.1' -and $b[0].M.reason -eq 'rollback')
    Check 'pre-rollback backup records v2 commit' ($b[0].M.commit -eq $c2) "manifest=$($b[0].M.commit) c2=$c2"
    Check 'rollback did not touch the source repo' ((& git -C $Repo status --porcelain 2>$null | Out-String).Trim() -eq '' -and (Head) -eq $c2)

    $r = Run 'rollback.ps1' $Dest $Hist
    Check 'second rollback reverts the first (v2 back)' ($r.Code -eq 0 -and (SameBuild (DestHashes $Dest) $v2)) $r.Out

    $r = Run 'rollback.ps1' $Dest $Hist @('-To', $v1Backup)
    Check 'rollback -To <v1 backup> restores v1' ($r.Code -eq 0 -and (SameBuild (DestHashes $Dest) $v1)) $r.Out
    $b = @(Backups $Hist)
    $v2Backup = ($b | Where-Object { $_.M.version -eq '1.0.1' } | Select-Object -First 1)
    Check 'restored v1 is recorded with its original commit (installed.json)' ((Get-Content "$Hist\installed.json" -Raw | ConvertFrom-Json).commit -eq $c1)

    $r = Run 'rollback.ps1' $Dest $Hist @('-To', $v1Backup)
    Check 'rollback -To the already-installed build is a no-op, exit 0' ($r.Code -eq 0 -and $r.Out -match 'Nothing to do') $r.Out

    $snap = Snapshot @($Dest, $Hist)
    $r = Run 'rollback.ps1' $Dest $Hist @('-To', 'no-such-backup')
    Check 'rollback -To unknown name exits 1' ($r.Code -eq 1) $r.Out
    Check 'rollback -To unknown name changed nothing' ((Snapshot @($Dest, $Hist)) -eq $snap)

    # corrupt a backup: hash no longer matches its manifest
    Add-Content -LiteralPath (Join-Path $v2Backup.Path 'GearMeter.lua') -Value '-- tampered'
    $snap = Snapshot @($Dest, $Hist)
    $r = Run 'rollback.ps1' $Dest $Hist @('-To', $v2Backup.Name)
    Check 'rollback from a corrupt backup exits 1 (SHA-256 vs manifest)' ($r.Code -eq 1 -and $r.Out -match 'does not match its manifest') $r.Out
    Check 'rollback from a corrupt backup changed nothing' ((Snapshot @($Dest, $Hist)) -eq $snap)

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'dirty-tree provenance'
    $vd = Set-Build '1.0.3-dirty'           # not committed
    $r = Run 'deploy.ps1' $Dest $Hist
    $null = Set-Build '1.0.4' -Commit
    $r2 = Run 'deploy.ps1' $Dest $Hist
    $bd = (Backups $Hist)[0].M
    Check 'backup of a build deployed from a dirty tree records dirty = true' ($r.Code -eq 0 -and $r2.Code -eq 0 -and $bd.version -eq '1.0.3-dirty' -and $bd.dirty -eq $true -and $bd.shippedFilesDirty -eq $true) ($bd | ConvertTo-Json)

    # hand-copied install: provenance unknown
    $D2 = Join-Path $Sandbox 'AddOns2\GearMeter'; $H2 = Join-Path $Sandbox 'history2'
    New-Item -ItemType Directory -Path $D2 -Force | Out-Null
    Copy-Item "$Repo\GearMeter.*" $D2
    $null = Set-Build '1.0.5' -Commit
    $r = Run 'deploy.ps1' $D2 $H2
    $bu = (Backups $H2)[0].M
    Check 'backup of a build not installed by deploy.ps1 records commit = null' ($r.Code -eq 0 -and $null -eq $bu.commit -and $bu.provenance -match 'unknown') ($bu | ConvertTo-Json)

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'rollback with no history fails cleanly'
    $H3 = Join-Path $Sandbox 'history-empty'
    $snap = Snapshot @($Dest, $H3)
    $r = Run 'rollback.ps1' $Dest $H3
    Check 'rollback with no history exits 1' ($r.Code -eq 1) $r.Out
    Check 'rollback with no history says there is nothing to roll back to' ($r.Out -match 'nothing to roll back to') $r.Out
    Check 'rollback with no history wrote nothing' ((Snapshot @($Dest, $H3)) -eq $snap)
    New-Item -ItemType Directory -Path $H3 | Out-Null
    $r = Run 'rollback.ps1' $Dest $H3
    Check 'rollback with an empty history dir exits 1' ($r.Code -eq 1) $r.Out

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'retention: newest 10 backups kept'
    $D4 = Join-Path $Sandbox 'AddOns4\GearMeter'; $H4 = Join-Path $Sandbox 'history4'
    New-Item -ItemType Directory -Path (Join-Path $H4 'not-a-backup') -Force | Out-Null
    $allOk = $true
    foreach ($i in 1..13) {
        $null = Set-Build "2.0.$i"
        $r = Run 'deploy.ps1' $D4 $H4
        if ($r.Code -ne 0) { $allOk = $false; Write-Host $r.Out }
    }
    Check '13 deploys all exit 0' $allOk
    $b = @(Backups $H4)
    $vers = @($b | ForEach-Object { $_.M.version } | Sort-Object { [int]($_ -replace '^2\.0\.', '') })
    $want = @(3..12 | ForEach-Object { "2.0.$_" })
    Check 'exactly 10 backups remain' ($b.Count -eq 10) "count=$($b.Count)"
    Check 'the 10 newest remain (2.0.3 .. 2.0.12), the 2 oldest were pruned' (($vers -join ',') -eq ($want -join ',')) ($vers -join ',')
    Check 'pruning left a non-backup folder alone' (Test-Path (Join-Path $H4 'not-a-backup'))
    Check 'install is still 2.0.13 after pruning' ((Get-Content "$D4\GearMeter.toc" -Raw) -match 'Version: 2\.0\.13')

    # ---------------------------------------------------------------------
    Write-Host ''
    Write-Host 'guards'
    $bad = Join-Path $Sandbox 'AddOns\NotGearMeter'
    $r = Run 'rollback.ps1' $bad $Hist;  Check 'rollback refuses a destination not named GearMeter' ($r.Code -eq 1 -and -not (Test-Path $bad)) $r.Out
    $r = Run 'deploy.ps1' $bad $Hist;    Check 'deploy refuses a destination not named GearMeter' ($r.Code -eq 1 -and -not (Test-Path $bad)) $r.Out
    $ws = Join-Path $Sandbox '.wowsync\GearMeter'
    $r = Run 'rollback.ps1' $ws $Hist;   Check 'rollback refuses a .wowsync destination' ($r.Code -eq 1 -and -not (Test-Path $ws)) $r.Out
    $r = Run 'deploy.ps1' $Dest (Join-Path $Sandbox 'AddOns\hist'); Check 'deploy refuses a history dir inside AddOns' ($r.Code -eq 1) $r.Out
    $r = Run 'rollback.ps1' $Dest (Join-Path $Sandbox 'AddOns\hist'); Check 'rollback refuses a history dir inside AddOns' ($r.Code -eq 1) $r.Out
    $r = Run 'deploy.ps1' $Dest (Join-Path $Repo 'hist'); Check 'deploy refuses a history dir inside the repo' ($r.Code -eq 1) $r.Out
    $r = Run 'deploy.ps1' $Dest (Join-Path $Sandbox 'wow-forever-sync\hist'); Check 'deploy refuses a wowsync history dir' ($r.Code -eq 1) $r.Out

    # ---------------------------------------------------------------------
    # Child suites: every tools/deploy_tests/*.ps1 runs in its own process and
    # sandbox, and ends with one "<pass>/<total> <name> checks passed." line.
    # Its counts are added to ours. No count line, or 0 checks, = one failure.
    $childDir = Join-Path $PSScriptRoot 'deploy_tests'
    $children = @()
    if (Test-Path -LiteralPath $childDir -PathType Container) {
        $children = @(Get-ChildItem -LiteralPath $childDir -Filter '*.ps1' -File | Sort-Object Name)
    }
    foreach ($c in $children) {
        Write-Host ''
        Write-Host "deploy_tests\$($c.Name)"
        $out = & powershell -NoProfile -ExecutionPolicy Bypass -File $c.FullName 2>&1 | Out-String
        $code = $LASTEXITCODE
        foreach ($line in ($out -split "`r?`n")) { if ($line -ne '') { Write-Host "  | $line" } }
        $m = [regex]::Matches($out, '(?m)^\s*(\d+)/(\d+) .*checks passed\.\s*$')
        if ($m.Count -eq 0) {
            Check "deploy_tests\$($c.Name) printed a count line" $false "exit code $code"
            continue
        }
        $cp = [int]$m[$m.Count - 1].Groups[1].Value
        $ct = [int]$m[$m.Count - 1].Groups[2].Value
        if ($ct -eq 0) { Check "deploy_tests\$($c.Name) ran at least one check" $false; continue }
        $Script:Pass += $cp
        $Script:Fail += ($ct - $cp)
        if ($cp -eq $ct -and $code -ne 0) { Check "deploy_tests\$($c.Name) exits 0 when all its checks pass" $false "exit code $code" }
    }
}
finally {
    # --- untouchable state, fingerprinted after ---------------------------
    Write-Host ''
    Check 'live AddOns folder, real deploy history and savedvars history untouched' ((Snapshot @($LiveDest, $RealHistory, $RealSvHist)) -eq $liveBefore)
    Remove-Item -LiteralPath $Sandbox -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$($Script:Pass)/$($Script:Pass + $Script:Fail) deploy/rollback checks passed."
if ($Script:Fail -eq 0) { Write-Host 'All clear.'; exit 0 } else { exit 1 }
