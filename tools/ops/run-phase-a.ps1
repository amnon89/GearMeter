# run-phase-a.ps1 - runs Phase A (Tasks 1, 3, 9) unattended, each step with its own model + effort.
# Start it by double-clicking tools\ops\run-phase-a.cmd

$ErrorActionPreference = "Stop"
Set-Location (Resolve-Path "$PSScriptRoot\..\..")   # repo root
$plan = "docs/ops-plan-phase-a.md"
$out  = "docs/phase-a"

if (-not (Get-Command claude -ErrorAction SilentlyContinue)) { throw "Claude Code CLI ('claude') not found on PATH." }
if (-not (Test-Path $plan)) { throw "$plan is missing." }
New-Item -ItemType Directory -Force $out | Out-Null

$common = @"
You are executing one step of $plan, unattended. The user is offline: do not ask questions.
Make the reasonable call, record any decision in $out/decisions.md, and keep going.
Never delete data; back up any file before changing it. Follow the step's Approach and "Done when" exactly.
Do not change UpgradeScout.lua, the .toc, tests/ or anything addon-related.
"@

function Run-Step($name, $model, $effort, $task) {
    Write-Host "`n== $name  [$model / $effort]" -ForegroundColor Cyan
    $prompt = "$common`n`nSTEP: $task`n`nWhen finished, write a 3-line result to $out/$name.md."
    claude -p $prompt --model $model --effort $effort `
        --permission-mode acceptEdits `
        --allowedTools "Read" "Edit" "Write" "Glob" "Grep" "Bash" |
        Tee-Object -FilePath "$out/$name.log"
    if ($LASTEXITCODE -ne 0) { throw "$name failed - see $out/$name.log" }
}

Run-Step "task1-tone" "sonnet" "low" `
  "Task 1 in $plan."

Run-Step "task3-local-llm" "sonnet" "medium" `
  "Task 3 in $plan."

Run-Step "task9a-analysis" "sonnet" "medium" `
  "Task 9, analysis part only: produce $out/task9-analysis.md. Save analysis scripts under $out/scripts."

Run-Step "task9b-recommendations" "opus" "medium" `
  "Task 9, synthesis part only: read $out/task9-analysis.md and produce $out/task9-recommendations.md."

Write-Host "`nPhase A done. Review $out/ and 'git diff' before Phase B." -ForegroundColor Green
