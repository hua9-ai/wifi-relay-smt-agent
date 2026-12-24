# update_demo_evidence.ps1 — 录像录完后，一条命令回填 README 第四节 + 验收表 D3
#
# 用法（正式回填）：
#   pwsh -NoProfile -File .\scripts\update_demo_evidence.ps1 `
#       -VideoFileName 'docs/demo-2026-12-25.mp4' `
#       -VideoUrl 'https://www.bilibili.com/video/BV1xx411c7mD' `
#       -Duration '8m12s' -Commit
#
# 用法（先看效果、不写文件）：
#   pwsh -NoProfile -File .\scripts\update_demo_evidence.ps1 `
#       -VideoFileName 'docs/demo-2026-12-25.mp4' `
#       -VideoUrl 'https://www.bilibili.com/video/BV1xx411c7mD' -DryRun
#
# 只做三件事，全部是先校验再改，找不到锚点就报错退出、不落半截改动：
#   1) README.md 第 99 行「**演示视频链接**：（待录制后填写）」→ 真实链接 + 文件名 + 录制日期
#   2) README.md 完成度清单「- [ ] 录像…与 Git push」→ 按 -PushDone 决定勾选哪一段
#   3) ACCEPTANCE_TABLE.md 的 D3 行 WIP → PASS，证据列补文件名与链接
# 最后在验收表「五、更新记录」追加一行日期记录。

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$VideoFileName,
    [Parameter(Mandatory = $true)][string]$VideoUrl,
    [string]$Duration   = '',
    [string]$RepoDir    = 'D:\wifi-relay-smt-agent',
    [string]$Date       = (Get-Date -Format 'yyyy-MM-dd'),
    [switch]$PushDone,
    [switch]$DryRun,
    [switch]$Commit
)

$ErrorActionPreference = 'Stop'
$readme = Join-Path $RepoDir 'README.md'
$table  = Join-Path $RepoDir 'ACCEPTANCE_TABLE.md'
foreach ($p in @($readme, $table)) {
    if (-not (Test-Path -LiteralPath $p)) { throw "找不到文件：$p" }
}
if ($VideoUrl -notmatch '^https?://') { throw "VideoUrl 不是 http(s) 链接：$VideoUrl" }

$readmeSrc = Get-Content -LiteralPath $readme -Raw -Encoding utf8
$tableSrc  = Get-Content -LiteralPath $table  -Raw -Encoding utf8

# ---------- 1) README 第四节：演示视频链接 ----------
$anchor1 = '**演示视频链接**：（待录制后填写）'
if ($readmeSrc -notmatch [regex]::Escape($anchor1)) {
    throw 'README 锚点 1 未命中：期望存在「' + $anchor1 + '」这一行，可能已被填过。'
}
$durText = if ($Duration) { '，时长 ' + $Duration } else { '' }
$replace1 = @"
**演示视频链接**：$VideoUrl

- 视频文件：``$VideoFileName``$durText
- 录制日期：$Date
- 镜头清单与屏幕判据：见 [``docs/录像脚本.md``](docs/录像脚本.md)；判据字符串必须与 README / ACCEPTANCE_TABLE / REPRODUCE 完全一致
"@
$readmeSrc = $readmeSrc.Replace($anchor1, $replace1)

# ---------- 2) README 完成度清单 ----------
$anchor2 = '- [ ] 录像（脚本见 docs/录像脚本.md）与 Git push'
if ($readmeSrc -notmatch [regex]::Escape($anchor2)) {
    throw 'README 锚点 2 未命中：完成度清单里的录像条目已被改动过。'
}
$replace2 = if ($PushDone) {
    '- [x] 录像（' + $VideoFileName + '）与 Git push（origin/main 已同步）'
} else {
    '- [x] 录像（' + $VideoFileName + '）；Git push 待网络/公钥打通后补推'
}
$readmeSrc = $readmeSrc.Replace($anchor2, $replace2)

