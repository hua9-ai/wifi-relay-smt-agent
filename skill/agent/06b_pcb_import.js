// 06b_pcb_import.js — 用 importChanges(force) 把「板内成对原理图」的网表导入 PCB
// 前提：00b_bootstrap_board.js 已建出成对的原理图/PCB（同一 Board），原理图已放好 30 颗符号
// 与旧路线的区别：器件与网络都由 EDA 自己从原理图导入，PCB 侧不存在“Import Changes 未同步”的结构性差异
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const EXPECT = { comps: A.expect_components ?? 30, pads: A.expect_pads ?? 118, nets: A.expect_nets ?? 27 };

async function boardPair() {
  const boards = ((await eda.dmt_Board.getAllBoardsInfo().catch(() => [])) || []);
  for (const b of boards) {
    if (b && b.schematic && b.pcb && b.schematic.uuid && b.pcb.uuid) return b;
  }
  return null;
}
async function stats() {
  const comps = ((await eda.pcb_PrimitiveComponent.getAllPrimitiveId().catch(() => [])) || []);
  const pads = ((await eda.pcb_PrimitivePad.getAll().catch(() => [])) || []);
  let withNet = 0;
  for (const p of pads) { let n = ''; try { n = await p.getState_Net(); } catch (e) {} if (n) withNet++; }
  const nets = ((await eda.pcb_Net.getAllNetsName().catch(() => [])) || []);
  return { comps: comps.length, pads: pads.length, padsWithNet: withNet, nets: nets.length };
}

const board = await boardPair();
if (!board) throw new Error('ASSERT_FAIL NO_BOARD_PAIR');
const schUuid = board.schematic.uuid;
const pcbUuid = board.pcb.uuid;

let tabId = null;
for (let i = 0; i < 20 && !tabId; i++) {
  tabId = await eda.dmt_EditorControl.openDocument(pcbUuid).catch(() => null);
  if (!tabId) await new Promise((r) => setTimeout(r, 500));
}
if (!tabId) throw new Error('ASSERT_FAIL OPEN_PCB');
await eda.dmt_EditorControl.waitForDocumentReady(tabId, 30000);
const activated = await eda.dmt_EditorControl.activateDocument(tabId).catch(() => false);
if (!activated) throw new Error('ASSERT_FAIL ACTIVATE_PCB');

const before = await stats();
const imported = await eda.pcb_Document.importChanges(schUuid, true).catch((e) => 'ERR:' + String(e && e.message || e));
if (imported !== true) throw new Error('ASSERT_FAIL IMPORT_CHANGES ' + imported);

let after = await stats();
for (let i = 0; i < 30 && after.comps === 0; i++) {
  await new Promise((r) => setTimeout(r, 500));
  after = await stats();
}

const checks = [];
const add = (k, want, got) => checks.push({ metric: k, expected: want, actual: got, pass: got === want });
add('pcbComponents', EXPECT.comps, after.comps);
add('pcbPadsWithNet', 88, after.padsWithNet);
add('pcbNets', EXPECT.nets, after.nets);
const failed = checks.filter((c) => !c.pass);
if (failed.length) throw new Error('ASSERT_FAIL PCB_IMPORT ' + JSON.stringify({ before, after, failed }));

return {
  stage: 'pcb-import', ok: true,
  boardName: board.name, schUuid, pcbUuid,
  imported, before, after,
  checks,
};
