<#
.SYNOPSIS
  Tests the UpgradeScout -> GearMeter rename handling of tools/deploy.ps1 and
  tools/rollback.ps1 in a throwaway sandbox.

.DESCRIPTION
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/deploy_tests/rename_migration.ps1

  A fake git repo (branch main) holds copies of the tools scripts and a fake
  GearMeter build; a fake game tree holds AddOns\UpgradeScout (a pre-rename
  install) and WTF SavedVariables for two accounts and two characters. Every
  call passes -Destination and -HistoryDir inside the sandbox. The real AddOns
  folders and state folders (both names) are only fingerprinted before and
  after. The sandbox is deleted at the end.

  Covers: fresh install; dry run writes nothing; migration copies account and
  per-character files (.lua and .lua.bak) and keeps the originals; an existing
  GearMeter.lua is never overwritten; the old addon folder is moved into the
  deploy history (not deleted); a second run is a no-op; rollback across the
  rename restores AddOns\UpgradeScout and removes AddOns\GearMeter; rolling
  forward again does the reverse.

  Last line: "<pass>/<total> rename-migration checks passed."; exit 0 if all passed.
#>
$ErrorActionPreference = 'Continue'

$ToolsDir = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$Real = @(
    'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\GearMeter',
    'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\UpgradeScout',
    (Join-Path $env:LOCALAPPDATA 'GearMeter'),
    (Join-Path $env:LOCALAPPDATA 'UpgradeScout')
)

$Sandbox = Join-Path ([IO.Path]::GetTempPath()) ('gearmeter-renametest-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$Repo    = Join-Path $Sandbox 'repo'
$AddOns  = Join-Path $Sandbox 'game\Interface\AddOns'
$Dest    = Join-Path $AddOns 'GearMeter'
$Old     = Join-Path $AddOns 'UpgradeScout'
$Wtf     = Join-Path $Sandbox 'game\WTF'
$Hist    = Join-Path $Sandbox 'state\deploy-history'
$SvHist  = Join-Path $Sandbox 'state\savedvars-history'
$AcctA   = Join-Path $Wtf 'Account\AAA\SavedVariables'
$AcctB   = Join-Path $Wtf 'Account\BBB\SavedVariables'
$CharA   = Join-Path $Wtf 'Account\AAA\Realm\Alice\SavedVariables'
$CharB   = Join-Path $Wtf 'Account\BBB\Realm\Bob\SavedVariables'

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
    if (-not [IO.Path]::GetFullPath($p).StartsWith($Sandbox, [StringComparison]::OrdinalIgnoreCase)) {
        throw "refusing to run: '$p' is outside the sandbox '$Sandbox'"
    }
}
function Run([string]$Tool, [string[]]$Extra = @()) {
    Assert-InSandbox $Dest; Assert-InSandbox $Hist
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Repo "tools\$Tool") -Destination $Dest -HistoryDir $Hist @Extra 2>&1 | Out-String
    [pscustomobject]@{ Code = $LASTEXITCODE; Out = $out }
}
function Invoke-RepoGit([string[]]$GitArgs) { & git -C $Repo -c user.name=test -c user.email=test@example.invalid -c core.autocrlf=false @GitArgs 2>&1 | Out-Null }
function Write-File([string]$p, [string]$Text) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $p) | Out-Null
    [IO.File]::WriteAllText($p, $Text)
}
function Backups {
    if (-not (Test-Path $Hist)) { return @() }
    @(Get-ChildItem -LiteralPath $Hist -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'manifest.json') } | ForEach-Object {
        [pscustomobject]@{ Name = $_.Name; Path = $_.FullName; M = (Get-Content (Join-Path $_.FullName 'manifest.json') -Raw | ConvertFrom-Json) }
    } | Sort-Object { $_.M.timestamp } -Descending)
}
function MatchCount([string]$s) { ([regex]::Matches($s, '-> MATCH')).Count }

$realBefore = Snapshot $Real

