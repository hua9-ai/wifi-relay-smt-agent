// 36_route_audit.js — 布线后独立几何自检（第三段校验的布线扩展）
// 不依赖 DRC：自己按图元坐标算"隔离槽穿线 / 天线净空 / 强弱电铜间距 / 飞线数"，
// 因为 ULTRA_FAST 极速引擎不避让槽与区域，必须有一道不信任引擎的独立判据。
// 口径：全部 mm；1mm = 39.3700787 mil
// 入参：__CLI__.args = { isoSlot?: {x0,y0,x1,y1}, antennaX?: number, hvClearance?: number, ants?: {} }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MM = 39.3700787;
const toMm = (v) => v / MM;

// spec.json 同源口径
const SLOT_MM = A.isoSlot || { x0: 43, y0: 8, x1: 47, y1: 64 };
const ANT_X_MM = A.antennaX || 94;
const HV_CLEAR_MM = A.hvClearance || 2.5;      // IEC 60664-1 / 250V / 污染度2 / 基本绝缘：爬电 2.5mm
const HV_TARGET_MM = A.hvTarget || 3.0;        // 本项目内部更保守目标（仅记录，不判失败）
const HV_NETS = ['AC_L_IN', 'AC_L_F', 'PGND', 'LAMP_L', 'LAMP_SW'];
const LV_NETS = null; // 其余皆弱电

// 线段是否穿过矩形（共享边界采样）
function segCrossRect(p, q, r) {
  const inside = (x, y) => x >= r.x0 && x <= r.x1 && y >= r.y0 && y <= r.y1;
  if (inside(p.x, p.y) || inside(q.x, q.y)) return true;
  const step = 0.02;
  const L = Math.hypot(q.x - p.x, q.y - p.y);
  const n = Math.max(1, Math.ceil(L / step));
  for (let i = 0; i <= n; i++) {
    if (inside(p.x + (q.x - p.x) * i / n, p.y + (q.y - p.y) * i / n)) return true;
  }
  return false;
}

// 两条线段最近点对（采样近似，够判"中间是否隔着槽"）
function closestPoints(a1, a2, b1, b2, n = 24) {
  let best = { d: Infinity, p: a1, q: b1 };
  for (let i = 0; i <= n; i++) {
    const p = { x: a1.x + (a2.x - a1.x) * i / n, y: a1.y + (a2.y - a1.y) * i / n };
    for (let j = 0; j <= n; j++) {
      const q = { x: b1.x + (b2.x - b1.x) * j / n, y: b1.y + (b2.y - b1.y) * j / n };
      const d = Math.hypot(p.x - q.x, p.y - q.y);
      if (d < best.d) best = { d, p, q };
    }
  }
  return best;
}

function segDist(p1, p2, q1, q2) {
  // 两条线段最短距离（2D）
  const sub = (a, b) => ({ x: a.x - b.x, y: a.y - b.y });
  const dot = (a, b) => a.x * b.x + a.y * b.y;
  const len2 = (a) => a.x * a.x + a.y * a.y;
  const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));
  const ptSeg = (p, a, b) => {
    const ab = sub(b, a), ap = sub(p, a);
    const t = len2(ab) === 0 ? 0 : clamp(dot(ap, ab) / len2(ab), 0, 1);
    const q = { x: a.x + ab.x * t, y: a.y + ab.y * t };
    return Math.hypot(p.x - q.x, p.y - q.y);
  };
  const cross = (a, b) => a.x * b.y - a.y * b.x;
  const d1 = cross(sub(p2, p1), sub(q1, p1)), d2 = cross(sub(p2, p1), sub(q2, p1));
  const d3 = cross(sub(q2, q1), sub(p1, q1)), d4 = cross(sub(q2, q1), sub(p2, q1));
  if (((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0))) return 0;
  return Math.min(ptSeg(p1, q1, q2), ptSeg(p2, q1, q2), ptSeg(q1, p1, p2), ptSeg(q2, p1, p2));
}

