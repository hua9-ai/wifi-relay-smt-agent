// stage-3 / 10：第三级校验 —— 独立几何自检（不依赖 EDA 自带 DRC）
// 检查项：
//  G1 强弱电分区：AC 区器件焊盘不得越过 x=42mm 线，弱电区器件焊盘不得进入 x=52mm 以内
//  G2 隔离带禁入：任何焊盘不得落在 42–50mm 隔离槽带内
//  G3 天线 keepout：任何焊盘/器件不得进入 x≥94mm
//  G4 最小焊盘间距：任意两个不同器件的焊盘，中心距减去焊盘半径后取全局最小值（同层异网交叉、端点粘连的最直观代偿指标）
const MIL = 39.3701;
const toMm = (v) => Math.round((v / MIL) * 1000) / 1000;

const AC_PARTS = ['J3', 'F1', 'RV1', 'U5', 'K1', 'J2'];
const DC_PARTS = ['U4', 'C2', 'C3', 'C5', 'C6', 'C1', 'C4', 'J1', 'R8', 'R9', 'U2', 'R4', 'R5', 'U1', 'U3', 'R1', 'R2', 'R3', 'Q1', 'D1', 'R6', 'LED1', 'R7', 'LED2'];

const AC_MAX_X = 42, BAND_MIN = 42, BAND_MAX = 50, DC_MIN_X = 52, ANT_KEEP = 94;

const comps = await eda.pcb_PrimitiveComponent.getAll();
const pads = [];
const issues = [];
for (const c of comps) {
  const d = c.getState_Designator ? c.getState_Designator() : (c.designator || '');
  if (!d) continue;
  const pid = c.getState_PrimitiveId ? c.getState_PrimitiveId() : (c.primitiveId || '');
  if (!pid) continue;
  const pl = await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(pid).catch(() => []);
  for (const p of pl || []) {
    if (!p || typeof p.x !== 'number') continue;
    const shape = Array.isArray(p.pad) ? p.pad : null;
    const r = shape && typeof shape[1] === 'number' ? Math.max(shape[1], shape[2] || shape[1]) / 2 : 0;
    pads.push({ d, n: p.padNumber, x: toMm(p.x), y: toMm(p.y), r: toMm(r), layer: p.layer });
  }
}
if (!pads.length) throw new Error('ASSERT_FAIL GEOM_NO_PADS');

// G1 分区
for (const p of pads) {
  if (AC_PARTS.includes(p.d) && p.x + p.r > AC_MAX_X) issues.push({ rule: 'G1', part: p.d, pad: p.n, x: p.x, why: 'AC 器件越过 42mm 分区线' });
  if (DC_PARTS.includes(p.d) && p.x - p.r < DC_MIN_X) issues.push({ rule: 'G1', part: p.d, pad: p.n, x: p.x, why: '弱电器件进入 52mm 以内' });
}
// G2 隔离带
for (const p of pads) {
  if (p.x + p.r > BAND_MIN && p.x - p.r < BAND_MAX) issues.push({ rule: 'G2', part: p.d, pad: p.n, x: p.x, why: '焊盘落在隔离槽带 42–50mm' });
}
// G3 天线 keepout
for (const p of pads) {
  if (p.x + p.r >= ANT_KEEP) issues.push({ rule: 'G3', part: p.d, pad: p.n, x: p.x, why: '焊盘进入天线 keepout x≥94mm' });
}
// G4 最小焊盘间距（不同器件之间）
let minClear = Infinity, minPair = null;
for (let i = 0; i < pads.length; i++) {
  for (let j = i + 1; j < pads.length; j++) {
    const a = pads[i], b = pads[j];
    if (a.d === b.d) continue;
    const dist = Math.hypot(a.x - b.x, a.y - b.y) - a.r - b.r;
    if (dist < minClear) { minClear = dist; minPair = [a.d + '.' + a.n, b.d + '.' + b.n]; }
  }
}
minClear = Math.round(minClear * 1000) / 1000;
if (minClear <= 0) issues.push({ rule: 'G4', pair: minPair, clearanceMm: minClear, why: '焊盘重叠或粘连' });

// G5 强弱电最小间距（爬电距离代理指标，CL 锁的是 ≥3mm）
let isoClear = Infinity, isoPair = null;
for (const a of pads) {
  for (const b of pads) {
    if (!(AC_PARTS.includes(a.d) && DC_PARTS.includes(b.d))) continue;
    const dist = Math.hypot(a.x - b.x, a.y - b.y) - a.r - b.r;
    if (dist < isoClear) { isoClear = dist; isoPair = [a.d + '.' + a.n, b.d + '.' + b.n]; }
  }
}
isoClear = Math.round(isoClear * 1000) / 1000;
if (isoClear < 3.0) issues.push({ rule: 'G5', pair: isoPair, clearanceMm: isoClear, why: '强弱电间距 < 3mm' });

return {
  stage: 'geom-check',
  ok: issues.length === 0,
  padCount: pads.length,
  componentCount: new Set(pads.map((p) => p.d)).size,
  minClearanceMm: minClear,
  minClearancePair: minPair,
  isolationClearanceMm: isoClear,
  isolationClearancePair: isoPair,
  zones: { acMaxX: AC_MAX_X, bandMin: BAND_MIN, bandMax: BAND_MAX, dcMinX: DC_MIN_X, antennaKeepoutMinX: ANT_KEEP },
  issues: issues.slice(0, 60),
  issueCount: issues.length,
};
