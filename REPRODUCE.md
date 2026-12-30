# REPRODUCE — 评审一键复现

## 一、环境清单（实测）

| 项 | 值 | 采集方式 |
|---|---|---|
| 操作系统 | Windows（本机实测 Windows 10/11 x64） | `[Environment]::OSVersion` |
| Shell | PowerShell 7（pwsh） | `$PSVersionTable.PSVersion` |
| lceda-pro CLI | **4.1.128.0**，路径 `D:\lceda-pro\lceda-pro.exe` | `Get-Command lceda-pro` |
| Node / 其他 | 不需要 | — |
| Git | **2.56.1.windows.2**（MinGit，装在 `D:\Git`） | `D:\Git\cmd\git.exe --version` |

> **注意 1**：`lceda-pro --version` 不是合法参数，会返回 `UNKNOWN_FLAG`。查身份用 `lceda-pro doctor`。
> **注意 2**：PowerShell 无法用 `$x = & lceda-pro ...` 捕获 stdout（拿到空串），必须 `| Out-String` 或 `Start-Process -RedirectStandardOutput`。`run.ps1` 已内置该写法。

## 二、一键复现

```powershell
# 1) 进入仓库
cd D:\wifi-relay-smt-agent

# 2) 环境自检（应返回 ok:true 与端点身份、bridgeVersion=4.1.128）
lceda-pro doctor

# 3) 单案例端到端（每个案例一条命令，互相独立）
pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run.ps1          # WiFi 灯控板 100×70mm，30 器件 / 27 网络
pwsh -NoProfile -File .\cases\case02-stm32f103-20x30\run.ps1         # STM32 最小系统 20×30mm，8 器件 / 6 网络
pwsh -NoProfile -File .\cases\case03-555-breath-led\run.ps1          # 555 呼吸灯 40×40mm，8 器件 / 7 网络

# 4) 负面测试（锁破坏 + 几何短路，期望两段都被拦截）
#    输出：outputs\case01-wifi-relay-smt\negatives\{negative-report.json,lock-broken-report.md,geom-short-report.md}
#          logs\case01-broken-lock-<stamp>.log / logs\case01-broken-geom-<stamp>.log
pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run-negative.ps1

# 5) 增量改版（A5：open --path 加载旧工程 → 板框非锁定项补丁 → 锁定项逐条复验 → 三段校验重跑 → 变更对照表）
#    输出：outputs\case01-wifi-relay-smt\v2-98x68\{patch.json,lock-check.json,change-report.md,report.json,manufacture\}
pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run-incremental.ps1

# 6) 批量回归（三案例 + 负面测试 + 增量改版，产出 logs\run-all-<时间戳>.log 与 run-all-summary-<时间戳>.json）
pwsh -NoProfile -File .\scripts\run_all_cases.ps1 -IncludeNegative -IncludeIncremental
```

每个案例退出码 0 表示 `report.json` 的 `verdict=PASS`（全部断言命中 expected.json）；负面测试退出码 0 表示两个破坏场景都被拦住（`negative-report.json` 的 `verdict=PASS`）。

录像复现（可选，需要 GUI 会话；route B 定义见 `docs/pcb-routing.md` 8 节）：

```powershell
# 全流程 7 段 + 布线审计特写（真跑 run-linked.ps1 -Route，约 6 分钟）
pwsh -NoProfile -File .\scripts\demo_full.ps1

# 板面成品特写（激活 PCB → 窗口置前 → 视图「适应全部」K → 抓帧 12s，成片 30fps 输出）
pwsh -NoProfile -File .\scripts\board_cameo.ps1 -Session <sid> -CaptureFrames D:\demo-frames-cameo -HoldSec 12 -WinWidth 1520 -WinHeight 720

# 图纸实拍（原理图整页 → 局部放大 → PCB 整板 → 走线放大 → 回整板；181 帧一条流）
pwsh -NoProfile -File .\scripts\board_tour.ps1 -Session <sid> -SchUuid <原理图页uuid> -PcbUuid <pcbuuid> -Frames D:\boardshot -OutMp4 outputs\demo\D3-board-tour-20261228.mp4

# 教程版 / 速览版剪接与配旁白（不重录屏幕，复用上面实录帧；机读清单与槽位见 docs/tutorial-cut.md）
pwsh -NoProfile -File .\scripts\make_tutorial.ps1
pwsh -NoProfile -File .\scripts\make_tutorial_short.ps1
pwsh -NoProfile -File .\scripts\make_voiced_tutorial.ps1
```
## 三、逐步复现（想看清楚每一步时用）

