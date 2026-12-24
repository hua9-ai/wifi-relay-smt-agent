// 负面测试 / 02_pcb_short.js：在 PCB 上把同一封装的两颗电阻摆到完全同一点，制造真实几何短路
// 目的：验证 10_geom_check.js（三段校验第三级，独立于 EDA 原生 DRC）能命中「焊盘重叠/粘连」(G4)。
// 前置：必须先跑 06_pcb_init.js 建好 PCB（本脚本读的是 PCB 焊盘，不是原理图引脚）。
// 说明：两颗同封装电阻落在同一坐标 → 焊盘中心完全重合、间距为负 → G4 必然命中。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB = A.library_uuid || '0819f05c4eef4c71ace90d822a990e87';
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);

try { eda.pcb_Drc.stopRealTimeDrc(); } catch (e) { /* 同步接口，忽略 */ }

const SAME = { x: 30, y: 40 };
const SPEC = [
  { d: 'R1', code: 'C705897', x: SAME.x, y: SAME.y },   // 1k 0603
  { d: 'R2', code: 'C705897', x: SAME.x, y: SAME.y },   // 同一封装、同一点 → 焊盘完全重合
  { d: 'R7', code: 'C705897', x: 70, y: 40 },           // 正常对照件
];

const placed = [], failed = [];
for (const p of SPEC) {
  let dev = null;
  try { const r = await eda.lib_Device.getByLcscIds(p.code, LIB, true); dev = Array.isArray(r) ? r[0] : r; }
  catch (e) { failed.push({ d: p.d, err: 'resolve:' + String(e && e.message || e) }); continue; }
  if (!dev) { failed.push({ d: p.d, code: p.code, err: 'not found' }); continue; }
  try {
    const comp = await eda.pcb_PrimitiveComponent.create(dev, 1, mm(p.x), mm(p.y), 0, false);
    if (!comp) { failed.push({ d: p.d, err: 'create undefined' }); continue; }
    if (comp.setState_Designator) { comp.setState_Designator(p.d); if (comp.done) await comp.done(); }
    placed.push({ d: p.d, code: p.code, x: p.x, y: p.y, designator: comp.getState_Designator ? comp.getState_Designator() : null, pid: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : null });
  } catch (e) { failed.push({ d: p.d, err: String(e && e.message || e) }); }
}
if (failed.length) throw new Error('ASSERT_FAIL NEG_PCB_PLACE ' + JSON.stringify(failed));
if (placed.length !== SPEC.length) throw new Error('ASSERT_FAIL NEG_PCB_COUNT ' + placed.length);

return { stage: 'neg-pcb-short', ok: true, placed, intentionalOverlap: 'R1 + R2 同封装焊盘完全重合 @ (30,40) mm' };
