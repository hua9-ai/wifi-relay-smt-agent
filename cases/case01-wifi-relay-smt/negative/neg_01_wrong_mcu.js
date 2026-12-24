// 负面测试 N1：故意违反 CL-01/CL-19 —— 把主控换成 C8734（STM32F103C8T6），当成 U1 落在原理图上
// 期望：13_lock_check.js 回读后判 LOCK_VIOLATION，流程在此终止，绝不进入 PCB 与制造文件导出。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB_UUID = A.library_uuid || '0819f05c4eef4c71ace90d822a990e87';
const WRONG_CODE = A.wrong_code || 'C8734';   // 赛事规则里点名的“把 CL-01 改成 C8734”场景

const callWithRetry = async (fn, tries = 20) => {
  let lastErr;
  for (let i = 0; i < tries; i++) {
    try { return await fn(); } catch (e) { lastErr = e; await new Promise((r) => setTimeout(r, 500)); }
  }
  throw lastErr;
};

const got = await callWithRetry(() => eda.lib_Device.getByLcscIds(WRONG_CODE, LIB_UUID, true));
const list = Array.isArray(got) ? got : (got ? [got] : []);
const hit = list.find((h) => {
  const op = h.otherProperty || {};
  return String(op['Supplier Part'] || op['LCSC Part'] || h.supplierId || '').trim() === WRONG_CODE;
}) || (list.length === 1 ? list[0] : null);
if (!hit) throw new Error('ASSERT_FAIL NEG_PART_NOT_FOUND ' + WRONG_CODE);

const pages = await eda.dmt_Schematic.getAllSchematicPagesInfo();
const page = (pages || []).find((p) => p.uuid) || null;
if (!page) throw new Error('ASSERT_FAIL NO_PAGE');
const t = await eda.dmt_EditorControl.openDocument(page.uuid).catch(() => null);
if (!t) throw new Error('ASSERT_FAIL NEG_OPEN_PAGE');
await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});

const comp = await eda.sch_PrimitiveComponent.create(hit, 600, 300, undefined, 0, false, true, true);
if (!comp) throw new Error('ASSERT_FAIL NEG_PLACE_FAILED');
if (comp.setState_Designator) { comp.setState_Designator('U1'); if (comp.done) await comp.done(); }

return {
  stage: 'neg-wrong-mcu',
  ok: true,
  intent: '故意违反 CL-01 / CL-19：主控料号改为 ' + WRONG_CODE,
  placedDesignator: comp.getState_Designator ? comp.getState_Designator() : 'U1',
  placedCode: WRONG_CODE,
  placedName: hit.name,
};