# --- sandbox: repo with a GearMeter build ---------------------------------
New-Item -ItemType Directory -Path (Join-Path $Repo 'tools') -Force | Out-Null
foreach ($t in 'deploy.ps1', 'rollback.ps1', 'DeployHistory.ps1', 'ValidationLock.ps1', 'SavedVarsBackup.ps1') {
    Copy-Item -LiteralPath (Join-Path $ToolsDir $t) -Destination (Join-Path $Repo "tools\$t")
}
Write-File (Join-Path $Repo 'GearMeter.toc') "## Interface: 16001`r`n## Title: GearMeter`r`n## Version: 0.29.0`r`n## SavedVariables: GearMeterDB, UpgradeScoutDB`r`nGearMeter.lua`r`n"
Write-File (Join-Path $Repo 'GearMeter.lua') "-- fake GearMeter build`r`n"
New-Item -ItemType Directory -Force -Path (Join-Path $Repo 'Media') | Out-Null
[IO.File]::WriteAllBytes((Join-Path $Repo 'Media\GearMeter-icon.tga'), [byte[]](0..63))
Invoke-RepoGit @('init', '-q'); Invoke-RepoGit @('symbolic-ref', 'HEAD', 'refs/heads/main')
Invoke-RepoGit @('add', '-A'); Invoke-RepoGit @('commit', '-q', '-m', 'base')

# --- sandbox: a pre-rename game install -----------------------------------
Write-File (Join-Path $Old 'UpgradeScout.toc') "## Interface: 16001`r`n## Title: UpgradeScout`r`n## Version: 0.28.1`r`n## SavedVariables: UpgradeScoutDB`r`nUpgradeScout.lua`r`n"
Write-File (Join-Path $Old 'UpgradeScout.lua') "-- fake UpgradeScout 0.28.1`r`n"
New-Item -ItemType Directory -Force -Path (Join-Path $Old 'Media') | Out-Null
[IO.File]::WriteAllBytes((Join-Path $Old 'Media\UpgradeScout-icon.tga'), [byte[]](64..127))
$oldHashes = @{}
foreach ($f in 'UpgradeScout.lua', 'UpgradeScout.toc', 'Media\UpgradeScout-icon.tga') { $oldHashes[$f] = Sha (Join-Path $Old $f) }

Write-File (Join-Path $AcctA 'UpgradeScout.lua')     "UpgradeScoutDB = { acct = 'A' }`r`n"
Write-File (Join-Path $AcctA 'UpgradeScout.lua.bak') "UpgradeScoutDB = { acct = 'A', bak = true }`r`n"
Write-File (Join-Path $AcctB 'UpgradeScout.lua')     "UpgradeScoutDB = { acct = 'B' }`r`n"
Write-File (Join-Path $AcctB 'GearMeter.lua')        "GearMeterDB = { already = 'here' }`r`n"   # must never be overwritten
Write-File (Join-Path $CharA 'UpgradeScout.lua')     "UpgradeScoutDB = { char = 'Alice' }`r`n"
Write-File (Join-Path $CharB 'UpgradeScout.lua')     "UpgradeScoutDB = { char = 'Bob' }`r`n"
Write-File (Join-Path $AcctA 'OtherAddon.lua')       "Other = {}`r`n"
$bExisting = Sha (Join-Path $AcctB 'GearMeter.lua')
$legacySv = @{}
foreach ($p in @((Join-Path $AcctA 'UpgradeScout.lua'), (Join-Path $AcctA 'UpgradeScout.lua.bak'), (Join-Path $AcctB 'UpgradeScout.lua'), (Join-Path $CharA 'UpgradeScout.lua'), (Join-Path $CharB 'UpgradeScout.lua'))) { $legacySv[$p] = Sha $p }

Write-Host "Sandbox: $Sandbox"
Write-Host ''

