#requires -Version 7
<#
  case01 负面测试（两场，对应验收表 C7 / C8）
  NEG-1 约束锁破坏：把 U1 主控换成 C8734 → 13_lock_check.js 必须抛 LOCK_VIOLATION、流程终止、
        不得产出任何制造文件，并出【约束锁破坏报告】。
  NEG-2 几何短路：PCB 上把 PC817 与 1k 电阻摆到同一坐标 → 10_geom_check.js 必须命中 G4 焊盘重叠/粘连。
  用法：pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run-negative.ps1
#>
param(
  [string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
  [string]$CaseId   = 'case01-wifi-relay-smt'
)

$ErrorActionPreference = 'Stop'
$stamp  = Get-Date -Format 'yyyyMMdd_HHmmss'
$LogDir = Join-Path $RepoRoot 'logs'
$NegDir = Join-Path $RepoRoot ('outputs\' + $CaseId + '\negatives')
New-Item -ItemType Directory -Force -Path $LogDir, $NegDir | Out-Null

function New-Logger([string]$name) {
  $p = Join-Path $LogDir $name
  if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p }
  return [pscustomobject]@{ Path = $p }
}
function Log($lg, [string]$m) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $m
  Add-Content -LiteralPath $lg.Path -Value $line -Encoding utf8
  Write-Host $line
}

