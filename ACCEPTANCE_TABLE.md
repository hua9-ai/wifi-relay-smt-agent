# ACCEPTANCE_TABLE — 验收表

> 状态取值：`TODO` 未开始 / `WIP` 进行中 / `PASS` 已通过 / `FAIL` 未通过
> 证据列填相对路径；跑完后由 `run.ps1` 生成的 `report.json` 与 `logs\*.log` 支撑。
> 最近一次全绿运行：`outputs/case01-wifi-relay-smt/report.json`（19 个步骤全部 PASS，`verdict=PASS`）。

## 一、机制验收

| # | 验收项 | 判定标准 | 落地文件 | 证据 | 状态 |
|---|---|---|---|---|---|
| A1 | 约束锁基线固化 | spec.json 含 locked 条目 ≥10，且有修订记录 | `cases/case01-wifi-relay-smt/spec.json` | CL-01…CL-24 / NG-01…NG-09 | PASS |
| A2 | 主控料号锁定 | CL-01 = C82891 且 BOM 一致 | spec.json / docs/smt-bom.md | 同左 | PASS |
| A3 | 地网隔离约束 | CL-15：PGND ∩ GND_S = ∅ | spec.json | `05_connect.js` 输出 isolationCl15=PASS（EDA 侧复核） | PASS |
| A4 | 爬电 ≥3.0mm | CL-16 断言通过 | `10_geom_check.js` | `isolationClearanceMm=12.44`（K1.2 ↔ D1.1） | PASS |
| A5 | 增量改版只打补丁 | 加载旧 eprj3 + 局部补丁，不重建 | `cases/case01-wifi-relay-smt/run-incremental.ps1`、`skill/agent/30_incr_open.js`、`skill/agent/31_incr_patch.js` | `outputs/case01-wifi-relay-smt/v2-98x68/`：`patch.json`（板框 100×70→98×68，图元 ID 不变、槽未变）、`change-report.md`（变动网络 0 / 未变动 27）、`lock-check.json`（违规 0）、`report.json`（12 断言 0 失败） | PASS |
| A6 | 约束锁破坏拦截 | 改 CL-01 为 C8734 → 输出破坏报告且无生产文件 | `skill/agent/13_lock_check.js`、`skill/agent/neg/01_lock_break.js`、`cases/case01-wifi-relay-smt/run-negative.ps1` | `outputs/case01-wifi-relay-smt/negatives/lock-broken-report.md`、`logs/case01-broken-lock-*.log` | PASS |

## 二、三段校验

| # | 验收项 | 判定标准 | 落地文件 | 证据 | 状态 |
|---|---|---|---|---|---|
| B1 | 第一级 结构校验 | `format validate` 全部 ok | run.ps1 | report.json（format-validate ok、error=0） | PASS |
| B2 | 第二级 ERC/DRC | 非结构性 DRC 违规 = 0 | `skill/agent/09_drc.js` | report.json `physicalViolationCount=0`（`Import Changes` 结构性差异单列） | PASS |
| B3 | 第三级 几何自检 | 分区/隔离带/keepout 违规 0、焊盘不粘连、强弱电 ≥3mm | `skill/agent/10_geom_check.js` | report.json `issueCount=0`、`minClearanceMm=0.244`、`isolationClearanceMm=12.44` | PASS |
| B4 | 任一失败即停 | 失败时不产生制造文件 | run.ps1（断言在前、导出在后） | 日志（导出阶段位于全部断言之后） | PASS |
| B5 | 原理图排版合规 | 30 颗器件全在 A4 图框内、不压标题栏、彼此不重叠 | `skill/agent/01_place.js` / `03_place_passives.js` | `SCH_OUT_OF_FRAME` / `SCH_TITLE_BLOCK_COVERED` / `SCH_SYMBOL_OVERLAP` 三条自检全过；可视证据 `manufacture/schematic.png` | PASS |

## 三、测试与断言

