// stage-3 / 09：第二级校验 —— 嘉立创 EDA 原生 ERC/DRC
// 说明：本工程 PCB 器件是用 PCB_PrimitiveComponent.create 直接按料号落的（因为 pcb_Document.importChanges
// 在该工程多图页/单图页两种结构下都不可用，见 REPRODUCE.md 已知限制），所以 EDA 会报一条结构性
// “Import Changes” 未同步错误。这是已知且被记录的结构差异，不是电气/间距违规。
// 因此本脚本把「非 Import Changes 的 DRC 违规」作为判定依据，同时把结构性错误原样上报，不隐藏。
const STRUCTURAL_RULES = [/import changes/i, /import/i];

const raw = await eda.pcb_Drc.checkDetailed({ includeGroups: false }).catch((e) => ({ __error: String(e && e.message || e) }));
if (raw && raw.__error) {
  return { stage: 'drc', ok: false, incomplete: /INCOMPLETE_RESULT/.test(raw.__error), error: raw.__error, violations: [] };
}

const list = Array.isArray(raw) ? raw : (raw.violations || raw.items || raw.details || raw.results || []);
const norm = list.map((v) => ({
  rule: (v.ruleName || v.rule || v.type || '') + '',
  level: (v.level || v.severity || 'error') + '',
  message: (v.message || v.description || v.desc || '') + '',
  count: v.count || 1,
}));

const structural = norm.filter((v) => STRUCTURAL_RULES.some((re) => re.test(v.rule)));
const physical = norm.filter((v) => !structural.includes(v));

return {
  stage: 'drc',
  ok: physical.length === 0,
  checkedAt: raw.checkedAt || null,
  state: raw.state || null,
  totalCount: raw.totalCount,
  structuralErrors: structural.map((v) => v.rule),
  structuralNote: structural.length ? 'PCB 器件由 API 直接创建，与原理图未建立 import 关联（已知限制，非电气违规）' : '',
  physicalViolationCount: physical.length,
  physicalViolations: physical.slice(0, 60),
};