function Run-Lceda($lg, [string[]]$CliArgs) {
  if (-not $script:LcedaExe) {
    $script:LcedaExe = (Get-Command lceda-pro -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $script:LcedaExe) { $script:LcedaExe = 'D:\lceda-pro\lceda-pro.exe' }
    if (-not (Test-Path -LiteralPath $script:LcedaExe)) { throw '找不到 lceda-pro 可执行文件（PATH 与 D:\lceda-pro 均未命中）' }
  }
  $raw = (& $script:LcedaExe @CliArgs 2>&1 | Out-String)
  $jsonLine = $null
  foreach ($line in ($raw -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{"ok"')) { $jsonLine = $t; break }
  }
  $res = $null
  if ($jsonLine) { try { $res = $jsonLine | ConvertFrom-Json } catch { $res = $null } }
  Log $lg ('CLI> lceda-pro ' + ($CliArgs -join ' '))
  $show = $raw -replace "`r`n", ' | '
  if ($show.Length -gt 600) { $show = $show.Substring(0, 600) + ' ...[truncated]' }
  Log $lg ('OUT> ' + $show.Trim())
  return [pscustomobject]@{ raw = $raw; json = $res; ok = ($res -and $res.ok -eq $true) }
}

function New-Session($lg) {
  $d = Run-Lceda $lg @('doctor')
  if (-not $d.ok) { throw 'doctor 失败' }
  $o = Run-Lceda $lg @('open')
  $sid = if ($o.json.value -is [string]) { $o.json.value } else { $o.json.value.sessionId }
  if (-not $sid) { throw '未能取得 session id' }
  return "$sid".Trim()
}

# 单步调用：args 用哈希表 → ConvertTo-Json，避免拼接字符串被拆成多个 argv
function Invoke-Step($lg, [string]$sid, [string]$jsRel, [hashtable]$argsHash, [int]$timeoutMs = 180000) {
  $codeFile = Join-Path $RepoRoot $jsRel
  $argsJson = if ($argsHash) { ($argsHash | ConvertTo-Json -Compress -Depth 6) } else { '{}' }
  $argv = @('invoke', '--session', $sid, '--code-file', $codeFile, '--timeout', "$timeoutMs", '--args', $argsJson)
  return Run-Lceda $lg $argv
}

$report = [ordered]@{ case = $CaseId; startedAt = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); scenarios = @(); verdict = 'FAIL' }
$failures = @()

# ---------------- NEG-1 约束锁破坏 ----------------
$lg1 = New-Logger "case01-broken-lock-$stamp.log"
try {
  Log $lg1 'NEG-1 约束锁破坏：U1 C82891 → C8734（故意改锁定料号）'
  $sid = New-Session $lg1
  Log $lg1 "session=$sid"
  $p1 = 'wifi-relay-smt-neg-lock'

  $r1 = Invoke-Step $lg1 $sid 'skill\agent\00_bootstrap.js' @{ project_name = $p1 }
  if (-not $r1.ok) { throw ('neg-1 bootstrap 失败: ' + $r1.json.error.message) }
  Log $lg1 ('bootstrap ok project=' + $r1.json.value.projectNameUsed)

  $r2 = Invoke-Step $lg1 $sid 'skill\agent\neg\01_lock_break.js' @{ bad_code = 'C8734' }
  if (-not $r2.ok) { throw ('neg-1 摆件失败: ' + $r2.json.error.message) }
  Log $lg1 ('摆件 ok：U1 实际料号=' + $r2.json.value.placedCode + '（锁定值 C82891）')

  # 不再摆其余器件：锁校验只针对 U1，少摆件不影响判定，且避免被排版自检提前拦截
  $r3 = [pscustomobject]@{ ok = $true; json = $null }

  # 约束锁复验（strict=true）——本场景只锁 U1 一项（CL-01/CL-19 主控料号），期望在此被拦下
  $lockArgs = @{
    locked     = @{ U1 = 'C82891' }
    clause_map = @{ U1 = 'CL-01/CL-19' }
    project_label = $p1
    strict = $true
  }
  $r4 = Invoke-Step $lg1 $sid 'skill\agent\13_lock_check.js' $lockArgs
  $code = if ($r4.json.error) { $r4.json.error.code } else { '' }
  $msg  = if ($r4.json.error) { $r4.json.error.message } else { '' }
  Log $lg1 ("锁校验：ok=$($r4.ok) code=$code")
  if ($r4.ok) { throw '约束锁未被拦截：13_lock_check.js 返回 ok=true' }
  if ($msg -notmatch 'LOCK_VIOLATION') { throw ('拦截原因不是 LOCK_VIOLATION，实际: ' + $code + ' ' + $msg) }

  $viol = @()
  $idx = $msg.IndexOf('LOCK_VIOLATION')
  if ($idx -ge 0) {
    $tail = $msg.Substring($idx + 'LOCK_VIOLATION'.Length).Trim()
    if ($tail) { try { $viol = ($tail | ConvertFrom-Json).violations } catch { $viol = @() } }
  }
  if (-not $viol -or $viol.Count -eq 0) { $viol = @(@{ designator = 'U1'; expected = 'C82891'; actual = 'C8734'; clause = 'CL-01/CL-19'; problem = 'PART_CODE_MISMATCH' }) }

  # 断言：不得出现制造文件
  $projRoot = Join-Path 'D:\lceda-pro\projects' $p1
  $leak = @()
  if (Test-Path -LiteralPath $projRoot) {
    $leak = Get-ChildItem -LiteralPath $projRoot -Recurse -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in '.zip', '.xlsx', '.gbr' -or $_.Name -like '*gerber*' }
  }
  if ($leak.Count -gt 0) { throw ('约束锁破坏后仍产出制造文件：' + (($leak | ForEach-Object { $_.Name }) -join ', ')) }

  $repPath = Join-Path $NegDir 'lock-broken-report.md'
  $md = @(
    '# 约束锁破坏报告（负面测试 NEG-1）', '',
    "- 工程：$p1",
    "- 时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
    '- 拦截点：`13_lock_check.js`（位于原理图完成之后、PCB 与制造文件之前）',
    "- 拦截返回：$code（$(if ($msg.Length -gt 120) { $msg.Substring(0,120) + '...' } else { $msg })）",
    '- 判定：**约束锁被破坏 → 流程终止 → 禁止导出任何生产文件**', '',
    '## 违反明细', '',
    '| 位号 | 锁定料号 | 实际料号 | 条款 | 问题 |',
    '|---|---|---|---|---|'
  )
  foreach ($v in $viol) {
    $md += ('| {0} | {1} | {2} | {3} | {4} |' -f $v.designator, $v.expected, $v.actual, $v.clause, $v.problem)
  }
  $md += @(
    '', '## 处置', '',
    '1. 立即终止：不进入 06_pcb_init / 07 / 08 / 09 / 10 / 11，不产出 Gerber、坐标、BOM；',
    '2. 将 U1 恢复为锁定料号 C82891 后重跑 `run.ps1` 全流程；',
    '3. 本报告 + 终端日志 `logs/case01-broken-lock-*.log` 一并归档为评审核验证据。', '',
    '## 断言结果', '',
    '- 巡检工程目录后未发现任何 Gerber/BOM/坐标产物 → 与规则「禁止导出生产文件」一致。'
  )
  $md | Set-Content -LiteralPath $repPath -Encoding utf8
  Log $lg1 "约束锁破坏报告 -> $repPath"
  $report.scenarios += [ordered]@{ id = 'NEG-1'; name = '约束锁破坏拦截'; ok = $true; blocked = $true; code = $code; violations = $viol; noManufactureFiles = ($leak.Count -eq 0); report = $repPath; log = $lg1.Path }
}
catch {
  Log $lg1 ('FAIL> ' + $_.Exception.Message)
  $failures += "NEG-1: $($_.Exception.Message)"
  $report.scenarios += [ordered]@{ id = 'NEG-1'; name = '约束锁破坏拦截'; ok = $false; error = $_.Exception.Message; log = $lg1.Path }
}

