# WiFi远程控制灯开关设置_SMT版 — lceda-pro CLI 硬件自动化工作流

> 嘉立创 OSHWHub AI 硬件工具生态赛 · AI-Agent 赛道参赛仓库
> 仓库地址：`https://github.com/hua9-ai/wifi-relay-smt-agent`

## 一、项目介绍

用**自然语言硬件需求**驱动 `lceda-pro` CLI（v4.1.128）完成 ESP8266 WiFi 远程灯控板的工程生成、约束锁复验、三段校验与制造文件输出。全程不模拟鼠标点击，所有动作都是可复现的命令 + JS 源码，可录像核验。

- 主控：ESP-12F（C82891，SMD 24×16）
- 供电：AC220V → 保险丝 → 压敏 → 隔离 AC-DC（HAW6-220S05B2，3750VAC）→ 5V → AMS1117-3.3
- 隔离：PC817 光耦跨隔离带，PGND 与 GND_S **禁止直连**
- 输出：5V 继电器 SRD-05VDC-SL-C 控灯，触点经 5.08mm 端子引出
- 工艺：SMT 25 件 + 后焊白名单 5 件（U5 / K1 / J2 / J3 / RV1）

### 使用场景与解决的问题

**使用场景**：面向需要把一句硬件需求尽快变成可打样板卡的个人开发者和小团队。典型场景是 WiFi 灯控、MCU 最小系统、小尺寸控制板这类 SMT 样板——方案要反复改版，料号、地网、隔离间距和下载口等约束容易在迭代中被悄悄换掉。

**解决的问题**：

1. 需求 → 可执行产物：自然语言需求直接落成约束锁、带立创料号 BOM 和 CLI 脚本，不靠手工在 EDA 里逐点画；
2. 改版不走样：主控料号、地网命名、隔离间距、下载口等锁定项，每次改版回读画布真实料号逐条复验，被换即拦截、不出生产文件；
3. 补原生 DRC 盲区：结构校验 → ERC/DRC → 独立几何自检三级把关，覆盖 220V 与弱电间距、焊盘粘连、天线净空等原生 DRC 不查的项；
4. 结果可追溯、可复现：每一步都回读画布真实数据做机器断言，留日志、报告和提交记录，评审按 `REPRODUCE.md` 一键复现，不靠脚本自述。

## 二、目录结构

```
wifi-relay-smt-agent/
├─ README.md                  本文件：项目介绍 + 流程图 + 视频说明 + 时间节点
├─ ACCEPTANCE_TABLE.md        验收表：条目 / 证据 / 状态
├─ REPRODUCE.md               评审一键复现
├─ docs/                      立项稿、提示词合集、SMT 物料表、安全说明
├─ skill/agent/               约束锁与三段校验的 CLI 阶段脚本
│   ├─ 00_bootstrap.js        建工程 + 建原理图，回读落地路径
│   ├─ 01_place.js            case01 主器件放置（含图框/标题栏/重叠自检）
│   ├─ 20_place_parts.js      通用放件（case02/03 复用）
│   ├─ 23_connect_nets.js     通用网络标签连通性（case02/03 复用）
│   ├─ 24_pcb_board.js        通用 PCB 落地 + 板框 + 板内自检
│   ├─ 13_lock_check.js       约束锁复验（锁破坏即 LOCK_VIOLATION 终止）
│   └─ 02_pinmap.js           导出真实引脚表（网表生成的唯一依据）
├─ cases/
│   ├─ case01-wifi-relay-smt/ 样板工程：spec.json / expected.json / run.ps1
│   ├─ case02-stm32f103-20x30/ STM32F103C8T6 最小系统（20×30mm），已跑通
│   └─ case03-555-breath-led/  555 呼吸灯（40×40mm，上限 50×50），已跑通
├─ scripts/run_all_cases.ps1  批量回归
├─ scripts/demo_full.ps1      录像：7 段全流程 + 布线审计特写（实抓约 14.5fps、成片 30fps）
├─ scripts/board_cameo.ps1    录像：板面成品特写（激活 PCB → 窗口置前 → 视图「适应全部」K → 抓帧）
├─ logs/                      每次运行的带时间戳终端日志
└─ outputs/                   eprj3、Gerber、BOM、坐标、PDF、report.json / report.md
```

## 三、完整工作流程图

