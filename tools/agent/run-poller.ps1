# Starts the GearMeter launcher poller and restarts it if it exits. Run by the GearMeterPoller startup task.
# Output: C:\agent\state\poller.log (stdout) and poller.err.log (stderr), each rolled over at 10 MB.
# PIDs: poller.wrapper.pid (this script) and poller.pid (python), so `gear stop` works from any session.
$ErrorActionPreference = 'Continue'
$py    = 'C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe'
$repo  = 'C:\Users\Amnon\GearMeter'
$state = 'C:\agent\state'
$log   = "$state\poller.log"
$err   = "$state\poller.err.log"
Set-Location $repo
Set-Content "$state\poller.wrapper.pid" $PID -Encoding ascii
# Act on GitHub as the machine user: DPAPI-encrypted (CurrentUser) classic token, inherited by poller.py's gh calls.
# Missing or unreadable file = fall back to Amnon's own gh login.
$botTok = 'C:\agent\secrets\gearmeterbot.token'
if (Test-Path $botTok) {
    try {
        $sec = Get-Content $botTok -ErrorAction Stop | ConvertTo-SecureString -ErrorAction Stop
        $env:GH_TOKEN = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
        "$(Get-Date -Format s) run-poller: GH_TOKEN from $botTok" | Out-File $log -Append -Encoding utf8
    } catch {
        "$(Get-Date -Format s) run-poller: could not read $botTok ($($_.Exception.Message)); using own gh login" | Out-File $log -Append -Encoding utf8
    }
}
while ($true) {
    foreach ($f in $log, $err) {
        if ((Test-Path $f) -and (Get-Item $f).Length -gt 10MB) { Move-Item $f "$f.1" -Force }
    }
    "$(Get-Date -Format s) run-poller: starting" | Out-File $log -Append -Encoding utf8
    # Start-Process overwrites redirect targets, so capture to .run files and append after exit.
    $p = Start-Process $py -ArgumentList '-u', 'tools\agent\poller.py' -WorkingDirectory $repo -NoNewWindow -PassThru `
        -RedirectStandardOutput "$log.run" -RedirectStandardError "$err.run"
    Set-Content "$state\poller.pid" $p.Id -Encoding ascii
    $p.WaitForExit()
    foreach ($pair in @(@("$log.run", $log), @("$err.run", $err))) {
        if (Test-Path $pair[0]) { Get-Content $pair[0] | Out-File $pair[1] -Append -Encoding utf8; Remove-Item $pair[0] }
    }
    Remove-Item "$state\poller.pid" -ErrorAction SilentlyContinue
    "$(Get-Date -Format s) run-poller: poller exited with $($p.ExitCode); restarting in 60s" | Out-File $log -Append -Encoding utf8
    Start-Sleep -Seconds 60
}
