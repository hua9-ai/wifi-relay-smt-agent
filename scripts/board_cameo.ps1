# board_cameo.ps1 — 板面特写：激活 PCB → 拉前窗口 → 适应整板 → 按 4.202fps 抓帧
#
# 为什么需要这一步（踩过的坑，记下来避免后人重踩）：
#   1) EDA 画布不会跟随文档自动适配视口。用 API 直接建/导的板子，画布常停在板框外的空坐标区
#      （黑底网格、什么都没有），录屏里看着像「板子是空的」。
#   2) pcb_Document.zoomToBoardOutline()（doc api 里写作「缩放到板框」）必须先有激活的 PCB 文档，
#      否则返回 false；而且实测它的比例不对——窗口 1520×950 时只框进板子左半（100mm 只显示到 50mm），
#      看起来像放大了 2 倍。所以它只当「激活文档」用，不作为最终取景手段。
#   3) 真正可靠的是视图菜单的「适应全部」，快捷键 K（菜单里直接写着 K）。前提是窗口在前台、焦点在画布上，
#      所以脚本顺序是：置前 → 点一下画布拿焦点 → 发 K。
#   4) 窗口尺寸必须在 K 之前摆好；先 K 再改窗口尺寸会让取景失效（缩放比例不会随窗口重算）。
#   5) SetForegroundWindow 会被前台的其它应用挡住，这里用 AttachThreadInput 借前台线程的输入权限。
#
# 用法：
#   pwsh -File .\scripts\board_cameo.ps1 -Session <sessionId> [-PcbUuid <uuid>] [-CaptureFrames D:\dir] [-HoldSec 10] [-OutPng <png>]

param(
  [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot),
  [Parameter(Mandatory = $true)][string]$Session,
  [string]$PcbUuid = '',
  [string]$CaptureFrames = '',
  [int]$HoldSec = 10,
  [double]$Fps = 4.202,
  [int]$WinWidth = 1520,
  [int]$WinHeight = 950,
  [string]$OutPng = ''
)

$ErrorActionPreference = 'Stop'
$lceda = 'D:\lceda-pro\lceda-pro.exe'
if (-not (Test-Path -LiteralPath $lceda)) {
  $c = (Get-Command lceda-pro -ErrorAction SilentlyContinue | Select-Object -First 1)
  if ($c) { $lceda = $c.Source } else { throw '找不到 lceda-pro' }
}

function Get-Envelope([string]$raw) {
  foreach ($line in ($raw -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{"ok"')) { try { return ($t | ConvertFrom-Json) } catch { return $null } }
  }
  return $null
}

# ---- 1. pcbUuid 缺省从 route B 报告里取
if (-not $PcbUuid) {
  $rp = Join-Path $RepoRoot 'outputs\case01-wifi-relay-smt-linked-routed\report.json'
  if (Test-Path -LiteralPath $rp) {
    $rep = Get-Content -LiteralPath $rp -Raw -Encoding utf8 | ConvertFrom-Json
    $imp = $rep.steps | Where-Object { $_.stage -eq '06b_pcb_import.js' } | Select-Object -First 1
    if ($imp -and $imp.value.pcbUuid) { $PcbUuid = [string]$imp.value.pcbUuid }
  }
}
if (-not $PcbUuid) { throw '未指定 -PcbUuid，且报告里取不到 pcbUuid' }

# ---- 2. 会话标题（= 窗口标题），用来精确定位窗口，避免多个 lceda 窗口串台
$sessTitle = $null
$listEnv = Get-Envelope ((& $lceda session list 2>&1 | Out-String))
if ($listEnv -and $listEnv.ok) {
  $hit = $listEnv.value | Where-Object { $_.sessionId -eq $Session } | Select-Object -First 1
  if ($hit) { $sessTitle = [string]$hit.title }
}

# ---- 3. 激活 PCB 文档（zoomToBoardOutline 顺带跑一次，只用来确认视口已激活）
$js = Join-Path $RepoRoot 'skill\agent\40_board_zoom.js'
if (-not (Test-Path -LiteralPath $js)) { throw "缺少脚本: $js" }
$argsJson = (@{ pcbUuid = $PcbUuid } | ConvertTo-Json -Compress)
$zoomEnv = Get-Envelope ((& $lceda invoke --session $Session --code-file $js --args $argsJson --timeout 180000 2>&1 | Out-String))
if (-not $zoomEnv -or -not $zoomEnv.ok) { throw ('激活 PCB 失败: ' + ($zoomEnv | ConvertTo-Json -Compress -Depth 4)) }
$zoom = $zoomEnv.value

# ---- 4. Win32：找窗口 / 置前 / 摆位 / 点画布 / 发 K
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class CameoWin {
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
        if (title.Length > 0 && t == title) { f = h; return false; }
        if (f == IntPtr.Zero && title.Length > 0 && t.Contains(title)) { f = h; }
      }
      return true;
    }, IntPtr.Zero);
    found = f;
    return f == IntPtr.Zero ? "not-found" : f.ToInt64().ToString();
  }

  public static bool Bring(IntPtr h, int x, int y, int cx, int cy) {
    var fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint my = GetCurrentThreadId();
    bool attached = AttachThreadInput(my, ft, true);
    ShowWindow(h, 9);
    SetWindowPos(h, new IntPtr(-1), x, y, cx, cy, 0u);   // HWND_TOPMOST + 定位/改尺寸
    bool ok = SetForegroundWindow(h);
    AttachThreadInput(my, ft, false);
    return ok;
  }

  public static void ClickCanvas(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(200);
    mouse_event(0x0002, 0, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0004, 0, 0, 0, UIntPtr.Zero);
  }

  public static void PressKey(byte vk) {
    keybd_event(vk, (byte)0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    keybd_event(vk, (byte)0, 0x0002, UIntPtr.Zero);
  }
}
'@

