#requires -Version 7
<#
  case01-wifi-relay-smt 走“板内成对文档 + importChanges(force)”路线（route B）
  与 run.ps1（route A，API 直接落件 + 手工挂网）的区别：
    · 00b_bootstrap_board.js 用 dmt_Board.createBoard() 建出成对的原理图/PCB
    · 06b_pcb_import.js 用 pcb_Document.importChanges(原理图UUID, force) 让 EDA 自己把 30 颗器件与 27 条网络导入 PCB
    · 07b_pcb_place_imported.js 只 modify 坐标（不重建器件），保留与原理图的关联
  预期收益：PCB 侧不再出现 “Import Changes / Netlist Error” 结构性差异，网表来自原理图而不是手工写焊盘。
  用法：pwsh -File .\cases\case01-wifi-relay-smt\run-linked.ps1 [-Route] [-Attempts 3] [-Headless]
        -Route 追加布线段（39 A6 隔离模型 → 35 清布线 → 34 COMPLETION 自动布线 → 36 独立几何自检，最多 -Attempts 轮择优），
        并把产物落到 outputs\case01-wifi-relay-smt-linked-routed\，与未布线的 route B 证据分开存放。
#>
param(
  [string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
  [string]$CaseId   = '',
  [switch]$Route,
  [int]$Attempts = 4,
  [switch]$KeepSession,
  [switch]$Headless
)
if (-not $CaseId) { $CaseId = if ($Route) { 'case01-wifi-relay-smt-linked-routed' } else { 'case01-wifi-relay-smt-linked' } }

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
  Log ('CLI> lceda-pro ' + ($CliArgs -join ' '))
  # 过滤掉 Chromium crashpad 的 stderr 噪音，日志只留真信封
  $clean = (($raw -split "`r?`n") | Where-Object { $_ -notmatch 'crashpad|TransactNamedPipe' }) -join ' | '
  Log ('OUT> ' + ((($clean -replace "`r`n", ' | ').Trim()) -replace '(?s)^(.{0,500}).*$', '$1'))
  if (-not $res) { throw "CLI 未返回 JSON 信封: $raw" }
  return [pscustomobject]@{ raw = $raw; json = $res; ok = ($res.ok -eq $true) }
}

$report = [ordered]@{ case = $CaseId; route = 'B-board-import'; startedAt = $stamp; cli = $null; steps = @(); verdict = 'FAIL' }
$exit = 1
$sid = $null

