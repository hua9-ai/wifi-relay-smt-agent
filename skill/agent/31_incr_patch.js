// stage-5 / 31：增量补丁——只动一处非锁定项（板框尺寸），不重建工程
// 依据：CL-23 板框上限 100×70 属“只可缩小、不可放大”的非锁定项；本次把板框缩到 args 给定尺寸。
// 入参：__CLI__.args = { new_w_mm: 98, new_h_mm: 68, old_w_mm: 100, old_h_mm: 70 }
// 手法：不删图元，直接对板框折线原地 modify(polygon)，保持图元 ID 不变，事后 get() 回读复核。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const NEW_W = typeof A.new_w_mm === 'number' ? A.new_w_mm : 98;
const NEW_H = typeof A.new_h_mm === 'number' ? A.new_h_mm : 68;
const OLD_W = typeof A.old_w_mm === 'number' ? A.old_w_mm : null;
const OLD_H = typeof A.old_h_mm === 'number' ? A.old_h_mm : null;
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);
const toMm = (v) => Math.round((v / MIL) * 1000) / 1000;

// 板框上限：只许缩小，不许放大（CL-23）
if (NEW_W > 100 || NEW_H > 70) throw new Error('ASSERT_FAIL PATCH_EXCEEDS_BOARD_LIMIT ' + NEW_W + 'x' + NEW_H);

// ---- 激活 PCB 文档（刚打开的工程要轮询等文档登记） ----
let pcbs = [];
for (let i = 0; i < 20 && pcbs.length === 0; i++) {
  await eda.dmt_Project.waitForReady().catch(() => false);
  pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
  if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
}
const pcb = (pcbs || []).find((p) => p && p.uuid);
if (!pcb) throw new Error('ASSERT_FAIL PATCH_NO_PCB');
const tabId = await eda.dmt_EditorControl.openDocument(pcb.uuid).catch(() => null);
if (!tabId) throw new Error('ASSERT_FAIL PATCH_OPEN_PCB');
await eda.dmt_EditorControl.waitForDocumentReady(tabId, 30000).catch(() => false);
await eda.dmt_EditorControl.activateDocument(tabId).catch(() => false);

const calc = (fn, polygon) => { try { const v = eda.pcb_MathPolygon[fn](polygon); return typeof v === 'number' && isFinite(v) ? v : null; } catch (e) { return null; } };
const bboxOf = async (poly) => {
  const pid = poly.getState_PrimitiveId ? poly.getState_PrimitiveId() : '';
  let p2 = poly;
  try { const g = await eda.pcb_PrimitivePolyline.get(pid); if (g) p2 = g; } catch (e) {}
  const polygon = p2.getState_Polygon ? p2.getState_Polygon() : null;
  if (!polygon) return null;
  const flat = Array.isArray(polygon.polygon) ? polygon.polygon : null;
  if (!flat) return null;
  const nums = flat.filter((v) => typeof v === 'number' && isFinite(v));
  if (nums.length < 6) return null;
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (let i = 0; i + 1 < nums.length; i += 2) {
    const x = nums[i], y = nums[i + 1];
    if (x < minX) minX = x; if (x > maxX) maxX = x;
    if (y < minY) minY = y; if (y > maxY) maxY = y;
  }
  return { primitiveId: pid, layer: p2.getState_Layer ? p2.getState_Layer() : null,
           wMm: toMm(maxX - minX), hMm: toMm(maxY - minY),
           minXMm: toMm(minX), minYMm: toMm(minY), maxXMm: toMm(maxX), maxYMm: toMm(maxY),
           areaMm2: Math.round(toMm(maxX - minX) * toMm(maxY - minY) * 100) / 100,
           calcWidthMm: calc('calculateWidth', polygon) === null ? null : toMm(calc('calculateWidth', polygon)),
           calcHeightMm: calc('calculateHeight', polygon) === null ? null : toMm(calc('calculateHeight', polygon)) };
};

