// stage-1 / 00：工程骨架（建工程 + 建原理图 + 回读落地路径）
// 调用：lceda-pro invoke --session <sid> --code-file skill\agent\00_bootstrap.js --args '{...}'
// 说明：本文件是 async 函数体，不是模块；返回值经 CLI 信封的 value 字段回传。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const log = (k, v) => console.log('[bootstrap] ' + k + ': ' + (typeof v === 'string' ? v : JSON.stringify(v)));
const fail = (code, detail) => { throw new Error('ASSERT_FAIL ' + code + ' ' + JSON.stringify(detail || {})); };

const PLAN = {
  friendly: A.friendly_name || 'WiFi远程控制灯开关设置_SMT版',
  code:     A.project_name  || 'wifi-relay-smt-case01',
  format:   A.file_format   || 'eprj3',
};

// createProject(friendlyName, projectName, teamUuid, folderUuid, description, collaborationMode, fileFormat)
// 实测：friendlyName 与 projectName 都必须唯一；重名时接口不报错、静默返回 undefined（不是抛出）
// 因此做两段重试：先用基线名，失败则两个名字同时加时间戳后缀
const DESC = '案例一：ESP8266 WiFi 远程灯控 SMT 板（AC220V 输入 / 继电器控灯 / PC817 隔离）';
const stamp = (() => {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return '' + d.getFullYear() + p(d.getMonth() + 1) + p(d.getDate()) + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
})();

const tryCreate = async (friendly, name) => {
  try {
    return await eda.dmt_Project.createProject(friendly, name, undefined, undefined, DESC, undefined, PLAN.format);
  } catch (e) {
    console.log('[bootstrap] createProject throw (' + friendly + ' / ' + name + '): ' + String(e));
    return undefined;
  }
};

let friendlyUsed = PLAN.friendly;
let projectNameUsed = PLAN.code;
let projectUuid = await tryCreate(friendlyUsed, projectNameUsed);
if (!projectUuid) {
  friendlyUsed = PLAN.friendly + ' ' + stamp;
  projectNameUsed = PLAN.code + '-' + stamp;
  projectUuid = await tryCreate(friendlyUsed, projectNameUsed);
}
if (!projectUuid) fail('CREATE_PROJECT_FAILED', { baseFriendly: PLAN.friendly, baseName: PLAN.code, triedFriendly: friendlyUsed, triedName: projectNameUsed });

// 新建工程不会自动成为“当前工程”；不 openProject 的话，dmt_Schematic 等“当前工程内”接口会静默返回 undefined
// 实测：createProject 返回 UUID 时，工程树可能尚未登记该工程，openProject 会短暂返回 false → 轮询重试
let opened = false;
for (let i = 0; i < 12 && !opened; i++) {
  await eda.dmt_Project.waitForReady().catch(() => false);
  opened = await eda.dmt_Project.openProject(projectUuid);
  if (!opened) await new Promise((r) => setTimeout(r, 500));
}
if (!opened) fail('OPEN_PROJECT_FAILED', { projectUuid, tries: 12 });
if (!(await eda.dmt_Project.waitForReady())) fail('PROJECT_NOT_READY', { projectUuid });
const brief = await eda.dmt_Project.getProjectInfo(projectUuid);
if (!brief) fail('PROJECT_READBACK_FAILED', { projectUuid });

// createProject 不初始化任何文档，必须显式建原理图
const schematicUuid = await eda.dmt_Schematic.createSchematic();
if (!schematicUuid) fail('CREATE_SCHEMATIC_FAILED', { projectUuid });

if (!(await eda.dmt_Project.waitForReady())) fail('PROJECT_NOT_READY_AFTER_SCHEMATIC', { projectUuid });
const schInfo = await eda.dmt_Schematic.getSchematicInfo(schematicUuid);
log('parentBoardName', schInfo && schInfo.parentBoardName);   // undefined = 游离原理图，属正常

// 画布 API 的前置条件：打开图页并等待就绪
const pages = await eda.dmt_Schematic.getAllSchematicPagesInfo();
const pageUuid = pages && pages.length ? pages[0].uuid : undefined;
if (!pageUuid) fail('SCHEMATIC_PAGE_MISSING', { schematicUuid });
const tabId = await eda.dmt_EditorControl.openDocument(pageUuid);
const docReady = tabId ? await eda.dmt_EditorControl.waitForDocumentReady(tabId, 20000) : false;
if (!tabId || !docReady) fail('OPEN_DOCUMENT_FAILED', { pageUuid, tabId, docReady });

let paths = [];
try { paths = await eda.sys_FileSystem.getProjectsPaths(); } catch (e) { log('paths-warn', String(e)); }

const result = {
  stage: 'bootstrap', ok: true,
  projectUuid,
  projectNameUsed,
  friendlyNameUsed: friendlyUsed,
  projectFriendlyName: brief.friendlyName,
  fileFormat: PLAN.format,
  schematicUuid,
  schematicName: schInfo && schInfo.name,
  parentBoardName: schInfo && schInfo.parentBoardName,
  pageUuid, pageName: pages[0] && pages[0].name, tabId, docReady,
  projectPaths: paths,
};
log('result', result);
return result;
