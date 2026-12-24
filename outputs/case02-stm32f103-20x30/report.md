# case02-stm32f103-20x30 运行报告  - 结论：**PASS** - 开始：20261224_212521　结束：2026-12-24 21:26:09 - 终端日志：`logs\case02-stm32f103-20x30-20261224_212521.log`  ## 阶段 
- 00_bootstrap：PASS
- 20_place_parts：PASS
- 02_pinmap：PASS
- 23_connect_nets：PASS
- 13_lock_check：PASS
- 06_pcb_init：PASS
- 24_pcb_board：PASS
- 09_drc：PASS
- 10_geom_check：PASS
- 11_export：PASS
- 12_sch_png：PASS

## 断言（对比 expected.json）

| 指标 | 预期 | 实测 | 结果 |
|---|---|---|---|
| componentCount | 8 | 8 | PASS |
| padCount | 62 | 62 | PASS |
| netCount | 6 | 6 | PASS |
| labelCount | 27 | 27 | PASS |
| drcPhysicalViolations | 0 | 0 | PASS |
| geomIssueCount | 0 | 0 | PASS |
| minPadClearanceMm | 0.678 | 0.678 | PASS |
| lockCheckPass | True | True | PASS |
| boardWidthMm | 20 | 20 | PASS |
| boardHeightMm | 30 | 30 | PASS |
| manufactureFiles | gerber.zip,pick-and-place.xlsx,bom.xlsx,netlist.net,schematic.png | bom.xlsx,gerber.zip,netlist.net,pick-and-place.xlsx,schematic.png | PASS |
