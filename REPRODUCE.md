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

# 2) 环境自检（应返回 ok:true 与端点身份）
lceda-pro doctor

# 3) 端到端跑 case01（可见窗口，便于录像）
pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run.ps1

# 4) 无窗口跑（CI 用）
pwsh -NoProfile -File .\cases\case01-wifi-relay-smt\run.ps1 -Headless

# 5) 批量回归（当前只有 case01 有 run.ps1）
pwsh -NoProfile -File .\scripts\run_all_cases.ps1
```

## 三、逐步复现（想看清楚每一步时用）

```powershell
lceda-pro open                                                        # 返回 {"ok":true,"value":"<sid>"}
lceda-pro invoke --session <sid> --code-file skill\agent\00_bootstrap.js --args '{"project_name":"wifi-relay-smt-case01"}'
lceda-pro invoke --session <sid> --code-file skill\agent\01_place.js
lceda-pro invoke --session <sid> --code-file skill\agent\02_pinmap.js
lceda-pro format validate --file <工程目录>\xxx.esch2 --fail-on-problem
```

## 四、预期产物

| 文件 | 位置 | 说明 |
|---|---|---|
| `report.json` | `outputs\case01-wifi-relay-smt\` | 每步结果、断言实际值 vs 期望值、verdict |
| `report.md` | 同上 | 人读版 |
| `pinmap.json` | 同上 | 13 颗器件的真实引脚表（号/名/网络） |
| 终端日志 | `logs\case01-<时间戳>.log` | 带毫秒时间戳，含 CLI 原始输出 |

## 五、已知限制（当前 stage-1 + 网表设计级断言）

1. **不导出任何生产文件**。当前跑到网表阶段，Gerber/BOM/坐标/PDF 属后续阶段，避免未过三段校验就产出制造文件。
2. `expected.json` 的 stage1 断言 `componentsWithPins=30`、`placedPrimaryParts=13`、`passivePlaced=17`；stage2 已启用第一项 `netCount=27`（`04_netlist.js` 自动比对），`drcErrors=0`、`ratlines=0`、`minClearanceMm=3.0` 待 PCB 阶段启用。
3. `RV1`、`J2/J3`、`U5`、`K1` 为插件料，SMT 不贴，需后焊；BOM 中已标 `hand-solder`。
4. **网表写回被 EDA 客户端拒绝，改用网络标签建连通性**（实测 `sch_Netlist.setNetlist` 对任何文本 4ms 就返回 `false`，连「2 颗电阻 + 原样写回」也 false，属客户端硬限制）。替代方案：`05_connect.js` 在每条网络的每个引脚端点用 `SCH_PrimitiveAttribute.createNetLabel(x, y, net)` 打同名网络标签，标签法同样被 EDA 自带网表提取器识别，回读 `getNetlist('Protel2')` 就能拿到真实网络归属（实测 88 个标签 → 27 条网络全部抽回）。注意 `createNetLabel` 返回 `false` 但仍会创建图元，别拿返回值当成功判据。
5. **`getNetlist` 有快照延迟**：刚打完标签或刚切换图页就读，会拿到不含任何网络段的旧快照（曾出现 20 字节 / 28KB 但网络段计数 0）。`05_connect.js` 采用「切回器件所在图页 + 1s 轮询最多 8 次」直到网络条数达标的做法。
6. **多图页陷阱**：新建工程默认不止一张图页（本工程 `pageCount=2`），标签必须打在器件实际所在的那张页上，否则回读一条网络都抽不出来。`05_connect.js` 会遍历所有图页建索引、按图页分组落标签。
5. **Git 装在 `D:\Git`**（MinGit，免管理员权限）：本会话内直接调 `D:\Git\cmd\git.exe`；已追加到用户 PATH，**新开的终端才会生效**。若 `git` 命令找不到，用完整路径或重开终端。GitHub 域名在本机网络下不可达（超时），故 git 本体从 npmmirror 镜像获取；将来 `git push` 若同样卡住，需配置代理或用镜像源。

### 实测得到的 CLI 行为约束（复现必读）

| 约束 | 现象 | 处理方式（脚本已内置） |
|---|---|---|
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
| `invoke` 返回 `ok:false` | 代码抛错 | 看 `logs\*.log` 里的 `ASSERT_FAIL` 码 |

## 七、本机工程残留说明

每次运行都会在 `D:\lceda-pro\projects\` 下新建一个以「友好名 + 时间戳」命名的工程（当前基名被占用，脚本自动加后缀）。若要清理历史工程，可在编辑器里删除，或让 `dmt_Project` 删；评审只需关注最新一次运行对应的目录（`report.json` 的 `steps[0].value.projectNameUsed` 与 `friendlyNameUsed` 即本次工程名）。

