# board_tour.ps1 — 图纸实拍：原理图整页 → PCB 整板 → 局部放大 → 回整板，一条连续抓帧流
#
# 与 board_cameo.ps1 的差别：cameo 只拍 PCB 小窗特写；本脚本按「看图纸」的顺序走一遍，
# 原理图与 PCB 各取整页（视图「适应全部」K），再滚轮放大看走线细节，最后回到整板，
# 全程一条 4.202fps 的抓帧流（中间不换流、不剪断）。
#
# 用法：
#   pwsh -File .\scripts\board_tour.ps1 -Session <sessionId> [-Frames D:\boardshot] [-OutMp4 <mp4>]

param(
  [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
  [Parameter(Mandatory = $true)][string]$Session,
  [string]$SchUuid = '',
  [string]$PcbUuid = '',
  [string]$Frames = 'D:\boardshot',
  [string]$OutMp4 = '',
  [double]$Fps = 4.202,
  [int]$WinW = 1920,
  [int]$WinH = 1200,
  [int]$WinX = 64,
  [int]$WinY = 0,
  [int]$SchHoldSec = 10,
  [int]$PcbHoldSec = 12,
  [int]$ZoomHoldSec = 9,
  [int]$BackHoldSec = 6,
  [int]$WheelNotches = 2,
  [int]$SchZoomOut = 1,
  [int]$SchZoomIn = 2,
  [int]$SchZoomHoldSec = 7,
  [int]$SchZoomPointX = 960,
  [int]$SchZoomPointY = 690,
  [int]$ZoomPointX = 1270,
  [int]$ZoomPointY = 420,
  [int]$PcbPanY = 230
)

$ErrorActionPreference = 'Stop'
$lceda = 'D:\lceda-pro\lceda-pro.exe'
if (-not (Test-Path -LiteralPath $lceda)) {
  $c = (Get-Command lceda-pro -ErrorAction SilentlyContinue | Select-Object -First 1)
  if ($c) { $lceda = $c.Source } else { throw '找不到 lceda-pro' }
}
$ff = 'D:\geshigongchang\FormatFactory\ffmpeg.exe'

function Get-Envelope([string]$raw) {
  foreach ($line in ($raw -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{"ok"')) { try { return ($t | ConvertFrom-Json) } catch { return $null } }
  }
  return $null
}

# ---- 1. 文档 uuid：缺省从 route B 报告里取（06b 同时给出 schUuid / pcbUuid）
if (-not $SchUuid -or -not $PcbUuid) {
  $rp = Join-Path $RepoRoot 'outputs\case01-wifi-relay-smt-linked-routed\report.json'
  if (-not (Test-Path -LiteralPath $rp)) { throw "缺少报告: $rp" }
  $rep = Get-Content -LiteralPath $rp -Raw -Encoding utf8 | ConvertFrom-Json
  $imp = $rep.steps | Where-Object { $_.stage -eq '06b_pcb_import.js' } | Select-Object -First 1
  if (-not $SchUuid -and $imp.value.schUuid) { $SchUuid = [string]$imp.value.schUuid }
  if (-not $PcbUuid -and $imp.value.pcbUuid) { $PcbUuid = [string]$imp.value.pcbUuid }
}
if (-not $SchUuid -or -not $PcbUuid) { throw '取不到 schUuid / pcbUuid' }

# ---- 2. 会话标题（= 窗口标题）
$sessTitle = $null
$listEnv = Get-Envelope ((& $lceda session list 2>&1 | Out-String))
if ($listEnv -and $listEnv.ok) {
  $hit = $listEnv.value | Where-Object { $_.sessionId -eq $Session } | Select-Object -First 1
  if ($hit) { $sessTitle = [string]$hit.title }
}

# ---- 3. Win32
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class TourWin {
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

  public static IntPtr Find(string title) {
    IntPtr f = IntPtr.Zero;
    EnumWindows((h, l) => {
      var sb = new StringBuilder(1024); GetWindowTextW(h, sb, 1024);
      var t = sb.ToString();
      if (t.Length > 0 && IsWindowVisible(h) && title.Length > 0 && t == title) { f = h; return false; }
      return true;
    }, IntPtr.Zero);
    return f;
  }

  public static bool Bring(IntPtr h, int x, int y, int cx, int cy) {
    var fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint my = GetCurrentThreadId();
    AttachThreadInput(my, ft, true);
    ShowWindow(h, 9);
    SetWindowPos(h, new IntPtr(-1), x, y, cx, cy, 0u);
    bool ok = SetForegroundWindow(h);
    AttachThreadInput(my, ft, false);
    return ok;
  }

  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
  }

  public static void Wheel(int x, int y, int notches) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(250);
    mouse_event(0x0800, 0, 0, (uint)(notches * 120), UIntPtr.Zero);
  }

  // 中键拖拽平移画布：先中键按下，再分段相对移动，最后抬起
  public static void Pan(int x, int y, int dx, int dy) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(250);
    mouse_event(0x0020, 0, 0, 0, UIntPtr.Zero); // MOUSEEVENTF_MIDDLEDOWN
    System.Threading.Thread.Sleep(150);
    int steps = 12;
    int sx = dx / steps, sy = dy / steps;
    for (int i = 0; i < steps; i++) {
      mouse_event(0x0001, 0, 0, 0, UIntPtr.Zero); // 占位，保持事件节奏
      SetCursorPos(x + sx * (i + 1), y + sy * (i + 1));
      System.Threading.Thread.Sleep(60);
    }
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0040, 0, 0, 0, UIntPtr.Zero); // MOUSEEVENTF_MIDDLEUP
  }

  public static void Key(byte vk) {
    keybd_event(vk, (byte)0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    keybd_event(vk, (byte)0, 0x0002, UIntPtr.Zero);
  }
}
'@

