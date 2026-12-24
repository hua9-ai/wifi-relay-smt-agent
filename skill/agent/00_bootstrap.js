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
const projectUuid = await eda.dmt_Project.createProject(
  PLAN.friendly, PLAN.code, undefined, undefined,
  '案例一：ESP8266 WiFi 远程灯控 SMT 板（AC220V 输入 / 继电器控灯 / PC817 隔离）',
  undefined, PLAN.format
);
if (!projectUuid) fail('CREATE_PROJECT_FAILED', PLAN);

await eda.dmt_Project.waitForReady();
const brief = await eda.dmt_Project.getProjectInfo(projectUuid);
if (!brief) fail('PROJECT_READBACK_FAILED', { projectUuid });

// createProject 不初始化任何文档，必须显式建原理图
const schematicUuid = await eda.dmt_Schematic.createSchematic();
if (!schematicUuid) fail('CREATE_SCHEMATIC_FAILED', { projectUuid });

await eda.dmt_Project.waitForReady();
const schInfo = await eda.dmt_Schematic.getSchematicInfo(schematicUuid);
log('parentBoardName', schInfo && schInfo.parentBoardName);   // undefined = 游离原理图，属正常

let paths = [];
try { paths = await eda.sys_FileSystem.getProjectsPaths(); } catch (e) { log('paths-warn', String(e)); }

const result = {
  stage: 'bootstrap', ok: true,
  projectUuid,
  projectFriendlyName: brief.friendlyName,
  fileFormat: PLAN.format,
  schematicUuid,
  schematicName: schInfo && schInfo.name,
  parentBoardName: schInfo && schInfo.parentBoardName,
  projectPaths: paths,
};
log('result', result);
return result;
