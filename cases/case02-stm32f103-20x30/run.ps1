#requires -Version 7
<#
  case02：STM32F103C8T6 最小系统板（板框 20×30 mm，全贴片）
  单命令跑完整链：建工程 → 放件 → 引脚表 → 网络标签 → 约束锁复验 → PCB 板框 → DRC → 独立几何自检 → 制造文件 → 原理图 PNG → 断言比对
  用法：pwsh -File .\cases\case02-stm32f103-20x30\run.ps1
#>
param(
  [string]$RepoRoot = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
  [string]$CaseId   = 'case02-stm32f103-20x30',
  [string]$Project  = 'wifi-relay-smt-case02'
)

$ErrorActionPreference = 'Stop'
$stamp  = Get-Date -Format 'yyyyMMdd_HHmmss'
$LogDir = Join-Path $RepoRoot 'logs'
$OutDir = Join-Path $RepoRoot ('outputs\' + $CaseId)
New-Item -ItemType Directory -Force -Path $LogDir, $OutDir, (Join-Path $OutDir 'manufacture') | Out-Null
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
  if (-not $jsonLine) { throw "CLI 未返回 JSON 信封: $raw" }
  $res = $jsonLine | ConvertFrom-Json
  Log ('CLI> ' + ($CliArgs -join ' ') + '  => ok=' + ($res.ok -eq $true))
  return [pscustomobject]@{ raw = $raw; json = $res; ok = ($res.ok -eq $true) }
}

$SCH_PARTS = @(
  @{ d = 'U1'; code = 'C8734';     x = 330; y = 430 },
  @{ d = 'Y1'; code = 'C669219';   x = 90;  y = 430 },
  @{ d = 'C1'; code = 'C180408';   x = 90;  y = 600 },
  @{ d = 'C2'; code = 'C180408';   x = 180; y = 600 },
  @{ d = 'C3'; code = 'C14663';    x = 560; y = 250 },
  @{ d = 'C4'; code = 'C15849';    x = 560; y = 330 },
  @{ d = 'R1'; code = 'C5879572';  x = 560; y = 430 },
  @{ d = 'R2'; code = 'C5879572';  x = 560; y = 520 }
)
$PCB_PARTS = @(
  @{ d = 'U1'; code = 'C8734';     x = 12;   y = 17 },
  @{ d = 'Y1'; code = 'C669219';   x = 5;    y = 5.5 },
  @{ d = 'C1'; code = 'C180408';   x = 4.5;  y = 10.5 },
  @{ d = 'C2'; code = 'C180408';   x = 7.5;  y = 10.5 },
  @{ d = 'C3'; code = 'C14663';    x = 17.2; y = 5.5 },
  @{ d = 'C4'; code = 'C15849';    x = 17.2; y = 8.5 },
  @{ d = 'R1'; code = 'C5879572';  x = 17.2; y = 12 },
  @{ d = 'R2'; code = 'C5879572';  x = 5;    y = 26 }
)
$NETS = [ordered]@{
  VDD_3V3 = @('U1-1', 'U1-9', 'U1-24', 'U1-36', 'U1-48', 'C3-1', 'C4-1', 'R1-1')
  GND     = @('U1-8', 'U1-23', 'U1-35', 'U1-47', 'C1-2', 'C2-2', 'C3-2', 'C4-2', 'R2-2')
  NRST    = @('U1-7', 'R1-2')
  BOOT0   = @('U1-44', 'R2-1')
  OSC_IN  = @('U1-5', 'Y1-1', 'C1-1')
  OSC_OUT = @('U1-6', 'Y1-2', 'C2-1')
}
$LOCK_ARGS = @{
  locked      = [ordered]@{ U1 = 'C8734'; Y1 = 'C669219' }
  clause_map  = @{ U1 = 'CL-01'; Y1 = 'CL-02' }
  project_label = $Project
  strict      = $true
} | ConvertTo-Json -Depth 5 -Compress

