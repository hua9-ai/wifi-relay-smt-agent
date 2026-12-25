// 37_add_relay_slot.js — 在继电器 K1 线圈侧/触点侧之间加一条铣槽（安规爬电距离）
// 依据（实测焊盘网络）：K1 pad1=V5_ISO / pad2=COIL_L（线圈，y≈52mm）；pad5=NC_SPARE(24.9,57.99) / pad4=LAMP_SW / pad3=LAMP_L（触点，y≈58~64mm）
// 现状：COMPLETION 档自动布线后 LAMP_L↔COIL_L 铜间距仅 1.84mm（要求 ≥3mm），只能靠"铣槽切断表面路径"补救。
// 槽位：x 23.0~41.0mm，y 54.2~56.6mm（宽 2.4mm），落在继电器本体下方，不压任何焊盘。
// 入参：__CLI__.args = { slot?: {x0,y0,x1,y1}, dry?: bool, keep?: bool }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MM = 39.3700787;
const SLOT = A.slot || { x0: 23.0, y0: 54.2, x1: 41.0, y1: 56.6 };

async function main() {
  const out = { stage: 'add-relay-slot', ok: false, slot: SLOT };
  let pcbs = [];
  for (let i = 0; i < 20 && pcbs.length === 0; i++) {
    pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
    if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
  }
  if (!pcbs.length) { out.error = 'NO_PCB'; return out; }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) { out.error = 'PCB_NOT_READY'; return out; }
  await eda.dmt_EditorControl.activateDocument(tabId);

  // 幂等：已有同尺寸槽就不重复加（按板框层 polyline 的矩形坐标比对）
  const polys = await eda.pcb_PrimitivePolyline.getAll();
  const want = [SLOT.x0, SLOT.y0, SLOT.x1, SLOT.y1].map((v) => Math.round(v * MM));
  const existing = polys.map((p) => {
    const poly = (p.getState_Polygon() || {}).polygon || p.getState_Polygon();
    const nums = Array.isArray(poly) ? poly.filter((v) => typeof v === 'number').slice(0, 4) : [];
    return { id: p.getState_PrimitiveId(), layer: p.getState_Layer(), nums };
  });
  out.polylines = existing;
  const hit = existing.find((e) => e.nums.length >= 4 &&
    Math.abs(e.nums[0] - want[0]) < 8 && Math.abs(e.nums[1] - want[1]) < 8 &&
    Math.abs(e.nums[2] - want[2]) < 8 && Math.abs(e.nums[3] - want[3]) < 8);
  if (A.keep === false) { out.skipped = 'keep=false'; out.ok = true; return out; }
  if (hit) { out.ok = true; out.reused = hit.id; return out; }
  if (A.dry) { out.ok = true; out.dry = true; out.wantMil = want; return out; }

  // 用 5 点闭合矩形构造（与既有隔离槽同构：layer 11 板框层）
  const x0 = Math.round(SLOT.x0 * MM), y0 = Math.round(SLOT.y0 * MM);
  const x1 = Math.round(SLOT.x1 * MM), y1 = Math.round(SLOT.y1 * MM);
  const polygon = eda.pcb_MathPolygon.createPolygon([x0, y0, 'L', x0, y1, x1, y1, x1, y0, x0, y0]);
  const res = await eda.pcb_PrimitivePolyline.create('', 11, polygon, 6, false).catch((e) => 'ERR:' + e.message);
  if (typeof res === 'string') { out.error = res; return out; }
  out.created = { id: res.getState_PrimitiveId(), layer: res.getState_Layer(), boxMil: [x0, y0, x1, y1] };
  out.polylineCount = (await eda.pcb_PrimitivePolyline.getAll()).length;
  out.saved = await eda.pcb_Document.save();
  out.ok = true;
  return out;
}
return await main();