$hwnd = [TourWin]::Find($sessTitle)
if ($hwnd -eq [IntPtr]::Zero) { throw "未找到 lceda 窗口（session 标题: '$sessTitle'）" }

# ---- 4. 抓帧器（一条流水，编号连续）；目录用新的，避免误删既有素材
New-Item -ItemType Directory -Force -Path $Frames | Out-Null
if ((Get-ChildItem $Frames -Filter 't_*.jpg' -ErrorAction SilentlyContinue | Measure-Object).Count -gt 0) {
  throw "抓帧目录里已有 t_*.jpg：$Frames（请换一个空目录，脚本不做批量删除）"
}
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$bmp = New-Object System.Drawing.Bitmap $WinW, $WinH
$g = [System.Drawing.Graphics]::FromImage($bmp)
$codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
$ep = New-Object System.Drawing.Imaging.EncoderParameters 1
$ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality, [int64]92)
$interval = [int](1000.0 / $Fps)
$script:fcount = 0   # 注意：不要叫 $frames（PowerShell 变量名不区分大小写，会撞上参数 $Frames）

function Capture-After([int]$seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $t0 = Get-Date
    try { $script:g.CopyFromScreen($script:WinX, $script:WinY, 0, 0, $script:bmp.Size) } catch { Start-Sleep -Milliseconds 60; continue }
    $script:bmp.Save((Join-Path $script:Frames ('t_{0:D5}.jpg' -f $script:fcount)), $script:codec, $script:ep)
    $script:fcount++
    $used = [int]((Get-Date) - $t0).TotalMilliseconds
    $sleep = $script:interval - $used; if ($sleep -gt 0) { Start-Sleep -Milliseconds $sleep }
  }
}

# 视图动作走 API（zoomToAllPrimitives），不依赖窗口焦点和 K 快捷键：
# 焦点一旦飘到别的控件，K 就失效，本轮首轮实拍就踩了这个坑。
$docJs = Join-Path $RepoRoot 'skill\agent\42_open_fit.js'
if (-not (Test-Path -LiteralPath $docJs)) { throw "缺少脚本: $docJs" }

function Open-Fit([string]$uuid) {
  $a = (@{ uuid = $uuid; fit = $true } | ConvertTo-Json -Compress)
  $env2 = Get-Envelope ((& $lceda invoke --session $Session --code-file $docJs --args $a --timeout 180000 2>&1 | Out-String))
  if (-not $env2 -or -not $env2.ok) { throw ('打开/缩放文档失败: ' + ($env2 | ConvertTo-Json -Compress -Depth 4)) }
  return $env2.value
}

