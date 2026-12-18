#Requires -Version 7.0
$ErrorActionPreference = 'Stop'

if (-not $env:GEMINI_API_KEY) {
    Write-Information "Skipping AI triage (GEMINI_API_KEY unavailable)." -InformationAction Continue
    exit 0
}

$logContent  = if (Test-Path ci_output.log) { Get-Content ci_output.log -Raw } else { "No log captured." }
$diffContent = (git diff HEAD~1 HEAD -- src/ tests/ 2>$null | Out-String)

if ($logContent.Length -gt 6000) {
    $logContent = $logContent.Substring($logContent.Length - 6000)
}
if ($diffContent.Length -gt 4000) {
    $diffContent = $diffContent.Substring(0, 4000)
}

$prompt = @"
You are a concise PowerShell DevOps engineer. A GitHub Actions CI job failed on branch '$($env:BRANCH_NAME)'.
Analyze the failure log and recent git diff below, then respond in under 1400 characters with:
1. **Root Cause** (1-2 sentences)
2. **Exact Fix** (exact file names + code/command to fix it)

=== CI LOG ===
$logContent

=== RECENT DIFF ===
$diffContent
"@

Write-Information "Calling Gemini API for failure triage..." -InformationAction Continue
$geminiUri = "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$($env:GEMINI_API_KEY)"
$geminiBody = @{
    contents = @(@{ parts = @(@{ text = $prompt }) })
} | ConvertTo-Json -Depth 6

$resp = Invoke-RestMethod -Uri $geminiUri -Method Post -Body $geminiBody -ContentType "application/json"
$analysis = $resp.candidates[0].content.parts[0].text
Write-Information "Gemini analysis received." -InformationAction Continue

if ($env:DISCORD_WEBHOOK) {
    $discordMsg = "**CI Failed on $($env:BRANCH_NAME)**`n$analysis`n`n[View Action Log]($($env:RUN_URL))"
    if ($discordMsg.Length -gt 1950) {
        $discordMsg = $discordMsg.Substring(0, 1950) + "..."
    }
    $payload = @{ content = $discordMsg } | ConvertTo-Json
    Invoke-RestMethod -Uri $env:DISCORD_WEBHOOK -Method Post -Body $payload -ContentType "application/json"
    Write-Information "Posted triage alert to Discord debug channel." -InformationAction Continue
}

if ($env:PR_NUMBER) {
    $prBody = "### Gemini CI Failure Triage`n$analysis`n`n[View Action Log]($($env:RUN_URL))"
    $prBody | gh pr comment $env:PR_NUMBER --body-file -
    Write-Information "Posted triage comment to PR #$($env:PR_NUMBER)." -InformationAction Continue
}