$expected = Get-Content -LiteralPath (Join-Path $RepoRoot ('cases\' + $CaseId + '\expected.json')) -Raw -Encoding utf8 | ConvertFrom-Json
$report = [ordered]@{ case = $CaseId; startedAt = $stamp; stages = @(); assertions = @(); verdict = 'FAIL' }
$exit = 1

try {
  $spec = Get-Content -LiteralPath (Join-Path $RepoRoot ('cases\' + $CaseId + '\spec.json')) -Raw -Encoding utf8 | ConvertFrom-Json
  Log ('spec 锁定项=' + @($spec.constraint_lock).Count + ' 禁止项=' + @($spec.forbidden).Count)

  $doctor = Run-Lceda @('doctor')
  if (-not $doctor.ok) { throw 'doctor 失败' }
  $report.cli = $doctor.json.value

  $open = Run-Lceda @('open')
  $sid = if ($open.json.value -is [string]) { $open.json.value } else { $open.json.value.sessionId }
  $sid = "$sid".Trim()
  if (-not $sid) { throw '取不到 session id' }
  Log "session=$sid"

  function Invoke-Stage([string]$codeFile, [string]$argsJson) {
    return Run-Lceda @('invoke', '--session', $sid, '--code-file', $codeFile, '--timeout', '180000', '--args', $argsJson)
  }

  $stages = @(
    @{ id = '00_bootstrap';    file = (Join-Path $RepoRoot 'skill\agent\00_bootstrap.js');    args = (@{ project_name = $Project } | ConvertTo-Json -Compress) },
    @{ id = '20_place_parts';  file = (Join-Path $RepoRoot 'skill\agent\20_place_parts.js');  args = (@{ parts = $SCH_PARTS } | ConvertTo-Json -Depth 6 -Compress) },
    @{ id = '02_pinmap';       file = (Join-Path $RepoRoot 'skill\agent\02_pinmap.js');       args = (@{ project_name = $Project; expect_components = $SCH_PARTS.Count } | ConvertTo-Json -Compress) },
    @{ id = '23_connect_nets'; file = (Join-Path $RepoRoot 'skill\agent\23_connect_nets.js'); args = (@{ nets = $NETS; isolation = @(, @('VDD_3V3', 'GND')) } | ConvertTo-Json -Depth 6 -Compress) },
    @{ id = '13_lock_check';   file = (Join-Path $RepoRoot 'skill\agent\13_lock_check.js');   args = $LOCK_ARGS },
    @{ id = '06_pcb_init';     file = (Join-Path $RepoRoot 'skill\agent\06_pcb_init.js');     args = '{}' },
    @{ id = '24_pcb_board';    file = (Join-Path $RepoRoot 'skill\agent\24_pcb_board.js');    args = (@{ parts = $PCB_PARTS; board = @{ w = 20; h = 30 }; marginMm = 0.5 } | ConvertTo-Json -Depth 6 -Compress) },
    @{ id = '09_drc';          file = (Join-Path $RepoRoot 'skill\agent\09_drc.js');          args = '{}' },
    @{ id = '10_geom_check';   file = (Join-Path $RepoRoot 'skill\agent\10_geom_check.js');   args = '{"zones":{"acParts":[],"dcParts":[],"acMaxX":null,"bandMin":null,"bandMax":null,"dcMinX":null,"antennaKeepoutMinX":null}}' },
    @{ id = '11_export';       file = (Join-Path $RepoRoot 'skill\agent\11_export.js');       args = (@{ out_dir = (Join-Path $OutDir 'manufacture') } | ConvertTo-Json -Compress) },
    @{ id = '12_sch_png';      file = (Join-Path $RepoRoot 'skill\agent\12_sch_png.js');      args = (@{ out_dir = (Join-Path $OutDir 'manufacture') } | ConvertTo-Json -Compress) }
  )

  $vals = @{}
  foreach ($s in $stages) {
    $r = Invoke-Stage $s.file $s.args
    if (-not $r.ok) { throw ('stage ' + $s.id + ' 失败: ' + $r.json.error.message) }
    $vals[$s.id] = $r.json.value
    $report.stages += [ordered]@{ stage = $s.id; ok = $true }
  }

  $pinmap  = $vals['02_pinmap']
  $connect = $vals['23_connect_nets']
  $lock    = $vals['13_lock_check']
  $board   = $vals['24_pcb_board']
  $drc     = $vals['09_drc']
  $geom    = $vals['10_geom_check']

  $items = @()
  function AddAssert($metric, $want, $got, $pass) {
    $script:items += [ordered]@{ metric = $metric; expected = $want; actual = $got; pass = $pass }
  }
  AddAssert 'componentCount'        $expected.componentCount        ([int]$pinmap.componentsWithPins)  ([int]$pinmap.componentsWithPins -eq $expected.componentCount)
  AddAssert 'padCount'              $expected.padCount              ([int]$geom.padCount)              ([int]$geom.padCount -eq $expected.padCount)
  AddAssert 'netCount'              $expected.netCount               ([int]$connect.readbackNetCount)   ([int]$connect.readbackNetCount -eq $expected.netCount)
  AddAssert 'labelCount'            $expected.labelCount             ([int]$connect.labelCreated)       ([int]$connect.labelCreated -eq $expected.labelCount)
  AddAssert 'drcPhysicalViolations' $expected.drcPhysicalViolations  ([int]$drc.physicalViolationCount) ([int]$drc.physicalViolationCount -eq $expected.drcPhysicalViolations)
  AddAssert 'geomIssueCount'        $expected.geomIssueCount         ([int]$geom.issueCount)            ([int]$geom.issueCount -eq $expected.geomIssueCount)
  AddAssert 'minPadClearanceMm'     $expected.minPadClearanceMm      ([double]$geom.minClearanceMm)     ([math]::Abs([double]$geom.minClearanceMm - [double]$expected.minPadClearanceMm) -lt 1e-6)
  AddAssert 'lockCheckPass'         $expected.lockCheckPass          ([bool]$lock.ok)                   ([bool]$lock.ok -eq $expected.lockCheckPass)
  AddAssert 'boardWidthMm'          $expected.board.widthMm          ([int]$board.boardMm.w)            ([int]$board.boardMm.w -eq $expected.board.widthMm)
  AddAssert 'boardHeightMm'         $expected.board.heightMm         ([int]$board.boardMm.h)            ([int]$board.boardMm.h -eq $expected.board.heightMm)
  $mfg = @(Get-ChildItem -LiteralPath (Join-Path $OutDir 'manufacture') -File | ForEach-Object { $_.Name })
  $missFiles = @($expected.manufactureFiles | Where-Object { $mfg -notcontains $_ })
  AddAssert 'manufactureFiles' ($expected.manufactureFiles -join ',') ($mfg -join ',') ($missFiles.Count -eq 0)

  $failed = @($items | Where-Object { -not $_.pass })
  foreach ($i in $items) { Log ('assert {0}: expected={1} actual={2} => {3}' -f $i.metric, $i.expected, $i.actual, $(if ($i.pass) { 'PASS' } else { 'FAIL' })) }
  $report.assertions = $items
  if ($failed.Count) { throw ('断言失败: ' + (($failed | ForEach-Object { $_.metric }) -join ', ')) }

  $report.verdict = 'PASS'
  $exit = 0
}
catch {
  Log ('FAIL> ' + $_.Exception.Message)
  $report.error = $_.Exception.Message
}
finally {
  $report.endedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  $report | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $OutDir 'report.json') -Encoding utf8

  $md = @('# ' + $CaseId + ' 运行报告', '',
          ('- 结论：**' + $report.verdict + '**'),
          ('- 开始：' + $report.startedAt + '　结束：' + $report.endedAt),
          ('- 终端日志：`logs\' + (Split-Path -Leaf $LogFile) + '`'), '',
          '## 阶段', '')
  foreach ($s in $report.stages) { $md += ('- ' + $s.stage + '：' + $(if ($s.ok) { 'PASS' } else { 'FAIL' })) }
  if ($report.assertions.Count) {
    $md += @('', '## 断言（对比 expected.json）', '', '| 指标 | 预期 | 实测 | 结果 |', '|---|---|---|---|')
    foreach ($a in $report.assertions) { $md += ('| ' + $a.metric + ' | ' + $a.expected + ' | ' + $a.actual + ' | ' + $(if ($a.pass) { 'PASS' } else { 'FAIL' }) + ' |') }
  }
  if ($report.error) { $md += @('', '## 失败原因', '', '```', $report.error, '```') }
  $md | Set-Content -LiteralPath (Join-Path $OutDir 'report.md') -Encoding utf8
  Log ('report.json / report.md -> ' + $OutDir)
  Log ("verdict={0} steps={1} asserts={2} failed={3}" -f $report.verdict, @($report.steps).Count, @($report.assertions).Count, @($report.assertions | Where-Object { -not $_.pass }).Count)
  # 收尾：销毁本次 CLI 开的编辑器窗口，避免批量回归时窗口/renderer 泄漏把 EDA 拖死
  if ($sid) {
    try { Run-Lceda @('session', 'close', '--session', "$sid", '--destroy', 'true') | Out-Null; Log "session closed (destroy): $sid" }
    catch { Log "session close 失败（忽略）: $($_.Exception.Message)" }
  }
}
exit $exit