$hwnd = [IntPtr]::Zero
$found = [CameoWin]::Find($sessTitle, [ref]$hwnd)
if ($found -eq 'not-found') { $found = [CameoWin]::Find('WiFi远程控制灯开关设置_SMT版', [ref]$hwnd) }
if ($hwnd -eq [IntPtr]::Zero) { throw "未找到 lceda 窗口（session 标题: '$sessTitle'）" }

$bringOk = [CameoWin]::Bring($hwnd, 0, 0, $WinWidth, $WinHeight)
Start-Sleep -Milliseconds 800
$bringOk = [CameoWin]::Bring($hwnd, 0, 0, $WinWidth, $WinHeight)
Start-Sleep -Milliseconds 1000

# 点画布中心拿焦点，再发 K（视图 → 适应全部）
$cx = [int]($WinWidth * 0.62)
$cy = [int]($WinHeight * 0.55)
[CameoWin]::ClickCanvas($cx, $cy)
Start-Sleep -Milliseconds 900
[CameoWin]::PressKey([byte]0x4B)
Start-Sleep -Milliseconds 1500

# ---- 5. 抓帧（可选）：只抓窗口区域，fps 与全长视频对齐（4.202）
$frameCount = 0
if ($CaptureFrames) {
  New-Item -ItemType Directory -Force -Path $CaptureFrames | Out-Null
  Get-ChildItem $CaptureFrames -Filter 'b_*.jpg' -ErrorAction SilentlyContinue | Remove-Item -Force
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $bmp = New-Object System.Drawing.Bitmap $WinWidth, $WinHeight
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
  $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
  $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality, [int64]92)
  $interval = [int](1000.0 / $Fps)
  $deadline = (Get-Date).AddSeconds($HoldSec)
  while ((Get-Date) -lt $deadline) {
    $t0 = Get-Date
    try { $g.CopyFromScreen(0, 0, 0, 0, $bmp.Size) } catch { Start-Sleep -Milliseconds 50; continue }
    $bmp.Save((Join-Path $CaptureFrames ('b_{0:D5}.jpg' -f $frameCount)), $codec, $ep)
    $frameCount++
    $used = [int]((Get-Date) - $t0).TotalMilliseconds
    $sleep = $interval - $used; if ($sleep -gt 0) { Start-Sleep -Milliseconds $sleep }
  }
  $g.Dispose(); $bmp.Dispose()
} else {
  Start-Sleep -Seconds $HoldSec
}

if ($OutPng) {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $bmp2 = New-Object System.Drawing.Bitmap $WinWidth, $WinHeight
  $g2 = [System.Drawing.Graphics]::FromImage($bmp2)
  $g2.CopyFromScreen(0, 0, 0, 0, $bmp2.Size)
  $bmp2.Save($OutPng, [System.Drawing.Imaging.ImageFormat]::Png)
  $g2.Dispose(); $bmp2.Dispose()
}

# 撤掉置顶，避免挡住后续窗口
[void][CameoWin]::SetWindowPos($hwnd, [IntPtr](-2), 0, 0, 0, 0, 0x0001u -bor 0x0002u)

[ordered]@{
  stage        = 'board-cameo'
  session      = $Session
  sessionTitle = $sessTitle
  hwnd         = $hwnd.ToInt64()
  bringFront   = [bool]$bringOk
  pcbUuid      = $zoom.pcbUuid
  docReady     = $zoom.docReady
  zoomApi      = $zoom.zoomed
  fitBy        = 'hotkey-K-适应全部'
  frames       = $frameCount
  fps          = $Fps
  holdSec      = $HoldSec
} | ConvertTo-Json -Compress