```powershell
lceda-pro open                                                        # 返回 {"ok":true,"value":"<sid>"}
lceda-pro invoke --session <sid> --code-file skill\agent\00_bootstrap.js --args '{"project_name":"wifi-relay-smt-case01"}'
lceda-pro invoke --session <sid> --code-file skill\agent\01_place.js
lceda-pro invoke --session <sid> --code-file skill\agent\03_place_passives.js
lceda-pro invoke --session <sid> --code-file skill\agent\02_pinmap.js
lceda-pro invoke --session <sid> --code-file skill\agent\04_netlist.js
lceda-pro invoke --session <sid> --code-file skill\agent\05_connect.js
lceda-pro invoke --session <sid> --code-file skill\agent\06_pcb_init.js
lceda-pro invoke --session <sid> --code-file skill\agent\07_pcb_place.js
lceda-pro invoke --session <sid> --code-file skill\agent\08_pcb_outline.js
lceda-pro invoke --session <sid> --code-file skill\agent\09_drc.js
lceda-pro invoke --session <sid> --code-file skill\agent\10_geom_check.js
lceda-pro invoke --session <sid> --code-file skill\agent\11_export.js
lceda-pro format validate --file <工程目录>\xxx.esch2 --fail-on-problem
```

## 四、预期产物