# 画布中心（窗口 1920 宽，左侧工程树约 340px；画布纵向 75~1200）
$canvasX = [int](($WinW + 340) / 2)
$canvasY = [int]($WinH * 0.53)

# 先摆窗口 + 拿焦点
[void][TourWin]::Bring($hwnd, $WinX, $WinY, $WinW, $WinH)
Start-Sleep -Milliseconds 900

# 段 A：原理图整页（适应全部 → A4 图框与全部器件入画），再向外滚一格留边，避免底边被窗口切掉
$sch = Open-Fit $SchUuid
Start-Sleep -Milliseconds 1200
[void][TourWin]::Bring($hwnd, $WinX, $WinY, $WinW, $WinH)
Start-Sleep -Milliseconds 1000
if ($SchZoomOut -gt 0) { [TourWin]::Wheel($canvasX, $canvasY, (-1 * $SchZoomOut)) ; Start-Sleep -Milliseconds 1200 }
Capture-After $SchHoldSec

# 段 B：原理图局部放大（滚轮压在 ESP8266 / CH340 / 光耦那一片，放大到能看清网络名与引脚）
if ($SchZoomIn -gt 0) {
  [TourWin]::Wheel($SchZoomPointX, $SchZoomPointY, $SchZoomIn)
  Start-Sleep -Milliseconds 1500
  Capture-After $SchZoomHoldSec
  [TourWin]::Wheel($SchZoomPointX, $SchZoomPointY, (-1 * $SchZoomIn))
  Start-Sleep -Milliseconds 1500
}

# 段 C：PCB 整板（适应全部会把板外的槽孔图形一起框进来，板子偏上，这一段就先这么看全板）
$pcb = Open-Fit $PcbUuid
Start-Sleep -Milliseconds 1200
[void][TourWin]::Bring($hwnd, $WinX, $WinY, $WinW, $WinH)
Start-Sleep -Milliseconds 1500
Capture-After $PcbHoldSec

# 段 D：PCB 走线放大（光标压在板上走线最密的区域，缩放以光标为中心）
[TourWin]::Wheel($ZoomPointX, $ZoomPointY, $WheelNotches)
Start-Sleep -Milliseconds 1500
Capture-After $ZoomHoldSec

# 段 E：滚回来 → 中键把板面挪到视野中间（中键拖拽之后 EDA 会吃掉后续滚轮事件，所以平移放在最后）
[TourWin]::Wheel($ZoomPointX, $ZoomPointY, (-1 * $WheelNotches))
Start-Sleep -Milliseconds 1800
if ($PcbPanY -ne 0) { [TourWin]::Pan($canvasX, 600, 0, $PcbPanY) ; Start-Sleep -Milliseconds 1200 }
Capture-After $BackHoldSec

# 撤置顶
[void][TourWin]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, 0x0001u -bor 0x0002u)
$g.Dispose(); $bmp.Dispose()

$compose = $null
if ($OutMp4) {
  & $ff -y -framerate $Fps -start_number 0 -i (Join-Path $Frames 't_%05d.jpg') `
    -vf "scale=1920:1200,fps=30" -c:v libx264 -preset veryfast -crf 20 -pix_fmt yuv420p -r 30 -movflags +faststart $OutMp4 2>&1 | Out-Null
  $compose = (& $ff -i $OutMp4 2>&1 | Select-String -Pattern 'Duration' | Out-String).Trim()
}

[ordered]@{
  stage        = 'board-tour'
  session      = $Session
  sessionTitle = $sessTitle
  schUuid      = $SchUuid
  pcbUuid      = $PcbUuid
  schDocReady  = $sch.docReady
  pcbDocReady  = $pcb.docReady
  frames       = $fcount
  fps          = $Fps
  window       = "$WinW x $WinH @ $WinX,$WinY"
  holds        = @{ sch = $SchHoldSec; pcb = $PcbHoldSec; zoom = $ZoomHoldSec; back = $BackHoldSec }
  wheelNotches = $WheelNotches
  schZoomOut   = $SchZoomOut
  schZoomIn    = "$SchZoomIn @ $SchZoomPointX,$SchZoomPointY"
  zoomPoint    = "$ZoomPointX,$ZoomPointY"
  outMp4       = $OutMp4
  durationInfo = $compose
} | ConvertTo-Json -Compress -Depth 4
