// stage-4 / 40：激活 PCB 文档视图（录像/截图取景的前置步骤）
//
// 为什么要单独一步：EDA 的视口不跟随文件自动适配，录屏/截图时画布常停在板框外的空坐标区，
// 看起来像「板子是空的」。pcb_Document.zoomToBoardOutline()（doc api 里叫「缩放到板框」）
// 需要当前激活的 PCB 文档，所以先 openDocument(pcbUuid) + waitForDocumentReady 再调它。
//
// 注意：zoomToBoardOutline 返回 true 只代表「视口已激活、缩放请求被接受」，**比例不可信**：
//   实测 1520×950 窗口下 100mm 宽（3937mil）的板只框进左半（x 轴标尺到 2000mil 就到窗口边），
//   即按半幅宽度算比例，放大了约 2 倍。它也不随窗口尺寸变化重算。
//   所以真正的取景交给 scripts/board_cameo.ps1：先摆好窗口 → 点画布拿焦点 → 视图「适应全部」（快捷键 K）。
//   本脚本的产出只当「激活成功 / docReady」的判据用（board_cameo.ps1 返回值里的 zoomApi 字段）。
//
// 用法：
//   lceda-pro invoke --session <sid> --code-file skill\agent\40_board_zoom.js --args '{"pcbUuid":"<pcbUuid>"}'
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const P = A.pcbUuid || null;
if (!P) throw new Error('缺少参数 pcbUuid');

const out = { stage: 'board-zoom', pcbUuid: P, treeReady: false, docReady: false, zoomed: false };
out.treeReady = await eda.dmt_Project.waitForReady().catch(() => false);
const tabId = await eda.dmt_EditorControl.openDocument(P);
out.tabId = tabId;
out.docReady = await eda.dmt_EditorControl.waitForDocumentReady(tabId);
out.zoomed = await eda.pcb_Document.zoomToBoardOutline();
out.zoomApiNote = 'zoomToBoardOutline 的比例实测偏大（约 2 倍），仅确认视口激活；取景请用 scripts/board_cameo.ps1 的「适应全部」';
if (!out.zoomed) throw new Error('zoomToBoardOutline 返回 false（PCB 视口未激活）');
return out;