```mermaid
flowchart TD
    A[自然语言硬件需求] --> B[立项稿要点]
    B --> C[constraint-lock.json 约束锁基线固化]
    C --> D[带立创料号 BOM]
    D --> E{首版还是增量改版}
    E -- 首版 --> F[00_bootstrap: 建工程/原理图]
    F --> G[01_place: 按料号放置器件]
    G --> H[02_pinmap: 导出真实引脚表]
    H --> I[网表生成与灌入]
    I --> J[约束锁逐条复验]
    E -- 增量改版 --> K[加载旧 eprj3 + 局部补丁]
    K --> J
    J --> L{锁定项是否全通过}
    L -- 任一破坏 --> M[输出约束锁破坏报告 → 终止，禁止导出生产文件]
    L -- 全通过 --> N[输出变更对照表 变动/未变动网络]
    N --> O[第一级 format-validate 结构校验]
    O --> P[第二级 ERC / DRC 电气校验]
    P --> Q[第三级 独立几何自检]
    Q --> R{三级是否全通过}
    R -- 否 --> S[输出问题清单 → 终止]
    R -- 是 --> T[机器量化断言比对 expected.json]
    T --> U[制造文件输出 Gerber/BOM/坐标/PDF]
    U --> V[版本记录 / 测试报告 / 验收表更新]
    V --> W[Git 语义化提交与推送]
```

### 图文对齐说明（与上图节点一一对应）

| 节点 | 做的事 | 落地文件 | 证据 |
|---|---|---|---|
| 立项稿要点 | 需求→指标→器件→约束的书面化 | `docs/立项稿.md` | — |
| 约束锁固化 | 锁定 20+ 条基线，区分 locked 与可改 | `cases/case01-wifi-relay-smt/spec.json` | 修订记录 |
| 带料号 BOM | 30 件器件，SMT 25 / 后焊 5 | `docs/smt-bom.md` | 商城料号 |
| 00_bootstrap | 建工程、建原理图、回读路径 | `skill/agent/00_bootstrap.js` | `logs/*.log` |
| 01_place | 13 颗主器件按料号放置并断言 | `skill/agent/01_place.js` | `logs/*.log` |
| 02_pinmap | 导出真实引脚号，禁止猜引脚 | `skill/agent/02_pinmap.js` | `outputs/*/pinmap.json` |
| 约束锁复验 | 逐条比对锁定项，破坏即停 | 阶段 2 脚本 | 破坏报告 |
| 三段校验 | format-validate → ERC/DRC → 几何自检 | 阶段 2 脚本 | `report.json` |
| 断言比对 | 器件数/网络数/DRC/飞线/间距/锁标记 | `expected.json` | `report.json` |
| 制造文件 | eprj3 + Gerber + BOM + 坐标 + PDF | `outputs/*/` | 产物目录 |

## 四、演示视频说明

录屏 7 段，一段一条命令，全程可见终端；逐镜台词与操作清单见 [`docs/录像脚本.md`](docs/录像脚本.md)。

1. **仓库目录 + 赛事信息**：展开 7 个固定目录，打开 `README.md`、`ACCEPTANCE_TABLE.md`、`REPRODUCE.md`
2. **豆包 Agent 需求交互**：展示需求原文 → 立项稿要点 → constraint-lock → 料号 BOM → 脚本指令的固定输出顺序
3. **约束锁与脚本输出**：打开 `spec.json`（locked 条目与修订记录）与 `13_lock_check.js`（LOCK_VIOLATION 抛错处）
4. **正常流程执行**：`pwsh -File .\cases\case01-wifi-relay-smt\run.ps1`，14 个阶段全绿，`verdict=PASS`
5. **锁破坏异常拦截**：`pwsh -File .\cases\case01-wifi-relay-smt\run-negative.ps1` 的 NEG-1：`neg/01_lock_break.js` 把 U1 换成 C8734 → `13_lock_check.js` 外层抛 `LOCK_VIOLATION`（违反明细 `PART_CODE_MISMATCH`：C82891→C8734），流程终止、不出制造文件，报告落 `negatives/lock-broken-report.md`
6. **三段校验 + 几何短路拦截 + 断言比对**：同一条命令的 NEG-2：PCB 上把 R1、R2 同封装摆到同一点 → `10_geom_check.js` 命中 **G4 焊盘重叠/粘连**（minClearance = −0.864 mm），报告落 `negatives/geom-short-report.md`；再对照 `report.json` 的三级校验与断言表
7. **产物 + 三案例回归 + Git 提交推送**：打开 `outputs/.../manufacture` 与 `schematic.png`，跑 `pwsh -File .\scripts\run_all_cases.ps1 -IncludeNegative`（case01/02/03 + 负面测试 四项全 PASS），`git log` 后 `git push`

