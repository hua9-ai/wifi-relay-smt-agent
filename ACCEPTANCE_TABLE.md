# ACCEPTANCE_TABLE — 验收表

> 状态取值：`TODO` 未开始 / `WIP` 进行中 / `PASS` 已通过 / `FAIL` 未通过
> 证据列填相对路径；跑完后由 `run.ps1` 生成的 `report.json` 与 `logs\*.log` 支撑。

## 一、机制验收

| # | 验收项 | 判定标准 | 落地文件 | 证据 | 状态 |
|---|---|---|---|---|---|
| A1 | 约束锁基线固化 | spec.json 含 locked 条目 ≥10，且有修订记录 | `cases/case01-wifi-relay-smt/spec.json` | 同左 | PASS |
| A2 | 主控料号锁定 | CL-01 = C82891 且 BOM 一致 | spec.json / docs/smt-bom.md | — | PASS |
| A3 | 地网隔离约束 | CL-15：PGND ∩ GND_S = ∅ | spec.json | 网表断言输出 | WIP |
| A4 | 爬电 ≥3.0mm | CL-16 断言通过 | spec.json | 几何自检输出 | WIP |
| A5 | 增量改版只打补丁 | 加载旧 eprj3 + 局部补丁，不重建 | skill/agent | diff 记录 | TODO |
| A6 | 约束锁破坏拦截 | 改 CL-01 为 C8734 → 输出破坏报告且无生产文件 | 阶段 2 脚本 | `logs/case01-broken-*.log` | TODO |

## 二、三段校验

| # | 验收项 | 判定标准 | 落地文件 | 证据 | 状态 |
|---|---|---|---|---|---|
| B1 | 第一级 结构校验 | `format validate` 全部 ok | run.ps1 | `outputs/case01-wifi-relay-smt/report.json`（3 文件、error=0） | PASS |
| B2 | 第二级 ERC/DRC | `eda.pcb_Drc.check(true,false,true)` 返回空数组 | 阶段 2 | report.json | TODO |
| B3 | 第三级 几何自检 | 同层异网交叉 = 0，端点粘连 = 0 | skill/agent | report.json | TODO |
| B4 | 任一失败即停 | 失败时不产生制造文件 | 阶段 2 | 日志 | TODO |

## 三、测试与断言

| # | 验收项 | 判定标准 | 落地文件 | 证据 | 状态 |
|---|---|---|---|---|---|
| C1 | 器件数 | 30（SMT 25 / 后焊 5） | expected.json | `report.json`（componentsWithPins=30、placedPrimaryParts=13、passivePlaced=17） | PASS |
| C2 | 网络数 | 27（设计级网表） | expected.json stage2.netCount | `report.json` assert netCount=27 | PASS（网表写回见 C2b） |
| C2b | 网表写回画布 | importApplied=true | eport.json steps.04_netlist.importStatus | REJECTED_BY_CLIENT（客户端拒绝写回，网表落盘 outputs\netlist-Protel2.txt） | WIP |
| C2c | EDA 网表回读网络数 | 27 | expected.json stage2.netCount | `05_connect.js` 标签 88 个 → 回读 27 条网络 | PASS |`n| C2d | 隔离约束复核（EDA 侧） | PGND 与 GND_S 无交集 / VBUS 与 V5_ISO 分离 | `05_connect.js` | isolationCl15 / isolationNg09 | PASS |`n| C3 | DRC 报错数 | 0 | expected.json | report.json | TODO |
| C4 | 飞线数 | 0 | expected.json | report.json | TODO |
| C5 | 最小安全间距 | ≥3.0mm | expected.json | report.json | TODO |
| C6 | 锁校验标记 | lockCheckPass = true | expected.json | report.json | TODO |
| C7 | 负面测试：破坏约束锁 | 被拦截 | cases/case01 | 日志 | TODO |
| C8 | 负面测试：几何短路 | 被拦截 | cases/case01 | 日志 | TODO |

## 四、交付与证据

| # | 验收项 | 判定标准 | 状态 |
|---|---|---|---|
| D1 | 制造文件齐全 | eprj3 + Gerber + BOM + 坐标 + PDF | TODO |
| D2 | 自动测试报告 | report.json + report.md | PASS |
| D3 | 录像覆盖 7 段 | 见 README 第四节 | TODO |
| D4 | Git 连续提交 | 语义化、逻辑拆分、非单条大提交 | PASS（16 条提交，worktree 干净；push 待网络打通） |
| D5 | 三案例齐全 | case01 完成，case02/03 待建 | WIP |

## 五、更新记录

| 日期 | 变更 |
|---|---|
| 2026-12-24 | 仓库骨架落地；A1/A2 首批通过；A3-A6、B2-B4、C2-C8、D1/D3/D4 待完成 |
| 2026-12-24 | case01 stage-1 端到端跑通（建工程→13 器件→引脚表→结构校验→断言）：B1/C1(stage-1)/D2/D4 转 PASS；新增 reporter 结论 evidence 提交 `55d8bba` |
