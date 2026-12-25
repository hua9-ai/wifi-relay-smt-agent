// stage-3 / 09：第二级校验 —— 嘉立创 EDA 原生 ERC/DRC
// 判定口径（2026-12-26 修订）：
//   1) 结构性差异：Import Changes（PCB 与原理图未同步）—— 走“板内成对文档 + importChanges(force)”路线后应为 0
//   2) 布线前未连通：errorType = No Connection —— 布线前的正常状态，单列上报，不计入电气违规
//   3) 其余（间距/铜厚/爬电/差分等）一律算电气违规，必须为 0
const STRUCTURAL_RULES = [/import changes/i];
const UNCONNECTED_TYPE = /no connection/i;

const raw = await eda.pcb_Drc.checkDetailed({ includeGroups: false }).catch((e) => ({ __error: String(e && e.message || e) }));
if (raw && raw.__error) {
  return { stage: 'drc', ok: false, incomplete: /INCOMPLETE_RESULT/.test(raw.__error), error: raw.__error, violations: [] };
}

const list = Array.isArray(raw) ? raw : (raw.violations || raw.items || raw.details || raw.results || []);
const norm = (list || []).map((v) => ({
  rule: (v.ruleName || v.rule || v.type || '') + '',
  errorType: (v.errorType || v.type || '') + '',
  message: (v.message || v.description || v.desc || v.explanation || '') + '',
  count: v.count || 1,
}));

const structural = norm.filter((v) => STRUCTURAL_RULES.some((re) => re.test(v.rule)));
const unconnected = norm.filter((v) => UNCONNECTED_TYPE.test(v.errorType));
const physical = norm.filter((v) => !structural.includes(v) && !unconnected.includes(v));

return {
  stage: 'drc',
  ok: physical.length === 0 && structural.length === 0,
  checkedAt: raw.checkedAt || null,
  state: raw.state || null,
  totalCount: raw.totalCount,
  structuralErrors: structural.map((v) => v.rule),
  structuralNote: structural.length ? 'PCB 与原理图未同步（importChanges 未生效）' : '',
  unconnectedCount: unconnected.length,
  unconnectedSample: unconnected.slice(0, 10).map((v) => v.rule),
  physicalViolationCount: physical.length,
  physicalViolations: physical.slice(0, 60),
};
