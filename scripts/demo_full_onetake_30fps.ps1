# demo_full_onetake.ps1 — D3 单条实录（7 段全流程 + 片尾板面镜头，一次录完不分段拼接）
#
# 与 demo_full.ps1 + 事后 cameo 拼接的区别：
#   本脚本一次连续抓帧 —— 先录演示控制台跑完 7 段，结束时把 EDA 窗口拉到前台、最大化、
#   点画布拿焦点、按 K（视图「适应全部」），保持 12 秒，同一串帧里就有了板面收尾。
#   因此成片是「一条时间线」，不是两段素材拼的。
#
# 关键前提（踩过）：
#   1) 抓帧必须是全屏 2048×1280，合成时统一 scale 到 1600×1000；不要让 EDA 窗口只占屏幕一角，
#      否则画面里会露出背后的控制台。
#   2) EDA 窗口必须最大化后再按 K —— 缩放比例不会随窗口尺寸重算。
#   3) SetForegroundWindow 单用会被压住，要 AttachThreadInput 借前台线程权限。
#   4) PCB 标签页在 route B 跑完后本来就是激活态（最后几步 39/35/34/36/09 都是 PCB 文档级脚本），
#      所以这里只需保证窗口在前台 + 画布有焦点。
#
# 用法：pwsh -NoProfile -File .\scripts\demo_full_onetake.ps1 [-HoldSec 12] [-Compose]

param(
  [int]$HoldSec = 12,
  [switch]$Compose,
  [double]$TargetFps = 16,
  [int]$JpegQuality = 72,
  [string]$Frames = 'D:\demo-frames-full-30',
  [string]$OutMp4 = '',
  [string]$Ffmpeg = 'D:\geshigongchang\FormatFactory\ffmpeg.exe'
)

$ErrorActionPreference = 'Continue'
$repo = Split-Path -Parent $PSScriptRoot
Set-Location $repo
$lceda = 'D:\lceda-pro\lceda-pro.exe'
if (-not (Test-Path -LiteralPath $lceda)) { $lceda = 'lceda-pro' }
if (-not $OutMp4) { $OutMp4 = Join-Path $repo ('outputs\demo\D3-demo-full-' + (Get-Date -Format 'yyyyMMdd') + '-30fps.mp4') }

New-Item -ItemType Directory -Force -Path $Frames | Out-Null
Get-ChildItem $Frames -Filter 'f_*.jpg' -ErrorAction SilentlyContinue | Remove-Item -Force
Remove-Item "$Frames\done_full.txt", "$Frames\stop.txt" -ErrorAction SilentlyContinue

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class RecWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool f);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint dx, uint dy, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);

  public static string Find(string title, out IntPtr found) {
    IntPtr f = IntPtr.Zero;
    EnumWindows((h, l) => {
      var sb = new StringBuilder(1024); GetWindowTextW(h, sb, 1024);
      var t = sb.ToString();
      if (t.Length > 0 && IsWindowVisible(h)) {
        if (title.Length > 0 && t.StartsWith(title)) { f = h; return false; }
        if (f == IntPtr.Zero && title.Length > 0 && t.Contains(title)) { f = h; }
      }
      return true;
    }, IntPtr.Zero);
    found = f;
    return f == IntPtr.Zero ? "not-found" : f.ToInt64().ToString();
  }

  public static bool Bring(IntPtr h) {
    var fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint my = GetCurrentThreadId();
    bool attached = AttachThreadInput(my, ft, true);
    ShowWindow(h, 3);                                   // SW_MAXIMIZE
    SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x0001u | 0x0002u);  // HWND_TOPMOST
    bool ok = SetForegroundWindow(h);
    AttachThreadInput(my, ft, false);
    return ok;
  }
  public static void ClickCanvas(int x, int y) {
    SetCursorPos(x, y); System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(120);
    mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
  }
  public static void PressKey(byte vk) {
    keybd_event(vk, (byte)0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    keybd_event(vk, (byte)0, 0x0002, UIntPtr.Zero);
  }
  public static void Untopmost(IntPtr h) {
    SetWindowPos(h, new IntPtr(-2), 0, 0, 0, 0, 0x0001u | 0x0002u);
  }
  public static string Title(IntPtr h) {
    var sb = new StringBuilder(1024); GetWindowTextW(h, sb, 1024); return sb.ToString();
  }
}
'@

