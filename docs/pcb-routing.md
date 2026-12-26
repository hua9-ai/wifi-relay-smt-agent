# PCB 布线阶段：脚本化自动布线 + 不信任引擎的几何审计

> 适用工程：`WiFi远程控制灯开关设置_SMT版`（v3 布线工作副本）。全部动作走 `lceda-pro` CLI 的 `invoke`/`--code-file`，不模拟 GUI 点击。

## 1. 为什么布不了：焊盘一开始没有网络

PCB 从原理图导入时只落了封装，**118 个焊盘全部 net 为空**。没有网络的板子没有飞线（ratline）、DRC 不做网络级检查、自动布线也无从下手。

两条路都试过：

| 路线 | 结果 |
| --- | --- |
| `pcb_Net.setNetlist('Protel2', 文本)` | 返回 `true` 但网络一个都没落地；`sys_FileSystem.readFileFromFileSystem` 在本环境返回 `undefined` |
| `pad.setState_Net('GND_S')` | 内存里可读可回写，`save()` 也返回 `true`，但**重开工程后全丢**（`.epcb2` 里查不到网络名） |
| `pcb_PrimitivePad.modify(id, { net })` | **可用**：走图元变更管线，写完 `getAllNetsName()` 立刻出现 27 个网络，文件从 665,449 字节涨到 670,947 字节，重开工程后 `padsWithNet=88 / nets=27` 稳定 |

结论：**网络必须通过 `modify` 注入**，`setState_Net` 只改内存态，`setNetlist` 不可用。

实现：`skill/agent/33_pcb_assign_nets.js`，入参 `{ map: { 设计ator: { 焊盘号: 网络名 } }, save }`。
映射由 `outputs/case01-wifi-relay-smt/netlist-Protel2.txt` 解析得到：**只取括号网络块**（`(` → 网络名 → `U1-9` 引脚 → `)`），
不能把文件头的器件属性区（`DESIGNATOR`/`FOOTPRINT`/`PARTTYPE`…）当网络块，否则会解析出 54 个假器件、126 个假引脚。

实测：`assigned=88 / distinctNets=27 / readbackMismatch=0 / missingKeys=0`，`unfilled=30`（U1/U2/J1 的 NC 与屏蔽脚，本就不接网络）。

## 2. 自动布线的两档引擎，差别很大

| 档位 | 表现 |
| --- | --- |
| `ULTRA_FAST` | 12 秒完成，但 59 个过孔、绕线凌乱；**槽/禁布区一概不避让**，直接压着隔离槽走（DRC 6 条 Track↔Slot Region 违规） |
| `COMPLETION` | 120~160 秒完成，23 个过孔，**会读板内槽与区域**，飞线全通 |

`ULTRA_FAST` 的 `engineConfig` 里 `width` 单位是 mil（40 = 1.02mm、25 = 0.635mm、12 = 0.305mm），几何坐标也是 mil。

## 3. 禁布区与铣槽

- `35_pcb_keepout.js`：先 `clearRouting('all')`，再在**多层（layer 12）**上建两个禁止区域（`NO_COMPONENTS|NO_WIRES|NO_FILLS|NO_POURS`）：
  `ISO_SLOT_KEEPOUT`（隔离槽 43–47mm 外扩 1.2mm）、`ANT_KEEPOUT`（ESP 天线净空 x≥93mm）。
  幂等靠**多边形坐标比对**——`getState_RegionName()` 回读是 `undefined`，按名字删会堆重复区域（实测曾堆到 4 个）。
- `37_add_relay_slot.js`：在继电器线圈与触点之间（K1 pad1/2 在 y≈52mm，pad5/4/3 在 y≈58~64mm）加一条铣槽 23–41mm × 54.2–56.6mm。
  实测这条槽**撞到 K1 的 TH 焊盘**（DRC `Board Outline↔TH Pad min=0 need=1.18`），且对强弱电间距没有帮助，已删除。

## 4. 审计口径（第三段校验）

`36_route_audit.js` 不读 DRC，自己按图元坐标算四件事：

1. **穿槽**：任走线/过孔是否进入任何铣槽矩形（槽从**板框层 11 的折线实际读出**，不写死坐标）；
2. **天线净空**：铜箔是否进入 x ≥ 94mm；
3. **强弱电间距**：HV 网络（AC_L_IN/AC_L_F/PGND/LAMP_L/LAMP_SW）与其余铜箔的最小边到边距离，**要求 2.5mm**（IEC 60664-1，250V、污染度 2、基本绝缘的爬电距离），另记本项目 3.0mm 内部目标与实际差值；
4. **飞线数**：`pcb_Document.getRatlines()` 全量翻页统计（这是 C4 的机器口径，比"网表连通性"更直接）。