try {
    # ---------------------------------------------------------------------
    Write-Host 'dry run over a pre-rename install writes nothing and lists the migration'
    $snap = Snapshot @($AddOns, $Wtf, (Join-Path $Sandbox 'state'))
    $r = Run 'deploy.ps1' @('-DryRun')
    Check 'dry run exits 0' ($r.Code -eq 0) $r.Out
    Check 'dry run changes nothing' ((Snapshot @($AddOns, $Wtf, (Join-Path $Sandbox 'state'))) -eq $snap)
    Check 'dry run lists the 4 files it would migrate' (([regex]::Matches($r.Out, 'would migrate ')).Count -eq 4) $r.Out
    Check 'dry run reports the existing GearMeter.lua it would leave' ($r.Out -match [regex]::Escape((Join-Path $AcctB 'GearMeter.lua')) + ' exists') $r.Out
    Check 'dry run says it would move the old addon folder' ($r.Out -match 'would move .*UpgradeScout') $r.Out

    # ---------------------------------------------------------------------
    Write-Host 'a failed install leaves the old addon and the SavedVariables alone'
    $blocker = Join-Path $Dest 'GearMeter.lua'
    New-Item -ItemType Directory -Force -Path $blocker | Out-Null   # a folder where the file must go: the copy fails
    $snapWtf = Snapshot @($Wtf); $snapOld = Snapshot @($Old)
    $r = Run 'deploy.ps1'
    Check 'failed install exits 1' ($r.Code -eq 1) $r.Out
    Check '... old addon folder still in AddOns, unchanged' ((Snapshot @($Old)) -eq $snapOld)
    Check '... nothing migrated in WTF' ((Snapshot @($Wtf)) -eq $snapWtf)
    Remove-Item -LiteralPath $Dest -Recurse -Force

    # ---------------------------------------------------------------------
    Write-Host 'first deploy: migrate, move the old folder, install'
    $r = Run 'deploy.ps1'
    Check 'deploy exits 0' ($r.Code -eq 0) $r.Out
    Check 'deploy output has 3 MATCH lines' ((MatchCount $r.Out) -eq 3) $r.Out
    Check 'GearMeter installed by hash' ((Sha (Join-Path $Dest 'GearMeter.lua')) -eq (Sha (Join-Path $Repo 'GearMeter.lua')) -and (Sha (Join-Path $Dest 'GearMeter.toc')) -eq (Sha (Join-Path $Repo 'GearMeter.toc')))
    Check 'account .lua migrated (same bytes)' ((Test-Path (Join-Path $AcctA 'GearMeter.lua')) -and (Sha (Join-Path $AcctA 'GearMeter.lua')) -eq $legacySv[(Join-Path $AcctA 'UpgradeScout.lua')])
    Check 'account .lua.bak migrated (same bytes)' ((Test-Path (Join-Path $AcctA 'GearMeter.lua.bak')) -and (Sha (Join-Path $AcctA 'GearMeter.lua.bak')) -eq $legacySv[(Join-Path $AcctA 'UpgradeScout.lua.bak')])
    Check 'per-character files migrated (two characters, two accounts)' ((Sha (Join-Path $CharA 'GearMeter.lua')) -eq $legacySv[(Join-Path $CharA 'UpgradeScout.lua')] -and (Sha (Join-Path $CharB 'GearMeter.lua')) -eq $legacySv[(Join-Path $CharB 'UpgradeScout.lua')])
    Check 'existing GearMeter.lua untouched' ((Sha (Join-Path $AcctB 'GearMeter.lua')) -eq $bExisting)
    Check 'existing GearMeter.lua reported as left as is' ($r.Out -match [regex]::Escape((Join-Path $AcctB 'GearMeter.lua')) + ' exists; left as is') $r.Out
    Check 'each migrated path is reported' (([regex]::Matches($r.Out, 'saved variables: migrated ')).Count -eq 4) $r.Out
    $origsOk = $true
    foreach ($p in $legacySv.Keys) { if (-not (Test-Path $p) -or (Sha $p) -ne $legacySv[$p]) { $origsOk = $false } }
    Check 'UpgradeScout originals left in place, unchanged' $origsOk
    Check 'other addons'' SavedVariables untouched and not copied' ((Test-Path (Join-Path $AcctA 'OtherAddon.lua')) -and -not (Test-Path (Join-Path $AcctA 'GearMeterOtherAddon.lua')))
    $svb = @(Get-ChildItem -LiteralPath $SvHist -Recurse -File -Filter 'UpgradeScout.lua' -ErrorAction SilentlyContinue)
    Check 'UpgradeScout SavedVariables were backed up before migrating' ($svb.Count -ge 3) "found $($svb.Count)"
    Check 'old addon folder is gone from AddOns' (-not (Test-Path $Old))
    $b = @(Backups)
    $lb = @($b | Where-Object { $_.M.addon -eq 'UpgradeScout' })
    Check 'old addon folder is in the deploy history as an UpgradeScout backup' ($lb.Count -eq 1 -and $lb[0].M.version -eq '0.28.1') (($b | ForEach-Object { "$($_.Name) $($_.M.addon)" }) -join '; ')
    $movedOk = $lb.Count -eq 1
    if ($movedOk) { foreach ($f in $oldHashes.Keys) { $p = Join-Path $lb[0].Path $f; if (-not (Test-Path $p) -or (Sha $p) -ne $oldHashes[$f]) { $movedOk = $false } } }
    Check '... with every old file byte-identical (hashes in the manifest too)' ($movedOk -and $lb[0].M.files.'UpgradeScout.lua' -eq $oldHashes['UpgradeScout.lua'])
    Check 'output says to restart the game, not /reload' ($r.Out -match 'quit WoW Forever completely') $r.Out

    # ---------------------------------------------------------------------
    Write-Host 'second deploy is a no-op for the migration'
    $wtfSnap = Snapshot @($Wtf)
    $histBefore = @(Backups).Count
    $r = Run 'deploy.ps1'
    Check 'second deploy exits 0' ($r.Code -eq 0) $r.Out
    Check 'second deploy migrates nothing' (-not ($r.Out -match 'saved variables: migrated ')) $r.Out
    Check 'second deploy leaves WTF unchanged' ((Snapshot @($Wtf)) -eq $wtfSnap)
    Check 'second deploy moves no folder and makes no addon backup' (-not ($r.Out -match 'old addon folder') -and @(Backups).Count -eq $histBefore) $r.Out
    Check 'second deploy says /reload' ($r.Out -match 'type /reload') $r.Out

    # ---------------------------------------------------------------------
    Write-Host 'rollback across the rename'
    $r = Run 'rollback.ps1' @('-To', $lb[0].Name, '-DryRun')
    Check 'rollback dry run exits 0' ($r.Code -eq 0) $r.Out
    Check 'rollback dry run keeps GearMeter installed' ((Test-Path $Dest) -and -not (Test-Path $Old)) $r.Out
    Check 'rollback dry run says it would remove GearMeter' ($r.Out -match 'would back up and remove .*GearMeter') $r.Out
    $gmHash = Sha (Join-Path $Dest 'GearMeter.lua')
    $r = Run 'rollback.ps1' @('-To', $lb[0].Name)
    Check 'rollback exits 0' ($r.Code -eq 0) $r.Out
    Check 'rollback reports 3 MATCH lines' ((MatchCount $r.Out) -eq 3) $r.Out
    $restoredOk = Test-Path $Old
    if ($restoredOk) { foreach ($f in $oldHashes.Keys) { $p = Join-Path $Old $f; if (-not (Test-Path $p) -or (Sha $p) -ne $oldHashes[$f]) { $restoredOk = $false } } }
    Check 'AddOns\UpgradeScout restored byte-identical' $restoredOk
    Check 'AddOns\GearMeter removed' (-not (Test-Path $Dest))
    $gb = @(Backups | Where-Object { $_.M.addon -eq 'GearMeter' -and $_.M.reason -eq 'rollback' })
    Check 'the removed GearMeter install was backed up first' ($gb.Count -ge 1 -and $gb[0].M.files.'GearMeter.lua' -eq $gmHash) (($gb | ConvertTo-Json -Depth 4))
    Check 'rollback left the SavedVariables alone' ((Snapshot @($Wtf)) -eq $wtfSnap)
    $r = Run 'rollback.ps1' @('-List')
    Check '-List marks the UpgradeScout backup as installed' ($r.Out -match "(?m)$([regex]::Escape($lb[0].Name))\s+UpgradeScout .*= installed") $r.Out

    # ---------------------------------------------------------------------
    Write-Host 'roll forward again (default rollback = newest differing backup)'
    $r = Run 'rollback.ps1'
    Check 'roll forward exits 0' ($r.Code -eq 0) $r.Out
    Check 'GearMeter is back and UpgradeScout gone' ((Test-Path $Dest) -and (Sha (Join-Path $Dest 'GearMeter.lua')) -eq $gmHash -and -not (Test-Path $Old)) $r.Out

    # ---------------------------------------------------------------------
    Write-Host 'odd leftovers: an old folder without addon files, a small existing GearMeter.lua'
    Write-File (Join-Path $Old 'notes.txt') 'not an addon'
    Write-File (Join-Path $CharB 'UpgradeScout.lua.bak') ("UpgradeScoutDB = { char = 'Bob', pad = '" + ('x' * 400) + "' }`r`n")
    Write-File (Join-Path $CharB 'GearMeter.lua.bak') "GearMeterDB = {}`r`n"
    $histBefore = @(Backups).Count
    $r = Run 'deploy.ps1'
    Check 'deploy with leftovers exits 0' ($r.Code -eq 0) $r.Out
    Check 'old folder without addon files is left in place, not backed up' ((Test-Path (Join-Path $Old 'notes.txt')) -and @(Backups).Count -eq $histBefore -and $r.Out -match 'holds no UpgradeScout addon files') $r.Out
    Check 'small existing GearMeter file is kept but warned about' ((Get-Content (Join-Path $CharB 'GearMeter.lua.bak') -Raw) -match 'GearMeterDB = \{\}' -and $r.Out -match 'WARNING: .*GearMeter\.lua\.bak .*much smaller') $r.Out
    Remove-Item -LiteralPath $Old -Recurse -Force
    # a GearMeter folder holding no addon files is not an install rollback made: it must not delete it
    foreach ($f in 'GearMeter.lua', 'GearMeter.toc', 'Media\GearMeter-icon.tga') { Remove-Item -LiteralPath (Join-Path $Dest $f) -Force }
    Write-File (Join-Path $Dest 'notes.txt') 'not an addon'
    $r = Run 'rollback.ps1' @('-To', $lb[0].Name)
    Check 'rollback refuses to delete an addon folder with no addon files' ($r.Code -eq 1 -and (Test-Path (Join-Path $Dest 'notes.txt')) -and -not (Test-Path (Join-Path $Old 'UpgradeScout.lua'))) $r.Out

    # ---------------------------------------------------------------------
    Write-Host 'fresh install (no old addon, no SavedVariables)'
    $fresh = Join-Path $Sandbox 'fresh\Interface\AddOns\GearMeter'
    $freshHist = Join-Path $Sandbox 'fresh-state\deploy-history'
    Assert-InSandbox $fresh; Assert-InSandbox $freshHist
    $out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Repo 'tools\deploy.ps1') -Destination $fresh -HistoryDir $freshHist 2>&1 | Out-String
    Check 'fresh deploy exits 0' ($LASTEXITCODE -eq 0) $out
    Check 'fresh deploy installs 3 files by hash' ((MatchCount $out) -eq 3) $out
    Check 'fresh deploy has nothing to migrate or move' (-not ($out -match 'migrated |old addon folder')) $out
    Check 'fresh deploy says /reload' ($out -match 'type /reload') $out
}
finally {
    Write-Host ''
    Check 'real AddOns and state folders (both names) untouched' ((Snapshot $Real) -eq $realBefore)
    Remove-Item -LiteralPath $Sandbox -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ''
Write-Host "$($Script:Pass)/$($Script:Pass + $Script:Fail) rename-migration checks passed."
if ($Script:Fail -eq 0) { exit 0 } else { exit 1 }