# ---------- 3) 验收表 D3 ----------
$d3Pattern = '(?m)^\| D3 \|.*$'
$m = [regex]::Match($tableSrc, $d3Pattern)
if (-not $m.Success) { throw 'ACCEPTANCE_TABLE 未找到 D3 行（期望以「| D3 |」开头）。' }
$oldD3 = $m.Value
if ($oldD3 -match '\|\s*PASS\s*\|') { throw 'D3 行已经是 PASS，无需重复回填。' }
$d3New = '| D3 | 录像覆盖 7 段 | 见 README 第四节 | `' + $VideoFileName + '`；链接 ' + $VideoUrl + '（录制 ' + $Date + $durText + '）；判据清单 `docs/录像脚本.md` | PASS（7 段齐全，判据字符串全部入镜：verdict=PASS / lock-check PASS / negative verdict=PASS / G4 −0.864 / 四项汇总 PASS） |'
$tableSrc = $tableSrc.Replace($oldD3, $d3New)

# ---------- 4) 验收表更新记录 ----------
$memoAnchor = ($tableSrc -split "`n" | Select-String -Pattern '^\| \d{4}-\d{2}-\d{2} \|' | Select-Object -First 1).Line
if (-not $memoAnchor) { throw 'ACCEPTANCE_TABLE「五、更新记录」未找到表格行，无法追加记录。' }
$memoNew = '| ' + $Date + ' | 演示视频录制与发布：D3 转 PASS（' + $VideoFileName + '） |' + "`r`n" + $memoAnchor
$tableSrc = $tableSrc.Replace($memoAnchor, $memoNew)

# ---------- 输出 ----------
Write-Host ''
Write-Host '=== README 改动 ===' -ForegroundColor Cyan
Write-Host ('-[旧] ' + $anchor1) -ForegroundColor DarkGray
Write-Host ('+[新] ' + ($replace1 -split "`n" | Select-Object -First 1))
Write-Host ('-[旧] ' + $anchor2) -ForegroundColor DarkGray
Write-Host ('+[新] ' + $replace2)
Write-Host ''
Write-Host '=== ACCEPTANCE_TABLE D3 ===' -ForegroundColor Cyan
Write-Host ('-[旧] ' + $oldD3) -ForegroundColor DarkGray
Write-Host ('+[新] ' + $d3New)
Write-Host ''

if ($DryRun) {
    Write-Host '[DryRun] 仅预览，未写入任何文件。' -ForegroundColor Yellow
    return
}

[System.IO.File]::WriteAllText($readme, $readmeSrc, (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText($table,  $tableSrc,  (New-Object System.Text.UTF8Encoding($false)))
Write-Host ('[OK] 已写入：' + $readme) -ForegroundColor Green
Write-Host ('[OK] 已写入：' + $table)  -ForegroundColor Green

# 回读校验：三个锚点必须都变过来了
$r2 = Get-Content -LiteralPath $readme -Raw -Encoding utf8
$t2 = Get-Content -LiteralPath $table  -Raw -Encoding utf8
$checks = @(
    @{ n = 'README 写入视频链接'; ok = ($r2 -match [regex]::Escape($VideoUrl)) },
    @{ n = 'README 写入视频文件名'; ok = ($r2 -match [regex]::Escape($VideoFileName)) },
    @{ n = 'README 待填占位已消失'; ok = ($r2 -notmatch [regex]::Escape('（待录制后填写）')) },
    @{ n = 'D3 已转 PASS'; ok = ([regex]::Match($t2, '(?m)^\| D3 \|.*\|.*PASS.*\|\s*$').Success) }
)
$bad = @($checks | Where-Object { -not $_.ok })
foreach ($c in $checks) {
    if ($c.ok) { Write-Host ('[ OK ] ' + $c.n) -ForegroundColor Green }
    else       { Write-Host ('[FAIL] ' + $c.n) -ForegroundColor Red }
}
if ($bad.Count -gt 0) { throw '回读校验未全部通过，请检查文件。' }

if ($Commit) {
    $git = 'D:\Git\cmd\git.exe'
    & $git -C $RepoDir add README.md ACCEPTANCE_TABLE.md
    & $git -C $RepoDir commit -m ('docs(evidence): 回填演示视频（' + $VideoFileName + '），D3 转 PASS') | Out-String | Write-Host
    & $git -C $RepoDir log --oneline -1 | Out-String | Write-Host
}
Write-Host ''
Write-Host '完成。下一步：pwsh -NoProfile -File .\scripts\push_to_github.ps1' -ForegroundColor Green
