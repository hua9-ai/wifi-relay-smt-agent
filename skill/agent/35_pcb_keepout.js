// 35_pcb_keepout.js — 布线前落禁布区（隔离槽 + ESP 天线区），并清掉旧布线
// 背景：ULTRA_FAST 极速引擎不认槽/区域避让，实测 6 条走线直接压在隔离槽（DRC err19~err24）。
// 因此先把"绝对不许走线"的地方做成 NO_WIRES/NO_FILLS/NO_POURS/NO_COMPONENTS 区域，再交给自动布线。
// 入参：__CLI__.args = { clearRouting?: bool(默认 true), onlyRegions?: bool, dry?: bool }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MM2MIL = 39.3700787;

// 与 10_geom_check.js / spec.json 保持同一口径（mm）
const ZONES = [
  { name: 'ISO_SLOT_KEEPOUT', mm: { x: 41.8, y: 5.8, w: 6.4, h: 59.4 }, rules: [2, 5, 6, 7], note: '隔离槽 43-47mm 外加 1.2mm 安全边' },
  { name: 'ANT_KEEPOUT', mm: { x: 93.0, y: 0.5, w: 5.0, h: 69.0 }, rules: [2, 5, 6, 7], note: 'ESP-12F 板载天线净空区' },
];

async function main() {
  const out = { stage: 'pcb-keepout', ok: false, zones: [] };
  let pcbs = [];
  for (let i = 0; i < 20 && pcbs.length === 0; i++) {
    pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
    if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
  }
  if (!pcbs.length) { out.error = 'NO_PCB'; return out; }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) { out.error = 'PCB_NOT_READY'; return out; }
  await eda.dmt_EditorControl.activateDocument(tabId);

  // 1. 清旧布线（走线 + 过孔），保留板框/槽/器件/焊盘
  if (A.clearRouting !== false) {
    out.cleared = await eda.pcb_Document.clearRouting('all').catch((e) => 'ERR:' + e.message);
    out.afterClear = {
      lines: (await eda.pcb_PrimitiveLine.getAll()).length,
      vias: (await eda.pcb_PrimitiveVia.getAll()).length,
      polylines: (await eda.pcb_PrimitivePolyline.getAll()).length,
    };
  }

  // 2. 幂等：同坐标区域先删（getState_RegionName 回读为 undefined，只能按多边形坐标比对）
  const existing = await eda.pcb_PrimitiveRegion.getAll();
  const deleted = [];
  for (const r of existing) {
    let poly = null;
    try { poly = (r.getState_ComplexPolygon() || {}).polygon || null; } catch (e) {}
    if (!Array.isArray(poly) || poly[0] !== 'R') continue;
    const same = ZONES.some((z) => {
      const px = Math.round(z.mm.x * MM2MIL * 1000) / 1000, py = Math.round(z.mm.y * MM2MIL * 1000) / 1000;
      return Math.abs(poly[1] - px) < 10 && Math.abs(poly[2] - py) < 10;
    });
    if (same) { await eda.pcb_PrimitiveRegion.delete(r.getState_PrimitiveId()).catch(() => {}); deleted.push(r.getState_PrimitiveId()); }
  }
  out.deleted = deleted;

  // 3. 建区域（12 = 多层，两层铜都禁）
  for (const z of ZONES) {
    const px = Math.round(z.mm.x * MM2MIL * 1000) / 1000;
    const py = Math.round(z.mm.y * MM2MIL * 1000) / 1000;
    const pw = Math.round(z.mm.w * MM2MIL * 1000) / 1000;
    const ph = Math.round(z.mm.h * MM2MIL * 1000) / 1000;
    const polygon = eda.pcb_MathPolygon.createPolygon(['R', px, py, pw, ph, 0, 0]);
    if (A.dry) { out.zones.push({ ...z, px, py, pw, ph, dry: true }); continue; }
    const region = await eda.pcb_PrimitiveRegion.create(12, polygon, z.rules, z.name, 10, false);
    out.zones.push({
      name: z.name, primitiveId: region.getState_PrimitiveId(),
      layer: region.getState_Layer(), ruleType: region.getState_RuleType ? region.getState_RuleType() : null,
      box: { px, py, pw, ph }, note: z.note,
    });
  }
  const all = await eda.pcb_PrimitiveRegion.getAll();
  out.regionCount = all.length;
  out.regionNames = all.map((r) => String(r.getState_RegionName ? r.getState_RegionName() : ''));
  if (!A.dry) out.saved = await eda.pcb_Document.save();
  out.ok = out.zones.length === ZONES.length && !out.zones.some((z) => !z.primitiveId);
  return out;
}
return await main();