视频文件名建议 `docs/demo-2027xxxx.mp4`，发布到 B 站/YouTube 后把链接补到本节末尾的“演示视频链接”处。

**教程版的四个变体（2026-12-27）**：`D3-tutorial-fullspeed-20261227.mp4`（**8:38 全原速**，零加速、无 2× 角标，`make_tutorial.ps1 -FullSpeed`）、`D3-tutorial-voiced-20261227.mp4`（**7:05 + 中文口播**，`make_voiced_tutorial.ps1`）、`D3-tutorial-fullspeed-voiced-20261227.mp4`（**8:38 + 中文口播**，`make_voiced_tutorial.ps1 -FullSpeed`，第 4 章旁白文案换成"原速播放"并加中途提示）。全部在 `outputs/demo/` 下；四者画面帧与字幕完全一致，只差速度与音轨，说明与旁白对齐表见 `docs/tutorial-cut.md` 第五节。

**速览版（2026-12-27，5 分钟以内）**：`D3-tutorial-short-20261227.mp4`（**4:10**，7 张章节卡 + 9 段关键画面，第 4 章 3 分钟日志整段跳过）与 `D3-tutorial-short-voiced-20261227.mp4`（**4:10 + 口语讲师腔旁白**，`make_voiced_tutorial.ps1 -Short`）。两者都在 `outputs/demo/`，取舍与源帧表见 `docs/tutorial-cut.md` 第七节。

**图纸实拍（2026-12-28）**：`D3-board-tour-20261228.mp4`（**43 秒**，一条连续抓帧流）。上面所有片子画面主体都在终端，EDA 画布只出现在片尾十余秒，原理图整页此前从未入镜；这一支把镜头交给 EDA，按「原理图整页 → 原理图局部放大 → PCB 整板 → 走线放大 → 回整板」走一遍，取景方式（API `zoomToAllPrimitives` + 留边 + 滚轮定位 + 末段中键平移）与六个踩坑见 `docs/board-tour.md`。

**演示视频链接**（2026-12-30 重录，route B 口径，三支 30fps 实录；原始抓帧约 14.5fps，成片统一 30fps 输出）：

1. **全流程走查（7 段 + 板面收尾，一整条实录 10 分 00 秒）** —— `outputs/demo/D3-demo-full-20261230-30fps.mp4`
   https://github.com/hua9-ai/wifi-relay-smt-agent/blob/main/outputs/demo/D3-demo-full-20261230-30fps.mp4
   段 1 仓库结构与提交历史 → 段 2 需求/立项稿/33 条约束锁/带料号 BOM/脚本序号 → 段 3 `13_lock_check.js` 抛错点 → 段 4 **真跑** `run-linked.ps1 -Route`（25 步，建对文档 → `importChanges` comps=30 / padsWithNet=88 / nets=27 → 摆件 → 板框 → A6 隔离模型 → COMPLETION 布线 → 审计 PASS → 布线后 DRC=0，结尾 `verdict=PASS steps=25 asserts=23 failed=0`）→ 段 5 **真跑** `run-negative.ps1`（外层 `LOCK_VIOLATION`，明细单项 `PART_CODE_MISMATCH`：U1 C82891→C8734）→ 段 6 几何短路 + route B 布线审计逐项 + `report.json` 断言清单 → 段 7 制造文件、5/5 全量回归汇总、`git log`/`git status` → **板面收尾**（同一条抓帧流里接着录：本次工程的 EDA 窗口置前 + 最大化 + 视图「适应全部」，整板 100×70mm、红蓝走线与两条铣槽一次全框）。
2. **布线审计特写（33 秒）** —— `outputs/demo/D3-demo-routeB-audit-20261230-30fps.mp4`
   https://github.com/hua9-ai/wifi-relay-smt-agent/blob/main/outputs/demo/D3-demo-routeB-audit-20261230-30fps.mp4
   实录断言逐条落盘：`ratline=0`、`slotCrossing=0`、`antennaHits=0`、`hvToLv≥2.5mm`、`drcPostPhysical=0`、四件制造文件非空，结尾 `verdict=PASS steps=25 asserts=23 failed=0`。
