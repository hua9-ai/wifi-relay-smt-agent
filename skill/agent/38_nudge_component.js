// 38_nudge_component.js — 按 designator 平移器件（修焊盘间距违规用）
// 背景：挂网后 DRC 才能查"不同网络焊盘间距"，暴露出 R1(RELAY_CTRL) 与 U3 pad3/pad4 仅 0.346mm（要求 0.598mm），
// 这是排版阶段留下的间距不足，与布线无关。用 modify 走变更管线挪开，再复跑 DRC。
// 入参：__CLI__.args = { designator: 'R1', dxMm: 0.6, dyMm: 0, dry?: bool }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MM = 39.3700787;

async function main() {
  const out = { stage: 'nudge-component', ok: false };
  if (!A.designator) { out.error = 'NO_DESIGNATOR'; return out; }
  let pcbs = [];
  for (let i = 0; i < 20 && pcbs.length === 0; i++) {
    pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
    if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
  }
  if (!pcbs.length) { out.error = 'NO_PCB'; return out; }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) { out.error = 'PCB_NOT_READY'; return out; }
  await eda.dmt_EditorControl.activateDocument(tabId);

  const comps = await eda.pcb_PrimitiveComponent.getAll();
  const c = comps.find((x) => String(x.getState_Designator()) === A.designator);
  if (!c) { out.error = 'COMPONENT_NOT_FOUND'; return out; }
  const before = { x: c.getState_X(), y: c.getState_Y(), id: c.getState_PrimitiveId() };
  const dx = (A.dxMm || 0) * MM, dy = (A.dyMm || 0) * MM;
  out.before = { x: Math.round(before.x / MM * 100) / 100, y: Math.round(before.y / MM * 100) / 100 };
  if (A.dry) { out.ok = true; out.dry = true; return out; }
  await eda.pcb_PrimitiveComponent.modify(before.id, { x: before.x + dx, y: before.y + dy });
  const after = await eda.pcb_PrimitiveComponent.get(before.id);
  out.after = { x: Math.round(after.getState_X() / MM * 100) / 100, y: Math.round(after.getState_Y() / MM * 100) / 100 };

  // 挪动后焊盘网络是否还在（modify 会重建焊盘，可能丢 net）
  const pins = await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(before.id);
  out.pads = pins.map((p) => {
    let n = ''; try { const v = p.getState_Net(); n = (v && v.net) ? v.net : (typeof v === 'string' ? v : ''); } catch (e) {}
    return { pad: p.getState_PadNumber(), net: n };
  });
  out.saved = await eda.pcb_Document.save();
  out.ok = true;
  return out;
}
return await main();