$screen = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

# ---- 1. 全屏抓帧作业（目标 ~16fps；实测每帧存盘耗时后按残留间隔补睡，成片再统一升 30fps）
$targetIntervalMs = [int](1000.0 / $TargetFps)
$job = Start-Job -ScriptBlock {
  param($dir, $w, $h, $x, $y, $intervalMs, $quality)
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
  $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality, [int64]$quality)
  $i = 0
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  $deadline = (Get-Date).AddSeconds(960)
  while ((Get-Date) -lt $deadline -and -not (Test-Path (Join-Path $dir 'stop.txt'))) {
    $t0 = Get-Date
    try { $g.CopyFromScreen($x, $y, 0, 0, $bmp.Size) } catch { Start-Sleep -Milliseconds 30; continue }
    $bmp.Save((Join-Path $dir ('f_{0:D5}.jpg' -f $i)), $codec, $ep)
    $i++
    $used = [int]((Get-Date) - $t0).TotalMilliseconds
    $sleep = $intervalMs - $used; if ($sleep -gt 0) { Start-Sleep -Milliseconds $sleep }
  }
  $sw.Stop()
  $g.Dispose(); $bmp.Dispose()
  Set-Content -LiteralPath (Join-Path $dir 'capture-stat.txt') -Value ("frames=$i`nelapsedSec={0}" -f [math]::Round($sw.Elapsed.TotalSeconds,3)) -Encoding utf8
  "frames=$i"
} -ArgumentList $Frames, $screen.Width, $screen.Height, $screen.X, $screen.Y, $targetIntervalMs, $JpegQuality

Start-Sleep -Milliseconds 1200

# ---- 2. 起演示控制台（新窗口），拉前 + 最大化 + 置顶
$env:DEMO_DONE_DIR = $Frames
$cursor = [RecWin]::SetCursorPos($screen.Width - 60, $screen.Height - 20)
$p = Start-Process -FilePath 'pwsh' -ArgumentList @('-NoProfile', '-NoExit', '-File', (Join-Path $repo 'scripts\demo_full.ps1')) -PassThru
Start-Sleep -Seconds 6
$sh = New-Object -ComObject WScript.Shell
for ($t = 0; $t -lt 10; $t++) { $sh.AppActivate($p.Id) | Out-Null; Start-Sleep -Milliseconds 400 }
$hConsole = [RecWin]::GetForegroundWindow()
[RecWin]::ShowWindow($hConsole, 3) | Out-Null
Start-Sleep -Milliseconds 500
[RecWin]::SetWindowPos($hConsole, [IntPtr](-1), 0, 0, 0, 0, 0x0003) | Out-Null   # HWND_TOPMOST + 不改尺寸/位置
"console: topmost + maximized (hwnd=$($hConsole.ToInt64()))"

# ---- 3. 等演示跑完（demo_full.ps1 末尾写 done_full.txt；DEMO_DONE_DIR 已指向 $Frames）
$wait = 0
while ($wait -lt 900 -and -not (Test-Path "$Frames\done_full.txt")) { Start-Sleep -Seconds 5; $wait += 5 }
"demo finished, waited=${wait}s"

