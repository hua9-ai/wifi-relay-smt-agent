# make_tutorial.ps1 — 把 D3 单条实录的原始帧剪成「教育式教程视频」
# 输入：D:\demo-frames-full\f_%05d.jpg（2048x1280 @4.202fps，2026-12-26 单条实录 1763 帧）
# 输出：outputs\demo\D3-tutorial-20261226.mp4（1920x1200 @30fps，7:07）+ 同名 manifest.json
# 手法：章节卡（教学信息，非画面声明）+ 连续实时片段（1x，不剪碎）+ 一段布线日志 2x（画面上常驻「2× 加速」标签）+ 字幕按段贴
# 素材真实性：所有画面帧都来自同一轮 one-take 录制，除 2x 段外均原速，未插任何生成画面
# 用法：pwsh -NoProfile -File .\scripts\make_tutorial.ps1               # 7:05 教学版（第 4 章中段 2×）
#       pwsh -NoProfile -File .\scripts\make_tutorial.ps1 -FullSpeed     # 8:58 全原速版（不加速，无角标）

param([switch]$FullSpeed)

$ErrorActionPreference = 'Stop'
$ff = 'D:\geshigongchang\FormatFactory\ffmpeg.exe'
$fp = 'D:\demo-frames-full'
$outDir = 'D:\wifi-relay-smt-agent\outputs\demo'
$work = if ($FullSpeed) { 'D:\eda-diag\tut-fullspeed' } else { 'D:\eda-diag\tut' }
$outMp4 = Join-Path $outDir $(if ($FullSpeed) { 'D3-tutorial-fullspeed-20261227.mp4' } else { 'D3-tutorial-20261226.mp4' })
$manName = if ($FullSpeed) { 'D3-tutorial-fullspeed-manifest.json' } else { 'D3-tutorial-manifest.json' }
$fontB = 'C\:/Windows/Fonts/msyhbd.ttc'
$fontR = 'C\:/Windows/Fonts/msyh.ttc'

New-Item -ItemType Directory -Force -Path $work | Out-Null
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)

