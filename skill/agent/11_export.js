// stage-4 / 11：制造文件导出（Gerber / 坐标 / BOM / PDF）
// CLI 会话不能用弹窗式 saveFile，改用 sys_FileSystem.saveFileToFileSystem 写绝对路径。
// open 方式启动的会话不受路径白名单限制；本接口不创建目录，所以目录由 PowerShell 侧先建好。
// 输出目录可由 --args 指定（多案例复用）：{ out_dir: 'D:\\...\\manufacture' }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const OUT = A.out_dir || 'D:\\wifi-relay-smt-agent\\outputs\\case01-wifi-relay-smt\\manufacture';
const saved = [];
const failed = [];

const save = async (blob, name) => {
  if (!blob) { failed.push({ name, why: 'EXPORT_RETURNED_UNDEFINED' }); return; }
  const ok = await eda.sys_FileSystem.saveFileToFileSystem(OUT + '\\' + name, blob).catch((e) => String(e));
  if (ok === true) saved.push(name); else failed.push({ name, why: String(ok) });
};

await save(await eda.pcb_ManufactureData.getGerberFile('gerber', false, 'mm'), 'gerber.zip');
await save(await eda.pcb_ManufactureData.getPickAndPlaceFile('pick-and-place', 'xlsx', 'mm'), 'pick-and-place.xlsx');
await save(await eda.pcb_ManufactureData.getBomFile('bom', 'xlsx'), 'bom.xlsx');
await save(await eda.pcb_ManufactureData.getNetlistFile('netlist', 'Protel2'), 'netlist.net');

if (failed.length) throw new Error('ASSERT_FAIL MANUFACTURE_EXPORT ' + JSON.stringify(failed));

return {
  stage: 'export', ok: true,
  outDir: OUT,
  savedFiles: saved,
  failedFiles: failed,
};
