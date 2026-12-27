# make_voiced_tutorial.ps1 — 给教程版配口播音轨（9 段旁白，落在 7 张章节卡各自的起点）
# 用法：pwsh -NoProfile -File .\scripts\make_voiced_tutorial.ps1               # 套在 7:05 主版（第 4 章 2×）
#       pwsh -NoProfile -File .\scripts\make_voiced_tutorial.ps1 -FullSpeed    # 套在 8:38 全原速版（第 4 章原速，换用 v05fs 旁白）
# 前置：video 已存在；D:\eda-diag\voice\v01..v09.bin（+ 全原速版额外的 v05fs.bin），均由 text_to_audio_plus 生成
# 输出：视频流直接 copy，只加 AAC 128k 音轨
# 对齐策略：每段旁白从对应章节起点开始，槽位内补静音；旁白过长则 atempo 微压缩（上限 1.35）保证不跨段叠音

param([switch]$FullSpeed, [switch]$Short)

$ErrorActionPreference = 'Stop'
$ff = 'D:\geshigongchang\FormatFactory\ffmpeg.exe'
$voiceDir = 'D:\eda-diag\voice'
$wk = if ($FullSpeed) { 'D:\eda-diag\voice\pad-fullspeed' } elseif ($Short) { 'D:\eda-diag\voice\pad-short' } else { 'D:\eda-diag\voice\pad' }
$video = Join-Path 'D:\wifi-relay-smt-agent\outputs\demo' $(
  if ($FullSpeed) { 'D3-tutorial-fullspeed-20261227.mp4' }
  elseif ($Short) { 'D3-tutorial-short-20261227.mp4' }
  else { 'D3-tutorial-20261226.mp4' })
$out = Join-Path 'D:\wifi-relay-smt-agent\outputs\demo' $(
  if ($FullSpeed) { 'D3-tutorial-fullspeed-voiced-20261227.mp4' }
  elseif ($Short) { 'D3-tutorial-short-voiced-20261227.mp4' }
  else { 'D3-tutorial-voiced-20261227.mp4' })
$lead = 0.30   # 每段旁白起播前的留白（秒）

# 槽位 = 各章在时间轴上的起点与长度（教学版取自 D3-tutorial-manifest.json；
# 全原速版仅第 4 章变长：10 + 21.89 + 185.63 + 14.75 = 232.27）
if ($Short) {
  # 4:10 速览版：9 段口语旁白，槽位 = 每章「卡 + 该章片段」长度
  $slots = @(
    @{ c='s1'; start=0.00;   dur=10.00 },
    @{ c='s2'; start=10.00;  dur=25.13 },
    @{ c='s3'; start=35.13;  dur=37.03 },
    @{ c='s4'; start=72.16;  dur=26.56 },
    @{ c='s5'; start=98.72;  dur=44.64 },
    @{ c='s6'; start=143.36; dur=26.56 },
    @{ c='s7'; start=169.92; dur=24.66 },
    @{ c='s8'; start=194.58; dur=46.08 },
    @{ c='s9'; start=240.66; dur=10.00 }
  )
} elseif ($FullSpeed) {
  $slots = @(
    @{ c='v01';   start=0.00;   dur=15.00 },
    @{ c='v02';   start=15.00;  dur=27.13 },
    @{ c='v03';   start=42.13;  dur=39.03 },
    @{ c='v04';   start=81.16;  dur=28.56 },
    @{ c='v05fs'; start=109.72; dur=130.28 },
    @{ c='v05m';  start=240.00; dur=101.99 },
    @{ c='v06';   start=341.99; dur=54.74 },
    @{ c='v07';   start=396.73; dur=48.08 },
    @{ c='v08';   start=444.81; dur=58.31 },
    @{ c='v09';   start=503.12; dur=15.00 }
  )
} else {
  $slots = @(
    @{ c='v01'; start=0.00;   dur=15.00 },  # 片头卡
    @{ c='v02'; start=15.00;  dur=27.13 },  # 第 1 章（卡 10 + 片段 17.13）
    @{ c='v03'; start=42.13;  dur=39.03 },  # 第 2 章（10 + 29.03）
    @{ c='v04'; start=81.16;  dur=28.56 },  # 第 3 章（10 + 18.56）
    @{ c='v05'; start=109.72; dur=65.28 },  # 第 4 章前半（卡 10 + 起跑 21.89 + 上段 33.39）
    @{ c='v05m'; start=175.00; dur=74.17 }, # 第 4 章中途提示（补上长时间静默）
    @{ c='v06'; start=249.17; dur=54.74 },  # 第 5 章（10 + 44.74）
    @{ c='v07'; start=303.91; dur=48.08 },  # 第 6 章（10 + 38.08）
    @{ c='v08'; start=351.99; dur=58.31 },  # 第 7 章（10 + 31.65 + 16.66）
    @{ c='v09'; start=410.30; dur=15.00 }   # 片尾卡
  )
}

New-Item -ItemType Directory -Force -Path $wk | Out-Null
$durOf = {
  param($f)
  $p = & $ff -i $f 2>&1 | Select-String -Pattern 'Duration: (\d+):(\d+):(\d+\.\d+)'
  if (-not $p) { return $null }
  $m = [regex]::Match($p.ToString(), 'Duration: (\d+):(\d+):(\d+\.\d+)')
  return ([double]$m.Groups[1].Value * 3600 + [double]$m.Groups[2].Value * 60 + [double]$m.Groups[3].Value)
}

$pads = @()
foreach ($s in $slots) {
  $src = Join-Path $voiceDir ($s.c + '.bin')
  if (-not (Test-Path $src)) { throw "缺少旁白文件：$src" }
  $d = & $durOf $src
  $budget = $s.dur - $lead - 0.20
  $tempo = 1.0
  if ($d -gt $budget) { $tempo = [math]::Min(1.35, [math]::Round($d / $budget, 3)) }
  $outWav = Join-Path $wk ($s.c + '_pad.wav')
  $af = "aresample=44100,atempo=$tempo,adelay=$([int]($lead * 1000))|$([int]($lead * 1000)),apad,atrim=0:$($s.dur),asetpts=N/SR/TB"
  & $ff -y -i $src -af $af -ar 44100 -ac 2 $outWav 2>&1 | Out-Null
  $pads += "file '$outWav'"
  "slot {0}: src {1:N2}s -> tempo {2:N2} / 槽位 {3:N2}s @ {4:N2}s" -f $s.c, $d, $tempo, $s.dur, $s.start
}

$listPath = Join-Path $wk 'audio_list.txt'
[System.IO.File]::WriteAllText($listPath, ($pads -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
$fullWav = Join-Path $wk 'narration_full.wav'
& $ff -y -f concat -safe 0 -i $listPath -c copy $fullWav 2>&1 | Out-Null

& $ff -y -i $video -i $fullWav -map 0:v -map 1:a -c:v copy -c:a aac -b:a 128k -ar 44100 -shortest -movflags +faststart $out 2>&1 | Select-Object -Last 2 | Out-String
"OUT: $out"
& $ff -i $out 2>&1 | Select-String -Pattern 'Duration|Stream' | Out-String