| # | 验收项 | 判定标准 | 落地文件 | 证据 | 状态 |
|---|---|---|---|---|---|
| C1 | 器件数 | 30（SMT 25 / 后焊 5） | expected.json | report.json（componentsWithPins=30、placedPrimaryParts=13、passivePlaced=17、PCB 落位 30/30） | PASS |
| C2 | 网络数 | 27（设计级网表） | expected.json stage2.netCount | report.json assert netCount=27 | PASS |
| C2b | 网表写回画布 | 原理图网表真正导入 PCB（`importChanges` 成功，EDA 自算网表，PCB 侧无 `Netlist Error`） | `cases/case01-wifi-relay-smt/run-linked.ps1` + `skill/agent/00b_bootstrap_board.js`、`06b_pcb_import.js`、`07b_pcb_place_imported.js` | **route B 实测 PASS**：`outputs/case01-wifi-relay-smt-linked/report.json` → `imported=true`、`pcbComponents=30`、`pcbPadsWithNet=88`、`pcbNets=27`、`drc.structuralErrors=0`。旧 route A（`sch_Netlist.setNetlist`）为 `REJECTED_BY_CLIENT` 客户端硬限制，已改用网络标签法兜底（`outputs/case01-wifi-relay-smt/netlist-Protel2.txt`） | PASS（route B） |
| C2c | EDA 网表回读网络数 | 27 | expected.json stage2.connect.readbackNets | `05_connect.js` 标签 88 个 → 回读 27 条网络 | PASS |
| C2d | 隔离约束复核（EDA 侧） | PGND 与 GND_S 无交集 / VBUS 与 V5_ISO 分离 | `05_connect.js` | isolationCl15 / isolationNg09 = PASS | PASS |
| C3 | DRC 报错数 | 布线版 totalCount = 0（电气违规 0、结构性 0、未连通 0） | expected.json stage2.drcPhysicalViolations | route B 布线版 `outputs/case01-wifi-relay-smt-linked-routed/report.json`：`drc-post` 电气 0 / 未连通 0 / 结构性 0 / 总数 0，八类错误分组计数全为 0；route A（v3）仍为「非结构性违规 0 + 1 条 Import Changes」，`09_drc.js` 把 No Connection 单列为 `unconnectedCount` 不计违规 | PASS |
| C4 | 飞线数 | 0 | `outputs/case01-wifi-relay-smt-linked-routed/routing/audit-route-b.json` | route B 布线：`netlist` 由 `importChanges` 从原理图导入（非手工写焊盘）→ `08` 板框 + `39` A6 隔离模型 → `34` COMPLETION 自动布线（72s）→ `36` 独立审计：`ratline.total=0`（27 网络全通）、`slotCrossing=0`、`antennaHits=0`，`trackCount=276` / `viaCount=27`（自动布线结果随机，此为 2026-12-30 30fps 实录那一轮的实测值，成片与产物同源；历史各轮见 `routing/best-of-attempts-route-b.json`） | PASS |
| C5 | 最小安全间距 | ≥2.5mm（强弱电，IEC 60664-1 250V/污染度2/基本绝缘，内部目标 3.0mm）/ ≥0.2mm（焊盘间） | expected.json + `36_route_audit.js` | route B 布线版 `audit-route-b.json`：`hvToLv.minClearanceMm=8.231`（要求 2.5，内部目标 3.0）、`violations=0`、`blocked=true`（最近一对 LAMP_SW↔V5_ISO 由 A6 局部铣槽 SLOT1 物理隔断）、`sameLayerMin=0.106`（ESP_TX↔VBUS，> JLCPCB 0.10mm 可制造）、穿槽 0、天线 0、飞线 0；原理图几何 `assert-geom` 亦 PASS（12.44 / 0.391）；布线结果随机，历史各轮数值见 `routing/best-of-attempts-route-b.json` | PASS |
| C6 | 锁校验标记 | lockCheckPass = true | expected.json | report.json（stage `13_lock_check.js`，checked=3、violations=0） | PASS |
| C7 | 负面测试：破坏约束锁 | 被拦截：`13_lock_check.js` 抛 LOCK_VIOLATION，且无任何制造文件产出 | `cases/case01-wifi-relay-smt/run-negative.ps1`（NEG-1：`skill/agent/neg/01_lock_break.js` 把 U1 换成 C8734） | `outputs/case01-wifi-relay-smt/negatives/lock-broken-report.md`、`logs/case01-broken-lock-*.log`（PART_CODE_MISMATCH U1: C82891→C8734） | PASS |
| C8 | 负面测试：几何短路 | 被拦截：`10_geom_check.js` 命中 G4 焊盘重叠/粘连 | `cases/case01-wifi-relay-smt/run-negative.ps1`（NEG-2：`skill/agent/neg/02_pcb_short.js` 把 R1、R2 同封装摆到同一点） | `outputs/case01-wifi-relay-smt/negatives/geom-short-report.md`、`logs/case01-broken-geom-*.log`（minClearanceMm=-0.864，规则 G4） | PASS |

