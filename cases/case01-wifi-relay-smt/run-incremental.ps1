#requires -Version 7
<#
  case01 增量改版运行脚本（A5：加载旧 eprj3 + 局部补丁，不重建工程）
  用法：pwsh -File .\cases\case01-wifi-relay-smt\run-incremental.ps1
        pwsh -File .\cases\case01-wifi-relay-smt\run-incremental.ps1 -NewW 99 -NewH 69
  前置：基线工程目录必须存在（默认取最近一轮 stage-1 生成的 20261224221610 版）
  流程：复制基线 → open --path（不新建工程） → 30 快照 → 31 打补丁 → 13 逐条复验锁
        → 30 二次快照（同时重新激活 PCB） → 09 DRC → 10 几何自检 → 11 导出 v2 制造文件
        → 机器量化断言（板框尺寸/器件/网表指纹/DRC/几何/导出一致性） → 变更对照表
#>
param(
  [string]$RepoRoot    = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
  [string]$CaseId      = 'case01-wifi-relay-smt',
  [string]$BaselineEprj = 'D:\LCEDA-Pro\projects\WiFi远程控制灯开关设置_SMT版 20261224221610\WiFi远程控制灯开关设置_SMT版 20261224221610.eprj3',
  [string]$WorkName    = 'WiFi远程控制灯开关设置_SMT版 v2 20261225',
  [double]$NewW        = 98,
  [double]$NewH        = 68,
  [switch]$Headless
)