3. **板面成品特写（11 秒，独立版）** —— `outputs/demo/D3-demo-board-cameo-20261230-30fps.mp4`
   https://github.com/hua9-ai/wifi-relay-smt-agent/blob/main/outputs/demo/D3-demo-board-cameo-20261230-30fps.mp4
   「整板长什么样」的小窗特写：100×70mm 板框、K1 继电器 / J2·J3 端子 / U5 隔离电源（含两条局部铣槽）/ ESP-12F 天线净空区 / CH340 与 Type-C、红蓝双面走线一次全框（1600×1000，30fps 输出）。

> 归档：2026-12-26 那三支 4.2fps 实录（`D3-demo-full-20261226.mp4`、`D3-demo-routeB-audit-20261226.mp4`、`D3-demo-board-cameo-20261226.mp4`）保留在 `outputs/demo/` 作留档，评审以本次 30fps 三支为准。

4. **教程版（教育式教学剪接版，7 分 05 秒，1920×1200 @30fps）** —— `outputs/demo/D3-tutorial-20261226.mp4`
   https://github.com/hua9-ai/wifi-relay-smt-agent/blob/main/outputs/demo/D3-tutorial-20261226.mp4
   把第 1 支的同一批原始帧（`D:\demo-frames-full` 1763 帧，同一轮 one-take）重剪成带教学结构的版本：7 张章节卡（每章目标 + 该章要看懂的判据）+ 按段贴的字幕（念白取自 [`docs/录像脚本.md`](docs/录像脚本.md)）+ 片头片尾判据速查卡；正片画面除「第 4 章中段布线日志」按 **2×** 播放并在画面右上角常驻「2× 加速 ｜ 原始日志滚动约 3 分 06 秒」角标外，其余全部原速、逐段连续不剪碎。切分表与合规说明见 [`docs/tutorial-cut.md`](docs/tutorial-cut.md)，可复现命令 `pwsh -NoProfile -File .\scripts\make_tutorial.ps1`。**这支是教学剪接版，评审核验用的「未剪」原件仍是上面第 1 支。**

5. **图纸实拍（43 秒，一条连续抓帧流）** —— `outputs/demo/D3-board-tour-20261228.mp4`
   https://github.com/hua9-ai/wifi-relay-smt-agent/blob/main/outputs/demo/D3-board-tour-20261228.mp4
   专门补「图纸本身长什么样」：**原理图整页**（A4 图框 + 标题栏 + 全部器件与网络名）→ 放大到能读 ESP8266 / CH340C / AMS1117 / 光耦 / 继电器的引脚名 → **PCB 整板**（100×70mm 板框、铣槽、全部封装）→ 放大看**红蓝双面走线**与过孔 → 回到整板。全程 181 帧一条时间线、4.2 fps 原速合成、中间不剪断；取景与踩坑见 [`docs/board-tour.md`](docs/board-tour.md)，重录命令 `pwsh -NoProfile -File .\scripts\board_tour.ps1 -Session <会话id> -SchUuid <原理图页uuid> -PcbUuid <pcbuuid> -Frames D:\boardshot -OutMp4 outputs\demo\D3-board-tour-20261228.mp4`。

三支实录都由现场驱动、连续抓帧后合成，非剪辑拼接。第 1 支是**单条实录**：`pwsh -NoProfile -File .\scripts\demo_full_onetake_30fps.ps1 -Compose`（全屏连续抓帧，目标约 16fps 实抓、成片输出 30fps；控制台跑完 7 段后把本次工程的 EDA 窗口最大化并按「适应全部」，持 12 秒，一条时间线含片尾板面）；分段版重录命令 `pwsh -NoProfile -File .\scripts\demo_full.ps1`（route B 全链，含真跑布线约 6 分钟）+ `pwsh -NoProfile -File .\scripts\board_cameo.ps1 -Session <sessionId> -CaptureFrames D:\demo-frames-cameo -HoldSec 12`。旧两支 route A 口径视频（`D3-demo-full-20261225.mp4`、`D3-demo-case01-routing-20261225.mp4`）已删除，口径改为「布线后 DRC 总数 0」。
## 五、赛事时间节点

| 节点 | 日期 | 状态 |
|---|---|---|
| 配套领券 / E 卡活动截止 | 2027-01-15 | 待跟进 |
| E 卡发放 | 2027-01-22 | 待跟进 |
| 正式赛报名 & 作品提交截止 | **2027-02-12** | 关键红线 |

## 六、当前完成度

