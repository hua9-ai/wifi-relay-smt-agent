// 44_zoom_region.js — 打开文档 + 按坐标区域缩放 + 回传画布截图为 base64（用于校准取景）
// 入参：{"uuid":"...","left":n,"right":n,"top":n,"bottom":n,"shot":true}
// 原理图坐标单位 0.01inch，PCB 单位 mil。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const out = { stage: 'zoom-region', uuid: A.uuid, tabId: null, region: null, shotBytes: 0 };
if (!A.uuid) throw new Error('缺少参数 uuid');

await eda.dmt_Project.waitForReady();
const tabId = await eda.dmt_EditorControl.openDocument(String(A.uuid));
if (!tabId) throw new Error('openDocument 返回空 tabId');
await eda.dmt_EditorControl.waitForDocumentReady(tabId);

if (typeof A.left === 'number') {
  await eda.dmt_EditorControl.zoomToRegion(A.left, A.right, A.top, A.bottom, tabId);
  out.region = { left: A.left, right: A.right, top: A.top, bottom: A.bottom };
}
out.tabId = tabId;

if (A.shot) {
  const blob = await eda.dmt_EditorControl.getCurrentRenderedAreaImage(tabId);
  if (blob && blob.size > 0) {
    const buf = await blob.arrayBuffer();
    const bytes = new Uint8Array(buf);
    let bin = '';
    const CH = 0x8000;
    for (let i = 0; i < bytes.length; i += CH) {
      bin += String.fromCharCode.apply(null, bytes.subarray(i, i + CH));
    }
    out.shotBytes = bytes.length;
    out.shotMime = blob.type;
    out.shotBase64 = btoa(bin);
  }
}
return out;