## 四、交付与证据

| # | 验收项 | 判定标准 | 证据 | 状态 |
|---|---|---|---|---|
| D1 | 制造文件齐全 | eprj3 + Gerber + BOM + 坐标 (+ PDF) | `outputs/case01-wifi-relay-smt/manufacture/`：gerber.zip / pick-and-place.xlsx / bom.xlsx / netlist.net | WIP（PDF 导出单次超 180s，改为可选步骤，见 REPRODUCE 第五节） |
| D2 | 自动测试报告 | report.json + report.md | `outputs/case01-wifi-relay-smt/` | PASS |
| D3 | 录像覆盖 7 段 | 全流程 ≥6 分钟（含板面收尾）+ 布线审计特写 ≥30 秒 + 板面成品特写 ≥10 秒 | `outputs/demo/D3-demo-full-20261230-30fps.mp4`、`outputs/demo/D3-demo-routeB-audit-20261230-30fps.mp4`、`outputs/demo/D3-demo-board-cameo-20261230-30fps.mp4`；驱动脚本 `scripts/demo_full_onetake_30fps.ps1`（单条实录）、`scripts/demo_full.ps1` + `scripts/board_cameo.ps1`（分段版） | PASS（2026-12-30 30fps 实录，route B 口径：**10:00 一整条实录**（连续抓帧，非分段拼接）—— 仓库结构 / 需求→约束锁→BOM / 锁复验抛错点 / 真跑 `run-linked.ps1 -Route`（`verdict=PASS steps=25 asserts=23 failed=0`，建对文档→`importChanges` comps=30/padsWithNet=88/nets=27→摆件→A6 隔离模型→COMPLETION 布线→审计 PASS→布线后 DRC=0）+ 负测 `run-negative.ps1`（外层 `LOCK_VIOLATION`，明细 `PART_CODE_MISMATCH`：U1 C82891→C8734）+ 几何短路 + 制造文件 + 5/5 回归 + git log → **同一串帧里的板面收尾**（EDA 窗口最大化 + 视图「适应全部」，整板 100×70mm 与红蓝走线一次全框）；0:33 特写为审计断言与 DRC 归零段；0:11 板面特写为独立小窗版（1600×1000 @30fps 输出）） |
| D4 | Git 连续提交 | 语义化、逻辑拆分、非单条大提交 | `git log`（本地）；远端 `https://github.com/hua9-ai/wifi-relay-smt-agent` | PASS（72+ 条语义化提交；2026-12-25 多次全量推送，远端 `origin/main` 与本地 HEAD 一致，259 个跟踪文件；仓库 public，SSH `Hi hua9-ai!` 通过） |
| D5 | 三案例齐全 | case01 / case02 / case03 各自 run.ps1 单命令全链 PASS | `cases/`、`scripts/run_all_cases.ps1` | `outputs/case02-stm32f103-20x30/report.json`（11/11 PASS）、`outputs/case03-555-breath-led/report.json`（11/11 PASS）、`logs/run-all-*.log` | PASS |

## 五、更新记录

