param(
    [string]$Repo = 'wye48064-arch/Kiok',
    [Parameter(Mandatory = $true)][long]$RunId,
    [int]$TimeoutMinutes = 45
)
$ErrorActionPreference = 'Stop'
$token = $env:GITHUB_TOKEN
if (-not $token) { throw 'GITHUB_TOKEN env var is required' }
$headers = @{ Authorization = "Bearer $token"; 'User-Agent' = 'kiok-cli'; Accept = 'application/vnd.github+json' }
$outDir = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\build-artifacts'))
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$deadline = (Get-Date).AddMinutes($TimeoutMinutes)
$run = $null
while ((Get-Date) -lt $deadline) {
    $run = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/actions/runs/$RunId" -Headers $headers
    if ($run.status -eq 'completed') { break }
    Start-Sleep -Seconds 15
}

$run = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/actions/runs/$RunId" -Headers $headers
Write-Output "RUN $RunId status=$($run.status) conclusion=$($run.conclusion)"

$jobs = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/actions/runs/$RunId/jobs" -Headers $headers
foreach ($j in $jobs.jobs) {
    Write-Output "JOB $($j.id) $($j.name) status=$($j.status) conclusion=$($j.conclusion)"
    foreach ($s in $j.steps) {
        Write-Output ("  [{0}/{1}] {2}" -f $s.status, $s.conclusion, $s.name)
    }
}

if ($jobs.jobs.Count -gt 0) {
    $jobId = $jobs.jobs[0].id
    $logPath = Join-Path $outDir "job-$RunId-logs.zip"
    & curl.exe -sL -H "Authorization: Bearer $token" -o $logPath "https://api.github.com/repos/$Repo/actions/jobs/$jobId/logs"
    if (Test-Path $logPath) { Write-Output "LOGS $logPath size=$((Get-Item $logPath).Length)" }
}

$arts = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/actions/artifacts?per_page=30" -Headers $headers
foreach ($a in $arts.artifacts) {
    if ($a.workflow_run.id -eq $RunId -and -not $a.expired) {
        $zipPath = Join-Path $outDir "$($a.name).zip"
        & curl.exe -sL -H "Authorization: Bearer $token" -o $zipPath "https://api.github.com/repos/$Repo/actions/artifacts/$($a.id)/zip"
        if (Test-Path $zipPath) { Write-Output "ARTIFACT $($a.name) -> $zipPath size=$((Get-Item $zipPath).Length)" }
    }
}
Write-Output 'WATCH_DONE'