# 逐镜表：frame 区间来自本轮录像（段界由 logs\*.log 时间戳 + 帧对照图定位）
$pieces = @(
  @{ id='C0'; kind='card'; dur=15; head=@('AI 驱动的硬件自动化 · 教程版','从一句自然语言需求，到可打样的 PCB','案例：WiFi 远程灯控 SMT 板（ESP8266 / AC220V / PC817 隔离 / CH340 Type-C）','素材：2026-12-26 单条实录 1763 帧，本片为教学剪接版；原片见 outputs/demo/D3-demo-full-20261226.mp4') },
  @{ id='C1'; kind='card'; dur=10; head=@('第 1 章 · 仓库结构','七个固定目录，目录名就是评审找东西的路径','README / ACCEPTANCE_TABLE / REPRODUCE ｜ cases / skill / scripts / logs / outputs') },
  @{ id='P1'; kind='seg'; start=6;    count=72;  speed=1; sub=@('一段一条命令：先确认仓库干净、CLI 身份、三案例全绿','七个固定目录齐全，提交按逻辑拆分，一条提交一件事') },
  @{ id='C2'; kind='card'; dur=10; head=@('第 2 章 · 需求 → 约束锁 → BOM','自然语言需求进去，三样结构化产物出来','立项稿要点 ｜ 约束锁 CL-01…CL-24 + NG-01…NG-09 ｜ 带立创商城料号的 BOM') },
  @{ id='P2'; kind='seg'; start=78;   count=122; speed=1; sub=@('锁定项：主控 C82891、晶振、网络命名、SWD 引出、隔离间距 —— 定下就不许改','非锁定项：板框尺寸、阻容封装 —— 才允许增量改版') },
  @{ id='C3'; kind='card'; dur=10; head=@('第 3 章 · 约束锁复验','不信脚本自述，回读画布上真实的料号来比','任何锁定项被换 → LOCK_VIOLATION，流程就地终止，不产出生产文件') },
  @{ id='P3'; kind='seg'; start=200;  count=78;  speed=1; sub=@('复验脚本逐条比对画布料号，抛错点在源码里可直接定位','这是后面两个负向测试要打的那道闸门') },
  @{ id='C4'; kind='card'; dur=10; head=@('第 4 章 · 一条命令跑全链（route B 布线版）','建对文档 → importChanges → 摆件 → 板框与隔离开槽 → 布线 → 审计 → DRC → 导出','本段中段的日志滚动按 2× 加速，画面常驻角标标注；两端判据段保持原速') },
  @{ id='P4a'; kind='seg'; start=278; count=92;  speed=1; sub=@('建对文档，importChanges 直落 30 颗器件 / 88 个焊盘带网 / 27 条网络','全程命令行驱动，鼠标不点画布') },
  @{ id='P4b'; kind='seg'; start=370; count=780; speed=2; hud='2× 加速 ｜ 原始日志滚动约 3 分 06 秒'; sub=@('摆件 → A6 隔离模型（强弱电分区、隔离开槽）→ COMPLETION 布线','每步都有 ok/断言输出，出错就地停，不带着错往下跑') },
  @{ id='P4c'; kind='seg'; start=1150;count=62;  speed=1; sub=@('判据入镜：verdict=PASS steps=25 asserts=23 failed=0','布线后原生 DRC 总数 0；audit：tracks=266 / vias=22 / ratline=0') },
  @{ id='C5'; kind='card'; dur=10; head=@('第 5 章 · 负向测试一：锁破坏拦截','故意把主控 CL-01 从 C82891 改成 C8734','期望：立刻 LOCK_VIOLATION，并断言工程目录里没有任何制造文件') },
  @{ id='P5'; kind='seg'; start=1212; count=188; speed=1; sub=@('换料后重跑：锁校验 ok=False，抛 LOCK_VIOLATION 并列出期望 / 实际 / 条款','报告落盘到 outputs\...\negatives\lock-broken-report.md') },
  @{ id='C6'; kind='card'; dur=10; head=@('第 6 章 · 负向测试二：几何短路','把两颗同封装 1k 电阻摆到同一个坐标 (30,40)mm','期望：独立几何层 G4「焊盘重叠」命中，最小间距为负值') },
  @{ id='P6'; kind='seg'; start=1400; count=160; speed=1; sub=@('原生 DRC 未必报得出来的重叠，独立几何自检一抓即中','这就是第三级校验存在的理由：补原生 DRC 的盲区') },
  @{ id='C7'; kind='card'; dur=10; head=@('第 7 章 · 产物、三案例回归与提交','制造文件四件 + 原理图截图；批量回归四项 PASS；提交语义化可追溯','gerber.zip / pick-and-place.xlsx / bom.xlsx / netlist.net') },
  @{ id='P7'; kind='seg'; start=1560; count=133; speed=1; sub=@('三个案例各自一条命令独立跑通，带负向测试一起四项全 PASS','提交按语义化拆分：脚本、案例、文档、产物各一条') },
  @{ id='P8'; kind='seg'; start=1693; count=70;  speed=1; sub=@('同一轮工程的成品板面：100×70mm，两条隔离开槽','ESP 天线净空区不铺铜、不走线，强弱电间距按约束锁复验') },
  @{ id='C8'; kind='card'; dur=15; head=@('本片判据速查（与 README / ACCEPTANCE_TABLE / REPRODUCE 同口径）','verdict=PASS steps=25 asserts=23 failed=0 ｜ lock-check 违规=0 => PASS','DRC 总数 0 ｜ tracks=266 vias=22 ｜ 强弱电 11.745mm ｜ 同层最小间距 0.106mm','负测：PART_CODE_MISMATCH(C8734) ｜ G4 焊盘重叠','仓库：https://github.com/hua9-ai/wifi-relay-smt-agent') }
)

function Write-Text($name, $lines) {
  $p = Join-Path $work $name
  [System.IO.File]::WriteAllText($p, ($lines -join "`n"), $utf8)
  return $name
}

if ($FullSpeed) {
  foreach ($pc in $pieces) {
    if ($pc.kind -eq 'seg') { $pc.speed = 1; if ($pc.ContainsKey('hud')) { $pc.Remove('hud') } }
  }
  ($pieces | Where-Object { $_.id -eq 'C4' }).head[2] = '全原速版：本段日志不加速，按约 3 分 06 秒原样播放'
}

