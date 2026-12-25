// 33_pcb_assign_nets.js — 按网表把 PCB 焊盘挂上网络（PCB 侧网络赋值的落地实现）
// 为什么这么做：实测 pad.setState_Net('NET') 可写并回读一致，但 PCB_Net.setNetlist 与文件读取在本环境都不可用，
// 所以走"器件→焊盘（getAllPinsByPrimitiveId）+ 网表映射（designator-pin → net）逐焊盘赋值"的路线。
// 入参：__CLI__.args = { map: { U1: { "9": "GND_S", ... }, ... }, save?: bool, expect_pads?: number }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const MAP = A.map || {};
const DO_SAVE = A.save !== false;

const pcbs = await eda.dmt_Pcb.getAllPcbsInfo();
if (!pcbs.length) throw new Error('NO_PCB');
const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) throw new Error('PCB_NOT_READY');
await eda.dmt_EditorControl.activateDocument(tabId);

const comps = await eda.pcb_PrimitiveComponent.getAll();
const netOf = (p) => { try { const v = p.getState_Net(); return (v && v.net) ? v.net : (v || ''); } catch (e) { return ''; } };
const assigned = [];       // {designator, pad, net}
const missing = [];        // 网表里有、PCB 上找不到的 器件/焊盘
const unfilled = [];       // PCB 上有焊盘、网表没给网络的（悬空）
for (const c of comps) {
  const d = String(c.getState_Designator() || '').toUpperCase();
  const pins = await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(c.getState_PrimitiveId());
  const dmap = MAP[d] || {};
  for (const p of pins) {
    const num = String(p.getState_PadNumber());
    const net = dmap[num];
    if (!net) { unfilled.push({ designator: d, pad: num }); continue; }
    // 注意：pad.setState_Net() 只改内存态，save() 返回 true 也不落盘（实测重开工程后 net 全丢），
    // 必须走图元 modify 变更管线才会写进 .epcb2
    const pid = p.getState_PrimitiveId();
    await eda.pcb_PrimitivePad.modify(pid, { net });
    const again = await eda.pcb_PrimitivePad.get(pid);
    const rb = netOf(again);
    assigned.push({ designator: d, pad: num, net, readback: rb, match: rb === net });
  }
}
// 网表里有但 PCB 上没有的键
for (const d of Object.keys(MAP)) {
  const c = comps.find((x) => String(x.getState_Designator() || '').toUpperCase() === d);
  if (!c) { missing.push({ designator: d, reason: 'NO_COMPONENT' }); continue; }
  const pins = await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(c.getState_PrimitiveId());
  const nums = new Set(pins.map((p) => String(p.getState_PadNumber())));
  for (const num of Object.keys(MAP[d])) if (!nums.has(num)) missing.push({ designator: d, pad: num, reason: 'NO_PAD' });
}

let nets = [];
for (let i = 0; i < 20 && nets.length === 0; i++) {
  nets = await eda.pcb_Net.getAllNetsName().catch(() => []);
  if (!nets.length) await new Promise((r) => setTimeout(r, 300));
}

let saved = null;
if (DO_SAVE) {
  saved = await eda.pcb_Document.save();
  nets = await eda.pcb_Net.getAllNetsName().catch(() => []);
}

const mismatch = assigned.filter((a) => !a.match);
return {
  stage: 'pcb-assign-nets', ok: mismatch.length === 0 && missing.length === 0,
  componentCount: comps.length,
  assignedCount: assigned.length,
  netCountDistinctRequested: new Set(assigned.map((a) => a.net)).size,
  netCountOnPcb: nets.length,
  netNamesOnPcb: nets,
  readbackMismatch: mismatch.slice(0, 20),
  missingKeys: missing.slice(0, 30),
  unfilledPads: unfilled.slice(0, 40),
  unfilledCount: unfilled.length,
  saved,
};
