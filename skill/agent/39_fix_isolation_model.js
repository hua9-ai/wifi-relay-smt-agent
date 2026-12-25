// 39_fix_isolation_model.js — 重定义隔离模型（组件级铣槽 + 去掉错位的全局隔离带）
// 诊断（实测坐标）：隔离问题不在布线器，而在布局的隔离几何本身：
//   · U5（HAW6-220S05B2 隔离电源）一次侧 pad1/2 在 x=5.31mm，二次侧 pad3/5 在 x=36.71mm —— 它自己就横跨左右；
//   · K1（SRD-05VDC-SL-C）线圈 pad1/2 在 y≈52mm，触点 pad5/4/3 在 y≈58~64mm —— 线圈与触点上下相邻；
//   · 而全局隔离带却画在 x=43~47mm，正好切成"U5 二次侧/K1 线圈"与 MCU 之间，逼着 V5_ISO/GND_S/COIL_L 横穿。
// 新模型：
//   1) 删掉 x=43~47 的全局槽（它把弱电分成了两半）；
//   2) U5 下方加槽 x 19.5~22.5 / y 24~40（一次侧↔二次侧）；
//   3) K1 下方加槽 x 23~41 / y 54.19~55.79（线圈↔触点），为让槽有 1.18mm 净空，先把手焊盘 110mil→80mil；
//   4) 220V 与弱电的间距改由 36_route_audit.js 的铜箔间距（≥2.5mm，IEC 60664-1）逐对核，不再依赖几何分隔带。
// 入参：__CLI__.args = { padShrinkMil?: 80, dry?: bool }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MM = 39.3700787;
const PAD_SHRINK = A.padShrinkMil || 80;
const OLD_GLOBAL_SLOT = { x0: 43, y0: 8, x1: 47, y1: 64 };
const NEW_SLOTS = [
  { name: 'U5_PRIMARY_SECONDARY', mm: { x0: 19.5, y0: 24, x1: 22.5, y1: 40 }, note: 'U5 一次侧(AC_L_F/PGND) ↔ 二次侧(V5_ISO/GND_S)' },
  { name: 'K1_COIL_CONTACT', mm: { x0: 23.0, y0: 54.19, x1: 41.0, y1: 55.79 }, note: 'K1 线圈(V5_ISO/COIL_L) ↔ 触点(LAMP_L/LAMP_SW/NC)' },
];

async function main() {
  const out = { stage: 'fix-isolation-model', ok: false, steps: [] };
  let pcbs = [];
  for (let i = 0; i < 20 && pcbs.length === 0; i++) {
    pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
    if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
  }
  if (!pcbs.length) { out.error = 'NO_PCB'; return out; }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) { out.error = 'PCB_NOT_READY'; return out; }
  await eda.dmt_EditorControl.activateDocument(tabId);

  // 1. 清布线（几何要动，旧线没意义）
  out.steps.push({ clear: await eda.pcb_Document.clearRouting('all').catch((e) => 'ERR:' + e.message) });

  // 2. K1 焊盘缩到 80mil（2.03mm），给槽腾出 1.18mm 净空
  const comps = await eda.pcb_PrimitiveComponent.getAll();
  const k1 = comps.find((c) => String(c.getState_Designator()) === 'K1');
  if (!k1) { out.error = 'K1_NOT_FOUND'; return out; }
  const pins = await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(k1.getState_PrimitiveId());
  const shrunk = [];
  for (const p of pins) {
    const before = p.getState_Pad();
    if (A.dry) { shrunk.push({ pad: p.getState_PadNumber(), before }); continue; }
    await eda.pcb_PrimitivePad.modify(p.getState_PrimitiveId(), { pad: ['ELLIPSE', PAD_SHRINK, PAD_SHRINK] });
    const after = await eda.pcb_PrimitivePad.get(p.getState_PrimitiveId());
    shrunk.push({ pad: after.getState_PadNumber(), padShape: after.getState_Pad() });
  }
  out.steps.push({ k1PadShrink: { to: PAD_SHRINK, pads: shrunk } });

  // 3. 删旧全局槽、建两条新槽（按矩形坐标匹配，不靠名字）
  const polys = await eda.pcb_PrimitivePolyline.getAll();
  const boxOf = (p) => {
    const poly = (p.getState_Polygon() || {}).polygon;
    if (!Array.isArray(poly)) return null;
    const nums = poly.filter((v) => typeof v === 'number');
    const xs = [], ys = [];
    for (let i = 0; i + 1 < nums.length; i += 2) { xs.push(nums[i]); ys.push(nums[i + 1]); }
    return { x0: Math.min(...xs) / MM, y0: Math.min(...ys) / MM, x1: Math.max(...xs) / MM, y1: Math.max(...ys) / MM };
  };
  const deleted = [];
  for (const p of polys) {
    const b = boxOf(p);
    if (!b) continue;
    if (Math.abs(b.x0 - OLD_GLOBAL_SLOT.x0) < 0.5 && Math.abs(b.x1 - OLD_GLOBAL_SLOT.x1) < 1 && Math.abs(b.y1 - OLD_GLOBAL_SLOT.y1) < 1) {
      if (!A.dry) await eda.pcb_PrimitivePolyline.delete(p.getState_PrimitiveId());
      deleted.push({ id: p.getState_PrimitiveId(), box: b });
    }
  }
  out.steps.push({ deletedGlobalSlot: deleted });

  const created = [];
  for (const s of NEW_SLOTS) {
    const x0 = Math.round(s.mm.x0 * MM), y0 = Math.round(s.mm.y0 * MM);
    const x1 = Math.round(s.mm.x1 * MM), y1 = Math.round(s.mm.y1 * MM);
    if (A.dry) { created.push({ ...s, mil: [x0, y0, x1, y1], dry: true }); continue; }
    // 幂等：同坐标已存在就跳过
    const exist = (await eda.pcb_PrimitivePolyline.getAll()).some((p) => {
      const b = boxOf(p);
      return b && Math.abs(b.x0 - s.mm.x0) < 0.6 && Math.abs(b.y0 - s.mm.y0) < 0.6;
    });
    if (exist) { created.push({ name: s.name, skipped: 'EXISTS' }); continue; }
    const polygon = eda.pcb_MathPolygon.createPolygon([x0, y0, 'L', x0, y1, x1, y1, x1, y0, x0, y0]);
    const r = await eda.pcb_PrimitivePolyline.create('', 11, polygon, 6, false);
    created.push({ name: s.name, id: r.getState_PrimitiveId(), mil: [x0, y0, x1, y1] });
  }
  out.steps.push({ createdSlots: created });
  out.polylineCount = (await eda.pcb_PrimitivePolyline.getAll()).length;
  if (!A.dry) out.saved = await eda.pcb_Document.save();
  out.ok = out.polylineCount === 3; // 板框 + 2 条槽
  return out;
}
return await main();