Push-Location $work
$manifest = @()
try {
  foreach ($pc in $pieces) {
    $out = Join-Path $work ("piece_" + $pc.id + ".mp4")
    if ($pc.kind -eq 'card') {
      $n = 0; $filters = @()
      foreach ($line in $pc.head) {
        $n++
        $tf = Write-Text ("txt_{0}_{1}.txt" -f $pc.id, $n) @($line)
        $size = if ($n -eq 1) { 62 } elseif ($n -eq 2) { 40 } else { 30 }
        $color = if ($n -eq 1) { '0xFFFFFF' } elseif ($n -eq 2) { '0x6FD3FF' } else { '0xB8C4D6' }
        $y = 130 + (($n - 1) * 96)
        if ($n -eq 2) { $y = 240 }
        if ($n -ge 3) { $y = 360 + (($n - 3) * 78) }
        $filters += ("drawtext=fontfile='{0}':textfile='{1}':fontsize={2}:fontcolor={3}:x=(w-text_w)/2:y={4}" -f $(if($n -eq 1){$fontB}else{$fontR}), $tf, $size, $color, $y)
      }
      # 底部细线 + 章节页码感：胶囊
      $filters += "drawbox=x=340:y=1120:w=1240:h=3:color=0x2B6FB6:t=fill"
      $ffArgs = @('-y','-f','lavfi','-i',("color=c=0x0B1220:s=1920x1200:r=30:d=" + $pc.dur),'-vf', ($filters -join ','), '-t', "$($pc.dur)", '-c:v','libx264','-preset','veryfast','-crf','20','-pix_fmt','yuv420p','-r','30','-movflags','+faststart', $out)
      & $ff @ffArgs 2>&1 | Out-Null
      $manifest += [pscustomobject]@{ id=$pc.id; kind='card'; durSec=$pc.dur; file=(Split-Path $out -Leaf) }
    }
    else {
      $n = 0; $filters = @("trim=end_frame=$($pc.count)", 'scale=1920:1200')
      if ($pc.speed -ne 1) { $filters += ("setpts=(PTS-STARTPTS)/{0}" -f $pc.speed) } else { $filters += 'setpts=PTS-STARTPTS' }
      $filters += 'fps=30'
      foreach ($line in $pc.sub) {
        $n++
        $tf = Write-Text ("txt_{0}_{1}.txt" -f $pc.id, $n) @($line)
        $y = if ($pc.sub.Count -gt 1) { if ($n -eq 1) { 'h-176' } else { 'h-112' } } else { 'h-148' }
        $fs = 34
        $filters += ("drawtext=fontfile='{0}':textfile='{1}':fontsize={2}:fontcolor=0xF2F6FC:box=1:boxcolor=0x000000@0.62:boxborderw=16:x=(w-text_w)/2:y={3}" -f $fontR, $tf, $fs, $y)
      }
      if ($pc.hud) {
        $tf = Write-Text ("txt_{0}_hud.txt" -f $pc.id) @($pc.hud)
        $filters += ("drawtext=fontfile='{0}':textfile='{1}':fontsize=30:fontcolor=0xFFD08A:box=1:boxcolor=0x000000@0.62:boxborderw=12:x=w-text_w-36:y=32" -f $fontB, $tf)
      }
      $ffArgs = @('-y','-framerate','4.202','-start_number',"$($pc.start)",'-i',(Join-Path $fp 'f_%05d.jpg'),'-vf',($filters -join ','),'-c:v','libx264','-preset','veryfast','-crf','20','-pix_fmt','yuv420p','-r','30','-movflags','+faststart', $out)
      & $ff @ffArgs 2>&1 | Out-Null
      $realSec = [math]::Round($pc.count / 4.202 / $pc.speed, 2)
      $manifest += [pscustomobject]@{ id=$pc.id; kind='seg'; startFrame=$pc.start; frames=$pc.count; speed=$pc.speed; durSec=$realSec; file=(Split-Path $out -Leaf) }
    }
    "piece {0} done" -f $pc.id
  }

  # concat
  $listFile = Join-Path $work 'list.txt'
  [System.IO.File]::WriteAllText($listFile, (($pieces | ForEach-Object { "file 'piece_$($_.id).mp4'" }) -join "`n"), $utf8)
  & $ff -y -f concat -safe 0 -i $listFile -c copy -movflags +faststart $outMp4 2>&1 | Out-Null
}
finally { Pop-Location }

$man = [pscustomobject]@{
  output = $outMp4
  sourceFrames = $fp
  sourceNote = '2026-12-26 单条实录 1763 帧（同一轮 one-take），本片为教学剪接版'
  fpsOut = 30; resolution = '1920x1200'
  pieces = $manifest
}
$manPath = Join-Path $outDir $manName
[System.IO.File]::WriteAllText($manPath, ($man | ConvertTo-Json -Depth 5), $utf8)

$ffprobe = 'D:\geshigongchang\FormatFactory\ffprobe.exe'
if (Test-Path $ffprobe) {
  & $ffprobe -v error -show_entries format=duration,size -show_entries stream=width,height,r_frame_rate -of default=noprint_wrappers=1 $outMp4
} else {
  Get-Item $outMp4 | Select-Object Name, Length
}
