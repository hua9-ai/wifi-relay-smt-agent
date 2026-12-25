// stage-1 / 03：补 17 颗无源件（电容/电阻/LED），把 BOM 的 30 件凑齐
// 目的：网表必须能引用全部 30 件的真实引脚，否则 CC 下拉、光耦限流这些关键支路在网表里根本不存在。
// 选型原则：只用本地系统库里「带 Supplier Part 编号」的商城件，参数与封装双条件过滤，命中即记录料号。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const EXPECT_NEW = Number(A.expect_passives || 17);

const PASSIVES = [
  { d: 'C1', q: '100nF 0603', fp: 'C0603', tok: ['104', '100n'], desc: 'CH340 V3 去耦' },
  { d: 'C2', q: '10uF 0805',  fp: 'C0805', tok: ['106', '10u'],  desc: '5V 储能' },
  { d: 'C3', q: '22uF 0805',  fp: 'C0805', tok: ['226', '22u'],  desc: '3.3V 储能' },
  { d: 'C4', q: '100nF 0603', fp: 'C0603', tok: ['104', '100n'], desc: 'ESP 去耦' },
  { d: 'C5', q: '10uF 0805',  fp: 'C0805', tok: ['106', '10u'],  desc: 'ESP 储能' },
  { d: 'C6', q: '100nF 0603', fp: 'C0603', tok: ['104', '100n'], desc: 'LDO 输出' },
  { d: 'R1', q: '1k 0603',    fp: 'R0603', tok: ['1K', '1001'],  desc: '光耦 LED 限流' },
  { d: 'R2', q: '1k 0603',    fp: 'R0603', tok: ['1K', '1001'],  desc: '基极限流' },
  { d: 'R3', q: '10k 0603',   fp: 'R0603', tok: ['10K', '1002'], desc: '基极下拉' },
  { d: 'R4', q: '10k 0603',   fp: 'R0603', tok: ['10K', '1002'], desc: 'EN 上拉' },
  { d: 'R5', q: '10k 0603',   fp: 'R0603', tok: ['10K', '1002'], desc: 'GPIO0 上拉' },
  { d: 'R6', q: '1k 0603',    fp: 'R0603', tok: ['1K', '1001'],  desc: 'LED1 限流' },
  { d: 'R7', q: '1k 0603',    fp: 'R0603', tok: ['1K', '1001'],  desc: 'LED2 限流' },
  { d: 'R8', q: '5.1k 0603',  fp: 'R0603', tok: ['5.1K', '5K1', '5101'], desc: 'CC1 下拉' },
  { d: 'R9', q: '5.1k 0603',  fp: 'R0603', tok: ['5.1K', '5K1', '5101'], desc: 'CC2 下拉' },
  { d: 'LED1', q: 'red LED 0805',   fp: 'LED0805', tok: ['RED', '红'], desc: '电源指示' },
  { d: 'LED2', q: 'green LED 0805', fp: 'LED0805', tok: ['GREEN', '绿'], desc: '继电器状态' },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const callWithRetry = async (fn, tries = 20) => {
  let lastErr;
  for (let i = 0; i < tries; i++) { try { return await fn(); } catch (e) { lastErr = e; await sleep(500); } }
  throw lastErr;
};

const supplierId = (h) => String((h.otherProperty && h.otherProperty['Supplier Part']) || h.supplierId || '').trim();

const pick = (list, spec) => {
  const cands = (list || []).filter((h) => {
    if (!supplierId(h)) return false;                       // 只认商城件，避免库里同名无编号图元
    const fp = String(h.footprintName || '').toUpperCase();
    if (!fp.startsWith(spec.fp.toUpperCase())) return false;
    const txt = (String(h.name || '') + ' ' + (h.otherProperty ? Object.values(h.otherProperty).join(' ') : '')).toUpperCase();
    return spec.tok.some((t) => txt.includes(String(t).toUpperCase()));
  });
  if (!cands.length) return null;
  // 有基础库件时优先取基础库（免上料费）；本版命中的全是扩展库件，按既定决策接受 SMT 上料费
  // （见 docs/smt-bom.md 第二节计费口径），不为了省上料费换料重摆。
  const basic = cands.filter((h) => String((h.otherProperty && h.otherProperty['JLCPCB Part Class']) || '').includes('Basic'));
  return (basic.length ? basic : cands)[0];
};

// 与 01_place.js 同一张图框安全区（A4 1170×825，标题栏在右下，避开 y>700）
const FRAME = { minX: 20, minY: 20, maxX: 1150, maxY: 760 };
// 标题栏在右下角（Title Block Position=3），实测占据 x>580 且 y<95 一带，任何器件都不许压上去
const TITLE_BLOCK = { minX: 455, minY: 0, maxX: 1150, maxY: 190 };
// 无源件按电气功能就近贴主器件，不另起一列到框外
const LAYOUT = {
  C1: { x: 200, y: 320 }, C2: { x: 340, y: 320 }, C3: { x: 240, y: 450 },
  C5: { x: 340, y: 450 }, C6: { x: 60,  y: 580 }, R6: { x: 60,  y: 700 },
  R1: { x: 820, y: 290 }, C4: { x: 500, y: 430 }, R4: { x: 660, y: 430 },
  R8: { x: 820, y: 430 }, LED2: { x: 980, y: 430 },
  R9: { x: 500, y: 590 }, R2: { x: 660, y: 590 }, R3: { x: 820, y: 590 },
  R5: { x: 500, y: 680 }, R7: { x: 660, y: 680 }, LED1: { x: 820, y: 680 },
};

const placed = [], missing = [];

for (const p of PASSIVES) {
  const lay = LAYOUT[p.d];
  if (!lay) throw new Error('ASSERT_FAIL LAYOUT_MISSING ' + p.d);
  const x = lay.x, y = lay.y;

  let hit = null;
  try {
    const list = await callWithRetry(() => eda.lib_Device.search(p.q));
    hit = pick(list, p);
  } catch (e) { console.log('[passives] search-fail ' + p.d + ': ' + String(e)); }
  if (!hit) { missing.push({ d: p.d, q: p.q, fp: p.fp, tok: p.tok }); continue; }

  const comp = await eda.sch_PrimitiveComponent.create(hit, x, y, undefined, 0, false, true, true);
  if (!comp) { missing.push({ d: p.d, q: p.q, reason: 'create returned undefined' }); continue; }

  // 位号必须落到目标值，否则网表引用不了
  const before = comp.getState_Designator ? comp.getState_Designator() : undefined;
  if (comp.setState_Designator) {
    comp.setState_Designator(p.d);
    if (comp.done) await comp.done();
  }
  const after = comp.getState_Designator ? comp.getState_Designator() : undefined;

  placed.push({
    d: p.d, desc: p.desc, q: p.q, x, y,
    matchedSupplierId: supplierId(hit),
    matchedName: hit.name,
    matchedFootprint: hit.footprintName,
    class: (hit.otherProperty && hit.otherProperty['JLCPCB Part Class']) || '-',
    designatorBefore: before, designatorAfter: after,
    primitiveId: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : undefined,
  });
}

if (missing.length) throw new Error('ASSERT_FAIL PASSIVE_NOT_FOUND ' + JSON.stringify(missing));
if (placed.length !== EXPECT_NEW) throw new Error('ASSERT_FAIL PASSIVE_COUNT expected=' + EXPECT_NEW + ' actual=' + placed.length);

const wrongDesignator = placed.filter((x) => x.designatorAfter !== x.d);
if (wrongDesignator.length) throw new Error('ASSERT_FAIL DESIGNATOR_MISMATCH ' + JSON.stringify(wrongDesignator));

const dupCode = [];
const seen = {};
for (const x of placed) { seen[x.d] = (seen[x.d] || 0) + 1; }
for (const k in seen) if (seen[k] > 1) dupCode.push(k);

// ---- 图框自检（覆盖全页 30 颗器件，不只看本次新增）----
const allComps = await eda.sch_PrimitiveComponent.getAll().catch(() => []);
const boxes = [];
for (const c of allComps || []) {
  const des = c.getState_Designator ? c.getState_Designator() : undefined;
  const pid = c.getState_PrimitiveId ? c.getState_PrimitiveId() : undefined;
  if (!des || !pid) continue;
  const pins = await eda.sch_PrimitiveComponent.getAllPinsByPrimitiveId(pid).catch(() => []);
  const xs = (pins || []).map((q) => q.x).filter((v) => typeof v === 'number');
  const ys = (pins || []).map((q) => q.y).filter((v) => typeof v === 'number');
  if (!xs.length) continue;
  boxes.push({ d: des, x1: Math.min(...xs) - 20, y1: Math.min(...ys) - 20, x2: Math.max(...xs) + 20, y2: Math.max(...ys) + 20 });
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

return {
  stage: 'passives', ok: true, frameChecked: boxes.length, overlaps: 0,
  expected: EXPECT_NEW, placedCount: placed.length,
  dupDesignators: dupCode, placed,
};