| 日期 | 变更 |
|---|---|
| 2026-12-24 | 仓库骨架落地；A1/A2 首批通过 |
| 2026-12-24 | case01 stage-1 端到端跑通（建工程→13 器件→引脚表→结构校验→断言）：B1/C1(stage-1)/D2/D4 转 PASS |
| 2026-12-24 | 网络标签法打通连通性：C2c/C2d/A3 转 PASS |
| 2026-12-24 | PCB 摆件 30/30、100×70mm 板框 + 4mm 隔离开槽、天线 keepout：B2/B3/A4/C3/C5 转 PASS，D1 制造文件四件落盘 |
| 2026-12-24 | 原理图改为图框内分区布局（左区 AC/电源、右区整体高于标题栏），新增 B5 三条排版自检；补 schematic.png 可视证据 |
| 2026-12-24 | 负面测试双场景（锁破坏 N1 / 几何短路 N2）实测拦截成功；约束锁复验接入 case01 主链；G7 补判端点粘连 |
| 2026-12-24 | case02 / case03 建案并全链 PASS；抽通用脚本 20_place_parts / 23_connect_nets / 24_pcb_board；run_all_cases 支持三案例 + 负面批量回归 |
| 2026-12-24 | 负面测试运行器定型：`run-negative.ps1` + `neg/01_lock_break.js`（锁破坏）+ `neg/02_pcb_short.js`（焊盘重合）；C7 以 LOCK_VIOLATION + 无制造文件为判据，C8 以 G4 命中为判据（minClearance=-0.864mm）；三案例 + 负测批量回归四项全 PASS |
| 2026-12-25 | A5 增量改版打通：`open --path` 加载旧 eprj3 → 板框图元原地 modify 100×70→98×68（图元 ID 不变、隔离槽未变）→ 锁定项逐条复验违规 0 → 三段校验重跑全过 → 变更对照表（变动网络 0 / 未变动 27）、12 断言 0 失败 |
| 2026-12-25 | 修 `run.ps1` / `run-negative.ps1` 的 `Run-Lceda`：不再依赖 PATH，自动回退 `D:\lceda-pro\lceda-pro.exe`，非交互会话不再报 `lceda-pro 不是内部或外部命令` |
| 2026-12-25 | 全量回归（三案例 + 负面双场景 + 增量改版）**5/5 PASS**：断言 18/11/11 + 负测拦截 + 增量 12；日志 `logs/run-all-20261225_190608.log`、汇总 `logs/run-all-summary-20261225_190608.json` |
| 2026-12-25 | **PCB 挂网破局**：`pad.setState_Net` 只改内存、`save` 后重开全丢；改走 `PCB_PrimitivePad.modify` 变更管线注入网络，`padsWithNet=88 / nets=27` 落盘稳定 | 
| 2026-12-25 | **自动布线打通**：`ULTRA_FAST` 12s 出线但压隔离槽；换 `COMPLETION` 后会读槽与禁布区，`getRatlines()=0` 全通；C4 由"网表连通性替代度量"改为 `getRatlines()` 机器口径并转 PASS |
| 2026-12-25 | **独立几何审计**：`36_route_audit.js` 自算穿槽/天线净空/强弱电间距/飞线数；发现 DRC 规则集无网络类、**完全不查 220V 与弱电间距**，安全判据只能靠自检 |
| 2026-12-25 | **隔离模型重构 A6（C5 布线版转 PASS）**：诊断出真因是隔离几何摆错（U5 一次侧在 x=5.31mm、二次侧在 x=36.71mm，本就在同一半区；K1 线圈 y≈52mm、触点 y≈58~64mm 上下相邻），全局竖槽 x=43~47mm 切错了位置。改为两条贴器件隔离面的局部铣槽（U5 x19.5~22.5/y24~40、K1 x23~41/y54.19~55.79）并删除全局槽，K1 焊盘 110→80mil 腾净空。重布一次即 `hvToLv=8.231mm`（要求 2.5）、`violations=0`、穿槽/天线/飞线全 0；`.epcb2` 670,947→904,485 B，旧槽坐标归零、新槽坐标在盘 | 
| 2026-12-25 | **D3 全流程录像（7 段）落地**：`scripts/demo_full.ps1` 真跑 run.ps1 + run-negative.ps1，录屏 899 帧合成 `outputs/demo/D3-demo-full-20261225.mp4`（3:44 / 1600×1000 / H.264）；排掉 git 默认分页器 `less` 缺失导致的 `cannot spawn less` |
| 2026-12-25 | **D3 录像第一支落地**：`scripts/demo.ps1` + `outputs/demo/D3-demo-case01-routing-20261225.mp4`（33 秒，1600×1000 H.264），实录审计 PASS 与 A6 隔离模型；录制中发现 GUI 会话 `waitForDocumentReady` 恒 false，`36_route_audit.js` 改为 ready=false 只记警告（docReadyFlag）不阻断 |
| 2026-12-25 | 遗留数值定位：`sameLayerMin=0.106mm` 为 `BOOT_NET`↔`EN_NET`（ESP-12F 相邻信号并行），> JLCPCB 最小线距 0.10mm，可制造，DRC 默认规则未报，已在 `docs/pcb-routing.md` 5.1 节记明 | |
| 2026-12-25 | 物料口径拍板：17 颗阻容/LED 经 BOM 解析全为 Extended Part，SMT 按「元件价 + 上料/焊点费」计费，**不换基础库件**；`docs/smt-bom.md` 第二节补 17 个立创料号与计费口径，第三节汇总补口径行 |
| 2026-12-26 | **route B 打通 DRC 结构性差异**：定位到 route A 的根因是「游离原理图 + 游离 PCB」不在同一 Board，`pcb_Document.importChanges` 恒 false；新增 `00b_bootstrap_board.js`（`dmt_Board.createBoard()` 建成对文档）、`06b_pcb_import.js`（`importChanges(schUuid,true)` → comps 30 / pads 118 / padsWithNet 88 / 27 nets）、`07b_pcb_place_imported.js`（只 modify 坐标不重建器件）。C2b 转 PASS，未布线版 `outputs/case01-wifi-relay-smt-linked/`（21 步 / 14 断言 / PASS，结构性 0） |
| 2026-12-26 | **route B 重建 + 重布 + 重审计全绿**：`run-linked.ps1 -Route` 一条命令 → `39` A6 隔离模型 → `35` 清布线 → `34` COMPLETION 布线（70~72s）→ `36` 审计 → 布线后 `09_drc` **总数 0**。结果：`verdict=PASS steps=25 asserts=23 failed=0`；`ratline=0`、`slotCrossing=0`、`antennaHits=0`、`hvToLv=8.231mm`（blocked by SLOT1）、`sameLayerMin=0.115`、`tracks=255`/`vias=23`、DRC 八类分组计数全 0；产物 `outputs/case01-wifi-relay-smt-linked-routed/`（含 Gerber 61,591 B / BOM / 坐标 / 网表 / schematic.png / audit-route-b.json）。至此 C3 由「非结构性 0 + 1 条 Import Changes」升级为「总数 0」。
| 2026-12-26 | **D3 重录（route B 口径）**：旧两支视频（`D3-demo-full-20261225.mp4` 3:44 / `D3-demo-case01-routing-20261225.mp4` 0:33）的念白仍是 route A 的「`Import Changes` 那条单列不计」，与现在仓库里「布线后 DRC 总数 0」的口径冲突，已删除并替换为 `D3-demo-full-20261226.mp4`（6:06 / 1600×1000 / 1541 帧 @4.2fps）与 `D3-demo-routeB-audit-20261226.mp4`（0:33）。录制前另修三处：择优判据加「原生 DRC=0」、CLI 日志滤掉 Chromium crashpad 噪音、`format validate` 只校验本次新建工程目录（此前会把历史 2026xxxx 同名副本一起校验） |
| 2026-12-26 | **板面取景打通（补上 D3 缺的板面镜头）**：`pcb_Document.zoomToBoardOutline()` 需先 `openDocument`+`waitForDocumentReady` 才返回 true，但实测比例偏大（1520×950 下 100mm 板只显示到 50.8mm），故只当激活用；最终改为「置前窗口 1520×720 → 点画布拿焦点 → 视图『适应全部』快捷键 K」，实测整板 + 走线 + 两条铣槽一次框满。新增 `skill/agent/40_board_zoom.js`、`scripts/board_cameo.ps1`，产出 `outputs/demo/D3-demo-board-cameo-20261226.mp4`（0:11 / 1520×720 / 48 帧 @4.202fps） |
| 2026-12-26 | **D3 全长片补板面尾巴**：`D3-demo-full-20261226.mp4` 由 6:06 重编码为 **6:18**（1541+48 帧），片尾按 `scale=1600:-2` + `pad=1600:1000:0:121` 居中补黑边硬切接入 cameo 素材，内容与数值未变，仅补「整板长什么样」的收尾镜头 |
| 2026-12-26 | **D3 改为单条实录（6:58，取消拼接）**：新增 `scripts/demo_full_onetake.ps1` —— 全屏 2048×1280 连续抓帧，控制台跑完 7 段后不停止抓帧，直接把本次 route B 的 EDA 窗口置前 + 最大化 + 点画布 + 视图「适应全部」，持 12 秒再停；1763 帧一条时间线合成 6:58 / 1600×1000。踩坑：前一轮用「最新工程目录」与标题 `Contains` 选窗，串到了上一轮的板子（已删片重录）；正解是从 `run-linked.ps1 -KeepSession` 的日志取 sid → `session list` 读其 **title**（alive 会话 `path` 是 null）→ 标题前缀精确匹配窗口。本轮产物同源实测：`tracks=266` / `vias=22` / `hvToLv=11.745`（LAMP_L↔COIL_L）/ `sameLayerMin=0.106`（GND_S↔VBUS）/ DRC 0 / 23 断言全 PASS，C4、C5 数值已按本轮更新 |

