# case01 负面测试报告

- 结论：**PASS**（PASS = 两个破坏场景都被拦住）
- 开始：20261224_212708　结束：2026-12-24 21:28:46
- 终端日志：`logs\case01-wifi-relay-smt-negative-20261224_212708.log`

## 场景

### N1-lock-violation
- 期望：LOCK_VIOLATION
- 是否拦截：**是**
- 证据：``LOCK_VIOLATION {"project":"wifi-relay-smt-neg-lock","violations":[{"designator":"U1","expected":"C82891","actual":"C8734","name":"={Manufacturer Part}","problem":"PART_CODE_MISMATCH","clause":"CL-01/CL-19"},{"designator":"U2","expected":"C84681","actual":null,"problem":"MISSING_IN_DESIGN","clause":"``

### N2-geometry-short
- 期望：G6/G7
- 是否拦截：**是**

