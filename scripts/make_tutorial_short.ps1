# make_tutorial_short.ps1 — 5 分钟以内的速览版（7 张章节卡 + 关键判据段，中线日志跳过）
# 输入：D:\demo-frames-full\f_%05d.jpg（同一轮 1763 帧）
# 输出：outputs\demo\D3-tutorial-short-20261227.mp4（1920×1200 @30fps，约 4:10）
# 取舍：每章只留「卡 + 该章最能说明问题的连续片段」；第 4 章跳过 3 分钟布线日志，只留起跑与判据两段，卡片上明示「中间日志已跳过」
# 画面真实性：所有片段均为原帧连续区间、1× 原速，未加速、未插生成画面

$ErrorActionPreference = 'Stop'
$ff = 'D:\geshigongchang\FormatFactory\ffmpeg.exe'
$fp = 'D:\demo-frames-full'
$outDir = 'D:\wifi-relay-smt-agent\outputs\demo'
$work = 'D:\eda-diag\tut-short'
$outMp4 = Join-Path $outDir 'D3-tutorial-short-20261227.mp4'
$fontB = 'C\:/Windows/Fonts/msyhbd.ttc'
$fontR = 'C\:/Windows/Fonts/msyh.ttc'

New-Item -ItemType Directory -Force -Path $work | Out-Null
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)

$pieces = @(
  @{ id='S0'; kind='card'; dur=10; head=@('AI 驱动的 PCB 自动化 · 4 分钟速览','一句话需求 → 命令行跑出可打样 PCB','案例：WiFi 远程灯控 SMT 板（ESP8266 / AC220V / PC817 隔离 / CH340 Type-C）','素材：2026-12-26 单条实录同一批原帧；完整版见 D3-tutorial-20261226.mp4（7:05）') },
  @{ id='SC1'; kind='card'; dur=8; head=@('第 1 章 · 仓库结构','七个固定目录 / 三份口径文档 / 提交一条一件事') },
  @{ id='SP1'; kind='seg'; start=6;    count=72; sub=@('七目录与三份口径文档一眼定位','开录前三连：工作区干净 / CLI 身份 / 三案例全绿') },
  @{ id='SC2'; kind='card'; dur=8; head=@('第 2 章 · 需求 → 约束锁 → BOM','立项稿 ｜ CL-01…CL-24 + NG-01…NG-09 ｜ 带立创商城料号 BOM') },
  @{ id='SP2'; kind='seg'; start=78;   count=122; sub=@('锁定项：主控 C82891、晶振、网络名、SWD、隔离间距','非锁定项才允许增量改版') },
  @{ id='SC3'; kind='card'; dur=8; head=@('第 3 章 · 约束锁复验','回读画布真实料号 ｜ 违反即 LOCK_VIOLATION ｜ 不产出生产文件') },
  @{ id='SP3'; kind='seg'; start=200;  count=78; sub=@('复验脚本逐条比对画布料号','抛错点源码可直接定位') },
  @{ id='SC4'; kind='card'; dur=8; head=@('第 4 章 · 一条命令跑全链（中间日志已跳过）','建对文档 → importChanges → 摆件 → 隔离模型 → 布线 → 审计 → DRC') },
  @{ id='SP4a'; kind='seg'; start=278; count=92; sub=@('起跑：建对文档，importChanges 落 30 器件 / 88 带网焊盘 / 27 网络','后面 3 分钟的布线日志本片跳过，下一段直接看判据') },
  @{ id='SP4c'; kind='seg'; start=1150; count=62; sub=@('判据入镜：verdict=PASS steps=25 asserts=23 failed=0','布线后原生 DRC 总数 0；tracks=266 / vias=22') },
  @{ id='SC5'; kind='card'; dur=8; head=@('第 5 章 · 负测一 锁破坏','C82891 → C8734 ｜ PART_CODE_MISMATCH ｜ 流程终止、无制造文件') },
  @{ id='SP5'; kind='seg'; start=1212; count=78; sub=@('换料重跑：锁校验报错并列出期望 / 实际 / 条款','报告落 negatives\lock-broken-report.md') },
  @{ id='SC6'; kind='card'; dur=8; head=@('第 6 章 · 负测二 几何短路','同坐标叠件 ｜ G4 焊盘重叠 ｜ 补原生 DRC 盲区') },
  @{ id='SP6'; kind='seg'; start=1400; count=70; sub=@('原生 DRC 未必报得出的重叠，独立几何层一抓即中','这就是第三级校验存在的理由') },
  @{ id='SC7'; kind='card'; dur=8; head=@('第 7 章 · 产物与回归','四件制造文件 ｜ 三案例回归四项 PASS ｜ 语义化提交') },
  @{ id='SP7'; kind='seg'; start=1560; count=90; sub=@('三个案例各自一条命令跑通，带负测一起四项全 PASS','提交按语义拆分：脚本 / 案例 / 文档 / 产物') },
  @{ id='SP8'; kind='seg'; start=1693; count=70; sub=@('同一轮工程成品：100×70mm，两条隔离开槽','ESP 天线净空区不铺铜、不走线') },
  @{ id='SC8'; kind='card'; dur=10; head=@('判据速查（与 README / ACCEPTANCE_TABLE / REPRODUCE 同口径）','verdict=PASS steps=25 asserts=23 failed=0 ｜ lock-check 违规=0','DRC 0 ｜ tracks=266 vias=22 ｜ 强弱电 11.745mm ｜ 同层最小 0.106mm','github.com/hua9-ai/wifi-relay-smt-agent') }
)

