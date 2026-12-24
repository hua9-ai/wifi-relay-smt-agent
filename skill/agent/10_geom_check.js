// stage-3 / 10：第三级校验 —— 独立几何自检（不依赖 EDA 自带 DRC）
// 检查项：
//  G1 强弱电分区：AC 区器件焊盘不得越过 x=42mm 线，弱电区器件焊盘不得进入 x=52mm 以内
//  G2 隔离带禁入：任何焊盘不得落在 42–50mm 隔离槽带内
//  G3 天线 keepout：任何焊盘/器件不得进入 x≥94mm
//  G4 最小焊盘间距：任意两个不同器件的焊盘，中心距减去焊盘半径后取全局最小值（同层异网交叉、端点粘连的最直观代偿指标）
const MIL = 39.3701;
const toMm = (v) => Math.round((v / MIL) * 1000) / 1000;

// 分区参数可由 --args 传入（多案例复用）：{ zones: { acParts, dcParts, acMaxX, bandMin, bandMax, dcMinX, antennaKeepoutMinX, isolationMinMm } }
// 不传时按 case01（WiFi 灯控板）的默认分区执行，保持原行为。
const ARGS = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const Z = ARGS.zones || null;

const AC_PARTS = Z ? (Z.acParts || []) : ['J3', 'F1', 'RV1', 'U5', 'K1', 'J2'];
const DC_PARTS = Z ? (Z.dcParts || []) : ['U4', 'C2', 'C3', 'C5', 'C6', 'C1', 'C4', 'J1', 'R8', 'R9', 'U2', 'R4', 'R5', 'U1', 'U3', 'R1', 'R2', 'R3', 'Q1', 'D1', 'R6', 'LED1', 'R7', 'LED2'];

const AC_MAX_X = Z ? Z.acMaxX : 42, BAND_MIN = Z ? Z.bandMin : 42, BAND_MAX = Z ? Z.bandMax : 50, DC_MIN_X = Z ? Z.dcMinX : 52, ANT_KEEP = Z ? Z.antennaKeepoutMinX : 94;
const ISO_MIN = Z ? Z.isolationMinMm : 3.0;

const comps = (await eda.pcb_PrimitiveComponent.getAll().catch(() => null)) || [];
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

// G1 分区（只有给了 AC/DC 分区名单才判）
for (const p of pads) {
  if (AC_MAX_X != null && AC_PARTS.includes(p.d) && p.x + p.r > AC_MAX_X) issues.push({ rule: 'G1', part: p.d, pad: p.n, x: p.x, why: 'AC 器件越过 42mm 分区线' });
  if (DC_MIN_X != null && DC_PARTS.includes(p.d) && p.x - p.r < DC_MIN_X) issues.push({ rule: 'G1', part: p.d, pad: p.n, x: p.x, why: '弱电器件进入 52mm 以内' });
}
// G2 隔离带（bandMin/bandMax 为 null 时跳过，适用于无强弱电分区的板）
if (BAND_MIN != null && BAND_MAX != null) {
  for (const p of pads) {
    if (p.x + p.r > BAND_MIN && p.x - p.r < BAND_MAX) issues.push({ rule: 'G2', part: p.d, pad: p.n, x: p.x, why: '焊盘落在隔离槽带 42–50mm' });
  }
}
// G3 天线 keepout
if (ANT_KEEP != null) {
  for (const p of pads) {
    if (p.x + p.r >= ANT_KEEP) issues.push({ rule: 'G3', part: p.d, pad: p.n, x: p.x, why: '焊盘进入天线 keepout x≥94mm' });
  }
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

// G5 强弱电最小间距（爬电距离代理指标，case01 锁 ≥3mm；无 AC/DC 名单的板跳过）
let isoClear = Infinity, isoPair = null;
if (AC_PARTS.length && DC_PARTS.length) {
  for (const a of pads) {
    for (const b of pads) {
      if (!(AC_PARTS.includes(a.d) && DC_PARTS.includes(b.d))) continue;
      const dist = Math.hypot(a.x - b.x, a.y - b.y) - a.r - b.r;
      if (dist < isoClear) { isoClear = dist; isoPair = [a.d + '.' + a.n, b.d + '.' + b.n]; }
    }
  }
  isoClear = Math.round(isoClear * 1000) / 1000;
  if (isoClear < ISO_MIN) issues.push({ rule: 'G5', pair: isoPair, clearanceMm: isoClear, why: '强弱电间距 < ' + ISO_MIN + 'mm' });
} else {
  isoClear = null;
}

// ---- G6/G7 铜走线自检（同层异网交叉、走线跨越隔离带）----
// EDA 原生 DRC 会按规则报间距，但“一条线横穿隔离带把强弱电连起来”这种结构性错误，
// 独立几何层必须能自己判出来，不能依赖 DRC 规则集是否覆盖。
const trackObjs = (await eda.pcb_PrimitiveLine.getAll().catch(() => null)) || [];
const tracks = [];
for (const o of trackObjs || []) {
  const get = (k) => (typeof o['getState_' + k] === 'function' ? o['getState_' + k]() : o[k]);
  const x1 = toMm(get('StartX')), y1 = toMm(get('StartY'));
  const x2 = toMm(get('EndX')), y2 = toMm(get('EndY'));
  const w = toMm(get('LineWidth') || 0);
  const layer = get('Layer');
  if (![x1, y1, x2, y2].every((v) => typeof v === 'number' && isFinite(v))) continue;
  tracks.push({ id: get('PrimitiveId'), layer, net: get('Net') || '', x1, y1, x2, y2, w });
}

const segCross = (a, b) => {
  // 共端点不算交叉（那是同一条网络的连接点）
  const eps = 0.05;
  const same = (p, q) => Math.abs(p[0] - q[0]) < eps && Math.abs(p[1] - q[1]) < eps;
  const A1 = [a.x1, a.y1], A2 = [a.x2, a.y2], B1 = [b.x1, b.y1], B2 = [b.x2, b.y2];
  if (same(A1, B1) || same(A1, B2) || same(A2, B1) || same(A2, B2)) return false;
  const orient = (p, q, r) => (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0]);
  const d1 = orient(B1, B2, A1), d2 = orient(B1, B2, A2), d3 = orient(A1, A2, B1), d4 = orient(A1, A2, B2);
  return ((d1 > 0) !== (d2 > 0)) && ((d3 > 0) !== (d4 > 0));
};

