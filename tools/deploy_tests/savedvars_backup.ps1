# Tests tools/SavedVarsBackup.ps1 in a throwaway %TEMP% sandbox.
# Never touches the real WTF folder; fingerprints the real savedvars-history before/after.
# Ends with one line "<pass>/<total> savedvars-backup checks passed." ; exit 0 if all pass.
$ErrorActionPreference = 'Continue'
. (Join-Path $PSScriptRoot '..\SavedVarsBackup.ps1')

$Script:Pass = 0
$Script:Fail = 0
function Check([string]$Name, [bool]$Ok, [string]$Detail = '') {
    if ($Ok) { $Script:Pass++; Write-Host "  PASS  $Name" }
    else     { $Script:Fail++; Write-Host "  FAIL  $Name"; if ($Detail) { Write-Host "        $Detail" } }
}
function Sha([string]$p) { (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() }
function Snapshot([string]$Dir) {
    if (-not (Test-Path -LiteralPath $Dir)) { return "ABSENT $Dir" }
    $lines = Get-ChildItem -LiteralPath $Dir -Recurse -Force -File | Sort-Object FullName | ForEach-Object { "F $($_.FullName) $(Sha $_.FullName)" }
    return "DIR $Dir`n" + ($lines -join "`n")
}
function Put([string]$Path, [string]$Text) {
    $d = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Path $d -Force) }
    [IO.File]::WriteAllText($Path, $Text)
}

