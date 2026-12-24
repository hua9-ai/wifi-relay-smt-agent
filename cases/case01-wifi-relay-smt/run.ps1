#requires -Version 7
<#
  case01-wifi-relay-smt 端到端运行脚本（stage-1）
  用法：pwsh -File .\cases\case01-wifi-relay-smt\run.ps1            # 可见窗口，便于录像
        pwsh -File .\cases\case01-wifi-relay-smt\run.ps1 -Headless  # 无窗口
  重要：lceda-pro 的 stdout 不能被 PowerShell 直接赋值捕获，必须走管道 | Out-String。
#>
param(
  [string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
  [string]$CaseId   = 'case01-wifi-relay-smt',
  [switch]$Headless
)

$ErrorActionPreference = 'Stop'
$stamp  = Get-Date -Format 'yyyyMMdd_HHmmss'
$LogDir = Join-Path $RepoRoot 'logs'
$OutDir = Join-Path $RepoRoot ('outputs\' + $CaseId)
New-Item -ItemType Directory -Force -Path $LogDir, $OutDir | Out-Null
$LogFile = Join-Path $LogDir ("$CaseId-$stamp.log")

function Log([string]$m) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $m
  Add-Content -LiteralPath $LogFile -Value $line -Encoding utf8
  Write-Host $line
}

function Run-Lceda([string[]]$CliArgs) {
  $raw = (& lceda-pro @CliArgs 2>&1 | Out-String)      # 管道是必须的
  # 信封是单行 JSON（前面可能混有 crashpad 噪声，后面可能跟一份可读错误文本），按行取第一行 {"ok"...}
  $jsonLine = $null
  foreach ($line in ($raw -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{"ok"')) { $jsonLine = $t; break }
  }
  $res = $null
  if ($jsonLine) { try { $res = $jsonLine | ConvertFrom-Json } catch { $res = $null } }
  Log ('CLI> lceda-pro ' + ($CliArgs -join ' '))
  Log ('OUT> ' + (($raw -replace "`r`n", ' | ').Trim()))
  if (-not $res) { throw "CLI 未返回 JSON 信封: $raw" }
  return [pscustomobject]@{ raw = $raw; json = $res; ok = ($res.ok -eq $true) }
}

$report = [ordered]@{ case = $CaseId; startedAt = $stamp; cli = $null; steps = @(); verdict = 'FAIL' }
$exit = 1

try {
  # ---- 0 环境探针 ----------------------------------------------------------
  $doctor = Run-Lceda @('doctor')
  if (-not $doctor.ok) { throw 'doctor 失败' }
  $report.cli = $doctor.json.value

  # ---- 1 打开无工程编辑器拿 session ---------------------------------------
  $openArgs = @('open'); if ($Headless) { $openArgs += @('--headless', 'true') }
  $open = Run-Lceda $openArgs
  $sid = $null
  if ($open.json.value -is [string]) { $sid = $open.json.value }
  else {
    if ($open.json.value.sessionId) { $sid = $open.json.value.sessionId }
    elseif ($open.json.value.id) { $sid = $open.json.value.id }
  }
  if (-not $sid) { throw '未能取得 session id' }
  $sid = "$sid".Trim()   # 防止把 if 分支的多个输出拼成带空格的字符串
  if (-not $sid) { throw 'session id 为空' }
  Log "session=$sid"
  $report.steps += [ordered]@{ stage = 'open'; ok = $true; session = "$sid" }

  # ---- 2 三阶段脚本 --------------------------------------------------------
  $stages = @('00_bootstrap.js', '01_place.js', '02_pinmap.js')
  $pinmap = $null
  foreach ($s in $stages) {
    $codeFile = Join-Path $RepoRoot ('skill\agent\' + $s)
    if (-not (Test-Path -LiteralPath $codeFile)) { throw "缺少脚本: $codeFile" }
    $r = Run-Lceda @('invoke', '--session', "$sid", '--code-file', $codeFile, '--timeout', '180000',
                     '--args', '{"project_name":"wifi-relay-smt-case01"}')
    if (-not $r.ok) { throw "stage $s 失败: $($r.json.error.message)" }
    $report.steps += [ordered]@{ stage = $s; ok = $true; value = $r.json.value }
    if ($s -eq '02_pinmap.js') {
      $pinmap = $r.json.value
      $pinmap | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutDir 'pinmap.json') -Encoding utf8
      Log "pinmap.json 已写入，器件数=$($pinmap.componentCount)"
    }
  }

  # ---- 3 第一级：format validate 结构校验 ---------------------------------
  $bootstrap = ($report.steps | Where-Object { $_.stage -eq '00_bootstrap.js' }).value
  $candidates = @()
  foreach ($p in @($bootstrap.projectPaths)) {
    $pathStr = if ($p -is [string]) { $p } elseif ($p.path) { $p.path } else { $null }
    if (-not $pathStr) { continue }
    if (Test-Path -LiteralPath $pathStr) { $candidates += $pathStr }   # 工程目录本身即候选（子目录按工程名匹配）
  }
  $files = @()
  $nameKeys = @()
  if ($bootstrap.projectNameUsed) { $nameKeys += [string]$bootstrap.projectNameUsed }
  if ($bootstrap.friendlyNameUsed) { $nameKeys += [string]$bootstrap.friendlyNameUsed }
  foreach ($c in $candidates) {
    $dirs = @()   # 只收本次工程目录，不递归整个工程根目录（否则会扫到其它工程）
    foreach ($d in (Get-ChildItem -LiteralPath $c -Directory -ErrorAction SilentlyContinue)) {
      $hit = $false
      foreach ($k in $nameKeys) { if ($k -and $d.Name -like "*$k*") { $hit = $true } }
      if (-not $hit -and $d.Name -match 'case01') { $hit = $true }   # 只认本次工程名，避免误扫其它 WiFi 工程
      if ($hit) { $dirs += $d.FullName }
    }
    foreach ($dir in $dirs) {
      $files += Get-ChildItem -LiteralPath $dir -Recurse -Include *.esch2, *.epcb2 -ErrorAction SilentlyContinue
    }
  }

  $fmt = @()
  foreach ($f in $files) {
    $v = Run-Lceda @('format', 'validate', '--file', $f.FullName)
    $fmt += [ordered]@{ file = $f.FullName; ok = $v.ok; problems = $v.json.value.problems }
    if (-not $v.ok) { throw "format validate 失败: $($f.Name)" }
  }
  $report.steps += [ordered]@{ stage = 'format-validate'; ok = $true; fileCount = $fmt.Count; files = $fmt }
  if ($fmt.Count -eq 0) { Log '警告：未在工程路径下找到 .esch2 源文件，第 1 级校验未覆盖任何文件' }

  # ---- 4 机器量化断言比对（对 expected.json） ------------------------------
  $expectedPath = Join-Path $PSScriptRoot 'expected.json'
  $exp = Get-Content -LiteralPath $expectedPath -Raw -Encoding utf8 | ConvertFrom-Json
  $placeStep = ($report.steps | Where-Object { $_.stage -eq '01_place.js' }).value
  $actual = [ordered]@{
    componentCount     = $pinmap.componentCount
    componentsWithPins = $pinmap.componentsWithPins
    placedPrimaryParts = $placeStep.placedCount
    netCount           = ($pinmap.pinmap | ForEach-Object { $_.pins } | Where-Object { $_.net } |
                          Select-Object -ExpandProperty net -Unique).Count
  }
  if ($pinmap.anomalies -and $pinmap.anomalies.Count -gt 0) {
    Log ("提示：工程内存在 {0} 个 0 引脚图元（Anomaly），已在 report 记录，不计入断言" -f $pinmap.anomalies.Count)
  }
  $assert = @()
  foreach ($p in $exp.stage1.PSObject.Properties) {
    $k = $p.Name; $want = $p.Value
    $ok = ($actual[$k] -eq $want)
    $assert += [ordered]@{ metric = $k; expected = $want; actual = $actual[$k]; pass = $ok }
    Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $want, $actual[$k], $(if ($ok) { 'PASS' } else { 'FAIL' }))
    if (-not $ok) { throw "断言失败: $k" }
  }
  $report.steps += [ordered]@{ stage = 'assert'; ok = $true; items = $assert }
  $report.verdict = 'PASS'
  $exit = 0
}
catch {
  Log ('FAIL> ' + $_.Exception.Message)
  $report.error = $_.Exception.Message
  $exit = 1
}
finally {
  $report.endedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  $report | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath (Join-Path $OutDir 'report.json') -Encoding utf8
  $md = @("# case01 运行报告", "", "- 结论：**$($report.verdict)**", "- 开始：$($report.startedAt)", "- 结束：$($report.endedAt)",
          "- 终端日志：``logs\$(Split-Path -Leaf $LogFile)``", "", '## 步骤', '')
  foreach ($s in $report.steps) { $md += ('- {0} — {1}' -f $s.stage, $(if ($s.ok) { 'PASS' } else { 'FAIL' })) }
  if ($report.error) { $md += @('', '## 失败原因', '', '```', $report.error, '```') }
  $md | Set-Content -LiteralPath (Join-Path $OutDir 'report.md') -Encoding utf8
  Log "report.json / report.md -> $OutDir"
}
exit $exit