| 文件 | 位置 | 说明 |
|---|---|---|
| `report.json` | `outputs\case01-wifi-relay-smt\` | 每步结果、断言实际值 vs 期望值、verdict |
| `report.md` | 同上 | 人读版 |
| `pinmap.json` | 同上 | 13 颗器件的真实引脚表（号/名/网络） |
| `netlist-Protel2.txt` | 同上 | 04 阶段生成的设计级网表 |
| `manufacture\gerber.zip` | 同上 | 嘉立创制版文件（mm / 4:5，板内实际层 + 钻孔层） |
| `manufacture\pick-and-place.xlsx` | 同上 | 坐标文件（mm） |
| `manufacture\bom.xlsx` | 同上 | EDA 导出的 BOM |
| `manufacture\netlist.net` | 同上 | Protel2 网表导出件 |
| 终端日志 | `logs\case01-<时间戳>.log` | 带毫秒时间戳，含 CLI 原始输出 |
| `negatives\negative-report.json` / `.md` | `outputs\case01-wifi-relay-smt\negatives\` | 负面测试总判定（NEG-1 / NEG-2 均应为 PASS） |
| `negatives\lock-broken-report.md` | 同上 | 【约束锁破坏报告】：U1 被换 C8734 → LOCK_VIOLATION，且无制造文件 |
| `negatives\geom-short-report.md` | 同上 | 几何短路报告：R1/R2 焊盘重合 → G4，minClearance 为负值 |
| 负面测试日志 | `logs\case01-broken-lock-<时间戳>.log`、`logs\case01-broken-geom-<时间戳>.log` | 两次破坏场景的完整终端轨迹 |
| `v2-98x68\report.json` | `outputs\case01-wifi-relay-smt\v2-98x68\` | 增量改版判定（12 条断言，含板框尺寸/网表指纹/DRC/几何/导出） |
| `v2-98x68\patch.json` | 同上 | 板框 100×70→98×68 的补丁记录（图元 ID 不变、隔离槽未动） |
| `v2-98x68\change-report.md` | 同上 | 变更对照表：变动网络 0 条 / 未变动网络 27 条 / 锁定项违规 0 |
| `v2-98x68\lock-check.json` | 同上 | 改版后约束锁逐条复验结果 |
| `v2-98x68\manufacture\` | 同上 | 改版后重新导出的 Gerber / 坐标 / BOM / 网表 |
| `demo\D3-demo-full-20261230-30fps.mp4` / `D3-demo-routeB-audit-20261230-30fps.mp4` / `D3-demo-board-cameo-20261230-30fps.mp4` | `outputs\demo\` | 三支实录：**单条实录 10:00（7 段 + 片尾板面，连续抓帧一条时间线）**、布线审计 0:33、板面成品 0:11（实抓约 14.5fps、成片 30fps 输出）；旧 4.2fps 三支留档 |
| `demo\D3-tutorial-20261226.mp4` / `D3-tutorial-fullspeed-20261227.mp4` / `D3-tutorial-voiced-20261227.mp4` / `D3-tutorial-fullspeed-voiced-20261227.mp4` | 同上 | 教程版四变体：7:05 教学剪接 / 8:38 全原速 / 7:05 中文口播 / 8:38 口播；画面帧与字幕一致，只差速度与音轨，清单 `outputs\demo\D3-tutorial*-manifest.json`，说明 `docs/tutorial-cut.md` |
| `demo\D3-tutorial-short-20261227.mp4` / `D3-tutorial-short-voiced-20261227.mp4` | 同上 | 4:10 速览两版（无声 / 口语讲师腔旁白），第 4 章 3 分钟布线日志整段跳过并在卡上明示 |
| `demo\D3-board-tour-20261228.mp4` | 同上 | 43 秒图纸实拍：原理图整页 → 原理图局部放大 → PCB 整板 → 走线放大 → 回整板；181 帧一条连续抓帧流，说明 `docs/board-tour.md` |

## 五、已知限制（route B 布线版：摆件 + 板框 + 三段校验 + 布线 + 制造文件全绿）

0. **两条口径要分清（2026-12-28 更正）**：主链 `run.ps1` 是 route A（游离原理图 + 游离 PCB，PCB 器件由 API 直落），未布线版的 `No Connection` 属布线前正常态；**评审口径以 route B 布线版为准**——`run-linked.ps1 -Route` 完成 `importChanges` → 摆件 → A6 隔离模型 → COMPLETION 布线 → 独立几何自检 → 布线后 DRC 总数 0（见 0b 条与 `outputs/case01-wifi-relay-smt-linked-routed/report.json`：`ratline=0`、`tracks=276`、`vias=27`、`hvToLv=8.231mm`）。
0b. **DRC 那条 `Import Changes` 已经被 route B 打通（2026-12-26）**：主链 `run.ps1` 用的是 route A —— PCB 器件由 `PCB_PrimitiveComponent.create` 直接按料号落下，`pcb_Document.importChanges` 恒 `false`，EDA 因此始终挂着一条 `Import Changes`（`36_route_audit` 分组视图叫 `Netlist Error`）。根因已定位并验证：`00_bootstrap.js` 建的是「游离原理图 + 游离 PCB」，两者不属于同一个 Board，游离 PCB 没有关联原理图，所以 importChanges 拿不到源。改用 **route B**（`cases\case01-wifi-relay-smt\run-linked.ps1`）即可彻底消除：
   - `00b_bootstrap_board.js` 用 `dmt_Board.createBoard()` 建出**成对**的原理图/PCB（同属 Board1）；
   - `06b_pcb_import.js` 用 `pcb_Document.importChanges(<原理图UUID>, true)` 让 EDA 自己算网表导入 → 实测 `comps=30 / pads=118 / padsWithNet=88 / nets=27`；
   - `07b_pcb_place_imported.js` 只 `modify` 坐标（不重建器件），保留器件与原理图的关联；随后 `38_nudge_component.js` R1 +0.7mm 修焊盘间距，`08_pcb_outline.js` 落板框。
   - 实测结果（`outputs\case01-wifi-relay-smt-linked\report.json`，verdict=PASS / 21 步 / 14 条断言）：`drc.structuralErrors=0`（Import Changes 消失）、`drc.physicalViolationCount=0`、`drc.unconnectedCount=87`（**布线前的正常状态**，单列上报不计违规）、`geom.minClearanceMm=0.391`、`isolationClearanceMm=12.44`、四件制造文件非空。
   - 注意：不加 `-Route` 跑出来的是**未布线的板**（87 条 `No Connection`，属布线前正常态）。加 `-Route` 会继续走布线段：`39_fix_isolation_model.js`（A6 隔离模型，删全局槽 + 两条局部铣槽 + K1 焊盘缩 80mil）→ `35_pcb_keepout.js` 清布线 → `34_auto_route.js` COMPLETION 自动布线 → `36_route_audit.js` 独立几何自检（最多 `-Attempts` 轮择优）→ 布线后重跑 `09_drc.js`。
     实测一条命令全绿（`outputs\case01-wifi-relay-smt-linked-routed\report.json`，verdict=PASS / 25 步 / 23 条断言）：`ratline=0`、`slotCrossing=0`、`antennaHits=0`、`hvToLv=8.231mm`（LAMP_SW↔V5_ISO，由 SLOT1 物理隔断）、`sameLayerMin=0.106mm`（ESP_TX↔VBUS）、`tracks=276`/`vias=27`，**布线后 DRC 总数 = 0**（八类分组全 0：Clearance/Physical/Differential/Connection/Netlist/Panel/Creepage）。停轮判据已收紧为「审计 PASS + 原生 DRC=0」，布线结果随机，多轮未达标会退化择优并打日志告警。
     命令：`pwsh -File .\cases\case01-wifi-relay-smt\run-linked.ps1 -Route -Attempts 3`
   - v3 成品板仍是 route A，其 DRC 保留那 1 条结构性差异，`09_drc.js` 已把它单列为 `structuralErrors` 而不混入电气违规；route B 的布线版（`...-linked-routed`）是 DRC 归零的那一版。
0c. **PDF 导出很慢**：`getPdfFile` 单次超过 180s 被 CLI 超时，故不放进 `run.ps1` 主链；需要装配 PDF 时单独跑 `--timeout 600000` 长超时调用（或编辑器里手动导出），属可选产物。
0d. **制造文件写入方式**：CLI 会话里不能用弹窗式的 `sys_FileSystem.saveFile`（它会弹保存框），改用 `sys_FileSystem.saveFileToFileSystem(<绝对路径>, <File>)`；该接口不创建目录，所以 `run.ps1` 会先建 `outputs\...\manufacture`。
0e. **`pcb_Drc.stopRealTimeDrc()` 是同步接口**，`await`/`.catch` 会报 "not a function"；`07_pcb_place.js` 用 try/catch 包住。
1. `expected.json` stage1 断言 `componentsWithPins=30`、`placedPrimaryParts=13`、`passivePlaced=17`；stage2 已启用 `componentCount=30`、`netCount=27`、`connect.labelPlanned=88`、`drcPhysicalViolations=0`、`geomIssueCount=0`、`minPadClearanceMm≥0.2`、`isolationClearanceMm≥3.0` 与四件制造文件存在性。
3. `RV1`、`J2/J3`、`U5`、`K1` 为插件料，SMT 不贴，需后焊；BOM 中已标 `hand-solder`。
4. **网表写回被 EDA 客户端拒绝，改用网络标签建连通性**（实测 `sch_Netlist.setNetlist` 对任何文本 4ms 就返回 `false`，连「2 颗电阻 + 原样写回」也 false，属客户端硬限制）。替代方案：`05_connect.js` 在每条网络的每个引脚端点用 `SCH_PrimitiveAttribute.createNetLabel(x, y, net)` 打同名网络标签，标签法同样被 EDA 自带网表提取器识别，回读 `getNetlist('Protel2')` 就能拿到真实网络归属（实测 88 个标签 → 27 条网络全部抽回）。注意 `createNetLabel` 返回 `false` 但仍会创建图元，别拿返回值当成功判据。
5. **`getNetlist` 有快照延迟**：刚打完标签或刚切换图页就读，会拿到不含任何网络段的旧快照（曾出现 20 字节 / 28KB 但网络段计数 0）。`05_connect.js` 采用「切回器件所在图页 + 1s 轮询最多 8 次」直到网络条数达标的做法。
6. **多图页陷阱**：新建工程默认不止一张图页（本工程 `pageCount=2`），标签必须打在器件实际所在的那张页上，否则回读一条网络都抽不出来。`05_connect.js` 会遍历所有图页建索引、按图页分组落标签。
5. **Git 装在 `D:\Git`**（MinGit，免管理员权限）：本会话内直接调 `D:\Git\cmd\git.exe`；已追加到用户 PATH，**新开的终端才会生效**。若 `git` 命令找不到，用完整路径或重开终端。GitHub 域名在本机网络下不可达（超时），故 git 本体从 npmmirror 镜像获取；将来 `git push` 若同样卡住，需配置代理或用镜像源。

### 实测得到的 CLI 行为约束（复现必读）

| 约束 | 现象 | 处理方式（脚本已内置） |
|---|---|---|
| **每个 `open` 都会留一个编辑器窗口** | 不做收尾时 `lceda-pro` 进程会累积到 40+ 个，GPU/network service 崩溃，后续 `open` 直接 `SESSION_DEAD: session render died while waiting for readiness` | 四个脚本的 `finally` 已用 `lceda-pro session close --session <id> --destroy true` 销毁本次窗口；手工清理见第六节 |
| 工程**友好名**与**工程名**都必须唯一 | 重名时 `createProject` **不报错、静默返回 `undefined`** | `00_bootstrap.js` 先试基线名，失败自动给两个名字加时间戳后缀 |
| 新工程不会自动成为「当前工程」 | 不 `openProject` 就调 `dmt_Schematic.createSchematic()` → 静默失败 | 先 `openProject`，并以 `waitForReady` + 500ms 轮询至成功（最多 12 次） |
| 工程树异步登记 | `createProject` 刚返回时 `openProject` 会短暂返回 `false` | 同上，轮询重试 |
| 画布 API 前置条件 | 未打开图页时引脚/网表/DRC 读到空数据 | `openDocument(pageUuid)` + `waitForDocumentReady` |
| 无头会话建工程会挂死 | `open --headless true` 后 `createProject` 120s 超时 | `run.ps1` 默认走**可见窗口**会话 |
| 引脚是纯数据对象 | 无 `net` 字段 | 引脚号/名在 stage-1 取，网络归属留到网表灌入后用 `sch_Netlist.getNetlist` 取 |
| 工程落盘位置 | 工程目录按**友好名**命名 | `D:\lceda-pro\projects\<友好名>\`（`sch\Schematic1\P1.esch2`、`pcb\PCB1.epcb2`），编辑器保存即落盘 |
| 网表写回被拒 | `sch_Netlist.setNetlist` 恒返回 `false`（连原样写回也 false），`warn` 日志报 `SQLITE_CANTOPEN` | 网表落盘为 `outputs\...\netlist-Protel2.txt`，`importStatus` 记 `REJECTED_BY_CLIENT`；隔离约束改为脚本内先算 |

## 六、故障排查

| 现象 | 原因 | 处理 |
|---|---|---|
| `CLI 未返回 JSON 信封` | 参数非法，或没走管道 | 检查命令拼写；确认 `\| Out-String` |
| `ASSERT_FAIL CREATE_PROJECT_FAILED` | 友好名/工程名重名 | 换名，或让脚本自动加时间戳后缀 |
| `ASSERT_FAIL LIB_NOT_FOUND` | 料号在库里搜不到 | 用 `lib_Device.search` 按器件名找同名器件，取其 `supplierId` 回填 BOM（如 Type-C 16P → `C9900216560`） |
| 器件落位但不是要的料 | `lib_Device.search` 是**模糊搜索**：`C35449` 首条命中是 70 脚排针（`C6069852`），不是继电器 | `01_place.js` 已改为 `getByLcscIds` 精确取件 + `supplierId` 逐件复核，错料直接 `ASSERT_FAIL PART_CODE_MISMATCH` |
| `ASSERT_FAIL COMPONENT_COUNT` | 图页器件数不符 | 看 `report.json` 里 `anomalies`（0 引脚图元）后再判断 |
| `format validate` 报行号 | 生成的源文件字段缺失 | 按 hint 修对应字段后重跑 |
| `invoke` 返回 `ok:false` | 代码抛错 | 看 `logs\*.log` 里的 `ASSERT_FAIL`
| `open` 报 `SESSION_DEAD … command-space-missing`，或日志里出现 `GPU process launch failed` / `Network service crashed` | 之前运行留下的编辑器窗口没关，renderer 累积把 EDA 拖垮 | 手工清理：`lceda-pro session list` 找到 `status=alive` 且 `origin=cli` 的会话，逐个 `lceda-pro session close --session <id> --destroy true`；脚本 `finally` 已自动收尾，正常不会再触发 | 码 |

## 七、本机工程残留说明

每次运行都会在 `D:\lceda-pro\projects\` 下新建一个以「友好名 + 时间戳」命名的工程（当前基名被占用，脚本自动加后缀）。若要清理历史工程，可在编辑器里删除，或让 `dmt_Project` 删；评审只需关注最新一次运行对应的目录（`report.json` 的 `steps[0].value.projectNameUsed` 与 `friendlyNameUsed` 即本次工程名）。