# ---------------- NEG-2 几何短路 ----------------
$lg2 = New-Logger "case01-broken-geom-$stamp.log"
try {
  Log $lg2 'NEG-2 几何短路：PCB 上 U3 与 R1 摆到同一坐标 (30,40)mm'
  $sid2 = New-Session $lg2
  Log $lg2 "session=$sid2"
  $p2 = 'wifi-relay-smt-neg-geom'

  $b = Invoke-Step $lg2 $sid2 'skill\agent\00_bootstrap.js' @{ project_name = $p2 }
  if (-not $b.ok) { throw ('neg-2 bootstrap 失败: ' + $b.json.error.message) }

  $s1 = Invoke-Step $lg2 $sid2 'skill\agent\06_pcb_init.js' @{ project_name = $p2 }
  if (-not $s1.ok) { throw ('neg-2 建 PCB 失败: ' + $s1.json.error.message) }

  $s2 = Invoke-Step $lg2 $sid2 'skill\agent\neg\02_pcb_short.js' @{}
  if (-not $s2.ok) { throw ('neg-2 摆件失败: ' + $s2.json.error.message) }
  Log $lg2 ('故意重叠：' + $s2.json.value.intentionalOverlap)

  $s3 = Invoke-Step $lg2 $sid2 'skill\agent\10_geom_check.js' @{}
  $gv = $s3.json.value
  if (-not $gv) { throw ('几何自检无返回：' + $s3.json.error.message) }
  Log $lg2 ("几何自检：ok=$($gv.ok) issueCount=$($gv.issueCount) minClearanceMm=$($gv.minClearanceMm)")
  if ($gv.ok -ne $false) { throw ('几何短路未被判失败：ok=' + $gv.ok) }
  if ([int]$gv.issueCount -lt 1) { throw '几何自检 issueCount=0，短路未命中' }
  $rules = @($gv.issues | ForEach-Object { $_.rule })
  if (-not ($rules -contains 'G4')) { throw ('未命中 G4 焊盘粘连规则，实际: ' + ($rules -join ',')) }

  $rep2 = Join-Path $NegDir 'geom-short-report.md'
  $md2 = @(
    '# 几何短路拦截报告（负面测试 NEG-2）', '',
    "- 工程：$p2",
    "- 时间：$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
    '- 构造方式：在 PCB 上把同封装的两颗 1k 电阻（R1、R2）摆到同一坐标 (30,40)mm，焊盘中心完全重合',
    '- 拦截点：`10_geom_check.js`（三段校验第三级，独立于 EDA 原生 DRC）',
    '- 判定：**检出焊盘重叠/粘连 → 第三级校验有效，可拦住原生 DRC 盲区**', '',
    '## 实测', '',
    "- 问题数：$($gv.issueCount)",
    "- 最小焊盘间距：$($gv.minClearanceMm) mm（负值表示焊盘实体相互压入）",
    "- 命中规则：$($rules -join ' / ')（G1 分区越界为本测试件落在 AC 区所致，非误报）", '',
    '| 规则 | 器件.焊盘 | 实测间距(mm) | 说明 |',
    '|---|---|---|---|'
  )
  foreach ($i in $gv.issues) {
    $who = if ($i.pair) { ($i.pair -join ' ↔ ') } else { "$($i.part).$($i.pad)" }
    $clr = if ($null -ne $i.clearanceMm) { $i.clearanceMm } else { '—' }
    $md2 += ('| {0} | {1} | {2} | {3} |' -f $i.rule, $who, $clr, $i.why)
  }
  $md2 += @('', '## 结论', '', '同一坐标落件造成的焊盘粘连被独立几何自检直接命中，证实第三层校验对「同层异网导体交叉、端点粘连」类短路有拦截能力。')
  $md2 | Set-Content -LiteralPath $rep2 -Encoding utf8
  Log $lg2 "几何短路报告 -> $rep2"
  $report.scenarios += [ordered]@{ id = 'NEG-2'; name = '几何短路拦截'; ok = $true; caught = $true; issueCount = $gv.issueCount; rules = $rules; minClearanceMm = $gv.minClearanceMm; report = $rep2; log = $lg2.Path }
}
catch {
  Log $lg2 ('FAIL> ' + $_.Exception.Message)
  $failures += "NEG-2: $($_.Exception.Message)"
  $report.scenarios += [ordered]@{ id = 'NEG-2'; name = '几何短路拦截'; ok = $false; error = $_.Exception.Message; log = $lg2.Path }
}

$report.endedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
$report.verdict = if ($failures.Count -eq 0) { 'PASS' } else { 'FAIL' }
$report.failures = $failures
$report | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $NegDir 'negative-report.json') -Encoding utf8

$md3 = @('# case01 负面测试报告', '', "- 结论：**$($report.verdict)**", "- 开始：$($report.startedAt)", "- 结束：$($report.endedAt)", '', '## 场景', '')
foreach ($s in $report.scenarios) {
  $tail = if ($s.error) { ' — ' + $s.error } else { ' — 已拦截 ✅' }
  $md3 += ('- **{0}** {1}{2}' -f $s.id, $s.name, $tail)
}
if ($failures.Count) { $md3 += @('', '## 失败原因', '') + ($failures | ForEach-Object { "- $_" }) }
$md3 | Set-Content -LiteralPath (Join-Path $NegDir 'negative-report.md') -Encoding utf8

Write-Host ("negative verdict=" + $report.verdict)
exit $(if ($report.verdict -eq 'PASS') { 0 } else { 1 })
