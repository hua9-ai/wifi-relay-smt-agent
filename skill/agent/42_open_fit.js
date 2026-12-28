// 42_open_fit.js — 打开指定文档并把视图缩放到全部图元（等价于 视图「适应全部」），
// 与 41_open_doc.js 的差别：不依赖窗口焦点与 K 快捷键，视图动作走 API，结果可判。
//
// 入参：{"uuid":"<pageUuid|pcbUuid>","fit":true}
// 出参：{stage, uuid, tabId, docReady, fit}
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const out = { stage: 'open+fit', uuid: A.uuid, tabId: null, docReady: null, fit: false };
const U = A.uuid;
if (!U) throw new Error('缺少参数 uuid');

await eda.dmt_Project.waitForReady();
const tabId = await eda.dmt_EditorControl.openDocument(String(U));
out.tabId = tabId || null;
if (tabId) {
  await eda.dmt_EditorControl.waitForDocumentReady(tabId);
  out.docReady = await eda.dmt_EditorControl.getDocumentReadyState(tabId);
  if (A.fit !== false) {
    await eda.dmt_EditorControl.zoomToAllPrimitives(tabId);
    out.fit = true;
  }
}
return out;
