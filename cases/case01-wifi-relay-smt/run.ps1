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
  # 可执行文件解析：非交互会话里 lceda-pro 常不在 PATH，退回到已知安装位置
  if (-not $script:LcedaExe) {
    $script:LcedaExe = (Get-Command lceda-pro -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $script:LcedaExe) { $script:LcedaExe = 'D:\lceda-pro\lceda-pro.exe' }
    if (-not (Test-Path -LiteralPath $script:LcedaExe)) { throw '找不到 lceda-pro 可执行文件（PATH 与 D:\lceda-pro 均未命中）' }
  }
  $raw = (& $script:LcedaExe @CliArgs 2>&1 | Out-String)      # 管道是必须的
  # 信封是单行 JSON（前面可能混有 crashpad 噪声，后面可能跟一份可读错误文本），按行取第一行 {"ok"...}
  $jsonLine = $null
  foreach ($line in ($raw -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{"ok"')) { $jsonLine = $t; break }
  }
  $res = $null
  if ($jsonLine) { try { $res = $jsonLine | ConvertFrom-Json } catch { $res = $null } }
  Log ('CLI> lceda-pro ' + ($CliArgs -join ' '))
  Log ('OUT> ' + ((($raw -replace "`r`n", ' | ').Trim()) -replace '(?s)^(.{0,600}).*$', '$1'))
  # 信封里可能夹着 28KB 网表原文，日志只留前 600 字符，完整内容在 outputs\*.txt / report.json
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

  # ---- 2 阶段脚本（先落 13 颗主器件，再补 17 颗无源件，最后统一导出引脚表）----
  # 13_lock_check.js 插在原理图完成之后、PCB 之前：约束锁复验不过就立刻终止，绝不进 PCB / 导出
  $lockArgs = @{ locked = [ordered]@{ U1 = 'C82891'; U2 = 'C84681'; U3 = 'C3025164' };
                 clause_map = @{ U1 = 'CL-01/CL-19'; U2 = 'CL-06'; U3 = 'CL-21' };
                 project_label = 'wifi-relay-smt-case01'; strict = $true } | ConvertTo-Json -Depth 5 -Compress
  $stages = @('00_bootstrap.js', '01_place.js', '03_place_passives.js', '02_pinmap.js', '04_netlist.js', '05_connect.js', '13_lock_check.js', '06_pcb_init.js', '07_pcb_place.js', '08_pcb_outline.js', '09_drc.js', '10_geom_check.js', '11_export.js', '12_sch_png.js')
  $pinmap = $null
  $netlist = $null
  foreach ($s in $stages) {
    $codeFile = Join-Path $RepoRoot ('skill\agent\' + $s)
    if (-not (Test-Path -LiteralPath $codeFile)) { throw "缺少脚本: $codeFile" }
    $stageArgs = if ($s -eq '02_pinmap.js') { '{"project_name":"wifi-relay-smt-case01","expect_components":30}' }
                 elseif ($s -eq '13_lock_check.js') { $lockArgs }
                 else { '{"project_name":"wifi-relay-smt-case01"}' }
    $r = Run-Lceda @('invoke', '--session', "$sid", '--code-file', $codeFile, '--timeout', '180000',
                     '--args', $stageArgs)
    if (-not $r.ok) { throw "stage $s 失败: $($r.json.error.message)" }
    $stepValue = $r.json.value
    if ($s -eq '04_netlist.js' -and $stepValue.netlistText) {
      # 网表原文已单独落盘到 outputs，报告里只留摘要，避免 report.json 被 28KB 网表撑爆
      $trimmed = $stepValue.PSObject.Copy()
      $trimmed.PSObject.Properties.Remove('netlistText')
      $stepValue = $trimmed
    }
    $report.steps += [ordered]@{ stage = $s; ok = $true; value = $stepValue }
    if ($s -eq '02_pinmap.js') {
      $pinmap = $r.json.value
      $pinmap | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutDir 'pinmap.json') -Encoding utf8
      Log "pinmap.json 已写入，器件数=$($pinmap.componentCount)"
    }
    if ($s -eq '04_netlist.js') {
      $netlist = $r.json.value
      if ($netlist.netlistText) {
        Set-Content -LiteralPath (Join-Path $OutDir 'netlist-Protel2.txt') -Value $netlist.netlistText -Encoding utf8 -NoNewline
      }
      Log ("netlist: netCount={0} 灌入状态={1} 回读网络数={2}" -f $netlist.netCount, $netlist.importStatus, $netlist.readbackNetCount)
      if (-not $netlist.importApplied) {
        Log '【WIP】网表未写入原理图画布：EDA 客户端拒绝写回（见报告 importStatus），改由 05_connect 用网络标签建立连通性'
      }
    }
    if ($s -eq '13_lock_check.js') {
      $lock = $r.json.value
      Log ("lock-check: 锁定条目={0} 画布读到器件={1} 违规={2} => {3}" -f $lock.checkedCount, $lock.observedDesignators, @($lock.violations).Count, $(if ($lock.ok) { 'PASS' } else { 'FAIL' }))
    }
    if ($s -eq '05_connect.js') {
      $connect = $r.json.value
      Log ("connect: 标签计划={0} 已创建={1} 回读网络数={2}" -f $connect.labelPlanned, $connect.labelCreated, $connect.readbackNetCount)
      if ($netlist -and $connect.netNames -and (($connect.netNames -join '|') -ne ($netlist.netNames -join '|'))) {
        throw 'ASSERT_FAIL NET_TABLE_DRIFT 04 与 05 的网络表不一致'
      }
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
  $passiveStep = ($report.steps | Where-Object { $_.stage -eq '03_place_passives.js' }).value
  $actual = [ordered]@{
    componentCount     = $pinmap.componentCount
    componentsWithPins = $pinmap.componentsWithPins
    placedPrimaryParts = $placeStep.placedCount
    passivePlaced      = $passiveStep.placedCount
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
  # 网表设计级断言（stage-2 第一批：网络数与隔离约束）
  if ($netlist) {
    $nAssert = @()
    $want = $exp.stage2.netCount
    $okN = ($netlist.netCount -eq $want)
    $nAssert += [ordered]@{ metric = 'netCount'; expected = $want; actual = $netlist.netCount; pass = $okN }
    Log ("assert netCount: expected={0} actual={1} => {2}" -f $want, $netlist.netCount, $(if ($okN) { 'PASS' } else { 'FAIL' }))
    foreach ($k in @('cl15', 'ng09')) {
      $got = $netlist.isolation.PSObject.Properties[$k].Value
      $okL = ($got -eq 'PASS')
      $nAssert += [ordered]@{ metric = ('isolation.' + $k); expected = 'PASS'; actual = $got; pass = $okL }
      Log ("assert isolation.{0}: expected=PASS actual={1} => {2}" -f $k, $got, $(if ($okL) { 'PASS' } else { 'FAIL' }))
    }
    $report.steps += [ordered]@{ stage = 'assert-netlist'; ok = ($nAssert | Where-Object { -not $_.pass }).Count -eq 0; items = $nAssert; importStatus = $netlist.importStatus; importApplied = $netlist.importApplied }
    if (-not $okN) { throw "断言失败: netCount" }
  }
  # 连通性断言（EDA 自己的网表回读结果）
  $connect = ($report.steps | Where-Object { $_.stage -eq '05_connect.js' }).value
  if ($connect) {
    $cAssert = @()
    $rules = [ordered]@{
      labelPlanned   = $exp.stage2.connect.labelPlanned
      readbackNets   = $exp.stage2.netCount
      isolationCl15  = 'PASS'
      isolationNg09  = 'PASS'
    }
    $gotMap = [ordered]@{
      labelPlanned  = $connect.labelPlanned
      readbackNets  = $connect.readbackNetCount
      isolationCl15 = $connect.isolation.cl15
      isolationNg09 = $connect.isolation.ng09
    }
    foreach ($k in $rules.Keys) {
      $okC = ($gotMap[$k] -eq $rules[$k])
      $cAssert += [ordered]@{ metric = $k; expected = $rules[$k]; actual = $gotMap[$k]; pass = $okC }
      Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $rules[$k], $gotMap[$k], $(if ($okC) { 'PASS' } else { 'FAIL' }))
      if (-not $okC) { throw "断言失败: $k" }
    }
    $report.steps += [ordered]@{ stage = 'assert-connect'; ok = $true; items = $cAssert }
  }
  # 第二级校验：EDA 原生 DRC（只把非结构性违规计入判定，Import Changes 结构性差异原样记录）
  $drc = ($report.steps | Where-Object { $_.stage -eq '09_drc.js' }).value
  if ($drc) {
    $dAssert = @()
    $dRules = [ordered]@{ drcPhysicalViolations = 0 }
    $dGot = [ordered]@{ drcPhysicalViolations = $drc.physicalViolationCount }
    foreach ($k in $dRules.Keys) {
      $okD = ($dGot[$k] -eq $dRules[$k])
      $dAssert += [ordered]@{ metric = $k; expected = $dRules[$k]; actual = $dGot[$k]; pass = $okD; note = $drc.structuralNote }
      Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $dRules[$k], $dGot[$k], $(if ($okD) { 'PASS' } else { 'FAIL' }))
      if (-not $okD) { throw "断言失败: $k" }
    }
    $report.steps += [ordered]@{ stage = 'assert-drc'; ok = $true; items = $dAssert }
  }
  # 第三级校验：独立几何自检
  $geom = ($report.steps | Where-Object { $_.stage -eq '10_geom_check.js' }).value
  if ($geom) {
    $gAssert = @()
    $gRules = [ordered]@{
      geomIssueCount          = 0
      minPadClearanceMmAtLeast = 0.2
      isolationClearanceMmAtLeast = 3.0
    }
    $gGot = [ordered]@{
      geomIssueCount          = $geom.issueCount
      minPadClearanceMmAtLeast = $geom.minClearanceMm
      isolationClearanceMmAtLeast = $geom.isolationClearanceMm
    }
    foreach ($k in $gRules.Keys) {
      $okG = if ($k -like '*AtLeast') { $gGot[$k] -ge $gRules[$k] } else { $gGot[$k] -eq $gRules[$k] }
      $gAssert += [ordered]@{ metric = $k; expected = $gRules[$k]; actual = $gGot[$k]; pass = $okG }
      Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $gRules[$k], $gGot[$k], $(if ($okG) { 'PASS' } else { 'FAIL' }))
      if (-not $okG) { throw "断言失败: $k" }
    }
    $report.steps += [ordered]@{ stage = 'assert-geom'; ok = $true; items = $gAssert }
  }
  # 制造文件导出（Gerber / 坐标 / BOM / 网表）
  $export = ($report.steps | Where-Object { $_.stage -eq '11_export.js' }).value
  if ($export) {
    $mDir = Join-Path $OutDir 'manufacture'
    $eAssert = @()
    foreach ($f in @('gerber.zip', 'pick-and-place.xlsx', 'bom.xlsx', 'netlist.net')) {
      $p = Join-Path $mDir $f
      $exists = Test-Path -LiteralPath $p
      $size = if ($exists) { (Get-Item -LiteralPath $p).Length } else { 0 }
      $okE = $exists -and $size -gt 0
      $eAssert += [ordered]@{ metric = "file:$f"; expected = '>0 bytes'; actual = "$size bytes"; pass = $okE }
      Log ("assert file {0}: {1} bytes => {2}" -f $f, $size, $(if ($okE) { 'PASS' } else { 'FAIL' }))
      if (-not $okE) { throw "断言失败: 制造文件缺失 $f" }
    }
    $report.steps += [ordered]@{ stage = 'assert-export'; ok = $true; items = $eAssert }
  }
  $report.assertions = @($report.steps | Where-Object { $_.items } | ForEach-Object { $_.items })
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
  Log ("verdict={0} steps={1} asserts={2} failed={3}" -f $report.verdict, @($report.steps).Count, @($report.assertions).Count, @($report.assertions | Where-Object { -not $_.pass }).Count)
  # 收尾：销毁本次 CLI 开的编辑器窗口，避免批量回归时窗口/renderer 泄漏把 EDA 拖死
  if ($sid) {
    try { Run-Lceda @('session', 'close', '--session', "$sid", '--destroy', 'true') | Out-Null; Log "session closed (destroy): $sid" }
    catch { Log "session close 失败（忽略）: $($_.Exception.Message)" }
  }
}
exit $exit
