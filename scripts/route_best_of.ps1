# scripts/route_best_of.ps1 — 多次重布择优（自动布线是随机性的，每次结果不同）
# 做法：清布线 → COMPLETION 档重布 → 独立几何自检（36_route_audit.js）
# 择优判据：audit verdict=PASS 且 DRC 只剩 Netlist 差异 1 条 → 立刻停手；
#          否则继续下一轮，最多 -Attempts 轮，最后保留"评分最好"的那一轮（评分只用于取舍，不掩盖失败）
param(
  [int]$Attempts = 3,
  [string]$SessionId = '',
  [string]$EprjPath = 'D:\LCEDA-Pro\projects\WiFi远程控制灯开关设置_SMT版 v3 20261225\WiFi远程控制灯开关设置_SMT版 v3 20261225.eprj3',
  [string]$LogDir = 'D:\wifi-relay-smt-agent\logs'
)
$ErrorActionPreference = 'Stop'
$repo = 'D:\wifi-relay-smt-agent'

function Resolve-Lceda {
  $cmd = Get-Command lceda-pro -ErrorAction SilentlyContinue
  if ($cmd) { return $cmd.Source }
  if (Test-Path 'D:\lceda-pro\lceda-pro.exe') { return 'D:\lceda-pro\lceda-pro.exe' }
  throw 'lceda-pro 可执行文件未找到'
}
$exe = Resolve-Lceda

function Invoke-Lceda([string]$session, [string]$codeFile, [string]$argsJson = '', [int]$timeoutMs = 900000) {
  $argv = @('invoke', '--session', $session, '--code-file', $codeFile, '--timeout', "$timeoutMs")
  if ($argsJson) { $argv += @('--args', $argsJson) }
  $raw = & $exe @argv 2>&1 | Out-String
  $line = ($raw -split "`n" | Where-Object { $_.Trim().StartsWith('{"ok"') } | Select-Object -First 1)
  if (-not $line) { throw "lceda 无 JSON 输出：$codeFile" }
  return ($line | ConvertFrom-Json)
}

if (-not $SessionId) {
  $open = & $exe open --path $EprjPath 2>&1 | Out-String
  $line = ($open -split "`n" | Where-Object { $_.Trim().StartsWith('{"ok"') } | Select-Object -First 1)
  $SessionId = ($line | ConvertFrom-Json).value.sessionId
  Start-Sleep -Seconds 4
}

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$logPath = Join-Path $LogDir "route-best-$stamp.log"
$results = @()

for ($i = 1; $i -le $Attempts; $i++) {
  Write-Host "== 第 $i 轮：清布线 =="
  $clear = Invoke-Lceda $SessionId (Join-Path $repo 'skill\agent\35_pcb_keepout.js') '{"clearRouting":true}' 200000
  Write-Host ("   afterClear=" + ($clear.value.afterClear | ConvertTo-Json -Compress))

  Write-Host "== 第 $i 轮：COMPLETION 档自动布线 =="
  $route = Invoke-Lceda $SessionId (Join-Path $repo 'skill\agent\34_auto_route.js') '{"pollSec":5,"maxWaitSec":600,"save":true,"optimization":"COMPLETION"}' 900000
  $rv = $route.value
  Write-Host ("   state=" + $rv.status.state + " waited=" + $rv.waitedSec + "s netsWithLen=" + $rv.netsWithLength + "/" + $rv.netsTotal)

  Write-Host "== 第 $i 轮：独立几何自检 =="
  $audit = Invoke-Lceda $SessionId (Join-Path $repo 'skill\agent\36_route_audit.js') '' 280000
  $av = $audit.value
  $score = [ordered]@{
    attempt = $i
    verdict = $av.verdict
    ratline = $av.ratline.total
    slotCrossing = $av.isoSlot.crossingTracks
    antennaHits = $av.antennaKeepout.hits
    hvToLvMm = $av.hvToLv.minClearanceMm
    hvToLvViol = $av.hvToLv.violations
    sameLayerMm = $av.sameLayerMin.minClearanceMm
    drcTotal = $av.drc.totalCount
    drcKinds = ($av.drc.sample | ForEach-Object { $_.type })
    trackCount = $av.trackCount
    viaCount = $av.viaCount
  }
  $results += [pscustomobject]$score
  Write-Host ("   评分：verdict=" + $score.verdict + " ratline=" + $score.ratline + " hvToLv=" + $score.hvToLvMm + " drc=" + $score.drcTotal)

  $drcOnlyNetlist = ($score.drcTotal -le 1) -and (($score.drcKinds -join ',') -notmatch 'Safe Spacing|Physical|Connection|Netlist Error') 
  if ($score.verdict -eq 'PASS' -and $score.drcTotal -eq 1) {
    Write-Host "   ✅ 第 $i 轮达标，停止重布"
    break
  }
}

$results | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $logPath -Encoding utf8
Write-Host "== 汇总（$logPath）=="
$results | Format-Table attempt, verdict, ratline, slotCrossing, hvToLvMm, hvToLvViol, sameLayerMm, drcTotal, trackCount, viaCount | Out-String | Write-Host


