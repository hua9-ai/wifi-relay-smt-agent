#requires -Version 7
<# 批量回归：遍历 cases\* 下含 run.ps1 的案例并依次执行 #>
param([string]$RepoRoot = (Split-Path -Parent $PSScriptRoot), [switch]$Headless)

$ErrorActionPreference = 'Stop'
$casesDir = Join-Path $RepoRoot 'cases'
$results = @()

foreach ($dir in Get-ChildItem -LiteralPath $casesDir -Directory) {
  $run = Join-Path $dir.FullName 'run.ps1'
  if (-not (Test-Path -LiteralPath $run)) {
    Write-Host "[skip] $($dir.Name) 无 run.ps1"
    $results += [pscustomobject]@{ case = $dir.Name; status = 'SKIP' }
    continue
  }
  Write-Host "[run ] $($dir.Name)"
  $pwshArgs = @('-NoProfile', '-File', $run)
  if ($Headless) { $pwshArgs += '-Headless' }
  & pwsh @pwshArgs
  $code = $LASTEXITCODE
  $results += [pscustomobject]@{ case = $dir.Name; status = $(if ($code -eq 0) { 'PASS' } else { "FAIL($code)" }) }
}

Write-Host ''
Write-Host '===== 汇总 ====='
$results | Format-Table -AutoSize
$bad = ($results | Where-Object { $_.status -ne 'PASS' -and $_.status -ne 'SKIP' }).Count
exit $(if ($bad -gt 0) { 1 } else { 0 })