$ErrorActionPreference = 'Stop'
$exe    = 'D:\lceda-pro\lceda-pro.exe'
$stamp  = Get-Date -Format 'yyyyMMdd_HHmmss'
$LogDir = Join-Path $RepoRoot 'logs'
$VersionDirName = ('v2-{0}x{1}' -f [int]$NewW, [int]$NewH)
$OutDir = Join-Path $RepoRoot (Join-Path ('outputs\' + $CaseId) $VersionDirName)
New-Item -ItemType Directory -Force -Path $LogDir, $OutDir, (Join-Path $OutDir 'manufacture') | Out-Null
$LogFile = Join-Path $LogDir ("$CaseId-incremental-$stamp.log")

function Log([string]$m) {
  $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $m
  Add-Content -LiteralPath $LogFile -Value $line -Encoding utf8
  Write-Host $line
}
function Run-Cli([string[]]$CliArgs) {
  $raw = (& $exe @CliArgs 2>&1 | Out-String)
  $jsonLine = $null
  foreach ($line in ($raw -split "`n")) { $t = $line.Trim(); if ($t.StartsWith('{"ok"')) { $jsonLine = $t; break } }
  if (-not $jsonLine) { throw "CLI 未返回 JSON 信封: $raw" }
  $res = $jsonLine | ConvertFrom-Json
  Log ('CLI> lceda-pro ' + ($CliArgs -join ' '))
  Log ('OUT> ' + ((($raw -replace "`r`n", ' | ').Trim()) -replace '(?s)^(.{0,400}).*$', '$1'))
  return [pscustomobject]@{ json = $res; ok = ($res.ok -eq $true) }
}
function Invoke-Stage([string]$session, [string]$file, [hashtable]$argv) {
  $argsJson = ($argv | ConvertTo-Json -Depth 5 -Compress)
  $r = Run-Cli @('invoke', '--session', $session, '--code-file', $file, '--timeout', '240000', '--args', $argsJson)
  if (-not $r.ok) { throw ("stage " + (Split-Path -Leaf $file) + " 失败: " + $r.json.error.message) }
  return $r.json.value
}

$report = [ordered]@{
  case = $CaseId; mode = 'incremental'; startedAt = $stamp; baseline = $BaselineEprj; workProject = $null
  patch = $null; steps = @(); assertions = @(); changes = $null; verdict = 'FAIL'
}
$exit = 1
$sid = $null

try {
  # ---- 0 环境探针 ----
  $doctor = Run-Cli @('doctor')
  if (-not $doctor.ok) { throw 'doctor 失败' }
  $report.cli = $doctor.json.value

  if (-not (Test-Path -LiteralPath $BaselineEprj)) { throw "基线工程不存在：$BaselineEprj" }

  # ---- 1 复制基线为工作副本（不动基线，改版只发生在副本上） ----
  $baseDir   = Split-Path -Parent $BaselineEprj
  $baseFile  = Split-Path -Leaf $BaselineEprj
  $projRoot  = Split-Path -Parent $baseDir
  $workDir   = Join-Path $projRoot $WorkName
  if (Test-Path -LiteralPath $workDir) {
    Log ("工作副本已存在，重建：" + $workDir)
    Remove-Item -LiteralPath $workDir -Recurse -Force
  }
  Copy-Item -LiteralPath $baseDir -Destination $workDir -Recurse -Force
  $oldE = Join-Path $workDir $baseFile
  $newE = Join-Path $workDir ($WorkName + '.eprj3')
  if (Test-Path -LiteralPath $oldE) { Rename-Item -LiteralPath $oldE -NewName ($WorkName + '.eprj3') }
  if (-not (Test-Path -LiteralPath $newE)) { throw "工作副本 eprj3 缺失：$newE" }
  $report.workProject = $newE
  Log ("基线复制完成：$newE")

  # ---- 2 打开既有工程（注意：不是 createProject，是 open --path） ----
  $openArgs = @('open', '--path', $newE); if ($Headless) { $openArgs += @('--headless', 'true') }
  $open = Run-Cli $openArgs
  $sid = if ($open.json.value -is [string]) { $open.json.value } else { $open.json.value.sessionId }
  if (-not $sid) { throw '未能取得 session id' }
  $sid = "$sid".Trim()
  Log "session=$sid（打开既有工程，非新建）"
  $report.steps += [ordered]@{ stage = 'open --path'; ok = $true; session = $sid }

  # ---- 3 改版前快照 ----
  $before = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\30_incr_open.js') @{ tag = 'before'; expect_components = 30 }
  $before | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $OutDir 'incremental-before.json') -Encoding utf8
  $report.steps += [ordered]@{ stage = '30_incr_open(before)'; ok = $true; value = $before }
  Log ("before: comps={0} nets={1} fp={2} board={3}x{4}mm pads={5}" -f $before.componentCount, $before.netCount, $before.netFingerprint, $before.pcb.boardMm.w, $before.pcb.boardMm.h, $before.pcb.padCount)

  # ---- 4 打补丁（只动非锁定项：板框尺寸，CL-23 允许缩小） ----
  $patch = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\31_incr_patch.js') @{ new_w_mm = $NewW; new_h_mm = $NewH; old_w_mm = $before.pcb.boardMm.w; old_h_mm = $before.pcb.boardMm.h }
  $patch | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $OutDir 'patch.json') -Encoding utf8
  $report.patch = $patch
  $report.steps += [ordered]@{ stage = '31_incr_patch'; ok = $true; value = $patch }
  Log ("patch: {0}x{1} -> {2}x{3}mm outlineId={4} 图元数 {5}->{6} 槽未变={7}" -f $patch.beforeMm.w, $patch.beforeMm.h, $patch.afterMm.w, $patch.afterMm.h, $patch.outlinePrimitiveId, $patch.primitiveCountBefore, $patch.primitiveCountAfter, $patch.slotUnchanged)

  # ---- 5 逐条复验约束锁（锁表与 stage-1 完全一致） ----
  $lockArgs = @{ locked = [ordered]@{ U1 = 'C82891'; U2 = 'C84681'; U3 = 'C3025164' };
                 clause_map = @{ U1 = 'CL-01/CL-19'; U2 = 'CL-06'; U3 = 'CL-21' };
                 project_label = 'wifi-relay-smt-case01(v2)'; strict = $true }
  $lock = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\13_lock_check.js') $lockArgs
  $lock | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $OutDir 'lock-check.json') -Encoding utf8
  $report.steps += [ordered]@{ stage = '13_lock_check'; ok = $true; value = $lock }
  Log ("lock-check: 锁定条目={0} 画布读到器件={1} 违规={2} => {3}" -f $lock.checkedCount, $lock.observedDesignators, @($lock.violations).Count, $(if ($lock.ok) { 'PASS' } else { 'FAIL' }))
  if (-not $lock.ok) { throw 'ASSERT_FAIL LOCK_VIOLATION_AFTER_PATCH' }

  # ---- 6 改版后快照（顺带把 PCB 文档重新激活，供下面三级校验使用） ----
  $after = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\30_incr_open.js') @{ tag = 'after'; expect_components = 30 }
  $after | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $OutDir 'incremental-after.json') -Encoding utf8
  $report.steps += [ordered]@{ stage = '30_incr_open(after)'; ok = $true; value = $after }
  Log ("after: comps={0} nets={1} fp={2} board={3}x{4}mm pads={5}" -f $after.componentCount, $after.netCount, $after.netFingerprint, $after.pcb.boardMm.w, $after.pcb.boardMm.h, $after.pcb.padCount)

  # ---- 7 三段校验中的后两级（结构级已由 open 早于任何改动完成，此处用 format validate 复核 eprj3 源） ----
  $fmtFiles = @(Get-ChildItem -LiteralPath $workDir -Recurse -Include *.esch2, *.epcb2 -File -ErrorAction SilentlyContinue)
  $fmt = @()
  foreach ($f in $fmtFiles) {
    $v = Run-Cli @('format', 'validate', '--file', $f.FullName)
    $fmt += [ordered]@{ file = $f.FullName; ok = $v.ok; problems = $v.json.value.problems }
    if (-not $v.ok) { throw ("format validate 失败: " + $f.Name) }
  }
  $report.steps += [ordered]@{ stage = 'format-validate'; ok = $true; fileCount = $fmt.Count; files = $fmt }
  Log ("format-validate: {0} 个源文件全部通过" -f $fmt.Count)

  $drc = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\09_drc.js') @{ project_name = 'wifi-relay-smt-case01-v2' }
  $report.steps += [ordered]@{ stage = '09_drc.js'; ok = $true; value = $drc }
  Log ("drc: 结构性={0} 物理违规={1}" -f $drc.structuralCount, $drc.physicalViolationCount)

  $geom = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\10_geom_check.js') @{ project_name = 'wifi-relay-smt-case01-v2' }
  $report.steps += [ordered]@{ stage = '10_geom_check.js'; ok = $true; value = $geom }
  Log ("geom: 问题={0} 最小焊盘间距={1}mm 强弱电={2}mm" -f $geom.issueCount, $geom.minClearanceMm, $geom.isolationClearanceMm)

  # ---- 8 导出 v2 制造文件 ----
  $export = Invoke-Stage $sid (Join-Path $RepoRoot 'skill\agent\11_export.js') @{ out_dir = (Join-Path $OutDir 'manufacture') }
  $report.steps += [ordered]@{ stage = '11_export.js'; ok = $true; value = $export }
  Log ("export: " + ($export.savedFiles -join ', '))

  # ---- 9 机器量化断言 ----
  $a = @()
  $assert = {
    param($metric, $expected, $actual, $pass, $note)
    $script:a += [ordered]@{ metric = $metric; expected = $expected; actual = $actual; pass = [bool]$pass; note = $note }
    Log ("assert {0}: expected={1} actual={2} => {3}" -f $metric, $expected, $actual, $(if ($pass) { 'PASS' } else { 'FAIL' }))
    if (-not $pass) { throw "断言失败: $metric" }
  }
  & $assert 'boardWmm' $NewW $after.pcb.boardMm.w ([Math]::Abs($after.pcb.boardMm.w - $NewW) -le 0.05) '板框宽度按补丁尺寸'
  & $assert 'boardHmm' $NewH $after.pcb.boardMm.h ([Math]::Abs($after.pcb.boardMm.h - $NewH) -le 0.05) '板框高度按补丁尺寸'
  & $assert 'componentCount' $before.componentCount $after.componentCount ($after.componentCount -eq $before.componentCount) '改版不动器件数量'
  & $assert 'codeFingerprint' $before.codeFingerprint $after.codeFingerprint ($after.codeFingerprint -eq $before.codeFingerprint) '料号集合逐字一致（锁未被触碰）'
  & $assert 'netCount' $before.netCount $after.netCount ($after.netCount -eq $before.netCount) '网络数不变'
  & $assert 'netFingerprint' $before.netFingerprint $after.netFingerprint ($after.netFingerprint -eq $before.netFingerprint) '网表文本逐字一致 ⇒ 0 条网络变动'
  & $assert 'padCount' $before.pcb.padCount $after.pcb.padCount ($after.pcb.padCount -eq $before.pcb.padCount) '焊盘数不变'
  & $assert 'drcPhysicalViolations' 0 $drc.physicalViolationCount ($drc.physicalViolationCount -eq 0) '第二级：原生 DRC 无物理违规'
  & $assert 'geomIssueCount' 0 $geom.issueCount ($geom.issueCount -eq 0) '第三级：独立几何自检 0 问题'
  & $assert 'minPadClearanceMmAtLeast' 0.2 $geom.minClearanceMm ($geom.minClearanceMm -ge 0.2) '焊盘最小间距'
  & $assert 'isolationClearanceMmAtLeast' 3.0 $geom.isolationClearanceMm ($geom.isolationClearanceMm -ge 3.0) '强弱电间距 ≥3mm'
  & $assert 'exportFiles' 4 $export.savedFiles.Count ($export.savedFiles.Count -eq 4) '制造文件四件齐全'
  $report.assertions = $a
  $report.steps += [ordered]@{ stage = 'assert'; ok = $true; items = $a }

  # ---- 10 变更对照表（区分变动网络 / 未变动网络） ----
  $changes = [ordered]@{
    boardFrame = [ordered]@{ before = ("{0}x{1}mm" -f $before.pcb.boardMm.w, $before.pcb.boardMm.h); after = ("{0}x{1}mm" -f $after.pcb.boardMm.w, $after.pcb.boardMm.h); changed = $true; clause = 'CL-23 板框上限（只缩不放，非锁定项）' }
    components = [ordered]@{ before = $before.componentCount; after = $after.componentCount; changed = $false; changedList = @(); unchangedList = @($before.components | ForEach-Object { $_.d }) }
    nets = [ordered]@{ before = $before.netCount; after = $after.netCount; changed = ($after.netFingerprint -ne $before.netFingerprint); changedList = @(); unchangedCount = $after.netCount; unchangedNote = '网表文本指纹一致（Fingerprint before/after 相同），全部网络未变动' }
    padCount = [ordered]@{ before = $before.pcb.padCount; after = $after.pcb.padCount; changed = $false }
    lockedItems = [ordered]@{ checked = $lock.checkedCount; violations = @($lock.violations).Count; designators = @($lock.checkedDesignators) }
    slot = [ordered]@{ before = ("{0},{1}-{2},{3}" -f $before.pcb.slot.minXMm, $before.pcb.slot.minYMm, $before.pcb.slot.maxXMm, $before.pcb.slot.maxYMm); after = ("{0},{1}-{2},{3}" -f $after.pcb.slot.minXMm, $after.pcb.slot.minYMm, $after.pcb.slot.maxXMm, $after.pcb.slot.maxYMm); changed = $false }
    outlinePrimitiveId = [ordered]@{ before = $before.pcb.outline.primitiveId; after = $after.pcb.outline.primitiveId; changed = ($after.pcb.outline.primitiveId -ne $before.pcb.outline.primitiveId) }
  }
  $report.changes = $changes
  $changes | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $OutDir 'change-report.json') -Encoding utf8

  $md = @(
    '# case01 增量改版变更对照表', '',
    ('- 基线工程：`' + $BaselineEprj + '`'),
    ('- 工作副本：`' + $newE + '`（复制后原地补丁，未重建工程）'),
    ('- 时间：' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')), '',
    '## 一、改了什么（非锁定项）', '',
    '| 项 | 改前 | 改后 | 是否锁定 | 依据 |',
    '|---|---|---|---|---|',
    ('| 板框尺寸 | ' + $changes.boardFrame.before + ' | ' + $changes.boardFrame.after + ' | 否（只缩不放） | ' + $changes.boardFrame.clause + ' |'),
    ('| 板框图元 ID | ' + $changes.outlinePrimitiveId.before + ' | ' + $changes.outlinePrimitiveId.after + ' | 不变 | 原地 modify，不删不建 |'), '',
    '## 二、变动网络', '',
    ('- 变动网络：**' + @($changes.nets.changedList).Count + ' 条**'),
    ('- 判定依据：改版前后 EDA 抽出的 Protel2 网表逐字指纹 —— before=`' + $before.netFingerprint + '` / after=`' + $after.netFingerprint + '`'), '',
    '## 三、未变动网络', '',
    ('- 未变动网络：**' + $changes.nets.unchangedCount + ' 条**（' + $changes.nets.unchangedNote + '）'), '',
    '## 四、未变动器件', '',
    ('- 器件数：' + $changes.components.before + ' → ' + $changes.components.after + '（无增减）'),
    ('- 料号集合指纹：`' + $before.codeFingerprint + '` → `' + $after.codeFingerprint + '`（一致）'),
    ('- 位号清单：' + ($changes.components.unchangedList -join '、')), '',
    '## 五、约束锁逐条复验', '',
    ('- 锁定条目：' + @($lock.checkedDesignators) -join '、'),
    ('- 复验结果：违规 ' + @($lock.violations).Count + ' 条（' + $(if ($lock.ok) { 'PASS' } else { 'FAIL' }) + '）'), '',
    '## 六、改版后三段校验', '',
    '| 级别 | 结果 | 关键值 |', '|---|---|---|',
    ('| 第一级 结构校验 | PASS | ' + $fmt.Count + ' 个源文件 |'),
    ('| 第二级 原生 DRC | PASS | 物理违规 ' + $drc.physicalViolationCount + '（结构性差异单列） |'),
    ('| 第三级 独立几何自检 | PASS | 问题 ' + $geom.issueCount + '、最小焊盘间距 ' + $geom.minClearanceMm + 'mm、强弱电 ' + $geom.isolationClearanceMm + 'mm |'), '',
    '## 七、产物', '',
    ('- 制造文件：`outputs\' + $CaseId + '\' + $VersionDirName + '\manufacture`（' + ($export.savedFiles -join '、') + '）'),
    ('- 快照/补丁/锁复验：`incremental-before.json`、`patch.json`、`lock-check.json`、`incremental-after.json`')
  )
  $md | Set-Content -LiteralPath (Join-Path $OutDir 'change-report.md') -Encoding utf8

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
  $repMd = @('# case01 增量改版运行报告', '', ("- 结论：**" + $report.verdict + "**"), ("- 开始：" + $report.startedAt), ("- 结束：" + $report.endedAt),
            ("- 终端日志：``logs\" + (Split-Path -Leaf $LogFile) + "``"), '', '## 步骤', '')
  foreach ($s in $report.steps) { $repMd += ('- {0} — {1}' -f $s.stage, $(if ($s.ok) { 'PASS' } else { 'FAIL' })) }
  if ($report.error) { $repMd += @('', '## 失败原因', '', '```', $report.error, '```') }
  $repMd | Set-Content -LiteralPath (Join-Path $OutDir 'report.md') -Encoding utf8
  Log ("verdict={0} steps={1} asserts={2} failed={3}" -f $report.verdict, @($report.steps).Count, @($report.assertions).Count, @($report.assertions | Where-Object { -not $_.pass }).Count)
  if ($sid) { try { Run-Cli @('session', 'close', '--session', "$sid", '--destroy', 'true') | Out-Null } catch { Log ("session close 失败（忽略）: " + $_.Exception.Message) } }
}
exit $exit