async function main() {
  const out = { stage: 'route-audit', ok: false, unit: 'mm' };
  let pcbs = [];
  for (let i = 0; i < 20 && pcbs.length === 0; i++) {
    pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
    if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
  }
  if (!pcbs.length) { out.error = 'NO_PCB'; return out; }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  // GUI 会话里文档已打开时 waitForDocumentReady 会一直返 false（实测 60s 超时），
  // 但图元 API 已经可用；所以 ready=false 只记警告，不当失败。
  const ready = await eda.dmt_EditorControl.waitForDocumentReady(tabId, 15000).catch(() => false);
  if (!tabId) { out.error = 'PCB_NOT_READY'; return out; }
  out.docReadyFlag = ready;
  if (!ready) await new Promise((r) => setTimeout(r, 2000));
  await eda.dmt_EditorControl.activateDocument(tabId);

  // 1. 铜箔图元清单（走线 + 过孔）
  const lines = await eda.pcb_PrimitiveLine.getAll();
  const vias = await eda.pcb_PrimitiveVia.getAll();
  out.trackCount = lines.length;
  out.viaCount = vias.length;

  // 1b. 槽从板上实际板框层折线里读出来（不写死坐标，避免脚本与板况漂移）
  const polys = await eda.pcb_PrimitivePolyline.getAll();
  const boxes = [];
  for (const p of polys) {
    if (p.getState_Layer() !== 11) continue;
    const poly = (p.getState_Polygon() || {}).polygon;
    if (!Array.isArray(poly)) continue;
    const nums = poly.filter((v) => typeof v === 'number');
    if (nums.length < 4) continue;
    const xs = [], ys = [];
    if (poly[0] === 'R') { xs.push(nums[0], nums[0] + nums[2]); ys.push(nums[1], nums[1] + nums[3]); }
    else { for (let i = 0; i + 1 < nums.length; i += 2) { xs.push(nums[i]); ys.push(nums[i + 1]); } }
    boxes.push({
      id: p.getState_PrimitiveId(),
      x0: toMm(Math.min(...xs)), y0: toMm(Math.min(...ys)),
      x1: toMm(Math.max(...xs)), y1: toMm(Math.max(...ys)),
    });
  }
  const round2 = (v) => Math.round(v * 100) / 100;
  const areaOf = (b) => (b.x1 - b.x0) * (b.y1 - b.y0);
  let outline = null;
  for (const b of boxes) if (!outline || areaOf(b) > areaOf(outline)) outline = b;
  const slotBoxes = boxes.filter((b) => b !== outline);
  const SLOTS = slotBoxes.length
    ? slotBoxes.map((b, i) => ({ name: 'SLOT' + i, x0: round2(b.x0), y0: round2(b.y0), x1: round2(b.x1), y1: round2(b.y1), id: b.id }))
    : [{ name: 'ISO_BAND', x0: SLOT_MM.x0, y0: SLOT_MM.y0, x1: SLOT_MM.x1, y1: SLOT_MM.y1 }];
  out.boardBoxMm = outline ? { x0: round2(outline.x0), y0: round2(outline.y0), x1: round2(outline.x1), y1: round2(outline.y1) } : null;
  out.slotsMm = SLOTS;
  const tracks = lines.map((l) => ({
    id: l.getState_PrimitiveId(), net: l.getState_Net(), layer: l.getState_Layer(),
    w: toMm(l.getState_LineWidth()),
    p1: { x: toMm(l.getState_StartX()), y: toMm(l.getState_StartY()) },
    p2: { x: toMm(l.getState_EndX()), y: toMm(l.getState_EndY()) },
  }));
  const viaList = vias.map((v) => ({ id: v.getState_PrimitiveId(), net: v.getState_Net(), r: toMm(v.getState_Diameter()) / 2, x: toMm(v.getState_X()), y: toMm(v.getState_Y()) }));

  // 2. 隔离槽穿线：线段是否进入槽矩形（含半个线宽的膨胀）
  const slotCross = [];
  for (const t of tracks) {
    const pad = t.w / 2;
    for (const s of SLOTS) {
      const rect = { x0: s.x0 - pad, y0: s.y0 - pad, x1: s.x1 + pad, y1: s.y1 + pad };
      if (segCrossRect(t.p1, t.p2, rect)) {
        slotCross.push({ slot: s.name, id: t.id, net: t.net, layer: t.layer, p1: t.p1, p2: t.p2 });
      }
    }
  }
  for (const v of viaList) {
    for (const s of SLOTS) {
      const rect = { x0: s.x0 - v.r, y0: s.y0 - v.r, x1: s.x1 + v.r, y1: s.y1 + v.r };
      if (v.x >= rect.x0 && v.x <= rect.x1 && v.y >= rect.y0 && v.y <= rect.y1) slotCross.push({ slot: s.name, id: v.id, net: v.net, type: 'via', x: v.x, y: v.y });
    }
  }
  out.isoSlot = { slots: SLOTS, crossingTracks: slotCross.length, crossing: slotCross.slice(0, 12) };

  // 3. 天线净空：任何铜（走线端点/过孔）进入 x >= antennaX
  const antHits = [];
  for (const t of tracks) {
    if (Math.max(t.p1.x, t.p2.x) >= ANT_X_MM || Math.min(t.p1.x, t.p2.x) >= ANT_X_MM) antHits.push({ type: 'track', id: t.id, net: t.net, layer: t.layer, maxX: Math.max(t.p1.x, t.p2.x) });
  }
  for (const v of viaList) if (v.x >= ANT_X_MM) antHits.push({ type: 'via', id: v.id, net: v.net, x: v.x });
  out.antennaKeepout = { xFrom: ANT_X_MM, hits: antHits.length, sample: antHits.slice(0, 8) };

  // 4. 强弱电铜间距：HV 走线/过孔 与 非 HV 走线/过孔 的最小距离
  //    若最近两点之间隔着铣槽，则表面爬电路径被切断，按"被槽隔开"记录，不计入违规
  const hvT = tracks.filter((t) => HV_NETS.includes(t.net));
  const lvT = tracks.filter((t) => !HV_NETS.includes(t.net));
  let minHVLV = { d: Infinity };
  const edge = (t) => t.w / 2;
  for (const a of hvT) {
    for (const b of lvT) {
      const d = segDist(a.p1, a.p2, b.p1, b.p2) - edge(a) - edge(b);
      if (d < minHVLV.d) minHVLV = { d, a, b };
    }
  }
  let separated = null;
  if (minHVLV.a && minHVLV.b) {
    const cp = closestPoints(minHVLV.a.p1, minHVLV.a.p2, minHVLV.b.p1, minHVLV.b.p2);
    separated = SLOTS.find((s) => segCrossRect(cp.p, cp.q, s)) || null;
  }
  out.hvToLv = {
    minClearanceMm: Number.isFinite(minHVLV.d) ? Math.round(minHVLV.d * 1000) / 1000 : null,
    requiredMm: HV_CLEAR_MM,
    internalTargetMm: HV_TARGET_MM,
    pair: minHVLV.a && minHVLV.b ? { a: { id: minHVLV.a.id, net: minHVLV.a.net }, b: { id: minHVLV.b.id, net: minHVLV.b.net } } : null,
    separatedBySlot: separated ? separated.name : null,
    blocked: !!separated,
    violations: (minHVLV.d < HV_CLEAR_MM && !separated) ? 1 : 0,
    shortOfInternalTarget: minHVLV.d < HV_TARGET_MM ? Math.round((HV_TARGET_MM - minHVLV.d) * 1000) / 1000 : 0,
  };

  // 5. 同层异网走线最小间距（抓"贴线"）
  let minSame = { d: Infinity };
  for (let i = 0; i < tracks.length; i++) {
    for (let j = i + 1; j < tracks.length; j++) {
      const a = tracks[i], b = tracks[j];
      if (a.layer !== b.layer || a.net === b.net) continue;
      const d = segDist(a.p1, a.p2, b.p1, b.p2) - edge(a) - edge(b);
      if (d < minSame.d) minSame = { d, a: { id: a.id, net: a.net }, b: { id: b.id, net: b.net }, layer: a.layer };
    }
  }
  out.sameLayerMin = { minClearanceMm: Number.isFinite(minSame.d) ? Math.round(minSame.d * 1000) / 1000 : null, pair: minSame.a && minSame.b ? minSame : null };

  // 6. 飞线数（C4 口径）：未布通的连接
  let rat = { items: [], total: 0, hasMore: false };
  let cursor = undefined; let all = [];
  for (let page = 0; page < 30; page++) {
    rat = await eda.pcb_Document.getRatlines({ limit: 200, cursor }).catch((e) => ({ error: e.message }));
    if (rat && rat.error) { out.ratlineError = rat.error; break; }
    all = all.concat(rat.items || []);
    if (!rat.hasMore) break;
    cursor = rat.nextCursor;
  }
  out.ratline = { total: all.length, byNet: all.reduce((m, r) => (m[r.net] = (m[r.net] || 0) + 1, m), {}), sample: all.slice(0, 5).map((r) => ({ net: r.net, len: Math.round(r.length * 100) / 100 })) };

  // 7. DRC 复核（含 checkedAt，用来识别缓存）
  const drc = await eda.pcb_Drc.checkDetailed({ includeGroups: true }).catch((e) => 'ERR:' + e.message);
  if (typeof drc === 'string') out.drcError = drc;
  else {
    const vio = drc.violations || [];
    const curIds = new Set([...tracks.map((t) => t.id), ...viaList.map((v) => v.id)]);
    out.drc = {
      state: drc.state, totalCount: drc.totalCount, failedItems: drc.failedItems, checkedAt: drc.checkedAt,
      staleRefCount: vio.filter((v) => (v.obj1 && curIds.has(v.obj1)) || (v.obj2 && curIds.has(v.obj2))).length,
      groups: drc.groups,
      sample: vio.slice(0, 10).map((v) => ({ type: v.errorType, a: v.obj1Type, b: v.obj2Type, min: Math.round(v.minDistance * 1000) / 1000, need: Math.round(v.clearance * 1000) / 1000, layers: v.layerIds })),
    };
  }

  out.ok = out.isoSlot.crossingTracks === 0 && out.antennaKeepout.hits === 0 && out.hvToLv.violations === 0 && out.ratline.total === 0;
  out.verdict = out.ok ? 'PASS' : 'FAIL';
  return out;
}
return await main();