# ---- 4. 撤掉控制台置顶，切到本次 route B 的 EDA 窗口
# 选窗口不能只看「最新工程目录」：负测（run-negative.ps1）也会建一个同名工程，且建得更晚。
# 判据改为「工程目录里 PCB 文件够大（>200KB，布线版 ~900KB，空板只有几百字节）且 20 分钟内改过」。
#
# 另一个必须做的事：只 open --path 打开工程，窗口会停在「开始页」，画布上按 K 无效（实测）。
# 必须先 openDocument + waitForDocumentReady 把 PCB 标签页激活 —— 用 run-linked.ps1 -KeepSession
# 打在日志里的 sid 调 40_board_zoom.js 完成这一步。
[RecWin]::Untopmost($hConsole)
Start-Sleep -Milliseconds 600

# 4a. 取 KeepSession 的 sid
$sid = ''
$linkedLog = Get-ChildItem (Join-Path $repo 'logs') -Filter 'case01-wifi-relay-smt-linked-routed-*.log' -ErrorAction SilentlyContinue |
  Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ($linkedLog) {
  $m = Select-String -Path $linkedLog.FullName -Pattern 'session kept \(KeepSession\): ([0-9a-f-]+)' | Select-Object -Last 1
  if ($m) { $sid = $m.Matches[0].Groups[1].Value }
}
"keep-session sid: $sid  (from $($linkedLog.Name))"

# 4b. 激活 PCB 文档（否则窗口停在开始页，K 无效）
$pcbUuid = ''
$rp = Join-Path $repo 'outputs\case01-wifi-relay-smt-linked-routed\report.json'
if (Test-Path -LiteralPath $rp) {
  $rep = Get-Content -LiteralPath $rp -Raw -Encoding utf8 | ConvertFrom-Json
  $imp = $rep.steps | Where-Object { $_.stage -eq '06b_pcb_import.js' } | Select-Object -First 1
  if ($imp) { $pcbUuid = [string]$imp.value.pcbUuid }
}
"pcbUuid: $pcbUuid"
if ($sid -and $pcbUuid) {
  $jsPath = Join-Path $repo 'skill\agent\40_board_zoom.js'
  $a = (@{ pcbUuid = $pcbUuid } | ConvertTo-Json -Compress)
  $raw = (& $lceda invoke --session $sid --code-file $jsPath --args $a --timeout 180000 2>&1 | Out-String)
  $env2 = ($raw -split "`n" | Where-Object { $_.Trim().StartsWith('{"ok"') } | Select-Object -First 1)
  "activate: " + ($env2 -replace '"tabId":"[^"]*"', '')
} else { "WARN: 拿不到 sid/pcbUuid，跳过文档激活" }

# 4c. 找窗口：**不能靠猜**。用 sid 去 session list 里读它自己的 title（形如
#     「<工程目录名> | 嘉立创EDA(专业版) - V4.1.128」），取 ' | ' 前的部分当标题前缀精确匹配。
#     —— 同名工程每次运行都是新时间戳，靠 title.Contains('WiFi远程控制灯开关设置_SMT版') 会串到上一次的窗口
#     （2026-12-26 22:00 那轮就踩了：片尾拍到了上一轮的板子）。另注意 alive 会话的 path 字段是 null，
#     只能从 title 里取工程名；.epcb2 在 pcb/ 子目录下，扫描必须加 -Recurse。
$targetTitle = ''
$projName = ''
if ($sid) {
  $raw2 = (& $lceda session list 2>&1 | Out-String)
  $sessEnv = ($raw2 -split "`n" | Where-Object { $_.Trim().StartsWith('{"ok"') } | Select-Object -First 1)
  if ($sessEnv) {
    $list = ($sessEnv | ConvertFrom-Json).value
    $me = $list | Where-Object { $_.sessionId -eq $sid } | Select-Object -First 1
    if ($me) {
      $targetTitle = [string]$me.title
      $projName = ($targetTitle -split ' \| ')[0]
      "session title: $targetTitle"
    }
  }
}
if (-not $projName) {
  # 退化：20 分钟内、pcb/ 子目录里 PCB 文件 >200KB 的工程目录（布线版 ~750KB，空板只有 300 多字节）
  $cut = (Get-Date).AddMinutes(-20)
  foreach ($d in (Get-ChildItem 'D:\lceda-pro\projects' -Directory -Filter 'WiFi远程控制灯开关设置_SMT版 *' -ErrorAction SilentlyContinue |
                  Sort-Object LastWriteTime -Descending)) {
    if ($d.LastWriteTime -lt $cut) { continue }
    $pcbBytes = (Get-ChildItem $d.FullName -Filter '*.epcb2' -File -Recurse -ErrorAction SilentlyContinue |
                 Measure-Object -Property Length -Sum).Sum
    if ($pcbBytes -and $pcbBytes -gt 200000) { $projName = $d.Name; "fallback routed project: $projName  pcb=$pcbBytes B"; break }
  }
}
"target window title prefix: $projName"