const polyObjs = (await eda.pcb_PrimitivePolyline.getAll().catch(() => [])) || [];
const boxes = [];
for (const p of polyObjs) { const b = await bboxOf(p); if (b && b.layer === 11) boxes.push(b); }
if (boxes.length < 2) throw new Error('ASSERT_FAIL PATCH_OUTLINE_COUNT actual=' + boxes.length);
boxes.sort((a, b) => b.areaMm2 - a.areaMm2);
const outline = boxes[0];
const slot = boxes[1];

if (OLD_W !== null && Math.abs(outline.wMm - OLD_W) > 0.05) throw new Error('ASSERT_FAIL PATCH_BASELINE_W expected=' + OLD_W + ' actual=' + outline.wMm);
if (OLD_H !== null && Math.abs(outline.hMm - OLD_H) > 0.05) throw new Error('ASSERT_FAIL PATCH_BASELINE_H expected=' + OLD_H + ' actual=' + outline.hMm);

// ---- 补丁：板框折线原地换多边形（图元 ID 不变） ----
const newPolygon = eda.pcb_MathPolygon.createPolygon([
  mm(0), mm(0), 'L', mm(NEW_W), mm(0), mm(NEW_W), mm(NEW_H), mm(0), mm(NEW_H), mm(0), mm(0),
]);
const modified = await eda.pcb_PrimitivePolyline.modify(outline.primitiveId, { polygon: newPolygon });
if (!modified) throw new Error('ASSERT_FAIL PATCH_MODIFY_RETURNED_FALSE');

// ---- 回读复核（modify 之后必须 get() 才能读到新值） ----
const after = await eda.pcb_PrimitivePolyline.get(outline.primitiveId).catch(() => null);
if (!after) throw new Error('ASSERT_FAIL PATCH_READBACK_MISSING');
const afterBox = await bboxOf(after);
if (!afterBox) throw new Error('ASSERT_FAIL PATCH_READBACK_BBOX');
if (Math.abs(afterBox.wMm - NEW_W) > 0.05 || Math.abs(afterBox.hMm - NEW_H) > 0.05) {
  throw new Error('ASSERT_FAIL PATCH_READBACK_SIZE expected=' + NEW_W + 'x' + NEW_H + ' actual=' + afterBox.wMm + 'x' + afterBox.hMm);
}

// ---- 隔离槽必须没被动过（增量改版只碰一处） ----
const slotAfter = await eda.pcb_PrimitivePolyline.get(slot.primitiveId).catch(() => null);
const slotBox = slotAfter ? await bboxOf(slotAfter) : null;
if (!slotBox) throw new Error('ASSERT_FAIL PATCH_SLOT_MISSING');
if (Math.abs(slotBox.wMm - slot.wMm) > 0.05 || Math.abs(slotBox.hMm - slot.hMm) > 0.05) {
  throw new Error('ASSERT_FAIL PATCH_SLOT_DRIFT before=' + slot.wMm + 'x' + slot.hMm + ' after=' + slotBox.wMm + 'x' + slotBox.hMm);
}

await eda.pcb_Document.save().catch(() => false);

const result = {
  stage: 'incr-patch', ok: true,
  patch: { kind: 'BOARD_OUTLINE_SHRINK', lockedItem: false, clause: 'CL-23 板框上限（只缩不放）' },
  outlinePrimitiveId: outline.primitiveId,
  beforeMm: { w: outline.wMm, h: outline.hMm },
  afterMm: { w: afterBox.wMm, h: afterBox.hMm },
  slotMm: { x1: slotBox.minXMm, y1: slotBox.minYMm, x2: slotBox.maxXMm, y2: slotBox.maxYMm },
  slotUnchanged: true,
  outlinePrimitiveIdStable: true,
  primitiveCountBefore: polyObjs.length,
  primitiveCountAfter: ((await eda.pcb_PrimitivePolyline.getAll().catch(() => [])) || []).length,
};
console.log('[incr-patch] board ' + outline.wMm + 'x' + outline.hMm + ' -> ' + afterBox.wMm + 'x' + afterBox.hMm +
            'mm, outlineId=' + outline.primitiveId + ' (未重建工程)');
return result;
