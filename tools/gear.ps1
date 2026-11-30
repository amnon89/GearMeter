# gear: manual controls for the GearMeter poller on the PC. `gear` alone lists the commands.
# Installed as C:\agent\bin\gear.cmd, which calls this file in the repo checkout.
# Normal operation needs none of this: the GearMeterPoller startup task starts the poller at boot,
# run-poller.ps1 restarts it 60s after any exit, and pause/stop-all also work from the phone via the
# `pause` / `stop-all` labels on the control issue (poller.json control_issue).
param([Parameter(Position = 0)][string]$Cmd = 'help', [Parameter(ValueFromRemainingArguments = $true)][string[]]$Rest)
$ErrorActionPreference = 'Stop'

# All paths come from here: the repo is this script's parent, the rest from tools/agent/poller.json.
$Repo  = Split-Path $PSScriptRoot -Parent
$Cfg   = Get-Content "$Repo\tools\agent\poller.json" -Raw -Encoding utf8 | ConvertFrom-Json
$State = Split-Path $Cfg.state_path -Parent
$Bin   = Join-Path (Split-Path $State -Parent) 'bin'
$Log   = "$State\poller.log"
$Task  = 'GearMeterPoller'

$Commands = [ordered]@{
    'status'  = 'poller/task state, pause, quota, cards in flight, last N events (default 5): gear status 20'
    'log'     = 'last 40 lines of the poller log; -f follows, -err shows stderr'
    'pause'   = 'stop claiming new cards (running cards finish); same as the pause label'
    'resume'  = 'undo pause'
    'restart' = 'stop the poller if running, then start it (use after merging poller changes)'
    'stop'    = 'stop the poller and its restart wrapper until restart or reboot (card workers keep running)'
    'sync'    = 'install launcher files to C:\agent\bin\launcher, SHA-256 verified (after launcher changes)'
    'install' = 'register the startup task (one time, admin PowerShell; asks your Windows password)'
}

function Show-Help {
    "gear <command> [args]`n"
    foreach ($k in $Commands.Keys) { "  {0,-8} {1}" -f $k, $Commands[$k] }
}

# The startup task runs in its own logon session, where an unelevated shell can't read command lines,
# so run-poller.ps1 records PIDs. Fallback: command-line match for a hand-started poller.
function Get-PidFile([string]$name, [string]$proc) {
    $f = "$State\$name"
    if (-not (Test-Path $f)) { return $null }
    $id = [int](Get-Content $f -Raw).Trim()
    Get-Process -Id $id -ErrorAction SilentlyContinue | Where-Object ProcessName -eq $proc
}

function Get-PollerProcs {
    # Wrapper first, so stopping in this order can't trigger a restart.
    $p = @(Get-PidFile 'poller.wrapper.pid' 'powershell') + @(Get-PidFile 'poller.pid' 'python') | Where-Object { $_ }
    if ($p) { return $p | ForEach-Object { [pscustomobject]@{ ProcessId = $_.Id; Name = $_.ProcessName } } }
    $c = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
        Where-Object CommandLine -like '*run-poller.ps1*')
    $c += @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" | Where-Object CommandLine -like '*poller.py*')
    $c
}

