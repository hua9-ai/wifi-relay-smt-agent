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

## 五、已知限制（当前 stage-1）

1. **不导出任何生产文件**。首版只跑第一级结构校验，Gerber/BOM/坐标/PDF 属 stage-2，避免未过三段校验就产出制造文件。
2. `expected.json` 的 stage1 只断言 `componentCount=30`；`netCount=16`、`drcErrors=0`、`ratlines=0`、`minClearanceMm=3.0` 等指标放在 stage2，网表未灌入前不参与判定，首跑不会被卡住。
3. `RV1`、`J2/J3`、`U5`、`K1` 为插件料，SMT 不贴，需后焊；BOM 中已标 `hand-solder`。
4. **Git 装在 `D:\Git`**（MinGit，免管理员权限）：本会话内直接调 `D:\Git\cmd\git.exe`；已追加到用户 PATH，**新开的终端才会生效**。若 `git` 命令找不到，用完整路径或重开终端。GitHub 域名在本机网络下不可达（超时），故 git 本体从 npmmirror 镜像获取；将来 `git push` 若同样卡住，需配置代理或用镜像源。

## 六、故障排查

| 现象 | 原因 | 处理 |
|---|---|---|
| `CLI 未返回 JSON 信封` | 参数非法，或没走管道 | 检查命令拼写；确认 `\| Out-String` |
| `ASSERT_FAIL LIB_NOT_FOUND` | 料号在库里搜不到 | 核对料号是否下架，改备选料号 |
| `ASSERT_FAIL EMPTY_PIN_LIST` | 器件未绑定库或封装缺引脚 | 重新放置该器件 |
| `format validate` 报行号 | 生成的源文件字段缺失 | 按 hint 修对应字段后重跑 |
| `invoke` 返回 `ok:false` | 代码抛错 | 看 `logs\*.log` 里的 `ASSERT_FAIL` 码 |