实测（R1 挪位 + COMPLETION 重布后）：`ratline=0`、`slotCrossing=0`、`antennaHits=0`，`DRC` 只剩 1 条 Netlist Error。

> **2026-12-26 补充：那条 Netlist Error 是 route A 的结构性产物，已消除。** 根因是 route A 的「游离原理图 + 游离 PCB」不在同一个 Board，`pcb_Document.importChanges` 拿不到源原理图，PCB 器件只能由 API 直落，EDA 便一直报 `Import Changes`。新路线（`cases/case01-wifi-relay-smt/run-linked.ps1 -Route`）用 `dmt_Board.createBoard()` 建成对文档 → `importChanges(schUuid, true)` 导入真实网表 → 走本节同样的 A6 开槽 + COMPLETION 布线 + 独立审计，一次到位：`ratline=0`、`slotCrossing=0`、`antennaHits=0`、`hvToLv=8.231mm`（LAMP_SW↔V5_ISO 由 SLOT1 隔断）、`sameLayerMin=0.115mm`（GND_S↔Q1_B）、`tracks=255`/`vias=23`，**布线后 DRC 总数 0**（八类分组计数全 0）。`-Attempts` 择优已收紧为「审计 PASS 且原生 DRC=0」才停轮（自动布线结果随机，实测曾出现 2 条 `Safe Spacing`）。证据 `outputs/case01-wifi-relay-smt-linked-routed/routing/audit-route-b.json`。

## 5. 挂网后才暴露的两个真问题

- **R1 与 U3 焊盘间距 0.346mm**（要求 0.598mm）：`R1.1(RELAY_CTRL)` ↔ `U3.4/pad3`。这是排版阶段留下的，只有焊盘有网络后 DRC 才会查"异网焊盘间距"。用 `38_nudge_component.js` 把 R1 沿 +x 挪 0.7mm 后该违规消失。
- **强弱电间距不稳**：同一块板反复布线，LAMP_L↔COIL_L 的间距在 1.545 / 1.84 / 2.34 / 2.839mm 之间跳，甚至出现 **-0.254mm（铜箔重叠）**。
  根因不在布线，而在**布局**：K1 的线圈脚（pad1 V5_ISO、pad2 COIL_L，y≈52mm）落在 AC 区（x<43mm），
  而驱动它的 Q1 在弱电区（x≈65mm），线圈网络必须横跨 43–50mm 隔离带——任何布线器都只能贴着槽边挤过去。
  **正确做法是把继电器旋转/移位，让线圈脚朝弱电区、触点在 AC 区，隔离槽正好落在两者之间**，然后再布。

## 5.1 隔离模型重构（A6，已落地并转 PASS）

按上一节的正确做法做了，但落地时发现"旋转移位"其实是**隔离几何本身摆错**，最终改的是隔离模型，不是器件角度：

| 事实（实测焊盘坐标） | 含义 |
| --- | --- |
| U5（HAW6-220S05B2 隔离电源）一次侧 pad1 AC_L_F / pad2 PGND 在 x=5.31mm，二次侧 pad3 V5_ISO / pad5 GND_S 在 x=36.71mm | 板子左半区里**同时**有一次侧（220V）和二次侧（弱电），"x<43mm 全是 AC 区"这个假设不成立 |
| K1（SRD-05VDC-SL-C）线圈 pad1/2 在 y≈52mm，触点 pad5/4/3 在 y≈58~64mm | 线圈与触点是**上下相邻**，隔离面是水平线，不是竖线 |
| 原全局槽画在 x=43~47mm | 它把 U5 二次侧、K1 线圈这些**都在弱电侧**的铜箔和 MCU 区切开了，却没在真正的 220V/弱电交界处切断 → 逼着 V5_ISO / GND_S / COIL_L 横穿槽口，才出现 -0.254mm 铜箔重叠 |

`skill/agent/39_fix_isolation_model.js` 把隔离拆成两条**贴着器件隔离面的局部铣槽**，并把全局竖槽删掉：

| 槽 | 范围（mm） | 隔开什么 |
| --- | --- | --- |
| `U5_PRIMARY_SECONDARY` | x 19.5~22.5 / y 24~40 | U5 一次侧（AC_L_F / PGND）↔ 二次侧（V5_ISO / GND_S） |
| `K1_COIL_CONTACT` | x 23~41 / y 54.19~55.79 | K1 线圈（V5_ISO / COIL_L）↔ 触点（LAMP_L / LAMP_SW / NC） |

