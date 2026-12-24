// stage-4 / 13：约束锁复验（在真实设计上回读，而不是信任上游脚本的自述）
// 入参：__CLI__.args = { locked: {U1:'C82891', U2:'C84681', U3:'C3025164'}, strict: true, project_label: '...' }
// 判定：任一锁定器件的实际料号 != 锁定值（或该器件在画布上根本不存在）即判 LOCK_VIOLATION。
// strict=true（默认）时抛错终止流程 —— 按赛事规则，锁被破坏必须输出【约束锁破坏报告】并且禁止导出任何生产文件。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LOCKED = A.locked || {};
if (!Object.keys(LOCKED).length) throw new Error('ASSERT_FAIL LOCK_TABLE_EMPTY');

const propsCode = (c) => {
  const op = c.otherProperty || {};
  return String(op['Supplier Part'] || op['LCSC Part'] || c.supplierId || '').trim();
};

const pages = await eda.dmt_Schematic.getAllSchematicPagesInfo();
const found = {};
const anomalies = [];
for (const p of pages || []) {
  const t = await eda.dmt_EditorControl.openDocument(p.uuid).catch(() => null);
  if (!t) continue;
  await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
  const comps = await eda.sch_PrimitiveComponent.getAll().catch(() => []);
  for (const c of comps || []) {
    const d = c.getState_Designator ? c.getState_Designator() : undefined;
    if (!d) { anomalies.push({ page: p.uuid, reason: 'no designator' }); continue; }
    found[d] = { code: propsCode(c), name: c.name, page: p.uuid };
  }
}

const violations = [];
for (const [des, lockedCode] of Object.entries(LOCKED)) {
  const got = found[des];
  if (!got) { violations.push({ designator: des, expected: lockedCode, actual: null, problem: 'MISSING_IN_DESIGN', clause: A.clause_map ? A.clause_map[des] : '' }); continue; }
  if (got.code !== lockedCode) {
    violations.push({ designator: des, expected: lockedCode, actual: got.code, name: got.name, problem: 'PART_CODE_MISMATCH', clause: A.clause_map ? A.clause_map[des] : '' });
  }
}

if (violations.length && A.strict !== false) {
  throw new Error('LOCK_VIOLATION ' + JSON.stringify({ project: A.project_label || '', violations, checked: Object.keys(LOCKED).length }));
}

return {
  stage: 'lock-check',
  ok: violations.length === 0,
  project: A.project_label || '',
  checkedDesignators: Object.keys(LOCKED),
  checkedCount: Object.keys(LOCKED).length,
  observedDesignators: Object.keys(found).length,
  violations,
  anomalies: anomalies.slice(0, 10),
};
