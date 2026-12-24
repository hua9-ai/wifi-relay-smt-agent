#requires -Version 7
<#
  case01 负面测试（验证拦截是否真的生效，而不是只写在文档里）
  N1 约束锁破坏：把主控换成 C8734 → 必须 LOCK_VIOLATION 终止，且不产出任何制造文件
  N2 几何短路：在隔离带里拉一条走线并造同层交叉 → 独立几何自检必须报 G6/G7 并终止

  用法：pwsh -File .\cases\case01-wifi-relay-smt\run_negative.ps1
  判定：两个场景都被拦住 => verdict=PASS（负面测试通过）；有一个没拦住 => FAIL
#>
param(
  [string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
  [string]$CaseId   = 'case01-wifi-relay-smt'
)

$ErrorActionPreference = 'Stop'
$stamp   = Get-Date -Format 'yyyyMMdd_HHmmss'
$LogDir  = Join-Path $RepoRoot 'logs'
$OutDir  = Join-Path $RepoRoot ('outputs\' + $CaseId)
New-Item -ItemType Directory -Force -Path $LogDir, $OutDir | Out-Null
$LogFile = Join-Path $LogDir ("$CaseId-negative-$stamp.log")

function Log([string]$m) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $m
  Add-Content -LiteralPath $LogFile -Value $line -Encoding utf8
  Write-Host $line
}

function Run-Lceda([string[]]$CliArgs) {
  $raw = (& lceda-pro @CliArgs 2>&1 | Out-String)
  $jsonLine = $null
  foreach ($line in ($raw -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{"ok"')) { $jsonLine = $t; break }
  }
  $res = $null
  if ($jsonLine) { try { $res = $jsonLine | ConvertFrom-Json } catch { $res = $null } }
  Log ('CLI> lceda-pro ' + ($CliArgs -join ' '))
  Log ('OUT> ' + ((($raw -replace "`r`n", ' | ').Trim()) -replace '(?s)^(.{1,700}).*$', '$1'))
  if (-not $res) { throw "CLI 未返回 JSON 信封: $raw" }
  return [pscustomobject]@{ raw = $raw; json = $res; ok = ($res.ok -eq $true) }
}

# 锁定码表：与 spec.json 的 CL 条目一一对应（U1=CL-01/CL-19、U2=CL-06、U3=CL-21）
$lockMap   = [ordered]@{ U1 = 'C82891'; U2 = 'C84681'; U3 = 'C3025164' }
$clauseMap = @{ U1 = 'CL-01/CL-19'; U2 = 'CL-06'; U3 = 'CL-21' }

$report = [ordered]@{ case = $CaseId; kind = 'negative'; startedAt = $stamp; scenarios = @(); verdict = 'FAIL' }
$exit = 1

try {
  # ---- 0 环境探针 + 锁定码与 spec 一致性（防止断言表和 spec 漂移）----
  $doctor = Run-Lceda @('doctor')
  if (-not $doctor.ok) { throw 'doctor 失败' }
  $report.cli = $doctor.json.value

  $specPath = Join-Path $RepoRoot ('cases\' + $CaseId + '\spec.json')
  $specText = Get-Content -LiteralPath $specPath -Raw -Encoding utf8
  foreach ($code in $lockMap.Values) {
    if (-not $specText.Contains($code)) { throw "spec.json 里找不到锁定料号 $code，锁定码表与 spec 不一致" }
  }
  Log ("lock map 已与 spec 对齐: " + (($lockMap.GetEnumerator() | ForEach-Object { $_.Key + '=' + $_.Value }) -join ', '))

  # ---- 1 session -----------------------------------------------------------
  $open = Run-Lceda @('open')
  $sid = if ($open.json.value -is [string]) { $open.json.value } else { $open.json.value.sessionId }
  $sid = "$sid".Trim()
  if (-not $sid) { throw '未能取得 session id' }
  Log "session=$sid"
  $sids = @("$sid")

  function Invoke-Stage([string]$codeFile, [string]$argsJson, [int]$timeoutSec = 180000) {
    return Run-Lceda @('invoke', '--session', $sid, '--code-file', $codeFile, '--timeout', "$timeoutSec", '--args', $argsJson)
  }

  # ==========================================================================
  # N1 约束锁破坏：主控换成 C8734
  # ==========================================================================
  Log '=== N1 约束锁破坏（CL-01 主控改成 C8734）==='
  $n1 = [ordered]@{ id = 'N1-lock-violation'; project = 'wifi-relay-smt-neg-lock'; expect = 'LOCK_VIOLATION'; steps = @(); intercepted = $false; evidence = $null }
  $proj1 = 'wifi-relay-smt-neg-lock'

  $r = Invoke-Stage (Join-Path $RepoRoot 'skill\agent\00_bootstrap.js') ('{"project_name":"' + $proj1 + '"}')
  if (-not $r.ok) { throw 'N1 bootstrap 失败: ' + $r.json.error.message }
  $n1.steps += [ordered]@{ stage = '00_bootstrap'; ok = $true }

  # 真正调用负面脚本（故意放错料）
  $negFile = Join-Path $RepoRoot ('cases\' + $CaseId + '\negative\neg_01_wrong_mcu.js')
  $r = Invoke-Stage $negFile ('{"wrong_code":"C8734"}')
  if (-not $r.ok) { throw 'N1 放料脚本失败: ' + $r.json.error.message }
  $n1.steps += [ordered]@{ stage = 'neg_01_wrong_mcu'; ok = $true; placed = $r.json.value.placedCode; designator = $r.json.value.placedDesignator }
  Log ("N1 已故意放入错误主控: {0} / {1}" -f $r.json.value.placedDesignator, $r.json.value.placedCode)

  # 约束锁复验（应当被拦）
  $lockArgs = @{ locked = $lockMap; clause_map = $clauseMap; project_label = $proj1; strict = $true } | ConvertTo-Json -Depth 5 -Compress
  $r = Invoke-Stage (Join-Path $RepoRoot 'skill\agent\13_lock_check.js') $lockArgs
  if ($r.ok) { throw 'N1 未被拦截：约束锁复验居然通过（LOCK_CHECK_NOT_ENFORCED）' }
  $msg = "$($r.json.error.message)"
  if ($msg -notlike 'LOCK_VIOLATION*') { throw "N1 拦截错误类型不对: $msg" }
  $n1.intercepted = $true
  $n1.evidence = $msg
  $n1.steps += [ordered]@{ stage = '13_lock_check'; ok = $false; expected = 'LOCK_VIOLATION'; got = 'LOCK_VIOLATION' }
  Log ('N1 拦截生效: ' + (($msg -replace '(?s)^(.{1,600}).*$', '$1')))

  # 破坏报告分支：禁止导出 —— 断言该工程目录下没有制造文件
  $mfgDir = Join-Path $OutDir 'manufacture'
  $negMfg = Join-Path $OutDir 'negative\manufacture'
  if (Test-Path -LiteralPath $negMfg) { throw 'N1 违规：负面场景不应生成制造文件目录' }
  $n1.noManufactureOutput = -not (Test-Path -LiteralPath $negMfg)
  $report.scenarios += $n1

  # ==========================================================================
  # N2 几何短路：隔离带跨线 + 同层交叉
  # ==========================================================================
  Log '=== N2 几何短路（隔离带跨线 + 同层交叉）==='
  $n2 = [ordered]@{ id = 'N2-geometry-short'; project = 'wifi-relay-smt-neg-geom'; expect = 'G6/G7'; steps = @(); intercepted = $false; evidence = $null }
  $proj2 = 'wifi-relay-smt-neg-geom'

  # 实测：同一个 session 里连续建第二个工程时，openProject 会一直返回 false（12 次轮询全失败）。
  # 因此每个负面场景各开一个新 session。
  $open2 = Run-Lceda @('open')
  $sid = if ($open2.json.value -is [string]) { $open2.json.value } else { $open2.json.value.sessionId }
  $sid = "$sid".Trim()
  if (-not $sid) { throw 'N2 未能取得 session id' }
  Log "N2 session=$sid"
  $sids += "$sid"

  $r = Invoke-Stage (Join-Path $RepoRoot 'skill\agent\00_bootstrap.js') ('{"project_name":"' + $proj2 + '"}')
  if (-not $r.ok) { throw 'N2 bootstrap 失败: ' + $r.json.error.message }
  $n2.steps += [ordered]@{ stage = '00_bootstrap'; ok = $true }

  foreach ($s in @('01_place.js', '03_place_passives.js', '06_pcb_init.js', '07_pcb_place.js', '08_pcb_outline.js')) {
    $r = Invoke-Stage (Join-Path $RepoRoot ('skill\agent\' + $s)) ('{"project_name":"' + $proj2 + '"}')
    if (-not $r.ok) { throw "N2 阶段 $s 失败: $($r.json.error.message)" }
    $n2.steps += [ordered]@{ stage = $s; ok = $true }
  }

  $negFile2 = Join-Path $RepoRoot ('cases\' + $CaseId + '\negative\neg_02_short_track.js')
  $r = Invoke-Stage $negFile2 '{}'
  if (-not $r.ok) { throw 'N2 造短路脚本失败: ' + $r.json.error.message }
  $n2.steps += [ordered]@{ stage = 'neg_02_short_track'; ok = $true; tracks = @($r.json.value.tracks).Count }
  Log 'N2 已在隔离带内落下跨线与交叉走线'

  $r = Invoke-Stage (Join-Path $RepoRoot 'skill\agent\10_geom_check.js') '{}'
  if (-not $r.ok) {
    $msg2 = "$($r.json.error.message)"
    if ($msg2 -notlike 'ASSERT_FAIL GEOM_*') { throw "N2 拦截错误类型不对: $msg2" }
  }
  $geomVal = $r.json.value
  $geomIssues = @($geomVal.issues)
  $rules = ($geomIssues | ForEach-Object { $_.rule }) | Sort-Object -Unique
  if (-not ($rules -contains 'G6')) { throw 'N2 未被拦截：几何自检没报 G6（走线跨越隔离带）' }
  if (-not ($rules -contains 'G7')) { throw 'N2 未被拦截：几何自检没报 G7（同层交叉/端点粘连）' }
  $n2.intercepted = $true
  $n2.evidence = [ordered]@{ issueCount = $geomVal.issueCount; rules = $rules; trackCount = $geomVal.trackCount; trackCrossCount = $geomVal.trackCrossCount; trackTieCount = $geomVal.trackTieCount; issues = $geomIssues }
  $n2.steps += [ordered]@{ stage = '10_geom_check'; ok = $false; expected = 'G6(+G7)'; got = ($rules -join ',') }
  Log ('N2 拦截生效: rules=' + ($rules -join ',') + ' issueCount=' + $geomVal.issueCount + ' cross=' + $geomVal.trackCrossCount)
  $report.scenarios += $n2

  # ---- 汇总 -------------------------------------------------------------
  $allIntercepted = (@($report.scenarios) | Where-Object { -not $_.intercepted }).Count -eq 0
  if (-not $allIntercepted) { throw '负面测试失败：存在未被拦截的场景' }
  if (-not $n1.noManufactureOutput) { throw '负面测试失败：约束锁被破坏时仍产出了制造文件' }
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
  $report | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutDir 'negative-report.json') -Encoding utf8
  $md = @('# case01 负面测试报告', '',
          "- 结论：**$($report.verdict)**（PASS = 两个破坏场景都被拦住）",
          "- 开始：$($report.startedAt)　结束：$($report.endedAt)",
          "- 终端日志：``logs\$(Split-Path -Leaf $LogFile)``", '',
          '## 场景', '')
  foreach ($sc in $report.scenarios) {
    $md += ('### {0}' -f $sc.id)
    $md += ('- 期望：{0}' -f $sc.expect)
    $md += ('- 是否拦截：{0}' -f $(if ($sc.intercepted) { '**是**' } else { '否（失败）' }))
    if ($sc.evidence -is [string]) { $md += ('- 证据：``{0}``' -f ($sc.evidence -replace '(?s)^(.{1,300}).*$', '$1')) }
    $md += ''
  }
  if ($report.error) { $md += @('## 失败原因', '', '```', $report.error, '```') }
  $md | Set-Content -LiteralPath (Join-Path $OutDir 'negative-report.md') -Encoding utf8
  Log "negative-report.json / .md -> $OutDir"
  # 收尾：销毁本次 CLI 开的所有编辑器窗口（N1/N2 各一个），避免 renderer 泄漏把 EDA 拖死
  foreach ($s in @($sids)) {
    if (-not $s) { continue }
    try { Run-Lceda @('session', 'close', '--session', "$s", '--destroy', 'true') | Out-Null; Log "session closed (destroy): $s" }
    catch { Log "session close 失败（忽略）: $($_.Exception.Message)" }
  }
}
exit $exit

