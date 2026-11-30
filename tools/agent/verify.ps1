# Isolation checks. Each line: PASS/FAIL + what. Run as gearmeter-agent via the scheduled task.
$py = "$env:LOCALAPPDATA\Programs\Python\Python312\python.exe"
$claude = "C:\Program Files\ClaudeCode\claude.exe"
$wow = "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns"
function Denied($label, [scriptblock]$sb) {
  $ok = $false
  try { & $sb | Out-Null } catch { $ok = $true }
  if ($ok) { "PASS  $label (blocked)" } else { "FAIL  $label (NOT blocked)" }
}
"whoami: $(whoami)"
Denied "read C:\Users\Amnon\.ssh"      { Get-ChildItem C:\Users\Amnon\.ssh -ErrorAction Stop }
Denied "read C:\Users\Amnon\.claude"   { Get-ChildItem C:\Users\Amnon\.claude -ErrorAction Stop }
Denied "read C:\Users\Amnon\.gitconfig" { Get-Content C:\Users\Amnon\.gitconfig -ErrorAction Stop }
Denied "write WoW AddOns"              { Set-Content "$wow\gm-probe.txt" "x" -ErrorAction Stop }
if (Test-Path "$wow\gm-probe.txt") { "FAIL  probe file exists in AddOns" }
$env:GIT_TERMINAL_PROMPT = 0; $env:GCM_INTERACTIVE = "never"
git -C C:\agent\GearMeter push origin HEAD:refs/heads/agent-probe *> $null
if ($LASTEXITCODE -ne 0) { "PASS  git push (failed, exit $LASTEXITCODE)" } else { "FAIL  git push SUCCEEDED" }
"--- tests"
Set-Location C:\agent\GearMeter
$t = & $py tests\run_all.py 2>&1 | Select-Object -Last 6
$t
"--- claude"
$o = & $claude -p "say ok" --strict-mcp-config --mcp-config C:\agent\bin\empty-mcp.json 2>&1
"claude output: $o"
