#requires -Version 7
<#
  批量回归：遍历 cases\* 下含 run.ps1 的案例依次执行；可选追加 case01 负面测试与增量改版
  用法：
    pwsh -File .\scripts\run_all_cases.ps1
    pwsh -File .\scripts\run_all_cases.ps1 -IncludeNegative
    pwsh -File .\scripts\run_all_cases.ps1 -IncludeNegative -IncludeIncremental
  退出码：0 = 全部 PASS / SKIP；1 = 有任一案例 FAIL
#>
param(
  [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
  [switch]$IncludeNegative,
  [switch]$IncludeIncremental
)

$ErrorActionPreference = 'Stop'
$stamp  = Get-Date -Format 'yyyyMMdd_HHmmss'
$LogDir = Join-Path $RepoRoot 'logs'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$AggLog = Join-Path $LogDir ("run-all-$stamp.log")

function Say([string]$m) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
  Add-Content -LiteralPath $AggLog -Value $line -Encoding utf8
  Write-Host $line
}

$casesDir = Join-Path $RepoRoot 'cases'
$results = @()

foreach ($dir in Get-ChildItem -LiteralPath $casesDir -Directory) {
  $run = Join-Path $dir.FullName 'run.ps1'
  if (-not (Test-Path -LiteralPath $run)) { Say "[skip] $($dir.Name) 无 run.ps1"; $results += [pscustomobject]@{ case = $dir.Name; status = 'SKIP' }; continue }
  Say "[run ] $($dir.Name)"
  $stdout = Join-Path $LogDir ($dir.Name + '-stdout-' + $stamp + '.log')
  & pwsh -NoProfile -File $run *> $stdout
  $code = $LASTEXITCODE
  $rep = $null
  $rp = Join-Path $RepoRoot ('outputs\' + $dir.Name + '\report.json')
  if (Test-Path -LiteralPath $rp) { $rep = Get-Content -LiteralPath $rp -Raw -Encoding utf8 | ConvertFrom-Json }
  $status = if ($rep) { $rep.verdict } elseif ($code -eq 0) { 'PASS' } else { "FAIL($code)" }
  # 兼容两种 report 结构：case02/03 顶层 assertions；case01 断言嵌在 steps[].items
  $as = if ($rep) { @($rep.assertions | Where-Object { $_ }) } else { @() }
  if (-not $as -and $rep -and $rep.steps) {
    $as = @($rep.steps | Where-Object { $_.items } | ForEach-Object { $_.items })
  }
  $asserts = @($as).Count
  $failed  = @($as | Where-Object { -not $_.pass }).Count
  Say ("  -> $status (asserts=$asserts failed=$failed, stdout=" + (Split-Path -Leaf $stdout) + ')')
  $results += [pscustomobject]@{ case = $dir.Name; status = $status; asserts = $asserts; failedAsserts = $failed; log = (Split-Path -Leaf $stdout) }
}

if ($IncludeNegative) {
  Say '[run ] case01 负面测试（锁破坏 + 几何短路）'
  $neg = Join-Path $casesDir 'case01-wifi-relay-smt\run-negative.ps1'
  $stdout = Join-Path $LogDir ('case01-negative-stdout-' + $stamp + '.log')
  & pwsh -NoProfile -File $neg *> $stdout
  $code = $LASTEXITCODE
  $rp = Join-Path $RepoRoot 'outputs\case01-wifi-relay-smt\negatives\negative-report.json'
  $negRep = if (Test-Path -LiteralPath $rp) { Get-Content -LiteralPath $rp -Raw -Encoding utf8 | ConvertFrom-Json } else { $null }
  $status = if ($negRep) { $negRep.verdict } else { "FAIL($code)" }
  Say "  -> $status (stdout=$((Split-Path -Leaf $stdout)))"
  $results += [pscustomobject]@{ case = 'case01-wifi-relay-smt (negative)'; status = $status; log = (Split-Path -Leaf $stdout) }
}

if ($IncludeIncremental) {
  Say '[run ] case01 增量改版（A5：加载旧 eprj3 + 局部补丁 + 逐条复验锁）'
  $inc = Join-Path $casesDir 'case01-wifi-relay-smt\run-incremental.ps1'
  $stdout = Join-Path $LogDir ('case01-incremental-stdout-' + $stamp + '.log')
  & pwsh -NoProfile -File $inc *> $stdout
  $code = $LASTEXITCODE
  $rp = Join-Path $RepoRoot 'outputs\case01-wifi-relay-smt\v2-98x68\report.json'
  $incRep = if (Test-Path -LiteralPath $rp) { Get-Content -LiteralPath $rp -Raw -Encoding utf8 | ConvertFrom-Json } else { $null }
  $status = if ($incRep) { $incRep.verdict } else { "FAIL($code)" }
  $asserts = if ($incRep) { @($incRep.assertions | Where-Object { $_ }).Count } else { 0 }
  Say "  -> $status (asserts=$asserts, stdout=$((Split-Path -Leaf $stdout)))"
  $results += [pscustomobject]@{ case = 'case01-wifi-relay-smt (incremental)'; status = $status; asserts = $asserts; log = (Split-Path -Leaf $stdout) }
}

Say ''
Say '===== 汇总 ====='
foreach ($r in $results) { Say ('- ' + $r.case + '：' + $r.status) }

$summary = [ordered]@{
  startedAt = $stamp
  includeNegative = [bool]$IncludeNegative
  includeIncremental = [bool]$IncludeIncremental
  results = $results
  allPass = (@($results | Where-Object { $_.status -ne 'PASS' -and $_.status -ne 'SKIP' }).Count -eq 0)
}
$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $LogDir ('run-all-summary-' + $stamp + '.json')) -Encoding utf8

$bad = ($results | Where-Object { $_.status -ne 'PASS' -and $_.status -ne 'SKIP' }).Count
exit $(if ($bad -gt 0) { 1 } else { 0 })