| 2026-12-26 | **D3 教程版（教学剪接）落地**：新增 `scripts/make_tutorial.ps1`，把同一批 1763 帧原帧重剪为 `outputs/demo/D3-tutorial-20261226.mp4`（7:05 / 1920×1200 / 30 fps / 35,227,136 B）：7 张章节卡 + 按段字幕（念白取自 `docs/录像脚本.md`）+ 片头片尾判据卡；18 个片段里仅第 4 章中段布线日志按 2× 播放且画面常驻「2× 加速 ｜ 原始日志滚动约 3 分 06 秒」角标，其余 1× 连续不剪碎；切分表与合规对照见 `docs/tutorial-cut.md`，机读清单 `outputs/demo/D3-tutorial-manifest.json`。评审核验用的未剪原件仍是 6:58 单条实录，未改动 |

| 2026-12-27 | **教程版两个变体落地**：`make_tutorial.ps1 -FullSpeed` 出 `D3-tutorial-fullspeed-20261227.mp4`（**8:38.17** / 1920×1200 / 30 fps / 41,232,558 B，全片零加速、第 4 章日志按 3:06 原样、无「2×」角标）；`make_voiced_tutorial.ps1` 出 `D3-tutorial-voiced-20261227.mp4`（**7:05.30** / 视频流 copy + AAC 128k，9 段 `text_to_audio_plus` 中文旁白按章节起播、槽位内补静音，v01 因超槽 0.72s 做 atempo 1.08，其余原速） |
| 2026-12-27 | **4:10 速览版 + 口语旁白落地**：`make_tutorial_short.ps1` 出 `D3-tutorial-short-20261227.mp4`（**4:10.73** / 1920×1200 / 30 fps / 17,552,092 B）：7 张章节卡 + 9 段关键画面（SP1/SP2/SP3/SP4a/SP4c/SP5/SP6/SP7/SP8），第 4 章 3 分钟布线日志整段跳过并在卡上明示；`make_voiced_tutorial.ps1 -Short` 出 `D3-tutorial-short-voiced-20261227.mp4`（**4:10.66** / 19,598,026 B），9 段口语讲师腔旁白（s1–s9，均短于槽位、全部 1× 未压缩）。修掉 SP4a 字幕错字「守 3 分钟」→「后面 3 分钟」。清单 `outputs/demo/D3-tutorial-short-manifest.json`，说明见 `docs/tutorial-cut.md` 第七节 |
| 2026-12-27 | **全原速口播版落地**：`make_voiced_tutorial.ps1 -FullSpeed` 出 `D3-tutorial-fullspeed-voiced-20261227.mp4`（**8:38.12** / 视频流 copy + AAC 128k / 42.4 MB）；第 4 章槽位 109.72→341.99s 拆成 `v05fs`（130.28s，文案改为「这里不加速，按原速播放」）+ `v05m`（240.00s 起，101.99s）补中途静默；同轮把 7:05 口播版也重出一遍（同样加 `v05m`，槽位 175.00s）。逐段起播/槽位/atempo 见 `docs/tutorial-cut.md` 第五节对齐表 |
| 2026-12-28 | **D3 图纸实拍落地（补原理图与走线画面）**：新增 `scripts/board_tour.ps1` + `skill/agent/42_open_fit.js`（`zoomToAllPrimitives` 走 API，不依赖窗口焦点）与 `skill/agent/44_zoom_region.js`（按坐标区域缩放 + 回传画布渲染图，用于校准），产出 `outputs/demo/D3-board-tour-20261228.mp4`（**43.07 s** / 1920×1200 / 30 fps / 3,107,758 B / 181 帧 @4.202fps 一条连续抓帧流）。镜头：原理图整页（A4 图框 + 标题栏 + 全部器件与网络名）→ 放大到能读 ESP8266/CH340C/AMS1117/光耦/继电器引脚名 → PCB 整板（100×70mm、铣槽、全封装）→ 走线放大（红蓝双面走线 + 过孔）→ 回整板。取景与六个踩坑（K 键焦点失效、页 uuid≠根 uuid、适应全部贴边、板外槽孔拉偏包围盒、中键拖拽后滚轮失效、`$frames` 与 `$Frames` 变量撞名）见 `docs/board-tour.md` |
| 2026-12-30 | **D3 三支实录重录为 30fps**：旧三支为 4.2fps 实抓、画面偏卡；新增 `scripts/demo_full_onetake_30fps.ps1`，目标约 16fps 实抓（全屏 2048×1280 JPEG q72，实测 ~14.55fps），成片 `fps=30` 统一输出。重跑 route B 全链 + 负测一轮，产物同源实测：`tracks=276` / `vias=27` / `ratline=0` / `slotCrossing=0` / `antennaHits=0` / `hvToLv=8.231mm` / `sameLayerMin=0.106mm`（ESP_TX↔VBUS）/ DRC 0 / 23 断言全 PASS。产出 `D3-demo-full-20261230-30fps.mp4`（10:00 / 1600×1000）、`D3-demo-routeB-audit-20261230-30fps.mp4`（0:33）、`D3-demo-board-cameo-20261230-30fps.mp4`（0:11）；旧 4.2fps 三支留档。另修 `demo_full.ps1` 完成标记路径（`DEMO_DONE_DIR` 可指定帧目录，避免重录时等待目录错位导致片尾前多出一段静止画面） |

## 六、三案例对照（2026-12-24 实测）

| 案例 | 板框 | 器件 | 焊盘 | 网络 | 标签 | DRC 电气 | 几何问题 | 最小焊盘间距 | 锁复验 |
|---|---|---|---|---|---|---|---|---|---|
| case01-wifi-relay-smt | 100×70 mm | 30 | 118 | 27 | 88 | 0 | 0 | 0.244 mm | PASS（U1/U2/U3） |
| case02-stm32f103-20x30 | 20×30 mm | 8 | 62 | 6 | 27 | 0 | 0 | 0.678 mm | PASS（U1/Y1） |
| case03-555-breath-led | 40×40 mm | 8 | 22 | 7 | 22 | 0 | 0 | 3.657 mm | PASS（U1） |




