// stage-3 / 06：准备 PCB 文档并激活（只建板，不做导入）
// 本机实测 pcb_Document.importChanges 不可靠：工程里多一张空原理图时返回 true 但 0 器件；
// 只剩一张原理图时又直接返回 false（两种都复现过）。所以器件不在这一步导入，
// 由 07_pcb_place.js 用 PCB_PrimitiveComponent.create 按料号直接落 30 颗封装。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};

const pcbs = await eda.dmt_Pcb.getAllPcbsInfo();
let pcb = (pcbs || []).find((p) => p && p.uuid);
if (!pcb) {
  const pcbUuid = await eda.dmt_Pcb.createPcb();
  if (!pcbUuid) throw new Error('ASSERT_FAIL CREATE_PCB');
  await eda.dmt_Project.waitForReady();
  await new Promise((r) => setTimeout(r, 800));
  pcb = await eda.dmt_Pcb.getPcbInfo(pcbUuid);
}
if (!pcb || !pcb.uuid) throw new Error('ASSERT_FAIL NO_PCB');

const tabId = await eda.dmt_EditorControl.openDocument(pcb.uuid);
if (!tabId) throw new Error('ASSERT_FAIL OPEN_PCB');
await eda.dmt_EditorControl.waitForDocumentReady(tabId, 30000);
const activated = await eda.dmt_EditorControl.activateDocument(tabId).catch(() => false);
if (!activated) throw new Error('ASSERT_FAIL ACTIVATE_PCB');

const ids = await eda.pcb_PrimitiveComponent.getAllPrimitiveId();
return {
  stage: 'pcb-init', ok: true,
  pcbUuid: pcb.uuid, pcbName: pcb.name, parentBoardName: pcb.parentBoardName || null,
  activated, componentCountAtStart: (ids || []).length,
};