$hwnd = [IntPtr]::Zero
$found = if ($projName) { [RecWin]::Find($projName, [ref]$hwnd) } else { 'no-prefix' }
if ($hwnd -eq [IntPtr]::Zero) {
  # 宁可不拍，也不拍错：串到上一轮的窗口会让「单条实录」名不副实。
  "WARN: 未找到标题以 '$projName' 开头的 EDA 窗口，板面收尾跳过"
} else {
  "matched window: " + [RecWin]::Title($hwnd)
  $bringOk = [RecWin]::Bring($hwnd)
  Start-Sleep -Milliseconds 1500
  $bringOk = [RecWin]::Bring($hwnd)
  Start-Sleep -Milliseconds 1200
  [RecWin]::ClickCanvas([int]($screen.Width * 0.62), [int]($screen.Height * 0.55))
  Start-Sleep -Milliseconds 900
  [RecWin]::PressKey([byte]0x4B)        # K = 视图「适应全部」
  Start-Sleep -Milliseconds 1200
  [RecWin]::PressKey([byte]0x4B)
  "lceda board fit: hwnd=$($hwnd.ToInt64()) bring=$bringOk"
  Start-Sleep -Seconds $HoldSec
  [RecWin]::Untopmost($hwnd)
}

# ---- 5. 停止抓帧
New-Item -ItemType File -Path "$Frames\stop.txt" -Force | Out-Null
Wait-Job $job -Timeout 60 | Out-Null
$stat = Receive-Job $job
Remove-Job $job -Force
$count = (Get-ChildItem $Frames -Filter 'f_*.jpg').Count
"$stat  files=$count"

# ---- 6. 合成（全屏 2048×1280 → 1600×1000；按实测抓帧率入流，输出统一 30fps 重复帧补齐）
if ($Compose -and $count -gt 0) {
  # 实测抓帧率：frames / elapsedSec（抓帧 Job 写的 capture-stat.txt）
  $statPath = Join-Path $Frames 'capture-stat.txt'
  $realFps = $TargetFps
  if (Test-Path -LiteralPath $statPath) {
    $stat = Get-Content -LiteralPath $statPath -Raw -Encoding utf8
    $mF = [regex]::Match($stat, 'frames=(\d+)'); $mE = [regex]::Match($stat, 'elapsedSec=([0-9.]+)')
    if ($mF.Success -and $mE.Success -and [double]$mE.Groups[1].Value -gt 1) {
      $realFps = [math]::Round([double]$mF.Groups[1].Value / [double]$mE.Groups[1].Value, 3)
    }
  }
  $first = Join-Path $Frames 'f_00000.jpg'
  $img = [System.Drawing.Image]::FromFile($first); $fw = $img.Width; $fh = $img.Height; $img.Dispose()
  & $Ffmpeg -y -framerate $realFps -start_number 6 -i (Join-Path $Frames 'f_%05d.jpg') `
    -vf "scale=1600:-2,fps=30,setsar=1" -c:v libx264 -pix_fmt yuv420p -crf 26 -preset medium -r 30 $OutMp4 2>&1 |
    Select-Object -Last 2 | Write-Host
  "composed: $OutMp4  ($fw x $fh -> 1600x1000, captureFps=$realFps, output 30fps)"
}
