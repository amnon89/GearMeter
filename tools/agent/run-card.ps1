# Dispatch wrapper for the "GearMeter card run" task (runs as gearmeter-agent every minute).
# Installed to C:\agent\bin\run-card.ps1 (copy by hand; install_launcher.ps1 does the launcher .py files).
# VERIFY in next.txt -> isolation checks. Otherwise: take a free slot mutex, run exactly one job, exit.
$ErrorActionPreference = 'Continue'
$log = "C:\agent\logs\run-$(Get-Date -Format yyyyMMdd-HHmmss).log"
if (Test-Path C:\agent\jobs\next.txt) {
  $job = (Get-Content C:\agent\jobs\next.txt -Raw).Trim()
  Remove-Item C:\agent\jobs\next.txt -Force
  if ($job -eq 'VERIFY') { & C:\agent\bin\verify.ps1 *>&1 | Out-File $log -Encoding utf8; exit }
}
$py = "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe"
$claude = "C:\Program Files\ClaudeCode\claude.exe"
$worker = 'C:\agent\bin\launcher\worker.py'
# N slots = max_parallel from policy.json. Each run holds one slot mutex; none free -> exit at once.
$slots = [int](& $py -I $worker --print-slots)
if ($slots -lt 1) { $slots = 1 }
$mutex = $null
for ($i = 0; $i -lt $slots -and -not $mutex; $i++) {
  $m = New-Object System.Threading.Mutex($false, "Local\GearMeterCardWorker-$i")
  $got = $false
  try { $got = $m.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $got = $true }  # crashed run: slot is ours
  if ($got) { $mutex = $m } else { $m.Dispose() }
}
if (-not $mutex) { exit }
try {
  # one pass of worker.py (no polling mode) claims and runs exactly one job, then exits
  $out = & $py -I $worker --jobs C:\agent\jobs --claude $claude *>&1
  if ($out) { "whoami: $(whoami)`n$out" | Out-File $log -Encoding utf8 }
} finally { $mutex.ReleaseMutex() }