function Write-Text($name, $lines) {
  $p = Join-Path $work $name
  [System.IO.File]::WriteAllText($p, ($lines -join "`n"), $utf8)
  return $name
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
        $size = if ($n -eq 1) { 58 } elseif ($n -eq 2) { 36 } else { 27 }
        $color = if ($n -eq 1) { '0xFFFFFF' } elseif ($n -eq 2) { '0x6FD3FF' } else { '0xB8C4D6' }
        $y = if ($n -eq 1) { 150 } elseif ($n -eq 2) { 260 } else { 380 + (($n - 3) * 74) }
        $filters += ("drawtext=fontfile='{0}':textfile='{1}':fontsize={2}:fontcolor={3}:x=(w-text_w)/2:y={4}" -f $(if($n -eq 1){$fontB}else{$fontR}), $tf, $size, $color, $y)
      }
      $filters += "drawbox=x=340:y=1120:w=1240:h=3:color=0x2B6FB6:t=fill"
      $ffArgs = @('-y','-f','lavfi','-i',("color=c=0x0B1220:s=1920x1200:r=30:d=" + $pc.dur),'-vf', ($filters -join ','), '-t', "$($pc.dur)", '-c:v','libx264','-preset','veryfast','-crf','20','-pix_fmt','yuv420p','-r','30','-movflags','+faststart', $out)
      & $ff @ffArgs 2>&1 | Out-Null
      $manifest += [pscustomobject]@{ id=$pc.id; kind='card'; durSec=$pc.dur; file=(Split-Path $out -Leaf) }
    }
    else {
      $n = 0; $filters = @("trim=end_frame=$($pc.count)", 'scale=1920:1200', 'setpts=PTS-STARTPTS', 'fps=30')
      foreach ($line in $pc.sub) {
        $n++
        $tf = Write-Text ("txt_{0}_{1}.txt" -f $pc.id, $n) @($line)
        $y = if ($pc.sub.Count -gt 1) { if ($n -eq 1) { 'h-176' } else { 'h-112' } } else { 'h-148' }
        $filters += ("drawtext=fontfile='{0}':textfile='{1}':fontsize=34:fontcolor=0xF2F6FC:box=1:boxcolor=0x000000@0.62:boxborderw=16:x=(w-text_w)/2:y={2}" -f $fontR, $tf, $y)
      }
      $ffArgs = @('-y','-framerate','4.202','-start_number',"$($pc.start)",'-i',(Join-Path $fp 'f_%05d.jpg'),'-vf',($filters -join ','),'-c:v','libx264','-preset','veryfast','-crf','20','-pix_fmt','yuv420p','-r','30','-movflags','+faststart', $out)
      & $ff @ffArgs 2>&1 | Out-Null
      $manifest += [pscustomobject]@{ id=$pc.id; kind='seg'; startFrame=$pc.start; frames=$pc.count; speed=1; durSec=[math]::Round($pc.count/4.202,2); file=(Split-Path $out -Leaf) }
    }
    "piece {0} done" -f $pc.id
  }

  $listFile = Join-Path $work 'list.txt'
  [System.IO.File]::WriteAllText($listFile, (($pieces | ForEach-Object { "file 'piece_$($_.id).mp4'" }) -join "`n"), $utf8)
  & $ff -y -f concat -safe 0 -i $listFile -c copy -movflags +faststart $outMp4 2>&1 | Out-Null
}
finally { Pop-Location }

$man = [pscustomobject]@{
  output = $outMp4
  sourceFrames = $fp
  sourceNote = '2026-12-26 单条实录同一批 1763 帧；本片为 5 分钟以内速览版'
  fpsOut = 30; resolution = '1920x1200'
  pieces = $manifest
}
[System.IO.File]::WriteAllText((Join-Path $outDir 'D3-tutorial-short-manifest.json'), ($man | ConvertTo-Json -Depth 5), $utf8)
& $ff -i $outMp4 2>&1 | Select-String -Pattern 'Duration|Stream' | Out-String
