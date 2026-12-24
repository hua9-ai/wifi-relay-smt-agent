// 通用放件脚本（case02 / case03 复用，避免每个案例复制一份 place 逻辑）
// 入参 --args：{ parts: [{ d:'U1', code:'C8734', x:120, y:300, rot:0 }], library_uuid? }
// 逻辑与 01_place.js 一致：料号精确命中 -> 位号强制落成 -> 图框/标题栏/重叠三项自检
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB_UUID = A.library_uuid || '0819f05c4eef4c71ace90d822a990e87';
const PARTS = (A.parts || []).map((p) => Object.assign({ rot: 0 }, p));
if (!PARTS.length) throw new Error('ASSERT_FAIL PARTS_EMPTY');

const FRAME = { minX: 20, minY: 20, maxX: 1150, maxY: 760 };
const TITLE_BLOCK = { minX: 455, minY: 0, maxX: 1150, maxY: 190 };

const callWithRetry = async (fn, tries = 20) => {
  let lastErr;
  for (let i = 0; i < tries; i++) {
    try { return await fn(); } catch (e) { lastErr = e; await new Promise((r) => setTimeout(r, 500)); }
  }
  throw lastErr;
};
const propsCode = (h) => {
  if (!h) return '';
  const p = (h.otherProperty && (h.otherProperty['Supplier Part'] || h.otherProperty['LCSC Part'])) || h.supplierId || '';
  return String(p).trim();
};

const placed = [], missing = [];
for (const p of PARTS) {
  if (p.x == null || p.y == null) throw new Error('ASSERT_FAIL LAYOUT_MISSING ' + p.d);
  if (p.x < FRAME.minX || p.x > FRAME.maxX || p.y < FRAME.minY || p.y > FRAME.maxY) {
    throw new Error('ASSERT_FAIL LAYOUT_OUT_OF_FRAME ' + p.d + ' ' + p.x + ',' + p.y);
  }
  let hit = null, via = 'none';
  try {
    const got = await callWithRetry(() => eda.lib_Device.getByLcscIds(p.code, LIB_UUID, true));
    const list = Array.isArray(got) ? got : (got ? [got] : []);
    const exact = list.find((h) => propsCode(h) === p.code) || (list.length === 1 ? list[0] : null);
    if (exact) { hit = exact; via = 'getByLcscIds'; }
  } catch (e) { console.log('[place] byLcsc fail ' + p.code); }
  if (!hit) { missing.push({ d: p.d, code: p.code, via }); continue; }

  const comp = await eda.sch_PrimitiveComponent.create(hit, p.x, p.y, undefined, p.rot || 0, false, true, true);
  if (!comp) { missing.push({ d: p.d, code: p.code, via, reason: 'create undefined' }); continue; }
  if (comp.setState_Designator) { comp.setState_Designator(p.d); if (comp.done) await comp.done(); }
  placed.push({
    d: p.d, code: p.code, x: p.x, y: p.y, rot: p.rot || 0,
    matchedSupplierId: propsCode(hit), matchedName: hit.name,
    primitiveId: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : undefined,
    designatorAfter: comp.getState_Designator ? comp.getState_Designator() : undefined,
  });
}
if (missing.length) throw new Error('ASSERT_FAIL LIB_NOT_FOUND ' + JSON.stringify(missing));
const wrongCode = placed.filter((x) => x.matchedSupplierId && x.matchedSupplierId !== x.code);
if (wrongCode.length) throw new Error('ASSERT_FAIL PART_CODE_MISMATCH ' + JSON.stringify(wrongCode));
const wrongDes = placed.filter((x) => x.designatorAfter !== x.d);
if (wrongDes.length) throw new Error('ASSERT_FAIL DESIGNATOR_NOT_APPLIED ' + JSON.stringify(wrongDes.map((x) => ({ d: x.d, got: x.designatorAfter }))));

const boxes = [];
for (const x of placed) {
  const pins = await eda.sch_PrimitiveComponent.getAllPinsByPrimitiveId(x.primitiveId).catch(() => []);
  const xs = (pins || []).map((q) => q.x).filter((v) => typeof v === 'number');
  const ys = (pins || []).map((q) => q.y).filter((v) => typeof v === 'number');
  if (!xs.length) { boxes.push({ d: x.d, x1: x.x, y1: x.y, x2: x.x, y2: x.y, pins: 0 }); continue; }
  boxes.push({ d: x.d, x1: Math.min(...xs) - 20, y1: Math.min(...ys) - 20, x2: Math.max(...xs) + 20, y2: Math.max(...ys) + 20, pins: xs.length });
}
const outOfFrame = boxes.filter((b) => b.x1 < FRAME.minX || b.y1 < FRAME.minY || b.x2 > FRAME.maxX || b.y2 > FRAME.maxY);
if (outOfFrame.length) throw new Error('ASSERT_FAIL SCH_OUT_OF_FRAME ' + JSON.stringify(outOfFrame.map((b) => ({ d: b.d, box: [b.x1, b.y1, b.x2, b.y2] }))));
const onTitle = boxes.filter((b) => b.x1 < TITLE_BLOCK.maxX && b.x2 > TITLE_BLOCK.minX && b.y1 < TITLE_BLOCK.maxY && b.y2 > TITLE_BLOCK.minY);
if (onTitle.length) throw new Error('ASSERT_FAIL SCH_TITLE_BLOCK_COVERED ' + JSON.stringify(onTitle.map((b) => ({ d: b.d, box: [b.x1, b.y1, b.x2, b.y2] }))));

const overlaps = [];
for (let i = 0; i < boxes.length; i++) {
  for (let j = i + 1; j < boxes.length; j++) {
    const a = boxes[i], b = boxes[j];
    if (a.x1 < b.x2 && b.x1 < a.x2 && a.y1 < b.y2 && b.y1 < a.y2) overlaps.push([a.d, b.d]);
  }
}
if (overlaps.length) throw new Error('ASSERT_FAIL SCH_SYMBOL_OVERLAP ' + JSON.stringify(overlaps.slice(0, 8)));

return { stage: 'place-any', ok: true, expected: PARTS.length, placedCount: placed.length, placed, boxes };