function Stop-Poller {
    $t = Get-ScheduledTask $Task -ErrorAction SilentlyContinue
    if ($t -and $t.State -eq 'Running') { Stop-ScheduledTask $Task; "stopped task $Task"; Start-Sleep 2 }
    $procs = @(Get-PollerProcs)
    foreach ($p in $procs) {
        "stopping pid $($p.ProcessId) $($p.Name)"
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
    if (-not $procs -and -not ($t -and $t.State -eq 'Running')) { 'poller not running' }
}

function Start-Poller {
    if (Get-ScheduledTask $Task -ErrorAction SilentlyContinue) {
        Start-ScheduledTask $Task; "started scheduled task $Task"
    } else {
        Start-Process powershell.exe -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$Bin\run-poller.ps1" -WindowStyle Minimized
        'started run-poller.ps1 in a minimized window (no startup task: gear install)'
    }
}

function Show-Status([int]$n = 5) {
    $py = @(Get-PollerProcs) | Where-Object { $_.Name -like 'python*' }
    $t = Get-ScheduledTask $Task -ErrorAction SilentlyContinue
    $sp = $Cfg.state_path
    $tickTxt = if (Test-Path $sp) { "last tick $([int]((Get-Date) - (Get-Item $sp).LastWriteTime).TotalSeconds)s ago" } else { 'no state file yet' }
    if ($py) { "poller   running (python pid $($py.ProcessId -join ','), $tickTxt)" }
    elseif ($t -and $t.State -eq 'Running') { "poller   running under the startup task ($tickTxt)" }
    else { "poller   NOT running ($tickTxt)" }
    if ($t) {
        $i = $t | Get-ScheduledTaskInfo
        "task     $($t.State), last run $($i.LastRunTime), result $($i.LastTaskResult)"
    } else { 'task     not installed (gear install)' }
    if (Test-Path $Cfg.pause_path) { 'claiming PAUSED (gear resume)' } else { 'claiming on (pause label on the control issue still applies)' }
    if (Test-Path $sp) {
        $s = Get-Content $sp -Raw -Encoding utf8 | ConvertFrom-Json
        if ($s.quota_until) {
            $q = [DateTimeOffset]::FromUnixTimeSeconds([long]$s.quota_until).LocalDateTime
            if ($q -gt (Get-Date)) { "quota    paused until $q" }
        }
        $active = @($s.cards.PSObject.Properties | Where-Object { $_.Value.active })
        if ($active) {
            'cards in flight:'
            foreach ($c in $active) { "  #{0}  {1}  round {2}  {3}" -f $c.Name, $c.Value.stage, $c.Value.round, $c.Value.branch }
        } else { 'cards in flight: none' }
    }
    ''
    'last events:'
    $lp = $Cfg.ledger_path
    if (-not (Test-Path $lp)) { '  no ledger yet'; return }
    foreach ($line in Get-Content $lp -Tail $n -Encoding utf8) {
        try { $e = $line | ConvertFrom-Json } catch { $line; continue }
        $extra = @()
        foreach ($k in 'stage', 'outcome', 'model', 'url', 'errors', 'detail') {
            if ($e.$k) { $extra += ($(if ($k -eq 'errors') { ($e.$k -join '; ') } else { $e.$k })) }
        }
        $ts = try { ([DateTimeOffset]::Parse($e.ts)).LocalDateTime.ToString('MM-dd HH:mm') } catch { $e.ts }
        "  {0}  #{1,-3} {2,-12} {3}" -f $ts, $e.card, $e.event, ($extra -join '  ')
    }
}

function Install-Task {
    $admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if (-not $admin) { 'run this from an admin PowerShell (right-click > Run as administrator)'; return }
    if (Get-PollerProcs) { 'stopping the hand-started poller first'; Stop-Poller }
    $a = New-ScheduledTaskAction -Execute powershell.exe -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $Bin\run-poller.ps1"
    $t = New-ScheduledTaskTrigger -AtStartup
    $s = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 5) `
        -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $c = Get-Credential "$env:COMPUTERNAME\$env:USERNAME" -Message 'Windows password (Microsoft account password, not the PIN)'
    Register-ScheduledTask $Task -Action $a -Trigger $t -Settings $s -User $c.UserName `
        -Password $c.GetNetworkCredential().Password -RunLevel Limited | Out-Null
    "registered $Task; starting it now"
    Start-ScheduledTask $Task
}

Push-Location $Repo
try {
    switch ($Cmd) {
        { $_ -in 'help', '-h', '--help', '/?' } { Show-Help }
        'status'  { Show-Status $(if ($Rest) { [int]$Rest[0] } else { 5 }) }
        'log'     {
            # run-poller.ps1 writes the live run to *.run files and appends them to the main logs on exit.
            $base = if ($Rest -contains '-err') { "$State\poller.err.log" } else { $Log }
            $f = if (Test-Path "$base.run") { "$base.run" } else { $base }
            if ($Rest -contains '-f') { Get-Content $f -Tail 40 -Wait } else { Get-Content $f -Tail 40 }
        }
        'pause'   { New-Item -ItemType File $Cfg.pause_path -Force | Out-Null; 'paused: no new cards will be claimed' }
        'resume'  { Remove-Item $Cfg.pause_path -ErrorAction SilentlyContinue; 'resumed' }
        'restart' { Stop-Poller; Start-Sleep 2; Start-Poller }
        'stop'    { Stop-Poller }
        'sync'    { & "$Repo\tools\agent\install_launcher.ps1" -Dest "$Bin\launcher"; exit $LASTEXITCODE }
        'install' { Install-Task }
        default   { "unknown command '$Cmd'`n"; Show-Help; exit 1 }
    }
} finally { Pop-Location }
