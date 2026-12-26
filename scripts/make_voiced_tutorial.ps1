# make_voiced_tutorial.ps1 — 给教程版配口播音轨（9 段旁白，落在 7 张章节卡各自的起点）
# 前置：outputs\demo\D3-tutorial-20261226.mp4（7:05 教学版）+ D:\eda-diag\voice\v01..v09.bin（text_to_audio_plus 生成的中文旁白）
# 输出：outputs\demo\D3-tutorial-voiced-20261227.mp4（视频流直接 copy，加 AAC 128k 音轨）
# 对齐策略：每段旁白从对应章节起点开始，按该章节槽位长度补静音/裁尾；旁白过长则 atempo 微压缩（上限 1.35）保证不跨段叠音

$ErrorActionPreference = 'Stop'
$ff = 'D:\geshigongchang\FormatFactory\ffmpeg.exe'
$voiceDir = 'D:\eda-diag\voice'
$wk = 'D:\eda-diag\voice\pad'
$video = 'D:\wifi-relay-smt-agent\outputs\demo\D3-tutorial-20261226.mp4'
$out = 'D:\wifi-relay-smt-agent\outputs\demo\D3-tutorial-voiced-20261227.mp4'
$lead = 0.30   # 每段旁白起播前的留白（秒）

# 槽位 = 7:05 教学版时间轴上各章起点与长度（取自 outputs\demo\D3-tutorial-manifest.json）
$slots = @(
  @{ c='v01'; start=0.00;   dur=15.00 },  # 片头卡
  @{ c='v02'; start=15.00;  dur=27.13 },  # 第 1 章（卡 10 + 片段 17.13）
  @{ c='v03'; start=42.13;  dur=39.03 },  # 第 2 章（10 + 29.03）
  @{ c='v04'; start=81.16;  dur=28.56 },  # 第 3 章（10 + 18.56）
  @{ c='v05'; start=109.72; dur=139.45 }, # 第 4 章（10 + 21.89 + 92.81 + 14.75）
  @{ c='v06'; start=249.17; dur=54.74 },  # 第 5 章（10 + 44.74）
  @{ c='v07'; start=303.91; dur=48.08 },  # 第 6 章（10 + 38.08）
  @{ c='v08'; start=351.99; dur=58.31 },  # 第 7 章（10 + 31.65 + 16.66）
  @{ c='v09'; start=410.30; dur=15.00 }   # 片尾卡
)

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
  "slot {0}: src {1:N2}s -> tempo {2:N2} / 槽位 {3:N2}s" -f $s.c, $d, $tempo, $s.dur
}

$listPath = Join-Path $wk 'audio_list.txt'
[System.IO.File]::WriteAllText($listPath, ($pads -join "`n"), (New-Object System.Text.UTF8Encoding($false)))
$fullWav = Join-Path $wk 'narration_full.wav'
& $ff -y -f concat -safe 0 -i $listPath -c copy $fullWav 2>&1 | Out-Null

& $ff -y -i $video -i $fullWav -map 0:v -map 1:a -c:v copy -c:a aac -b:a 128k -ar 44100 -shortest -movflags +faststart $out 2>&1 | Select-Object -Last 3 | Out-String
"OUT: $out"
& $ff -i $out 2>&1 | Select-String -Pattern 'Duration|Stream' | Out-String
