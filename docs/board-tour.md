# 图纸实拍：原理图整页 → 局部放大 → 板面走线（`D3-board-tour-20261228.mp4`）

这一支专门补「图纸本身长什么样」。前几支片子（6:58 单条实录、7:05 / 8:38 教程版、4:10 速览版）的画面主体是**终端里的日志与判据**，EDA 画布只在片尾出现 11~12 秒；原理图整页此前从未入镜。本片把镜头交给 EDA：

**原理图整页（A4 图框 + 标题栏完整入画）→ 放大到能看清网络名/引脚 → PCB 整板 → 放大看红蓝双面走线 → 回整板。**

## 一、成片规格

| 项 | 值 |
| --- | --- |
| 文件 | `outputs/demo/D3-board-tour-20261228.mp4` |
| 时长 | 43.07 s |
| 分辨率 / 帧率 | 1920×1200 / 30 fps（源抓帧 1920×1200 @ 4.202 fps） |
| 大小 | 3,107,758 B（2.96 MB） |
| 录制方式 | 一条连续抓帧流（181 帧 `t_00000`~`t_00180`），中间不换流、不剪断、无拼接 |
| 工程 | `WiFi远程控制灯开关设置_SMT版 20261226221544`（本轮 route B 全链产物，非历史副本） |
| 文档 | 原理图页 `bd369309f8575247`（`Schematic1 / P1`，A4）、PCB `f458626cb57b585b`（`PCB1`） |

## 二、镜头顺序（与成片时间轴）

| 时间 | 内容 | 取景方式 |
| --- | --- | --- |
| 0:00–0:10 | 原理图整页 | `openDocument` + `zoomToAllPrimitives` 后再向外滚一格留边，A4 图框、标题栏、全部器件与网络名入画 |
| 0:10–0:17 | 原理图局部放大 | 滚轮压在 ESP8266 / CH340C / AMS1117 / 光耦 / 继电器那一片（窗口坐标 960,690），放大到能读引脚名与网络名 |
| 0:17–0:29 | PCB 整板 | `openDocument` + `zoomToAllPrimitives`，100×70mm 板框、铣槽、全部封装与走线入画 |
| 0:29–0:38 | PCB 走线放大 | 滚轮压在板上走线最密的一片（窗口坐标 1270,420），能看到顶层红色走线、底层蓝色走线、过孔与焊盘 |
| 0:38–0:43 | 回到整板 | 反向滚轮 + 中键拖拽把板面挪到视野中间，收尾停在整板 |

## 三、复现命令

```powershell
pwsh -NoProfile -File .\scripts\board_tour.ps1 `
  -Session <lceda 会话 id> `
  -SchUuid <原理图页 uuid> -PcbUuid <PCB uuid> `
  -Frames D:\boardshot -OutMp4 outputs\demo\D3-board-tour-20261228.mp4
```

- 会话 id 用 `lceda-pro session list` 取，脚本按 title **精确匹配**窗口（同一工程有多个副本时不会串窗）。
- 文档 uuid 可从 `outputs/case01-wifi-relay-smt-linked-routed/report.json` 的 `06b_pcb_import.js` 取；若原理图打不开，用 `skill/agent/44_zoom_region.js` 或 `dmt_Schematic.getAllSchematicPagesInfo()` 现查页 uuid（**页 uuid ≠ 原理图根 uuid**，`openDocument` 只认页 uuid）。
- 合成固定 `-framerate 4.202`（实测抓帧率），`scale=1920:1200`，`fps=30`。

## 四、踩坑记录（都是本轮实测）

| 现象 | 原因 | 处理 |
| --- | --- | --- |
| 视图「适应全部」按 K 键无效 | 焦点不在画布时 K 被别的控件吃掉 | 改用 API `zoomToAllPrimitives(tabId)`，不依赖焦点 |
| `openDocument` 报 `documentUuidOrTabId 必须为非空字符串` | 传的是原理图**根** uuid，不是页 uuid | 先 `getAllSchematicPagesInfo()` 取页 uuid |
| 原理图放到底边被窗口切掉 | `zoomToAllPrimitives` 贴边、无留边 | 适应后再向外滚一格（`-SchZoomOut 1`） |
| PCB 整板偏上、下方大片空白 | 视野里还有板外槽孔图形，包围盒比板框大 | 收尾用中键拖拽把板面挪到中间（`-PcbPanY 230`） |
| 中键拖拽之后的滚轮缩放无效 | 拖拽留下捕获状态，EDA 吃掉后续滚轮事件 | **先滚轮缩放，再平移**，平移只放在最后一段 |
| `getCurrentRenderedAreaImage` 前后两张字节完全相同 | 渲染图有缓存，拿不到“改完视图”的即时画面 | 改用屏幕抓帧取景核对，不靠它校准 |
| 抓帧计数量变量叫 `$frames` 与参数 `$Frames` 冲突 | PowerShell 变量名不区分大小写，计数器把目录参数覆盖成 0 | 计数器改名 `$fcount` |
