// 07b_pcb_place_imported.js — 把 importChanges 导进来的 30 颗器件按强弱电分区坐标表摆到位置
// 与 07_pcb_place.js 的区别：不再用 PCB_PrimitiveComponent.create 造件（那会丢失与原理图的关联），
// 只对已存在的器件做 modify(x, y, rotation)，位号以画布回读为准，不做任何库检索。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);

// 与 07_pcb_place.js 完全一致的坐标表（mm）：AC 强电区 x≤42，隔离带 42~50 留空，弱电区 x≥52，天线 keepout x≥94
const LAYOUT = [
  { d: 'J3',  x: 8,    y: 8,  rot: 0 },
  { d: 'F1',  x: 18,   y: 8,  rot: 0 },
  { d: 'RV1', x: 28,   y: 8,  rot: 0 },
  { d: 'U5',  x: 21,   y: 32, rot: 0 },
  { d: 'K1',  x: 32,   y: 58, rot: 0 },
  { d: 'J2',  x: 8,    y: 58, rot: 0 },
  { d: 'U4',  x: 59.5, y: 8,  rot: 0 },
  { d: 'C2',  x: 67,   y: 8,  rot: 0 },
  { d: 'C3',  x: 72,   y: 8,  rot: 0 },
  { d: 'C5',  x: 77,   y: 8,  rot: 0 },
  { d: 'C6',  x: 82,   y: 8,  rot: 0 },
  { d: 'C1',  x: 60,   y: 15, rot: 0 },
  { d: 'C4',  x: 66,   y: 15, rot: 0 },
  { d: 'J1',  x: 58.5, y: 44, rot: 0 },
  { d: 'R8',  x: 63,   y: 40, rot: 0 },
  { d: 'R9',  x: 66,   y: 40, rot: 0 },
  { d: 'U2',  x: 69,   y: 22, rot: 0 },
  { d: 'R4',  x: 56,   y: 22, rot: 0 },
  { d: 'R5',  x: 60,   y: 22, rot: 0 },
  { d: 'U1',  x: 82,   y: 30, rot: 0 },
  { d: 'U3',  x: 58.5, y: 30, rot: 0 },
  { d: 'R1',  x: 65,   y: 30, rot: 0 },
  { d: 'R2',  x: 56,   y: 36, rot: 0 },
  { d: 'R3',  x: 60,   y: 36, rot: 0 },
  { d: 'Q1',  x: 66,   y: 44, rot: 0 },
  { d: 'D1',  x: 56,   y: 50, rot: 0 },
  { d: 'R6',  x: 66,   y: 50, rot: 0 },
  { d: 'LED1', x: 70,  y: 50, rot: 0 },
  { d: 'R7',  x: 74,   y: 50, rot: 0 },
  { d: 'LED2', x: 78,  y: 50, rot: 0 },
];

const boards = ((await eda.dmt_Board.getAllBoardsInfo().catch(() => [])) || []);
const board = boards.find((b) => b && b.pcb && b.pcb.uuid);
if (!board) throw new Error('ASSERT_FAIL NO_BOARD_PAIR');
const tabId = await eda.dmt_EditorControl.openDocument(board.pcb.uuid);
if (!tabId) throw new Error('ASSERT_FAIL OPEN_PCB');
await eda.dmt_EditorControl.waitForDocumentReady(tabId, 30000);
await eda.dmt_EditorControl.activateDocument(tabId).catch(() => false);

try { eda.pcb_Drc.stopRealTimeDrc(); } catch (e) { /* 忽略 */ }

// 位号 → 图元 ID
const ids = ((await eda.pcb_PrimitiveComponent.getAllPrimitiveId().catch(() => [])) || []);
const byDes = new Map();
for (const id of ids) {
  const comps = (await eda.pcb_PrimitiveComponent.get([id]).catch(() => [])) || [];
  const c = comps[0];
  if (!c) continue;
  let des = null;
  try { des = await c.getState_Designator(); } catch (e) {}
  if (des) byDes.set(des, id);
}

const moved = [];
const missing = [];
for (const p of LAYOUT) {
  const id = byDes.get(p.d);
  if (!id) { missing.push(p.d); continue; }
  const r = await eda.pcb_PrimitiveComponent.modify(id, { x: mm(p.x), y: mm(p.y), rotation: p.rot || 0 }).catch((e) => 'ERR:' + String(e && e.message || e));
  moved.push({ d: p.d, id, ok: r !== undefined && !(typeof r === 'string' && r.startsWith('ERR')) });
}
if (missing.length) throw new Error('ASSERT_FAIL PCB_PLACE_MISSING ' + JSON.stringify(missing));

// 回读坐标核对
const readback = [];
for (const p of LAYOUT) {
  const id = byDes.get(p.d);
  const comps = (await eda.pcb_PrimitiveComponent.get([id]).catch(() => [])) || [];
  const c = comps[0];
  if (!c) { readback.push({ d: p.d, error: 'gone' }); continue; }
  let x = null, y = null;
  try { x = await c.getState_X(); y = await c.getState_Y(); } catch (e) {}
  readback.push({ d: p.d, x, y, dx: (x === null ? null : x - mm(p.x)), dy: (y === null ? null : y - mm(p.y)) });
}
const off = readback.filter((r) => r.error || Math.abs(r.dx) > 2 || Math.abs(r.dy) > 2);
if (off.length) throw new Error('ASSERT_FAIL PCB_PLACE_READBACK ' + JSON.stringify(off));

return {
  stage: 'pcb-place-imported', ok: true,
  placedCount: moved.length,
  boardOutlineMm: { w: 100, h: 70 },
  zones: { acMaxX: 42, keepoutMinX: 42, keepoutMaxX: 50, dcMinX: 52, antennaKeepoutX: 94 },
  moved: moved.map((m) => m.d),
};
