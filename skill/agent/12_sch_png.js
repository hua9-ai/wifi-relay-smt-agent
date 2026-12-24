// stage-4 / 12：导出原理图 PNG，作为「器件全部落在图框内、不压标题栏」的可视证据
// 注意：工程可能不止一张图页，多图页会返回 ZIP 而不是 PNG（本工程实测两张页 → 落 zip 后由 PowerShell 侧甄别）
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const OUT = A.out_dir || 'D:\\wifi-relay-smt-agent\\outputs\\case01-wifi-relay-smt\\manufacture';
const pages = await eda.dmt_Schematic.getAllSchematicPagesInfo();
const page = (pages || [])[0];
if (!page) throw new Error('ASSERT_FAIL NO_PAGE_FOR_PNG');
const t = await eda.dmt_EditorControl.openDocument(page.uuid).catch(() => null);
if (!t) throw new Error('ASSERT_FAIL PNG_OPEN_PAGE');
await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
await eda.dmt_EditorControl.activateDocument(t).catch(() => false);

const file = await eda.sch_ManufactureData.getPngFile('schematic', { width: 2000 });
if (!file) throw new Error('ASSERT_FAIL PNG_EXPORT_EMPTY');
// 实测：多图页也只返回单张 PNG（文件头 89 50 4E 47），故统一按 .png 落盘；
// 若将来真返回 ZIP（文件头 PK），run.ps1 会按文件头改名为 .zip。
const name = 'schematic.png';
const ok = await eda.sys_FileSystem.saveFileToFileSystem(OUT + '\\' + name, file).catch((e) => String(e));
if (ok !== true) throw new Error('ASSERT_FAIL PNG_SAVE ' + String(ok));

return { stage: 'sch-png', ok: true, saved: name, pageCount: pages.length, pageUuid: page.uuid };
