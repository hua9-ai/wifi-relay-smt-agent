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

## 二、目录结构

```
wifi-relay-smt-agent/
├─ README.md                  本文件：项目介绍 + 流程图 + 视频说明 + 时间节点
├─ ACCEPTANCE_TABLE.md        验收表：条目 / 证据 / 状态
├─ REPRODUCE.md               评审一键复现
├─ docs/                      立项稿、提示词合集、SMT 物料表、安全说明
├─ skill/agent/               约束锁与三段校验的 CLI 阶段脚本
│   ├─ 00_bootstrap.js        建工程 + 建原理图，回读落地路径
│   ├─ 01_place.js            按立创料号放置 13 颗主器件
│   └─ 02_pinmap.js           导出真实引脚表（网表生成的唯一依据）
├─ cases/
│   ├─ case01-wifi-relay-smt/ 样板工程：spec.json / expected.json / run.ps1
│   ├─ case02-stm32f103-20x30/（规划中）
│   └─ case03-555-breath-led/ （规划中）
├─ scripts/run_all_cases.ps1  批量回归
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

建议录屏分 6 段，一段一条命令，全程可见终端：

1. **仓库展示**：`ls` 目录树，打开 `README.md` 与 `ACCEPTANCE_TABLE.md`
2. **需求交互**：把自然语言需求发给 Agent，得到立项稿要点与 constraint-lock
3. **约束锁与脚本**：打开 `spec.json`，指出 locked=true 条目与修订记录
4. **PowerShell 执行**：`lceda-pro doctor` → `open` → 三次 `invoke`，可见 `ASSERT_` 断言输出
5. **校验与断言**：`format validate --file ...`，`report.json` 里 verdict=PASS
6. **异常拦截**：手工把 `spec.json` 里 CL-01 改回 C8734，重跑，演示【约束锁破坏报告】并确认没有导出任何生产文件
7. **Git 提交**：逐条 `git add` + `git commit`，`git log --oneline` 展示连续记录

视频文件名建议 `docs/demo-2027xxxx.mp4`，发布到 B 站/YouTube 后把链接写回本 README 的“演示视频”一节。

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
- [ ] PCB 布线（本版只落封装与板框，无铜走线）
- [ ] case02 / case03、负面测试、录像与 Git 推送