- [x] 立项稿、constraint-lock（含 4 条修订记录）、30 件带料号 BOM
- [x] 阶段脚本 00 / 01 / 02 / 03 + `run.ps1` 编排 + 第一级结构校验 + 断言比对
- [x] 连通性：网络标签法打通 88 个标签 → EDA 回读 27 条网络，`PGND ∩ GND_S = ∅` 在 EDA 侧复核通过
- [x] PCB：30 颗封装按强弱电分区落位（位号回写）、100×70mm 板框、4mm 隔离开槽、天线 keepout
- [x] 三段校验第 2/3 级：原生 DRC（非结构性违规 0）+ 独立几何自检（0 问题、焊盘间距 0.244mm、强弱电 12.44mm）
- [x] 制造文件导出：Gerber / 坐标 / BOM / 网表四件落盘（PDF 因单次 >180s 列为可选）
- [x] PCB 布线：焊盘网络经 `pad modify` 注入（88/27 稳定落盘）→ COMPLETION 档自动布线 `getRatlines()=0`、276 条走线 / 27 个过孔 → 隔离模型 A6（U5 一二次侧、K1 线圈/触点各一条局部铣槽，删掉错位的 43~47mm 全局竖槽）→ 强弱电最小间距 8.231mm（要求 2.5mm）、穿槽 0、天线净空 0
- [x] 负面测试双场景：锁破坏（U1 换 C8734）→ `13_lock_check.js` 外层抛 `LOCK_VIOLATION`（明细 `PART_CODE_MISMATCH`：C82891→C8734）且不产出制造文件；几何短路（R1、R2 同封装重合）→ `10_geom_check.js` 命中 G4（−0.864 mm）
- [x] case02 STM32F103C8T6 最小系统（20×30mm）：8 器件 / 62 焊盘 / 6 网络 / 11 断言全 PASS
- [x] case03 555 呼吸灯（40×40mm，上限 50×50）：8 器件 / 22 焊盘 / 7 网络 / 11 断言全 PASS
- [x] 增量改版（A5）：`cases/case01-wifi-relay-smt/run-incremental.ps1` —— `open --path` 加载旧 eprj3 → 板框图元原地 `modify` 从 100×70 收到 98×68（非锁定项 CL-23）→ 3 条锁定项逐条复验违规 0 → 三段校验重跑全过 → 变更对照表（变动网络 0 / 未变动 27，12 断言 0 失败）
- [x] 通用脚本与三案例批量回归：`scripts/run_all_cases.ps1 -IncludeNegative -IncludeIncremental`（7 个产物目录 + 负面测试 + 增量改版一次跑完）；2026-12-25 实测 **5/5 PASS**（case01 18 断言 / case02 11 / case03 11 / 负测 2 场景拦截 / 增量改版 12），日志 `logs/run-all-20261225_190608.log`、汇总 `logs/run-all-summary-20261225_190608.json`
- [x] 全量推送到公开仓库：2026-12-25 通过 SSH（无口令 ed25519）推送，远端 `origin/main` = `0fa9dad` 与本地 HEAD 完全一致，62 条提交 / 224 个跟踪文件（含 12 个二进制：eprj3、Gerber、BOM、坐标、schematic.png）全部落盘，仓库已 public
- [x] 录像（route B 口径，单条实录，30fps 输出）：7 段 + 板面收尾（10:00）+ 布线审计特写（33s）+ 板面成品特写（11s） `outputs/demo/D3-demo-full-20261230-30fps.mp4` / `outputs/demo/D3-demo-routeB-audit-20261230-30fps.mp4` / `outputs/demo/D3-demo-board-cameo-20261230-30fps.mp4`，录制脚本 `scripts/demo_full_onetake_30fps.ps1`（连续抓帧一条时间线）、`scripts/demo_full.ps1` + `scripts/board_cameo.ps1`（分段版，实抓约 14.5fps、成片 30fps）；板面镜头靠 `skill/agent/40_board_zoom.js` 激活 PCB 文档 + 视图「适应全部」取景（API `zoomToBoardOutline` 实测比例偏大，仅作激活用，见 `docs/pcb-routing.md` 第 8 节）
- [x] 教程剪接与图纸实拍：教程版 4 变体（7:05 教学剪接 / 8:38 全原速 / 两版中文口播）+ 4:10 速览两版（无声 / 口语旁白）+ 43 秒图纸实拍 `outputs/demo/D3-tutorial-*`、`outputs/demo/D3-board-tour-20261228.mp4`；剪接与配旁白脚本 `scripts/make_tutorial.ps1` / `make_tutorial_short.ps1` / `make_voiced_tutorial.ps1`，图纸实拍脚本 `scripts/board_tour.ps1`（清单与取舍见 `docs/tutorial-cut.md`、`docs/board-tour.md`）