$RealSvHist = Join-Path $env:LOCALAPPDATA 'UpgradeScout\savedvars-history'
$before = Snapshot $RealSvHist
$Sandbox = Join-Path ([IO.Path]::GetTempPath()) ('upgradescout-svtest-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

try {
    $Game = Join-Path $Sandbox 'game'
    $Dest = Join-Path $Game 'Interface\AddOns\UpgradeScout'
    $Wtf  = Join-Path $Game 'WTF'
    [void](New-Item -ItemType Directory -Path $Dest -Force)

    # ---- Get-WtfDir (pure) ----
    $real = 'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\UpgradeScout'
    Check 'Get-WtfDir real default path' ((Get-WtfDir $real) -eq 'C:\Program Files (x86)\World of Warcraft\_forever_\WTF') (Get-WtfDir $real)
    Check 'Get-WtfDir real path with trailing backslash' ((Get-WtfDir ($real + '\')) -eq 'C:\Program Files (x86)\World of Warcraft\_forever_\WTF')
    Check 'Get-WtfDir sandbox tree' ((Get-WtfDir $Dest) -eq $Wtf)
    Check 'Get-WtfDir case-insensitive folder names' ((Get-WtfDir 'D:\Game\interface\addons\UpgradeScout') -eq 'D:\Game\WTF')
    Check 'Get-WtfDir no Interface parent -> null' ($null -eq (Get-WtfDir 'X:\AddOns\UpgradeScout'))
    Check 'Get-WtfDir parent not AddOns -> null' ($null -eq (Get-WtfDir 'X:\Interface\Other\UpgradeScout'))
    Check 'Get-WtfDir empty -> null' ($null -eq (Get-WtfDir ''))

    # ---- Get-SavedVarsFiles ----
    Check 'Get-SavedVarsFiles missing WtfDir -> empty' (@(Get-SavedVarsFiles (Join-Path $Sandbox 'nope')).Count -eq 0)
    Check 'Get-SavedVarsFiles empty string -> empty' (@(Get-SavedVarsFiles '').Count -eq 0)
    [void](New-Item -ItemType Directory -Path $Wtf -Force)
    Check 'Get-SavedVarsFiles empty WtfDir -> empty' (@(Get-SavedVarsFiles $Wtf).Count -eq 0)

    $acctA = Join-Path $Wtf 'Account\ALTONYP'
    $acctB = Join-Path $Wtf 'Account\SECOND'
    $svA   = Join-Path $acctA 'SavedVariables'
    $charA = Join-Path $acctA 'Realm1\Charone\SavedVariables'
    $svB   = Join-Path $acctB 'SavedVariables'
    $charB = Join-Path $acctB 'Realm2\Chartwo\SavedVariables'
    $wanted = @(
        (Join-Path $svA 'UpgradeScout.lua'), (Join-Path $svA 'UpgradeScout.lua.bak'),
        (Join-Path $charA 'UpgradeScout.lua'), (Join-Path $charA 'UpgradeScout.lua.bak'),
        (Join-Path $svB 'UpgradeScout.lua'),
        (Join-Path $charB 'UpgradeScout.lua')
    )
    foreach ($w in $wanted) { Put $w ("data of " + $w) }
    # noise that must be ignored
    $noise = @(
        (Join-Path $svA 'OtherAddon.lua'), (Join-Path $svA 'UpgradeScoutExtra.lua'),
        (Join-Path $charA 'OtherAddon.lua.bak'),
        (Join-Path $acctA 'UpgradeScout.lua'),                       # wrong folder (no SavedVariables)
        (Join-Path $acctA 'Realm1\SavedVariables\UpgradeScout.lua'), # one level too shallow
        (Join-Path $acctA 'Realm1\Charone\Deep\SavedVariables\UpgradeScout.lua'), # too deep
        (Join-Path $acctA 'Realm1\Charone\Other\UpgradeScout.lua'),
        (Join-Path $Wtf 'SavedVariables\UpgradeScout.lua'),
        (Join-Path $Wtf 'Account\SavedVariables\UpgradeScout.lua')    # "SavedVariables" used as account name
    )
    foreach ($n in $noise) { Put $n 'noise' }

    $found = @(Get-SavedVarsFiles $Wtf)
    $expected = @($wanted | Sort-Object)
    Check 'Get-SavedVarsFiles finds exactly the 6 wanted files' ($found.Count -eq 6 -and (($found -join '|') -eq ($expected -join '|'))) ($found -join "`n")
    Check 'Get-SavedVarsFiles finds account .lua and .lua.bak' ($found -contains (Join-Path $svA 'UpgradeScout.lua') -and $found -contains (Join-Path $svA 'UpgradeScout.lua.bak'))
    Check 'Get-SavedVarsFiles finds per-character files' ($found -contains (Join-Path $charA 'UpgradeScout.lua') -and $found -contains (Join-Path $charB 'UpgradeScout.lua'))
    Check 'Get-SavedVarsFiles covers two accounts' (@($found | Where-Object { $_ -like "$acctB*" }).Count -eq 2 -and @($found | Where-Object { $_ -like "$acctA*" }).Count -eq 4)
    Check 'Get-SavedVarsFiles result is sorted' (($found -join '|') -eq (($found | Sort-Object) -join '|'))
    Check 'Get-SavedVarsFiles ignores other addons and wrong folders' (@($found | Where-Object { $_ -match 'OtherAddon|UpgradeScoutExtra|Deep|Other\\|Realm1\\SavedVariables' }).Count -eq 0)
    $otherFound = @(Get-SavedVarsFiles $Wtf 'OtherAddon')
    Check 'Get-SavedVarsFiles honours AddonName' ($otherFound.Count -eq 2)

    # ---- Backup-SavedVars ----
    $Root = Join-Path $Sandbox 'history'
    $srcHashBefore = @{}
    foreach ($w in $wanted) { $srcHashBefore[$w] = Sha $w }

    $r = Backup-SavedVars $Wtf $Root 'deploy'
    Check 'Backup returns a Path under BackupRoot' ($r.Path -and (Test-Path -LiteralPath $r.Path -PathType Container) -and ((Split-Path -Parent $r.Path) -eq $Root)) "$($r.Path)"
    Check 'Backup folder name pattern' ((Split-Path -Leaf $r.Path) -match '^\d{8}-\d{6}(-\d+)?_deploy$') (Split-Path -Leaf $r.Path)
    Check 'Backup result has WtfDir and Message' ($r.WtfDir -eq $Wtf -and -not [string]::IsNullOrEmpty($r.Message))
    Check 'Backup Files count' (@($r.Files).Count -eq 6)
    $relExpected = @($wanted | ForEach-Object { $_.Substring($Wtf.Length + 1) } | Sort-Object)
    Check 'Backup Files lists relative paths' ((@($r.Files | Sort-Object) -join '|') -eq ($relExpected -join '|')) (@($r.Files) -join "`n")
    Check 'Backup Files include Account\ALTONYP\SavedVariables\UpgradeScout.lua' (@($r.Files) -contains 'Account\ALTONYP\SavedVariables\UpgradeScout.lua')

    $allCopied = $true; $allSame = $true
    foreach ($w in $wanted) {
        $rel = $w.Substring($Wtf.Length + 1)
        $c = Join-Path $r.Path $rel
        if (-not (Test-Path -LiteralPath $c -PathType Leaf)) { $allCopied = $false; continue }
        if ((Sha $c) -ne $srcHashBefore[$w]) { $allSame = $false }
    }
    Check 'Backup copied each file to its mirrored relative path' $allCopied
    Check 'Backup copies sha256 equal their sources' $allSame
    Check 'Backup did not copy noise' (-not (Test-Path -LiteralPath (Join-Path $r.Path 'Account\ALTONYP\SavedVariables\OtherAddon.lua')))

    $mfPath = Join-Path $r.Path 'manifest.json'
    Check 'manifest.json exists' (Test-Path -LiteralPath $mfPath -PathType Leaf)
    $bytes = [IO.File]::ReadAllBytes($mfPath)
    Check 'manifest.json has no BOM' (-not ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF))
    $mf = [IO.File]::ReadAllText($mfPath) | ConvertFrom-Json
    Check 'manifest has timestamp' (-not [string]::IsNullOrEmpty([string]$mf.timestamp))
    Check 'manifest reason' ($mf.reason -eq 'deploy')
    Check 'manifest wtfDir' ($mf.wtfDir -eq $Wtf)
    $mfKeys = @($mf.files.PSObject.Properties.Name | Sort-Object)
    Check 'manifest files keys are the relative paths' (($mfKeys -join '|') -eq ($relExpected -join '|')) ($mfKeys -join "`n")
    $hashOk = $true
    foreach ($w in $wanted) {
        $rel = $w.Substring($Wtf.Length + 1)
        if ($mf.files.$rel -ne $srcHashBefore[$w]) { $hashOk = $false }
    }
    Check 'manifest hashes are lowercase sha256 of sources' $hashOk

    $srcUnchanged = $true
    foreach ($w in $wanted) { if ((Sha $w) -ne $srcHashBefore[$w]) { $srcUnchanged = $false } }
    Check 'source files unchanged after backup' $srcUnchanged

    # reason sanitising
    $r2 = Backup-SavedVars $Wtf $Root 'post merge/x'
    Check 'reason sanitised to safe characters' ((Split-Path -Leaf $r2.Path) -match '^\d{8}-\d{6}(-\d+)?_post-merge-x$') (Split-Path -Leaf $r2.Path)
    Check 'manifest keeps the original reason' ((([IO.File]::ReadAllText((Join-Path $r2.Path 'manifest.json'))) | ConvertFrom-Json).reason -eq 'post merge/x')
    Check 'two backups in the same run get distinct folders' ($r.Path -ne $r2.Path)

    $r3 = Backup-SavedVars $Wtf $Root 'deploy'
    $r4 = Backup-SavedVars $Wtf $Root 'deploy'
    Check 'rapid same-reason backups get distinct folders' ($r3.Path -ne $r4.Path -and $r3.Path -ne $r.Path)
    Check 'all backup folders still match the name pattern' (@(Get-ChildItem -LiteralPath $Root -Directory | Where-Object { $_.Name -notmatch '^\d{8}-\d{6}(-\d+)?_[A-Za-z0-9._-]+$' }).Count -eq 0)

    # ---- Get-SavedVarsBackups ----
    $list = @(Get-SavedVarsBackups $Root)
    Check 'Get-SavedVarsBackups lists all 4' ($list.Count -eq 4)
    Check 'Get-SavedVarsBackups newest first' ($list[0].Path -eq $r4.Path -and $list[1].Path -eq $r3.Path -and $list[2].Path -eq $r2.Path -and $list[3].Path -eq $r.Path) (($list | ForEach-Object Name) -join ', ')
    Check 'Get-SavedVarsBackups items have Name/Path/Manifest' ($list[0].Name -and $list[0].Path -and $list[0].Manifest.reason)
    Check 'Get-SavedVarsBackups missing root -> empty' (@(Get-SavedVarsBackups (Join-Path $Sandbox 'absent-root')).Count -eq 0)
    Check 'Get-SavedVarsBackups empty string -> empty' (@(Get-SavedVarsBackups '').Count -eq 0)

    # ---- no WTF / no files ----
    $RootNone = Join-Path $Sandbox 'history-none'
    $n1 = Backup-SavedVars (Join-Path $Sandbox 'no-wtf') $RootNone
    Check 'no WTF folder -> Path null, Files empty' ($null -eq $n1.Path -and @($n1.Files).Count -eq 0 -and -not [string]::IsNullOrEmpty($n1.Message))
    Check 'no WTF folder -> BackupRoot not created' (-not (Test-Path -LiteralPath $RootNone))
    $EmptyWtf = Join-Path $Sandbox 'emptywtf'
    [void](New-Item -ItemType Directory -Path (Join-Path $EmptyWtf 'Account\A\SavedVariables') -Force)
    Put (Join-Path $EmptyWtf 'Account\A\SavedVariables\OtherAddon.lua') 'x'
    $n2 = Backup-SavedVars $EmptyWtf $RootNone
    Check 'no matching files -> Path null, Files empty' ($null -eq $n2.Path -and @($n2.Files).Count -eq 0 -and -not [string]::IsNullOrEmpty($n2.Message))
    Check 'no matching files -> BackupRoot not created' (-not (Test-Path -LiteralPath $RootNone))

    # ---- throws ----
    $inside = Join-Path $Wtf 'backups'
    $threw = $false; try { [void](Backup-SavedVars $Wtf $inside) } catch { $threw = $true }
    Check 'BackupRoot inside WtfDir throws' $threw
    Check 'BackupRoot inside WtfDir creates nothing' (-not (Test-Path -LiteralPath $inside))
    $threw = $false; try { [void](Backup-SavedVars $Wtf $Wtf) } catch { $threw = $true }
    Check 'BackupRoot equal to WtfDir throws' $threw
    $threw = $false; try { [void](Backup-SavedVars $Wtf ($Wtf.ToUpper() + '\Account\x')) } catch { $threw = $true }
    Check 'BackupRoot inside WtfDir throws (case-insensitive)' $threw
    $threw = $false; try { [void](Backup-SavedVars $Wtf '') } catch { $threw = $true }
    Check 'empty BackupRoot throws' $threw
    $threw = $false; try { [void](Backup-SavedVars $Wtf (Join-Path $Sandbox 'history-sibling')) } catch { $threw = $true }
    Check 'sibling BackupRoot does not throw' (-not $threw)
    $siblingWtf = $Wtf + '-extra'
    $threw = $false; try { [void](Backup-SavedVars $Wtf (Join-Path $Sandbox 'game\WTF-backups')) } catch { $threw = $true }
    Check 'BackupRoot with WTF as name prefix is not "inside"' (-not $threw)
    Check 'source files unchanged after all backups' ((@($wanted | Where-Object { (Sha $_) -ne $srcHashBefore[$_] })).Count -eq 0)

    # ---- retention ----
    Check 'default SavedVarsKeep is 20' ($Script:SavedVarsKeep -eq 20)
    $RootRet = Join-Path $Sandbox 'history-ret'
    [void](New-Item -ItemType Directory -Path (Join-Path $RootRet 'keep-me-not-a-backup') -Force)
    Put (Join-Path $RootRet 'keep-me-not-a-backup\note.txt') 'precious'
    $made = @()
    for ($i = 1; $i -le 23; $i++) { $made += (Backup-SavedVars $Wtf $RootRet 'deploy').Path }
    $remaining = @(Get-SavedVarsBackups $RootRet)
    Check 'after 23 backups exactly 20 remain' ($remaining.Count -eq 20) "$($remaining.Count)"
    $newest20 = @($made | Select-Object -Last 20)
    $gone3 = @($made | Select-Object -First 3)
    Check 'the 20 newest are kept' (@($newest20 | Where-Object { -not (Test-Path -LiteralPath $_) }).Count -eq 0)
    Check 'the 3 oldest are pruned' (@($gone3 | Where-Object { Test-Path -LiteralPath $_ }).Count -eq 0)
    Check 'Get-SavedVarsBackups returns the newest first after pruning' ($remaining[0].Path -eq $made[22] -and $remaining[19].Path -eq $made[3]) (($remaining | ForEach-Object Name) -join ', ')
    Check 'non-backup folder in BackupRoot survives pruning' (Test-Path -LiteralPath (Join-Path $RootRet 'keep-me-not-a-backup\note.txt'))
}
finally {
    if (Test-Path -LiteralPath $Sandbox) { Remove-Item -LiteralPath $Sandbox -Recurse -Force -ErrorAction SilentlyContinue }
}

Check 'sandbox deleted' (-not (Test-Path -LiteralPath $Sandbox))
$after = Snapshot $RealSvHist
Check 'real savedvars-history unchanged' ($before -eq $after)

$total = $Script:Pass + $Script:Fail
Write-Host "$($Script:Pass)/$total savedvars-backup checks passed."
if ($Script:Fail -eq 0) { exit 0 } else { exit 1 }
