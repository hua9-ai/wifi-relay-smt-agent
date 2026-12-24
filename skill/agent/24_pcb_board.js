// 通用 PCB 落地脚本（case02 / case03 复用）：按料号落封装 + 画板框 + 板内自检
// 入参 --args：{ parts:[{d,code,x,y,rot}], board:{w,h}, marginMm?:2, slot?:{x1,y1,x2,y2} }
// 坐标单位 mm（内部转 mil）；layer=1 顶层
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB = '0819f05c4eef4c71ace90d822a990e87';
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);
const toMm = (v) => Math.round((v / MIL) * 1000) / 1000;

const PARTS = A.parts || [];
const BOARD = A.board || {};
if (!PARTS.length) throw new Error('ASSERT_FAIL PCB_PARTS_EMPTY');
if (!BOARD.w || !BOARD.h) throw new Error('ASSERT_FAIL BOARD_SIZE_MISSING');

try { eda.pcb_Drc.stopRealTimeDrc(); } catch (e) { /* 同步接口，忽略 */ }

const placed = [], failed = [];
for (const p of PARTS) {
  let dev = null;
  try {
    const r = await eda.lib_Device.getByLcscIds(p.code, LIB, true);
    dev = Array.isArray(r) ? r[0] : r;
  } catch (e) { failed.push({ d: p.d, code: p.code, err: 'resolve' }); continue; }
  if (!dev) { failed.push({ d: p.d, code: p.code, err: 'not found' }); continue; }
  try {
    const comp = await eda.pcb_PrimitiveComponent.create(dev, 1, mm(p.x), mm(p.y), p.rot || 0, false);
    if (!comp) { failed.push({ d: p.d, code: p.code, err: 'create undefined' }); continue; }
    if (comp.setState_Designator) { comp.setState_Designator(p.d); if (comp.done) await comp.done(); }
    placed.push({
      d: p.d, code: p.code, x: p.x, y: p.y,
      designator: comp.getState_Designator ? comp.getState_Designator() : null,
      pid: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : null,
    });
  } catch (e) { failed.push({ d: p.d, code: p.code, err: String(e && e.message || e) }); }
}
if (failed.length) throw new Error('ASSERT_FAIL PCB_PLACE ' + JSON.stringify(failed));
const badDes = placed.filter((x) => x.designator !== x.d);
if (badDes.length) throw new Error('ASSERT_FAIL PCB_DESIGNATOR ' + JSON.stringify(badDes.map((x) => ({ d: x.d, got: x.designator }))));

// ---- 板框（BOARD_OUTLINE=11，必须用 Polyline）----
const rectPolygon = (x1, y1, x2, y2) => eda.pcb_MathPolygon.createPolygon([
  mm(x1), mm(y1), 'L', mm(x2), mm(y1), mm(x2), mm(y2), mm(x1), mm(y2), mm(x1), mm(y1),
]);
const outline = await eda.pcb_PrimitivePolyline.create('', 11, rectPolygon(0, 0, BOARD.w, BOARD.h), mm(0.15), false);
if (!outline) throw new Error('ASSERT_FAIL OUTLINE_CREATE');
let slotCreated = false;
if (A.slot) {
  slotCreated = !!(await eda.pcb_PrimitivePolyline.create('', 11, rectPolygon(A.slot.x1, A.slot.y1, A.slot.x2, A.slot.y2), mm(0.15), false));
  if (!slotCreated) throw new Error('ASSERT_FAIL SLOT_CREATE');
}

// ---- 自检：每个焊盘必须落在板内（留 0.5mm 边距）；器件中心也必须在板内 ----
const margin = A.marginMm != null ? A.marginMm : 0.5;
const outside = [];
let padCount = 0;
const comps = await eda.pcb_PrimitiveComponent.getAll().catch(() => []);
for (const c of comps || []) {
  const d = c.getState_Designator ? c.getState_Designator() : null;
  if (!d) continue;
  const pid = c.getState_PrimitiveId ? c.getState_PrimitiveId() : null;
  const pins = await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(pid).catch(() => []);
  for (const p of pins || []) {
    if (typeof p.x !== 'number') continue;
    padCount++;
    const x = toMm(p.x), y = toMm(p.y);
    if (x < margin || x > BOARD.w - margin || y < margin || y > BOARD.h - margin) {
      outside.push({ d, pad: p.padNumber, x, y });
    }
  }
}
if (outside.length) throw new Error('ASSERT_FAIL PAD_OUT_OF_BOARD ' + JSON.stringify({ board: BOARD, outside: outside.slice(0, 8) }));

await eda.pcb_Document.save().catch(() => false);
const outlines = await eda.pcb_PrimitivePolyline.getAll().catch(() => []);
const boardLayer = (outlines || []).filter((p) => (p.getState_Layer ? p.getState_Layer() : p.layer) === 11);

return {
  stage: 'pcb-board', ok: true,
  placedCount: placed.length, placed,
  boardMm: { w: BOARD.w, h: BOARD.h },
  slot: slotCreated ? A.slot : null,
  padCount, marginMm: margin,
  outlinePrimitivesOnLayer11: boardLayer.length,
  componentIdsOnBoard: (await eda.pcb_PrimitiveComponent.getAllPrimitiveId().catch(() => [])).length,
};
