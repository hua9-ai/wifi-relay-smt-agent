// 32_pcb_netlist.js — 把原理图导出的 Protel2 网表导入 PCB，给焊盘挂上网络
// 目的：PCB 侧 net 为空时飞线 / DRC 网络检查 / 自动布线全都无从谈起，这是"能布线"的前置
// 入参：__CLI__.args = { netlist_path: '绝对路径', netlist_text?, type?: 'Protel2'|'JLCEDA', dry?: bool }
// 说明：网表 ~28KB 塞不进命令行（Windows ~32KB 上限），故用 netlist_path 由脚本内部读文件
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const TYPE = A.type || 'Protel2';
let text = A.netlist_text || '';
if (!text && A.netlist_path) {
  const f = await eda.sys_FileSystem.readFileFromFileSystem(A.netlist_path);
  if (!f) throw new Error('NETLIST_FILE_NOT_READ ' + A.netlist_path);
  text = typeof f.text === 'function' ? await f.text() : String(f);
}
if (!text || !text.trim()) throw new Error('NETLIST_TEXT_EMPTY');

const pcbs = await eda.dmt_Pcb.getAllPcbsInfo();
if (!pcbs.length) throw new Error('NO_PCB');
const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) throw new Error('PCB_NOT_READY');
await eda.dmt_EditorControl.activateDocument(tabId);

// ---- 导入前基线 ----
const pads0 = await eda.pcb_PrimitivePad.getAll();
let withNet0 = 0;
for (const p of pads0) { const n = await p.getState_Net().catch(() => ''); if (n) withNet0++; }
const nets0 = await eda.pcb_Net.getAllNetsName().catch(() => []);
const before = { netCount: nets0.length, padCount: pads0.length, padsWithNet: withNet0 };

if (A.dry) return { stage: 'pcb-netlist', ok: true, dry: true, netlistLength: text.length, before };

// ---- 导入 ----
const accepted = await eda.pcb_Net.setNetlist(TYPE, text);

// ---- 回读（导入是异步链路，轮询到网络出现为止）----
let nets = [];
for (let i = 0; i < 30 && nets.length === 0; i++) {
  nets = await eda.pcb_Net.getAllNetsName().catch(() => []);
  if (!nets.length) await new Promise((r) => setTimeout(r, 300));
}
const pads1 = await eda.pcb_PrimitivePad.getAll();
let withNet = 0;
const byNet = {};
const padDetail = [];
for (const p of pads1) {
  const n = await p.getState_Net().catch(() => '');
  if (n) { withNet++; byNet[n] = (byNet[n] || 0) + 1; }
  if (padDetail.length < 12) padDetail.push({ id: await p.getState_PrimitiveId(), layer: p.getState_Layer(), num: p.getState_PadNumber(), net: n });
}

return {
  stage: 'pcb-netlist', ok: nets.length > 0 && withNet > 0,
  netlistLength: text.length, type: TYPE, setNetlistAccepted: accepted,
  before, after: { netCount: nets.length, padCount: pads1.length, padsWithNet: withNet },
  netNames: nets, padPerNet: byNet, padDetail,
  error: (nets.length > 0 && withNet > 0) ? null : 'NETLIST_NOT_APPLIED',
};
