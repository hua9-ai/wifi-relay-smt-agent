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

## 5. 挂网后才暴露的两个真问题

- **R1 与 U3 焊盘间距 0.346mm**（要求 0.598mm）：`R1.1(RELAY_CTRL)` ↔ `U3.4/pad3`。这是排版阶段留下的，只有焊盘有网络后 DRC 才会查"异网焊盘间距"。用 `38_nudge_component.js` 把 R1 沿 +x 挪 0.7mm 后该违规消失。
- **强弱电间距不稳**：同一块板反复布线，LAMP_L↔COIL_L 的间距在 1.545 / 1.84 / 2.34 / 2.839mm 之间跳，甚至出现 **-0.254mm（铜箔重叠）**。
  根因不在布线，而在**布局**：K1 的线圈脚（pad1 V5_ISO、pad2 COIL_L，y≈52mm）落在 AC 区（x<43mm），
  而驱动它的 Q1 在弱电区（x≈65mm），线圈网络必须横跨 43–50mm 隔离带——任何布线器都只能贴着槽边挤过去。
  **正确做法是把继电器旋转/移位，让线圈脚朝弱电区、触点在 AC 区，隔离槽正好落在两者之间**，然后再布。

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

# 2. 禁布区 + 清布线
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\35_pcb_keepout.js --args '{"clearRouting":true}'

# 3. 布线（COMPLETION 档）
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\34_auto_route.js --args '{"pollSec":5,"maxWaitSec":600,"save":true,"optimization":"COMPLETION"}'

# 4. 独立几何审计
& D:\lceda-pro\lceda-pro.exe invoke --session <sid> --code-file skill\agent\36_route_audit.js

# 5. 多轮择优（布线有随机性，择优停手）
pwsh -File scripts\route_best_of.ps1 -Attempts 3
```
