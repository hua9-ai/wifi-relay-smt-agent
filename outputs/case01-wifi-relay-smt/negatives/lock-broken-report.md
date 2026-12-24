# 约束锁破坏报告（负面测试 NEG-1）

- 工程：wifi-relay-smt-neg-lock
- 时间：2026-12-24 21:43:01
- 拦截点：`13_lock_check.js`（位于原理图完成之后、PCB 与制造文件之前）
- 拦截返回：EXECUTION_ERROR（LOCK_VIOLATION {"project":"wifi-relay-smt-neg-lock","violations":[{"designator":"U1","expected":"C82891","actual":"C8734...）
- 判定：**约束锁被破坏 → 流程终止 → 禁止导出任何生产文件**

## 违反明细

| 位号 | 锁定料号 | 实际料号 | 条款 | 问题 |
|---|---|---|---|---|
| U1 | C82891 | C8734 | CL-01/CL-19 | PART_CODE_MISMATCH |

## 处置

1. 立即终止：不进入 06_pcb_init / 07 / 08 / 09 / 10 / 11，不产出 Gerber、坐标、BOM；
2. 将 U1 恢复为锁定料号 C82891 后重跑 `run.ps1` 全流程；
3. 本报告 + 终端日志 `logs/case01-broken-lock-*.log` 一并归档为评审核验证据。

## 断言结果

- 巡检工程目录后未发现任何 Gerber/BOM/坐标产物 → 与规则「禁止导出生产文件」一致。
