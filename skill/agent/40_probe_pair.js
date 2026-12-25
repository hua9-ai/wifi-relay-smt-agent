// 40_probe_pair.js — 定位 sameLayerMin=0.106mm 的真实几何（BOOT_NET ↔ EN_NET）
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MM = 39.3700787;
async function main() {
  const out = { pairs: [] };
  let pcbs = [];
  for (let i = 0; i < 20 && !pcbs.length; i++) {
    pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
    if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
  }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  await eda.dmt_EditorControl.waitForDocumentReady(tabId);
  await eda.dmt_EditorControl.activateDocument(tabId);
  const lines = await eda.pcb_PrimitiveLine.getAll();
  const targets = A.ids || ['b2e2fe00a7d14c39', 'c272b08bf8ead331'];
  for (const id of targets) {
    const l = lines.find((x) => x.getState_PrimitiveId() === id);
    if (!l) { out.pairs.push({ id, missing: true }); continue; }
    out.pairs.push({
      id,
      net: l.getState_Net && l.getState_Net(),
      layer: l.getState_Layer(),
      start: [l.getState_StartX() / MM, l.getState_StartY() / MM],
      end: [l.getState_EndX() / MM, l.getState_EndY() / MM],
      widthMm: l.getState_LineWidth() / MM,
    });
  }
  // 顺带列出同一区域（x 40~60, y 0~20）所有线，看看是否同一网络堆叠
  out.nearby = lines.filter((l) => {
    const x = l.getState_StartX() / MM, y = l.getState_StartY() / MM;
    return x > 40 && x < 60 && y > 0 && y < 22;
  }).map((l) => ({
    id: l.getState_PrimitiveId(), net: l.getState_Net(), layer: l.getState_Layer(),
    s: [l.getState_StartX() / MM, l.getState_StartY() / MM], e: [l.getState_EndX() / MM, l.getState_EndY() / MM],
    w: l.getState_LineWidth() / MM,
  }));
  // 规则现值
  out.rules = await eda.pcb_Document.getDesignRule && await eda.pcb_Document.getDesignRule().catch((e) => 'ERR:' + e.message);
  return out;
}
return await main();