// G6：走线（考虑线宽）不得进入隔离带 42–50mm
for (const t of tracks) {
  const lo = Math.min(t.x1, t.x2) - t.w / 2, hi = Math.max(t.x1, t.x2) + t.w / 2;
  if (hi > BAND_MIN && lo < BAND_MAX) {
    issues.push({ rule: 'G6', trackId: t.id, xRange: [lo, hi], why: '走线进入隔离带 42–50mm（CL-13/CL-17/NG-02）' });
  }
}

// G7：同层铜层交叉 / 端点粘连
// 实测发现：EDA 在两条走线相交处会自动把线打断成多段，于是“真交叉”在 getAll()
// 里表现为 4 段两两共享交点，用纯线段相交判据永远抓不到（负测 N2 复现了这个盲区）。
// 所以 G7 必须同时判两类：
//   a) 无共享端点的真相交        -> G7 / kind=CROSS
//   b) 共享端点但两段不共线（T 型或 X 型变 T 型）-> 端点粘连，异网或未知网都算
// 同一根线被打断后的两段是共线的，不算粘连，避免误报。
let crossCount = 0, tieCount = 0;
const dirOf = (t) => [t.x2 - t.x1, t.y2 - t.y1];
const isCollinear = (a, b) => {
  const da = dirOf(a), db = dirOf(b);
  const la = Math.hypot(da[0], da[1]) || 1e-9, lb = Math.hypot(db[0], db[1]) || 1e-9;
  const cr = (da[0] * db[1] - da[1] * db[0]) / (la * lb);
  return Math.abs(cr) < 0.02; // 夹角 < 约 1.1 度
};
const sharedEnd = (a, b) => {
  const eps = 0.05;
  const same = (p, q) => Math.abs(p[0] - q[0]) < eps && Math.abs(p[1] - q[1]) < eps;
  const pts = [[a.x1, a.y1], [a.x2, a.y2]];
  for (const p of pts) {
    if (same(p, [b.x1, b.y1]) || same(p, [b.x2, b.y2])) return p;
  }
  return null;
};
for (let i = 0; i < tracks.length; i++) {
  for (let j = i + 1; j < tracks.length; j++) {
    const a = tracks[i], b = tracks[j];
    if (a.layer !== b.layer) continue;
    const pt = sharedEnd(a, b);
    if (pt) {
      if (isCollinear(a, b)) continue;
      tieCount++;
      const an = a.net || '', bn = b.net || '';
      issues.push({
        rule: 'G7',
        kind: an === bn ? 'ENDPOINT_TIE_UNKNOWN_NET' : 'ENDPOINT_TIE_DIFF_NET',
        pair: [a.id, b.id],
        nets: [a.net || '?', b.net || '?'],
        at: [Math.round(pt[0] * 1000) / 1000, Math.round(pt[1] * 1000) / 1000],
        layer: a.layer,
        why: '同层走线在端点处粘连（T/X 型短路，NG-04）',
      });
      continue;
    }
    if (segCross(a, b)) {
      crossCount++;
      issues.push({ rule: 'G7', kind: 'CROSS', pair: [a.id, b.id], nets: [a.net || '?', b.net || '?'], layer: a.layer, why: '同层导体交叉（NG-04）' });
    }
  }
}

return {
  stage: 'geom-check',
  ok: issues.length === 0,
  padCount: pads.length,
  componentCount: new Set(pads.map((p) => p.d)).size,
  trackCount: tracks.length,
  trackCrossCount: crossCount,
  trackTieCount: tieCount,
  minClearanceMm: minClear,
  minClearancePair: minPair,
  isolationClearanceMm: isoClear,
  isolationClearancePair: isoPair,
  zones: { acMaxX: AC_MAX_X, bandMin: BAND_MIN, bandMax: BAND_MAX, dcMinX: DC_MIN_X, antennaKeepoutMinX: ANT_KEEP },
  issues: issues.slice(0, 60),
  issueCount: issues.length,
};