try {
  $doctor = Run-Lceda @('doctor')
  if (-not $doctor.ok) { throw 'doctor 失败' }
  $report.cli = $doctor.json.value

  $openArgs = @('open'); if ($Headless) { $openArgs += @('--headless', 'true') }
  $open = Run-Lceda $openArgs
  $sid = if ($open.json.value -is [string]) { $open.json.value } else { $open.json.value.sessionId }
  if (-not $sid) { throw '未能取得 session id' }
  $sid = "$sid".Trim()
  Log "session=$sid"
  $report.steps += [ordered]@{ stage = 'open'; ok = $true; session = "$sid" }

  $lockArgs = @{ locked = [ordered]@{ U1 = 'C82891'; U2 = 'C84681'; U3 = 'C3025164' };
                 clause_map = @{ U1 = 'CL-01/CL-19'; U2 = 'CL-06'; U3 = 'CL-21' };
                 project_label = 'wifi-relay-smt-case01-linked'; strict = $true } | ConvertTo-Json -Depth 5 -Compress
  $stages = @('00b_bootstrap_board.js','01_place.js','03_place_passives.js','02_pinmap.js','04_netlist.js','05_connect.js',
              '13_lock_check.js','06b_pcb_import.js','07b_pcb_place_imported.js','38_nudge_component.js',
              '08_pcb_outline.js','09_drc.js','10_geom_check.js')
  $pinmap = $null; $netlist = $null; $connect = $null; $drc = $null; $geom = $null
  foreach ($s in $stages) {
    $codeFile = Join-Path $RepoRoot ('skill\agent\' + $s)
    if (-not (Test-Path -LiteralPath $codeFile)) { throw "缺少脚本: $codeFile" }
    $stageArgs = if ($s -eq '02_pinmap.js') { '{"project_name":"wifi-relay-smt-case01","expect_components":30}' }
                 elseif ($s -eq '13_lock_check.js') { $lockArgs }
                 elseif ($s -eq '38_nudge_component.js') { '{"designator":"R1","dxMm":0.7,"dyMm":0}' }
                 elseif ($s -eq '11_export.js' -or $s -eq '12_sch_png.js') {
                   $mOut = Join-Path $OutDir 'manufacture'
                   New-Item -ItemType Directory -Force -Path $mOut | Out-Null
                   (@{ out_dir = $mOut } | ConvertTo-Json -Compress)
                 }
                 else { '{"project_name":"wifi-relay-smt-case01"}' }
    $r = Run-Lceda @('invoke', '--session', "$sid", '--code-file', $codeFile, '--timeout', '180000', '--args', $stageArgs)
    if (-not $r.ok) { throw "stage $s 失败: $($r.json.error.message)" }
    $v = $r.json.value
    if ($s -eq '04_netlist.js' -and $v.netlistText) {
      $trim = $v.PSObject.Copy(); $trim.PSObject.Properties.Remove('netlistText'); $v = $trim
    }
    $report.steps += [ordered]@{ stage = $s; ok = $true; value = $v }
    switch ($s) {
      '02_pinmap.js' {
        $pinmap = $r.json.value
        $pinmap | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutDir 'pinmap.json') -Encoding utf8
        Log "pinmap.json 已写入，器件数=$($pinmap.componentCount)"
      }
      '04_netlist.js' {
        $netlist = $r.json.value
        if ($v.netlistText) { Set-Content -LiteralPath (Join-Path $OutDir 'netlist-Protel2.txt') -Value $v.netlistText -Encoding utf8 -NoNewline }
        Log ("netlist: netCount={0}" -f $netlist.netCount)
      }
      '05_connect.js' {
        $connect = $r.json.value
        Log ("connect: 标签计划={0} 已创建={1} 回读网络数={2}" -f $connect.labelPlanned, $connect.labelCreated, $connect.readbackNetCount)
      }
      '13_lock_check.js' {
        $lock = $r.json.value
        Log ("lock-check: 锁定条目={0} 画布读到器件={1} 违规={2} => {3}" -f $lock.checkedCount, $lock.observedDesignators, @($lock.violations).Count, $(if ($lock.ok) { 'PASS' } else { 'FAIL' }))
      }
      '06b_pcb_import.js' {
        Log ("import: imported={0} comps={1} pads={2} padsWithNet={3} nets={4}" -f $r.json.value.imported, $r.json.value.after.comps, $r.json.value.after.pads, $r.json.value.after.padsWithNet, $r.json.value.after.nets)
      }
      '09_drc.js' {
        $drc = $r.json.value
        Log ("drc: 电气违规={0} 未连通={1} 结构性={2} 总数={3}" -f $drc.physicalViolationCount, $drc.unconnectedCount, @($drc.structuralErrors).Count, $drc.totalCount)
      }
      '10_geom_check.js' {
        $geom = $r.json.value
        Log ("geom: issueCount={0} minClearanceMm={1} isolationClearanceMm={2}" -f $geom.issueCount, $geom.minClearanceMm, $geom.isolationClearanceMm)
      }
    }
  }

  function Invoke-Stage([string]$name, [string]$stageArgs, [int]$timeoutMs = 180000) {
    $codeFile = Join-Path $RepoRoot ('skill\agent\' + $name)
    if (-not (Test-Path -LiteralPath $codeFile)) { throw "缺少脚本: $codeFile" }
    $r = Run-Lceda @('invoke', '--session', "$sid", '--code-file', $codeFile, '--timeout', "$timeoutMs", '--args', $stageArgs)
    if ($r.ok -ne $true) { throw "stage $name 失败: $($r.json.error.message)" }
    return $r.json.value
  }

  # 可选：布线段（route B 的板是未布线的，要拿到与 v3 同等完成度必须走这一段）
  if ($Route) {
    # A6 隔离模型：删全局隔离带 → U5 一次侧/二次侧槽 + K1 线圈/触点槽，并把 K1 焊盘缩到 80mil
    $iso = Invoke-Stage '39_fix_isolation_model.js' '{"padShrinkMil":80}'
    $report.steps += [ordered]@{ stage = '39_fix_isolation_model.js'; ok = $true; value = $iso }
    Log ("isolation-model: polylineCount={0} slots={1} deleted={2}" -f $iso.polylineCount, @($iso.steps[2].createdSlots).Count, @($iso.steps[1].deletedGlobalSlot).Count)

    $routeTries = @()
    $audits = @{}
    $chosen = 0
    for ($i = 1; $i -le $Attempts; $i++) {
      Log "round $i 开始：清布线"
      $clear = Invoke-Stage '35_pcb_keepout.js' '{"clearRouting":true}'
      Log ("round " + $i + " clear: " + ($clear.afterClear | ConvertTo-Json -Compress))
      $routeRes = Invoke-Stage '34_auto_route.js' '{"pollSec":5,"maxWaitSec":600,"save":true,"optimization":"COMPLETION"}'
      Log ("round " + $i + " route: state=" + [string]$routeRes.status.state + " waited=" + [string]$routeRes.waitedSec + "s nets=" + [string]$routeRes.netsWithLength + "/" + [string]$routeRes.netsTotal)
      $auditRes = Invoke-Stage '36_route_audit.js' '{}'
      $audits[$i] = $auditRes
      $t = [ordered]@{}
      $t.attempt = $i
      $t.verdict = [string]$auditRes.verdict
      $t.ratline = [int]$auditRes.ratline.total
      $t.slotCrossing = [int]$auditRes.isoSlot.crossingTracks
      $t.antennaHits = [int]$auditRes.antennaKeepout.hits
      $t.hvToLvMm = $auditRes.hvToLv.minClearanceMm
      $t.hvToLvViolations = [int]$auditRes.hvToLv.violations
      $t.hvBlockedBySlot = [bool]$auditRes.hvToLv.blocked
      $t.sameLayerMm = $auditRes.sameLayerMin.minClearanceMm
      $t.drcTotal = [int]$auditRes.drc.totalCount
      $t.trackCount = [int]$auditRes.trackCount
      $t.viaCount = [int]$auditRes.viaCount
      $routeTries += $t
      Log ("round " + $i + " audit: verdict=" + $t.verdict + " ratline=" + $t.ratline + " slotCross=" + $t.slotCrossing + " antenna=" + $t.antennaHits + " hvToLv=" + [string]$t.hvToLvMm + "(viol " + $t.hvToLvViolations + ") sameLayer=" + [string]$t.sameLayerMm + " drc=" + $t.drcTotal + " tracks=" + $t.trackCount + " vias=" + $t.viaCount)
      if ($t.verdict -eq 'PASS' -and $t.ratline -eq 0 -and $t.slotCrossing -eq 0 -and $t.antennaHits -eq 0 -and $t.hvToLvViolations -eq 0 -and $t.drcTotal -eq 0) {
        $chosen = $i; Log "round $i 达标（含原生 DRC=0），停止重布"; break
      }
      Log "round $i 未达标（drc=$($t.drcTotal)），继续下一轮"
    }
    if ($chosen -eq 0) {
      $chosen = (($routeTries | Sort-Object drcTotal, ratline, hvToLvViolations | Select-Object -First 1).attempt)
      Log "多轮均未做到 DRC=0，退化择优：选 round $chosen（drc=$(($routeTries | Where-Object { $_.attempt -eq $chosen }).drcTotal)）"
    }
    $bestAudit = $audits[[int]$chosen]
    $report.routing = [ordered]@{ attempts = $routeTries; chosen = $chosen }
    New-Item -ItemType Directory -Force -Path (Join-Path $OutDir 'routing') | Out-Null
    $bestAudit | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutDir 'routing\audit-route-b.json') -Encoding utf8
    $routeTries | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $OutDir 'routing\best-of-attempts-route-b.json') -Encoding utf8
    $chosenTry = $routeTries | Where-Object { $_.attempt -eq $chosen } | Select-Object -First 1
    $report.steps += [ordered]@{ stage = '36_route_audit.js'; ok = ($chosenTry.verdict -eq 'PASS'); value = $chosenTry }

    # 布线后再复核一次原生 DRC（此时不该再有未连通）
    $drcPost = Invoke-Stage '09_drc.js' '{}'
    $report.steps += [ordered]@{ stage = '09_drc-post-route'; ok = $true; value = $drcPost }
    Log ("drc-post: 电气违规=" + [string]$drcPost.physicalViolationCount + " 未连通=" + [string]$drcPost.unconnectedCount + " 结构性=" + [string]@($drcPost.structuralErrors).Count + " 总数=" + [string]$drcPost.totalCount)
  }

  # 制造文件 + 原理图 PNG（放在最后，确保导的是最终板况）
  $mOutDir = Join-Path $OutDir 'manufacture'
  New-Item -ItemType Directory -Force -Path $mOutDir | Out-Null
  $expArgs = (@{ out_dir = $mOutDir } | ConvertTo-Json -Compress)
  $export = Invoke-Stage '11_export.js' $expArgs
  $report.steps += [ordered]@{ stage = '11_export.js'; ok = $true; value = $export }
  Log ("export: {0}" -f (($export.savedFiles) -join ','))
  $png = Invoke-Stage '12_sch_png.js' $expArgs
  $report.steps += [ordered]@{ stage = '12_sch_png.js'; ok = $true; value = $png }
  Log ("sch-png: {0} pages={1}" -f $png.saved, $png.pageCount)

  # 一级：format validate
  $boot = ($report.steps | Where-Object { $_.stage -eq '00b_bootstrap_board.js' }).value
  $files = @()
  $nameKeys = @([string]$boot.projectNameUsed, [string]$boot.friendlyNameUsed) | Where-Object { $_ }
  foreach ($p in @($boot.projectPaths)) {
    $pathStr = if ($p -is [string]) { $p } elseif ($p.path) { $p.path } else { $null }
    if (-not $pathStr -or -not (Test-Path -LiteralPath $pathStr)) { continue }
    # 只校验本次运行新建的那个工程目录（历史上同名的 2026xxxx 残留副本不参与，避免把旧工程一起拉进来）
    $dirs = Get-ChildItem -LiteralPath $pathStr -Directory -ErrorAction SilentlyContinue | Where-Object {
      $d = $_; $h = $false
      foreach ($k in $nameKeys) { if ($k -and $d.Name -like "*$k*") { $h = $true } }
      $h
    } | Sort-Object CreationTime -Descending | Select-Object -First 1
    if ($dirs) { $files += Get-ChildItem -LiteralPath $dirs.FullName -Recurse -Include *.esch2, *.epcb2 -ErrorAction SilentlyContinue }
  }
  $fmt = @()
  foreach ($f in $files) {
    $v = Run-Lceda @('format', 'validate', '--file', $f.FullName)
    $fmt += [ordered]@{ file = $f.FullName; ok = $v.ok; problems = $v.json.value.problems }
    if (-not $v.ok) { throw "format validate 失败: $($f.Name)" }
  }
  $report.steps += [ordered]@{ stage = 'format-validate'; ok = $true; fileCount = $fmt.Count; files = $fmt }

  # 机器量化断言
  $exp = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'expected.json') -Raw -Encoding utf8 | ConvertFrom-Json
  $placeStep = ($report.steps | Where-Object { $_.stage -eq '01_place.js' }).value
  $passiveStep = ($report.steps | Where-Object { $_.stage -eq '03_place_passives.js' }).value
  $netCountPin = ($pinmap.pinmap | ForEach-Object { $_.pins } | Where-Object { $_.net } | Select-Object -ExpandProperty net -Unique).Count
  $actual = [ordered]@{
    componentCount     = $pinmap.componentCount
    componentsWithPins = $pinmap.componentsWithPins
    placedPrimaryParts = $placeStep.placedCount
    passivePlaced      = $passiveStep.placedCount
    netCount           = $netCountPin
  }
  $assert = @()
  foreach ($p in $exp.stage1.PSObject.Properties) {
    $k = $p.Name; $want = $p.Value; $ok = ($actual[$k] -eq $want)
    $assert += [ordered]@{ metric = $k; expected = $want; actual = $actual[$k]; pass = $ok }
    Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $want, $actual[$k], $(if ($ok) { 'PASS' } else { 'FAIL' }))
    if (-not $ok) { throw "断言失败: $k" }
  }
  # PCB 侧导入结果断言（与原理图器件/网络一致）
  $imp = ($report.steps | Where-Object { $_.stage -eq '06b_pcb_import.js' }).value
  foreach ($c in $imp.checks) {
    $assert += [ordered]@{ metric = ('pcb.' + $c.metric); expected = $c.expected; actual = $c.actual; pass = $c.pass }
    Log ("assert pcb.{0}: expected={1} actual={2} => {3}" -f $c.metric, $c.expected, $c.actual, $(if ($c.pass) { 'PASS' } else { 'FAIL' }))
    if (-not $c.pass) { throw "断言失败: pcb.$($c.metric)" }
  }
  # 连通性断言
  $cAssert = @()
  foreach ($k in @('labelPlanned', 'readbackNets', 'isolationCl15', 'isolationNg09')) {
    $want = if ($k -eq 'labelPlanned') { $exp.stage2.connect.labelPlanned } elseif ($k -eq 'readbackNets') { $exp.stage2.netCount } else { 'PASS' }
    $got = if ($k -eq 'labelPlanned') { $connect.labelPlanned } elseif ($k -eq 'readbackNets') { $connect.readbackNetCount } elseif ($k -eq 'isolationCl15') { $connect.isolation.cl15 } else { $connect.isolation.ng09 }
    $ok = ($got -eq $want)
    $cAssert += [ordered]@{ metric = $k; expected = $want; actual = $got; pass = $ok }
    Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $want, $got, $(if ($ok) { 'PASS' } else { 'FAIL' }))
    if (-not $ok) { throw "断言失败: $k" }
  }
  $report.steps += [ordered]@{ stage = 'assert-connect'; ok = $true; items = $cAssert }
  # DRC 断言：电气违规 0、结构性差异 0（未连通按布线前状态单列记录）
  $dAssert = @(
    [ordered]@{ metric = 'drcPhysicalViolations'; expected = 0; actual = $drc.physicalViolationCount; pass = ($drc.physicalViolationCount -eq 0) },
    [ordered]@{ metric = 'drcStructuralErrors'; expected = 0; actual = @($drc.structuralErrors).Count; pass = (@($drc.structuralErrors).Count -eq 0) }
  )
  foreach ($a in $dAssert) {
    Log ("assert {0}: expected={1} actual={2} => {3}" -f $a.metric, $a.expected, $a.actual, $(if ($a.pass) { 'PASS' } else { 'FAIL' }))
    if (-not $a.pass) { throw "断言失败: $($a.metric)" }
  }
  $dAssert += [ordered]@{ metric = 'drcUnconnectedBeforeRouting'; expected = 'recorded'; actual = $drc.unconnectedCount; pass = $true }
  $report.steps += [ordered]@{ stage = 'assert-drc'; ok = $true; items = $dAssert }
  # 几何断言
  $gAssert = @()
  foreach ($k in @('geomIssueCount', 'minPadClearanceMmAtLeast', 'isolationClearanceMmAtLeast')) {
    $want = if ($k -eq 'geomIssueCount') { 0 } elseif ($k -eq 'minPadClearanceMmAtLeast') { 0.2 } else { 3.0 }
    $got = if ($k -eq 'geomIssueCount') { $geom.issueCount } elseif ($k -eq 'minPadClearanceMmAtLeast') { $geom.minClearanceMm } else { $geom.isolationClearanceMm }
    $ok = if ($k -like '*AtLeast') { $got -ge $want } else { $got -eq $want }
    $gAssert += [ordered]@{ metric = $k; expected = $want; actual = $got; pass = $ok }
    Log ("assert {0}: expected={1} actual={2} => {3}" -f $k, $want, $got, $(if ($ok) { 'PASS' } else { 'FAIL' }))
    if (-not $ok) { throw "断言失败: $k" }
  }
  $report.steps += [ordered]@{ stage = 'assert-geom'; ok = $true; items = $gAssert }
  # 布线段断言（仅 -Route）
  if ($Route) {
    $auditStep = ($report.steps | Where-Object { $_.stage -eq '36_route_audit.js' }).value
    $drcPost = ($report.steps | Where-Object { $_.stage -eq '09_drc-post-route' }).value
    $rAssert = @()
    $checks = @(
      @{ m = 'auditVerdict'; want = 'PASS'; got = $auditStep.verdict; cmp = 'eq' },
      @{ m = 'ratlineTotal'; want = 0; got = $auditStep.ratline; cmp = 'eq' },
      @{ m = 'slotCrossing'; want = 0; got = $auditStep.slotCrossing; cmp = 'eq' },
      @{ m = 'antennaHits'; want = 0; got = $auditStep.antennaHits; cmp = 'eq' },
      @{ m = 'hvToLvViolations'; want = 0; got = $auditStep.hvToLvViolations; cmp = 'eq' },
      @{ m = 'hvToLvMmAtLeast'; want = 2.5; got = $auditStep.hvToLvMm; cmp = 'ge' },
      @{ m = 'drcPostPhysical'; want = 0; got = $drcPost.physicalViolationCount; cmp = 'eq' },
      @{ m = 'drcPostStructural'; want = 0; got = @($drcPost.structuralErrors).Count; cmp = 'eq' },
      @{ m = 'drcPostUnconnected'; want = 0; got = $drcPost.unconnectedCount; cmp = 'eq' }
    )
    foreach ($c in $checks) {
      $okR = if ($c.cmp -eq 'ge') { $c.got -ge $c.want } else { $c.got -eq $c.want }
      $rAssert += [ordered]@{ metric = $c.m; expected = $c.want; actual = $c.got; pass = $okR }
      Log ("assert {0}: expected={1} actual={2} => {3}" -f $c.m, $c.want, $c.got, $(if ($okR) { 'PASS' } else { 'FAIL' }))
      if (-not $okR) { throw "断言失败: $($c.m)" }
    }
    $report.steps += [ordered]@{ stage = 'assert-route'; ok = $true; items = $rAssert }
  }
  # 制造文件
  $export = ($report.steps | Where-Object { $_.stage -eq '11_export.js' }).value
  if ($export) {
    $mDir = if ($export.outDir) { $export.outDir } else { Join-Path $OutDir 'manufacture' }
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
  $where = ''
  try { $where = ' @line ' + $_.InvocationInfo.ScriptLineNumber + ' in: ' + ($_.InvocationInfo.MyCommand -replace "`n", ' ') } catch {}
  $detail = ''
  try { $detail = ' | type=' + $_.Exception.GetType().FullName + ' | cat=' + $_.CategoryInfo + ' | target=' + ($_.TargetObject -as [string]) + ' | stack=' + ($_.ScriptStackTrace -replace "`n", ' <- ') } catch {}
  Log ('FAIL> ' + $_.Exception.Message + $where + $detail)
  $report.error = ($_.Exception.Message + $where + $detail)
  $exit = 1
}
finally {
  $report.endedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  $report | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath (Join-Path $OutDir 'report.json') -Encoding utf8
  $md = @("# case01（route B：板内成对文档 + importChanges）运行报告", "", "- 结论：**$($report.verdict)**", "- 开始：$($report.startedAt)", "- 结束：$($report.endedAt)", "", '## 步骤', '')
  foreach ($s in $report.steps) { $md += ('- {0} — {1}' -f $s.stage, $(if ($s.ok) { 'PASS' } else { 'FAIL' })) }
  if ($report.error) { $md += @('', '## 失败原因', '', '```', $report.error, '```') }
  $md | Set-Content -LiteralPath (Join-Path $OutDir 'report.md') -Encoding utf8
  Log "report.json / report.md -> $OutDir"
  Log ("verdict={0} steps={1} asserts={2} failed={3}" -f $report.verdict, @($report.steps).Count, @($report.assertions).Count, @($report.assertions | Where-Object { -not $_.pass }).Count)
  if ($sid) {
    if ($KeepSession) { Log "session kept (KeepSession): $sid  （录屏收尾要用这块板的窗口，用完手动 session close）" }
    else {
      try { Run-Lceda @('session', 'close', '--session', "$sid", '--destroy', 'true') | Out-Null; Log "session closed (destroy): $sid" } catch { Log "session close 失败（忽略）: $($_.Exception.Message)" }
    }
  }
}
exit $exit
