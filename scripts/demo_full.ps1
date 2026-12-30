# demo_full.ps1 — D3 全流程走查（v2 / route B 版，7 段），按 docs/录像脚本.md 逐段执行
# 用法：pwsh -NoProfile -File .\scripts\demo_full.ps1
# 与 v1（route A）的区别：段 4 真跑的是 run-linked.ps1 -Route —— 板内成对文档 + importChanges 真实网表导入
#   → A6 隔离模型 → COMPLETION 自动布线 → 独立几何审计 → 布线后原生 DRC 归零。全链约 6 分钟。
#   run-negative.ps1（锁破坏拦截）仍为真跑，约 55 秒。
$OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo
$git = 'D:\Git\cmd\git.exe'
$routed = '.\outputs\case01-wifi-relay-smt-linked-routed'

function Head($n, $t) {
    Write-Host ''
    Write-Host ('=' * 78) -ForegroundColor DarkGray
    Write-Host ("[{0}] {1}" -f $n, $t) -ForegroundColor Cyan
    Write-Host ('=' * 78) -ForegroundColor DarkGray
}
function Beat([int]$s) { Start-Sleep -Seconds $s }

Clear-Host
Write-Host ('=' * 78) -ForegroundColor Green
Write-Host ' 嘉立创 OSHWHub AI 硬件工具生态赛 · AI-Agent 赛道' -ForegroundColor Green
Write-Host ' 项目：WiFi远程控制灯开关设置_SMT版（ESP8266 灯控 / AC220V / PC817 隔离 / 全贴片）' -ForegroundColor Green
Write-Host ' D3 全流程走查 v2 · 7 段 · 全程本机真实执行，非剪辑合成' -ForegroundColor Green
Write-Host ' 本版走 route B：原理图网表经 importChanges 真正导入 PCB，布线后原生 DRC 总数 = 0' -ForegroundColor Green
Write-Host (" 录制时间：{0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm')) -ForegroundColor Green
Write-Host ' 仓库：https://github.com/hua9-ai/wifi-relay-smt-agent' -ForegroundColor Green
Write-Host ('=' * 78) -ForegroundColor Green
Beat 4

# ---------------------------------------------------------------- 第 1 段
Head '1/7' '仓库结构：七个固定目录齐全，提交按逻辑拆分'
Write-Host '仓库三份主文档：' -ForegroundColor Yellow
Get-ChildItem .\README.md, .\ACCEPTANCE_TABLE.md, .\REPRODUCE.md | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Write-Host
Write-Host '七个固定目录（赛事要求：README/ACCEPTANCE_TABLE/REPRODUCE/docs/skill/cases/scripts/logs/outputs）：' -ForegroundColor Yellow
foreach ($d in 'docs', 'skill', 'cases', 'scripts', 'logs', 'outputs') {
    $files = (Get-ChildItem ".\$d" -Recurse -File -ErrorAction SilentlyContinue | Measure-Object).Count
    Write-Host ("  {0,-10} 文件 {1,4} 个" -f $d, $files)
}
Beat 3
Write-Host ''
Write-Host '两条路线的脚本都在（route A 的 00~10 与 route B 的 00b/06b/07b）：' -ForegroundColor Yellow
Get-ChildItem .\skill\agent -File | Where-Object { $_.Name -match '^\d\d' } | Select-Object -First 18 | ForEach-Object { Write-Host ("  " + $_.Name) }
Write-Host ''
Write-Host '提交历史（每条一件事）：' -ForegroundColor Yellow
& $git --no-pager log --oneline -10
Write-Host ("  提交总数 {0} / 跟踪文件 {1}" -f (& $git rev-list --count HEAD), (& $git ls-files).Count)
Beat 4

# ---------------------------------------------------------------- 第 2 段
Head '2/7' '需求 → 立项稿 → 约束锁 → 带料号 BOM（固定输出顺序）'
Write-Host '原始需求（一句话）：ESP8266 WiFi 远程灯控 SMT 板，AC220V 输入、继电器控灯、PC817 光耦隔离、' -ForegroundColor Yellow
Write-Host 'CH340 Type-C 下载、全部贴片；强弱电分区，PGND 与信号 GND 禁止直连，满足安规爬电距离。' -ForegroundColor Yellow
Write-Host ''
Write-Host '① 立项稿要点（docs/立项稿.md 前 14 行）：' -ForegroundColor Yellow
Get-Content .\docs\立项稿.md -TotalCount 14 -Encoding utf8 | Write-Host
Beat 3
Write-Host ''
Write-Host '② 约束锁 constraint_lock（改版先读锁、改完复验）：' -ForegroundColor Yellow
$s = Get-Content .\cases\case01-wifi-relay-smt\spec.json -Raw -Encoding utf8 | ConvertFrom-Json
$items = @()
foreach ($c in $s.constraint_lock.PSObject.Properties) {
    foreach ($it in $c.Value) { $items += [pscustomobject]@{ id = $it.id; 类别 = $c.Name; 锁定 = $it.locked; 锁定值 = if ($it.PSObject.Properties['锁定值']) { $it.'锁定值' } else { $it.'禁止' } } }
}
$items | Select-Object -First 12 id, 类别, 锁定, 锁定值 | Format-Table -Wrap -AutoSize | Out-String | Write-Host
Write-Host ('  合计 {0} 条，locked={1} 条（下面只列前 12 条）' -f $items.Count, ($items | Where-Object { $_.锁定 }).Count) -ForegroundColor Gray
Beat 3
Write-Host ''
Write-Host '③ 30 件带立创商城料号 BOM（docs/smt-bom.md 主料节选）：' -ForegroundColor Yellow
Select-String -Path .\docs\smt-bom.md -Pattern 'C8|C3|C2|C6|C5|C4|C9|C7' | Select-Object -First 12 | ForEach-Object { Write-Host ("  " + $_.Line.Trim()) }
Beat 3

# ---------------------------------------------------------------- 第 3 段
Head '3/7' '约束锁复验：回读画布真实料号，违反即 LOCK_VIOLATION'
Write-Host '13_lock_check.js 的抛错点（不是自述，是回读画布比对）：' -ForegroundColor Yellow
Select-String -Path .\skill\agent\13_lock_check.js -Pattern 'LOCK_VIOLATION', 'PART_CODE_MISMATCH' -Context 1, 1 | ForEach-Object {
    Write-Host ("  行 {0}: {1}" -f $_.LineNumber, $_.Line.Trim()) -ForegroundColor Red
}
Beat 3
Write-Host ''
Write-Host '任何一条 locked 项被换 → 抛 LOCK_VIOLATION，流程就地终止，不导出任何生产文件。' -ForegroundColor Gray
Beat 2
Write-Host ''
Write-Host '本版 DRC 归零的关键：route A 的问题是「游离原理图 + 游离 PCB 不在同一 Board」，' -ForegroundColor Gray
Write-Host 'pcb_Document.importChanges 拿不到源原理图 → EDA 永远挂着一条 Import Changes（Netlist Error）。' -ForegroundColor Gray
Write-Host 'route B 用 dmt_Board.createBoard() 建出成对文档，再 importChanges(schUuid, true)，网表由 EDA 自己算。' -ForegroundColor Gray
Beat 3

# ---------------------------------------------------------------- 第 4 段
Head '4/7' 'route B 全链真跑：建对文档 → 网表导入 → 摆件 → 板框 → A6 隔离模型 → 布线 → 审计 → DRC 0（约 6 分钟）'
Write-Host '命令：pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run-linked.ps1 -Route' -ForegroundColor Gray
Write-Host '关键判据：25 步全 ok、comps 30 / padsWithNet 88 / nets 27、ratline 0、穿槽 0、天线 0、' -ForegroundColor Gray
Write-Host '          hvToLv≥2.5mm、布线后 DRC 总数 0、23 条断言全 PASS' -ForegroundColor Gray
Beat 2
if ($env:DEMO_SKIP_RUNS -eq '1') { Write-Host '（演练模式：跳过真实执行）' -ForegroundColor DarkYellow }
else { & pwsh -NoProfile -File '.\cases\case01-wifi-relay-smt\run-linked.ps1' -Route -KeepSession }
Beat 3

# ---------------------------------------------------------------- 第 5 段
Head '5/7' '锁破坏拦截：U1 换成 C8734（真实执行，约 55 秒）'
Write-Host '命令：pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run-negative.ps1' -ForegroundColor Gray
Beat 2
if ($env:DEMO_SKIP_RUNS -eq '1') { Write-Host '（演练模式：跳过真实执行）' -ForegroundColor DarkYellow }
else { & pwsh -NoProfile -File '.\cases\case01-wifi-relay-smt\run-negative.ps1' }
Beat 3
Write-Host ''
Write-Host '负向报告（锁破坏明细）：' -ForegroundColor Yellow
Select-String -Path .\outputs\case01-wifi-relay-smt\negatives\lock-broken-report.md -Pattern 'C8734', 'PART_CODE_MISMATCH', '制造' | Select-Object -First 5 | ForEach-Object { Write-Host ("  " + $_.Line.Trim()) }
Beat 3

# ---------------------------------------------------------------- 第 6 段
Head '6/7' '第三级：独立几何自检 + 布线版审计（不信任布线引擎）'
Write-Host '几何短路报告（R1、R2 同封装摆同一坐标）：' -ForegroundColor Yellow
Select-String -Path .\outputs\case01-wifi-relay-smt\negatives\geom-short-report.md -Pattern 'G4', '-0.864', 'minClearance' | Select-Object -First 5 | ForEach-Object { Write-Host ("  " + $_.Line.Trim()) }
Beat 3
Write-Host ''
Write-Host 'route B 布线版审计（outputs/case01-wifi-relay-smt-linked-routed/routing/audit-route-b.json）：' -ForegroundColor Yellow
$a = Get-Content "$routed\routing\audit-route-b.json" -Raw -Encoding utf8 | ConvertFrom-Json
Write-Host ("  verdict={0}  track={1} via={2}  ratline(飞线)={3}  穿槽={4}  天线净空命中={5}  DRC总数={6}" -f `
        $a.verdict, $a.trackCount, $a.viaCount, $a.ratline.total, $a.isoSlot.crossingTracks, $a.antennaKeepout.hits, $a.drc.totalCount)
Write-Host ("  强弱电最小间距 hvToLv={0}mm（要求 {1}mm）violations={2}  被隔离槽隔断={3}" -f `
        $a.hvToLv.minClearanceMm, $a.hvToLv.requiredMm, $a.hvToLv.violations, $a.hvToLv.blocked)
Write-Host ("  两条局部铣槽：{0}" -f (($a.slotsMm | ForEach-Object { "$($_.name) x$($_.x0)~$($_.x1)/y$($_.y0)~$($_.y1)" }) -join '  |  '))
Write-Host ("  同层异网最小间距 {0}mm（{1}↔{2}，> JLCPCB 0.10 可制造）" -f $a.sameLayerMin.minClearanceMm, $a.sameLayerMin.pair.a.net, $a.sameLayerMin.pair.b.net)
Beat 4
Write-Host ''
Write-Host 'route B 报告的断言清单（report.json，23 条）：' -ForegroundColor Yellow
$r = Get-Content "$routed\report.json" -Raw -Encoding utf8 | ConvertFrom-Json
$r.assertions | Select-Object metric, expected, actual, pass | Format-Table -AutoSize | Out-String | Write-Host
Beat 4

# ---------------------------------------------------------------- 第 7 段
Head '7/7' '产物 → 三案例回归 → Git 连续提交'
Write-Host 'route B 制造文件四件 + 原理图截图（outputs/case01-wifi-relay-smt-linked-routed/manufacture）：' -ForegroundColor Yellow
Get-ChildItem "$routed\manufacture" | Select-Object Name, Length | Format-Table -AutoSize | Out-String | Write-Host
Beat 3
Write-Host ''
Write-Host '三案例 + 负向 + 增量 全量回归结论（5/5 PASS）：' -ForegroundColor Yellow
Get-Content .\logs\run-all-summary-20261225_213008.json -Raw -Encoding utf8 | Write-Host
Beat 3
Write-Host ''
Write-Host 'Git：连续语义化提交，远端 main = 本地 HEAD' -ForegroundColor Yellow
& $git --no-pager log --oneline -6
& $git --no-pager status --short
Write-Host ("  提交总数 {0} / 跟踪文件 {1}" -f (& $git rev-list --count HEAD), (& $git ls-files).Count)
Beat 3
Write-Host ''
Write-Host ('=' * 78) -ForegroundColor Green
Write-Host ' 演示结束 · 仓库 https://github.com/hua9-ai/wifi-relay-smt-agent' -ForegroundColor Green
Write-Host ' 复现：pwsh -File .\cases\case01-wifi-relay-smt\run-linked.ps1 -Route' -ForegroundColor Green
Write-Host ' 验收：ACCEPTANCE_TABLE.md 每条都挂可核验文件与日志' -ForegroundColor Green
Write-Host ('=' * 78) -ForegroundColor Green
if (-not (Test-Path 'D:\demo-frames-full')) { New-Item -ItemType Directory -Force -Path 'D:\demo-frames-full' | Out-Null }
$doneDir = if ($env:DEMO_DONE_DIR) { $env:DEMO_DONE_DIR } else { 'D:\demo-frames-full' }
New-Item -ItemType Directory -Force -Path $doneDir | Out-Null
Set-Content -LiteralPath (Join-Path $doneDir 'done_full.txt') -Value ('done ' + (Get-Date -Format 'HH:mm:ss')) -Encoding utf8
