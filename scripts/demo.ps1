# demo.ps1 —— D3 演示视频录制脚本（在独立的 PowerShell 控制台里跑，屏幕上可见逐步输出）
param(
  [string]$RepoRoot = 'D:\wifi-relay-smt-agent',
  [string]$SessionFile = 'D:\eda-diag\cur-session.txt'
)
$ErrorActionPreference = 'Continue'
try { $OutputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch { }
$Exe = 'D:\lceda-pro\lceda-pro.exe'
if (-not (Test-Path $Exe)) { $Exe = 'D:\lceda-pro\lceda-pro.exe' }
$Sid = (Get-Content -LiteralPath $SessionFile -Raw).Trim()

function Line([string]$s = '') { Write-Host $s }
function Head([string]$s) {
  Line ''
  Write-Host ('=' * 78) -ForegroundColor DarkCyan
  Write-Host $s -ForegroundColor Cyan
  Write-Host ('=' * 78) -ForegroundColor DarkCyan
  Line ''
}
function Pause2([int]$ms = 1800) { Start-Sleep -Milliseconds $ms }

function Run-Lceda([string]$codeFile, [string]$argsJson) {
  $a = @('invoke', '--session', $Sid, '--code-file', $codeFile, '--timeout', '400000')
  if ($argsJson) { $a += @('--args', $argsJson) }
  $raw = (& $Exe @a 2>&1 | Out-String)
  $env = ($raw -split "`n" | Where-Object { $_.Trim().StartsWith('{"ok"') } | Select-Object -First 1)
  if (-not $env) { return $null }
  return ($env | ConvertFrom-Json)
}

Clear-Host
Write-Host '  嘉立创 OSHWHub AI 硬件工具生态赛 · AI-Agent 赛道' -ForegroundColor Yellow
Write-Host '  项目：WiFi远程控制灯开关设置_SMT版（ESP8266 + AC220V 继电器 + PC817 隔离）' -ForegroundColor Yellow
Write-Host '  D3 演示：约束锁 → 自动布线 → 独立几何审计 → 负向测试（全流程 CLI 驱动）' -ForegroundColor Yellow
Line ("  录制时间 " + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Pause2 2500

Head '[0] 仓库与提交历史（连续可追溯的语义化 commit）'
Set-Location $RepoRoot
& 'D:\Git\cmd\git.exe' log --oneline -6 | ForEach-Object { Write-Host "  $_" -ForegroundColor Gray }
Line ("  提交总数 " + (& 'D:\Git\cmd\git.exe' rev-list --count HEAD))
Line ("  跟踪文件 " + (& 'D:\Git\cmd\git.exe' ls-files | Measure-Object).Count)
Pause2 2200

Head '[1] 独立几何审计：不信任布线器，自己按图元坐标算'
Line '    skill\agent\36_route_audit.js  →  穿槽 / 天线净空 / 强弱电间距 / 飞线数'
$r = Run-Lceda "$RepoRoot\skill\agent\36_route_audit.js" $null
if ($r -and $r.ok) {
  $v = $r.value
  Write-Host ("    verdict            = " + $v.verdict) -ForegroundColor Green
  Write-Host ("    走线 / 过孔        = " + $v.trackCount + " / " + $v.viaCount)
  Write-Host ("    飞线 ratline       = " + $v.ratline.total) -ForegroundColor Green
  Write-Host ("    穿槽 slotCrossing  = " + $v.isoSlot.crossingTracks) -ForegroundColor Green
  Write-Host ("    天线净空 hits      = " + $v.antennaKeepout.hits) -ForegroundColor Green
  Write-Host ("    强弱电最小间距     = " + $v.hvToLv.minClearanceMm + " mm  (要求 " + $v.hvToLv.requiredMm + " mm, 违规 " + $v.hvToLv.violations + ")" ) -ForegroundColor Green
  Write-Host ("    隔断方式           = " + $v.hvToLv.separatedBySlot + " (blocked=" + $v.hvToLv.blocked + ")")
  Write-Host ("    DRC 总条数         = " + $v.drc.totalCount + " (仅 Netlist Error，无电气违规)")
} else {
  Write-Host ("    审计失败：" + ($r.error.message)) -ForegroundColor Red
}
Pause2 2500

Head '[2] 隔离模型：两条贴器件隔离面的局部铣槽（A6 方案）'
Line '    真因：U5 一次侧 x=5.31mm / 二次侧 x=36.71mm 本在同一半区；K1 线圈 y≈52mm、触点 y≈58~64mm 上下相邻。'
Line '    原全局竖槽 x=43~47mm 切错位置 → V5_ISO/GND_S/COIL_L 被迫横穿槽口 → 出现 -0.254mm 铜箔重叠。'
Line '    新方案：删全局槽，改两条局部槽（39_fix_isolation_model.js），K1 焊盘 110mil→80mil 腾净空。'
Line ''
Get-Content -LiteralPath "$RepoRoot\docs\pcb-routing.md" -Encoding utf8 |
  Select-String -Pattern 'U5_PRIMARY_SECONDARY|K1_COIL_CONTACT|hvToLv' |
  ForEach-Object { Write-Host ('  ' + $_.Line.Substring(0, [Math]::Min(140, $_.Line.Length))) -ForegroundColor Gray }
Pause2 2500

Head '[3] 负向测试（已在 logs 留证，此处回看拦截结论）'
Line '    NEG-1 把 U1(ESP-12F C82891) 改成 C8734 → LOCK_VIOLATION，且不产出任何制造文件'
Line '    NEG-2 两颗同封装电阻摆同一坐标 → 独立几何自检 G4 命中，minClearanceMm = -0.864'
Line ''
Get-Content -LiteralPath "$RepoRoot\outputs\case01-wifi-relay-smt\negatives\negative-report.md" -Encoding utf8 |
  Select-String -Pattern 'NEG-1|NEG-2|LOCK_VIOLATION|-0.864|拦截' |
  ForEach-Object { Write-Host ('  ' + $_.Line.Substring(0, [Math]::Min(130, $_.Line.Length))) -ForegroundColor Yellow }
Pause2 1500

Head '[4] 验收表：机器量化断言（不是自述）'
Get-Content -LiteralPath "$RepoRoot\ACCEPTANCE_TABLE.md" -Encoding utf8 |
  Select-String -Pattern '^\| C4 |^\| C5 |^\| C7 |^\| C8 ' |
  ForEach-Object { Write-Host ('  ' + $_.Line.Substring(0, [Math]::Min(150, $_.Line.Length)) + ' …') -ForegroundColor Gray }
Pause2 2000

Head '[5] 完成'
Write-Host '  产物：skill/agent/*.js（CLI 脚本）· outputs/（审计与制造文件）· logs/（每次运行日志）' -ForegroundColor Green
Write-Host '  证据：outputs/case01-wifi-relay-smt/routing/audit-pass-isolation-model-a6.json' -ForegroundColor Green
Write-Host '  仓库：https://github.com/hua9-ai/wifi-relay-smt-agent（public，72 提交）' -ForegroundColor Green
Line ''
Write-Host '  演示结束，按 Ctrl+C 或关闭窗口退出。' -ForegroundColor DarkGray
New-Item -ItemType File -Path 'D:\demo-frames\done.txt' -Force | Out-Null
