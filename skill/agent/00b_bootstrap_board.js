// 00b_bootstrap_board.js — 建工程 + 建「成对」的板（原理图/PCB 同属一个 Board），并把画布交给该板的原理图页
// 与 00_bootstrap.js 的区别：00 建的是“游离原理图”（parentBoardName 为空），PCB 又是另一个游离文档，
// 结果 pcb_Document.importChanges 恒 false（游离 PCB 无关联原理图）→ 只能靠 API 手工落件与写网，
// DRC 永远挂着一条 “Import Changes / Netlist Error”。本脚本用 dmt_Board.createBoard() 生成成对文档规避该问题。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const log = (k, v) => console.log('[bootstrapB] ' + k + ': ' + (typeof v === 'string' ? v : JSON.stringify(v)));
const fail = (code, detail) => { throw new Error('ASSERT_FAIL ' + code + ' ' + JSON.stringify(detail || {})); };

const friendly = A.friendly_name || 'WiFi远程控制灯开关设置_SMT版';
const code = A.project_name || 'wifi-relay-smt-case01';
const format = A.file_format || 'eprj3';
const DESC = '案例一：ESP8266 WiFi 远程灯控 SMT 板（AC220V 输入 / 继电器控灯 / PC817 隔离）';
const stamp = (() => {
  const d = new Date(); const p = (n) => String(n).padStart(2, '0');
  return '' + d.getFullYear() + p(d.getMonth() + 1) + p(d.getDate()) + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
})();

let projectUuid = await eda.dmt_Project.createProject(friendly, code, undefined, undefined, DESC, undefined, format).catch(() => undefined);
if (!projectUuid) {
  projectUuid = await eda.dmt_Project.createProject(friendly + ' ' + stamp, code + '-' + stamp, undefined, undefined, DESC, undefined, format).catch(() => undefined);
}
if (!projectUuid) fail('CREATE_PROJECT_FAILED', { friendly, code });

let opened = false;
for (let i = 0; i < 12 && !opened; i++) {
  await eda.dmt_Project.waitForReady().catch(() => false);
  opened = await eda.dmt_Project.openProject(projectUuid).catch(() => false);
  if (!opened) await new Promise((r) => setTimeout(r, 500));
}
if (!opened) fail('OPEN_PROJECT_FAILED', { projectUuid });
if (!(await eda.dmt_Project.waitForReady())) fail('PROJECT_NOT_READY', { projectUuid });

// 只建一对（若工程里已有一对可用文档则复用，避免出现第二对造成歧义）
let board = null;
const boards = (await eda.dmt_Board.getAllBoardsInfo().catch(() => [])) || [];
for (const b of boards) { if (b && b.schematic && b.pcb && b.schematic.uuid && b.pcb.uuid) { board = b; break; } }
if (!board) {
  const boardName = await eda.dmt_Board.createBoard();
  if (!boardName) fail('CREATE_BOARD_FAILED', { projectUuid });
  await eda.dmt_Project.waitForReady();
  await new Promise((r) => setTimeout(r, 800));
  board = await eda.dmt_Board.getBoardInfo(boardName);
}
if (!board || !board.schematic || !board.pcb) fail('BOARD_NO_PAIR', { projectUuid });

const schUuid = board.schematic.uuid;
const pcbUuid = board.pcb.uuid;

// 画布 API 的前置条件：打开并激活该板原理图的首页
const pages = (await eda.dmt_Schematic.getAllSchematicPagesInfo().catch(() => [])) || [];
const pageUuid = pages.length ? pages[0].uuid : undefined;
if (!pageUuid) fail('SCHEMATIC_PAGE_MISSING', { schUuid });
const tabId = await eda.dmt_EditorControl.openDocument(pageUuid);
const docReady = tabId ? await eda.dmt_EditorControl.waitForDocumentReady(tabId, 20000) : false;
if (!tabId || !docReady) fail('OPEN_DOCUMENT_FAILED', { pageUuid, docReady });

let paths = [];
try { paths = await eda.sys_FileSystem.getProjectsPaths(); } catch (e) { log('paths-warn', String(e)); }

const result = {
  stage: 'bootstrap-board', ok: true,
  projectUuid, boardName: board.name, schUuid, pcbUuid,
  projectNameUsed: code, friendlyNameUsed: friendly,
  fileFormat: format,
  pageUuid, pageName: pages[0] && pages[0].name, docReady,
  schematicCount: ((await eda.dmt_Schematic.getAllSchematicsInfo().catch(() => [])) || []).length,
  projectPaths: paths,
};
log('result', result);
return result;