为让槽边到焊盘留够 DRC 要求的 1.18mm 净空，先把 K1 五个 TH 焊盘从 `ELLIPSE 110×110mil`（2.79mm）缩到 `80×80mil`（2.03mm）——手焊继电器引脚 1.0mm 孔径、环宽 0.5mm，仍满足手焊强度。

改完重开工程复核（静态核验，不依赖 GUI）：`.epcb2` 从 670,947 B 增到 **904,485 B**，文件内旧槽坐标 `1693/1850` 归零、新槽坐标 `906/2133/1614` 与 `768/886` 均在，27 个网络名全部保留。

重布（COMPLETION 档，60 秒完成，`autoroute-7`）+ `36_route_audit.js` 实测：

| 指标 | 改造前（三轮择优） | 改造后 |
| --- | --- | --- |
| 强弱电最小间距 `hvToLv` | 2.341 / -0.254 / 1.545mm | **11.745mm**（要求 2.5mm，内部目标 3.0mm，`violations=0`，`blocked=true`，最近一对 `LAMP_L`↔`COIL_L` 由 `SLOT1` 物理隔断；布线有随机性，实测落在 8.231~11.745mm 之间，均远高于 2.5mm） |
| 穿槽 `slotCrossing` | 0 | 0 |
| 天线净空 `antennaHits` | 0 | 0 |
| 飞线 `ratlines` | 0 | 0 |
| DRC | 1 条 Netlist Error | 1 条 Netlist Error（无新增电气违规） |

证据：`outputs/case01-wifi-relay-smt/routing/audit-pass-isolation-model-a6.json`。

顺带澄清一个遗留数值：`sameLayerMin` 这次定位到具体一对——`BOOT_NET`（y=20.55mm 水平段）与 `EN_NET`（斜段端点 73.06/20.91mm），边到边 **0.106mm**。这是 ESP-12F 的 EN/BOOT 两根相邻信号在模块下方并行，0.106mm > JLCPCB 最小线距 0.10mm，可制造；DRC（默认间距规则）未报，已作为已知余量记在此处，不再作为结论性缺陷。

## 6. DRC 规则本身的盲区

`JLCPCB Capability(Two Layers Board)` 规则集**没有任何网络类**（`getAllNetClasses()` 为空），
所以 DRC 不会检查 220V 与弱电之间的间距——本次 DRC 全程没报过一条强弱电违规，而独立审计量到 1.5~2.8mm。
布线阶段的安全判据必须靠第 4 节的自检，不能只看 DRC。

## 7. 复现命令

```powershell
# 0. 打开工程（拿到 sessionId）
& D:\lceda-pro\lceda-pro.exe open --path "<v3 eprj3>"

# 1. 挂网（map 由网表解析得到，见 33 脚本头注释）
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\33_pcb_assign_nets.js --args '{"save":true,"map":{...}}'

# 2. 隔离模型重构（两条局部铣槽，删掉全局竖槽；含 K1 焊盘 110→80mil）
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\39_fix_isolation_model.js --args '{"padShrinkMil":80,"dry":false}'

# 3. 禁布区 + 清布线
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\35_pcb_keepout.js --args '{"clearRouting":true}'

# 4. 布线（COMPLETION 档）
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\34_auto_route.js --args '{"pollSec":5,"maxWaitSec":600,"save":true,"optimization":"COMPLETION"}'

# 5. 独立几何审计
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\36_route_audit.js

# 6. 多轮择优（布线有随机性，择优停手）
pwsh -File scripts\route_best_of.ps1 -Attempts 3
```

## 8. 板面取景：为什么录制时画布是黑的

布线跑完，工程里确实有 266 条走线 / 22 个过孔，但录屏切到 EDA 时经常是一片黑底网格——因为**画布视口不会跟随文档走**，脚本建/导的板子默认停在板框外的空坐标区。要拍「整板长什么样」，必须显式做一次取景。

排查结论（都实测过，别再重踩）：

| 手段 | 结果 | 能不能用 |
|---|---|---|
| `PCB_Document.zoomToBoardOutline()`（doc api 里叫「缩放到板框」） | 必须先 `openDocument(pcbUuid)` + `waitForDocumentReady(tabId)` 否则返回 `false`；激活后返回 `true`，但**比例偏大**：1520×950 窗口下只框进板子左半（100mm 的板只显示到 50.8mm / x 轴标尺 2000mil 就到窗口边），像按半幅宽度算的比例 | 只当「激活文档」用，不作取景 |
| `navigateToRegion(left,right,top,bottom)` | 文档明写「本接口不进行缩放操作」，只定位 + 画个矩形框提示 | 不能替代 fit |
| `convertDataOriginToCanvasOrigin` / `getCanvasOrigin` 反推缩放 | 恒等 1:1（`pxPerMil` 前后都 =1、offset=0），量不出真实缩放 | 不能用来校验 fit |
| 视图菜单「适应全部」，快捷键 **K** | 焦点在画布上按 K，一次就把整块板（含板框外铣槽）框满窗口 | **用这个** |
| 视图菜单「适应板框」 | 存在独立菜单项，等价于上面那个 API 的取景口径 | 同 API，比例同样偏大 |

