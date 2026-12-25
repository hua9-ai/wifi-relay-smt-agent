# case01 增量改版变更对照表

- 基线工程：`D:\LCEDA-Pro\projects\WiFi远程控制灯开关设置_SMT版 20261224221610\WiFi远程控制灯开关设置_SMT版 20261224221610.eprj3`
- 工作副本：`D:\LCEDA-Pro\projects\WiFi远程控制灯开关设置_SMT版 v2 20261225\WiFi远程控制灯开关设置_SMT版 v2 20261225.eprj3`（复制后原地补丁，未重建工程）
- 时间：2026-12-25 21:35:47

## 一、改了什么（非锁定项）

| 项 | 改前 | 改后 | 是否锁定 | 依据 |
|---|---|---|---|---|
| 板框尺寸 | 100x70.002mm | 97.993x67.996mm | 否（只缩不放） | CL-23 板框上限（只缩不放，非锁定项） |
| 板框图元 ID | ce0b40c7aa5c561e | ce0b40c7aa5c561e | 不变 | 原地 modify，不删不建 |

## 二、变动网络

- 变动网络：**0 条**
- 判定依据：改版前后 EDA 抽出的 Protel2 网表逐字指纹 —— before=`8f5dcefa` / after=`8f5dcefa`

## 三、未变动网络

- 未变动网络：**27 条**（网表文本指纹一致（Fingerprint before/after 相同），全部网络未变动）

## 四、未变动器件

- 器件数：30 → 30（无增减）
- 料号集合指纹：`7063c71b` → `7063c71b`（一致）
- 位号清单：C1、C2、C3、C4、C5、C6、D1、F1、J1、J2、J3、K1、LED1、LED2、Q1、R1、R2、R3、R4、R5、R6、R7、R8、R9、RV1、U1、U2、U3、U4、U5

## 五、约束锁逐条复验

- 锁定条目：U1 U2 U3
- 复验结果：违规 0 条（PASS）

## 六、改版后三段校验

| 级别 | 结果 | 关键值 |
|---|---|---|
| 第一级 结构校验 | PASS | 3 个源文件 |
| 第二级 原生 DRC | PASS | 物理违规 0（结构性差异单列） |
| 第三级 独立几何自检 | PASS | 问题 0、最小焊盘间距 0.244mm、强弱电 12.44mm |

## 七、产物

- 制造文件：`outputs\case01-wifi-relay-smt\v2-98x68\manufacture`（gerber.zip、pick-and-place.xlsx、bom.xlsx、netlist.net）
- 快照/补丁/锁复验：`incremental-before.json`、`patch.json`、`lock-check.json`、`incremental-after.json`
