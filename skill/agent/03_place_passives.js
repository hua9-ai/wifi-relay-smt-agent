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
  // 优先基础库（SMT 免费贴）
  const basic = cands.filter((h) => String((h.otherProperty && h.otherProperty['JLCPCB Part Class']) || '').includes('Basic'));
  return (basic.length ? basic : cands)[0];
};

const placed = [], missing = [];
let col = 0, row = 0;
const ROW_START = 1060;   // 主器件占 400/620/840 三行，无源件从 1060 起排

for (const p of PASSIVES) {
  const x = 400 + col * 160, y = ROW_START + row * 220;
  col++; if (col >= 5) { col = 0; row++; }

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

return {
  stage: 'passives', ok: true,
  expected: EXPECT_NEW, placedCount: placed.length,
  dupDesignators: dupCode, placed,
};