两条硬前提：

1. **先把窗口尺寸摆好，再按 K**。缩放比例不会随窗口尺寸重算；先 K 再改窗口大小，取景立刻失效（这也是最初「板子右半出窗」的直接原因）。
2. **窗口必须真在前台，焦点必须在画布上**。`SetForegroundWindow` 单用会被前台应用压住，要 `AttachThreadInput` 借前台线程的输入权限；`PrintWindow(hwnd, hdc, 2)` 对 Chromium 窗口返回 true 但画面全白，只能真前台 + `CopyFromScreen`。

固化脚本：

```powershell
# 激活 PCB 文档（40_board_zoom.js 里 openDocument + waitForDocumentReady + zoomToBoardOutline）
# → 拉前窗口并摆成 1520×720（板子 100×70，窗口比例贴近板形才不留大片空网格）
# → 点一下画布拿焦点 → 发 K
# → 按 4.202 fps 抓窗口区域帧（与全长视频同帧率，便于拼接）
pwsh -NoProfile -File scripts\board_cameo.ps1 -Session <sid> -PcbUuid <pcbUuid> -CaptureFrames D:\demo-frames-cameo -HoldSec 12 -WinWidth 1520 -WinHeight 720

# 合成（1520×720，11.4 秒）
& D:\geshigongchang\FormatFactory\ffmpeg.exe -y -framerate 4.202 -start_number 0 -i 'D:\demo-frames-cameo\b_%05d.jpg' -vf "scale=1520:-2" -c:v libx264 -pix_fmt yuv420p -crf 24 -preset medium outputs\demo\D3-demo-board-cameo-20261226.mp4
```

`board_cameo.ps1` 的返回值里 `fitBy=hotkey-K-适应全部`、`zoomApi=true`、`bringFront=true` 三项同时成立，才算取景成功；产物见 `outputs/demo/D3-demo-board-cameo-20261226.mp4`（整板 + 走线 + 两条铣槽同框）。

接进全长片有两种做法，**现在用的是第一种（单条实录，不拼接）**：

**A. 单条实录（当前主成片，推荐）** —— 抓帧流从头到尾不停，控制台跑完 7 段后直接把本次工程的 EDA 窗口最大化 + 按「适应全部」再持 12 秒，所以片尾板面与前面是同一串帧：

```powershell
pwsh -NoProfile -File .\scripts\demo_full_onetake.ps1 -Compose -HoldSec 12
# 产物：outputs\demo\D3-demo-onetake-<日期>.mp4（全屏 2048×1280 抓帧 → scale 1600×1000，4.202fps）
```

选窗这一步有个坑：`session list` 里 alive 会话的 `path` 是 `null`，项目名只能从 `title` 取（形如 `<工程目录名> | 嘉立创EDA(专业版) - V4.1.128`）；靠标题 `Contains('WiFi远程控制灯开关设置_SMT版')` 会串到上一次同名工程的窗口——第一次就拍成了上一轮的板子，只能删片重录。正解：从 `run-linked.ps1 -KeepSession` 的日志里取 sid，再用它查 `title`，拿 `' | '` 前的部分精确匹配。

**B. 事后拼接（分段录制时才用）** —— 片子 1600×1000@4.202fps、cameo 1520×720@4.202fps，帧率一致才能直接 `concat`；画幅不同要补黑边，不能 `-c copy`：

```powershell
& D:\geshigongchang\FormatFactory\ffmpeg.exe -y `
  -i outputs\demo\D3-demo-full-<主片>.mp4 `
  -i outputs\demo\<cameo>.mp4 `
  -filter_complex "[0:v]setsar=1,fps=4.202[f0];[1:v]scale=1600:-2,pad=1600:1000:0:121:black,setsar=1,fps=4.202[f1];[f0][f1]concat=n=2:v=1:a=0[v]" `
  -map "[v]" -c:v libx264 -pix_fmt yuv420p -crf 26 -preset medium outputs\demo\D3-demo-full-20261226.mp4
```
