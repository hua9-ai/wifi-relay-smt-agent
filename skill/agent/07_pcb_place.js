// stage-3 / 07：在 PCB 上直接摆放 30 颗封装（按强弱电分区坐标表）
// 为什么不用 pcb_Document.importChanges：本机实测它恒返回 false / 或返回 true 但 0 器件
// （工程里有空原理图时挂错图；仅有一张图时又直接 false），不可靠。
// 改用 PCB_PrimitiveComponent.create 直接按料号取封装落位，位号自己落，坐标自己定。
// PCB 坐标单位 = mil（1mm = 39.3701mil），旋转绕器件原点逆时针为正。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB = '0819f05c4eef4c71ace90d822a990e87';
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);

// 版图分区（mm）：AC 强电区 x≤42，隔离带 42~50（不铺铜、不放件），弱电区 x≥52
// 板框 100×70；ESP 天线区 x≥94 为 keepout
const LAYOUT = [
  // 强电区
  { d: 'J3',  code: 'C430594',     x: 8,  y: 8,  rot: 0 },   // AC 输入端子
  { d: 'F1',  code: 'C19712546',   x: 18, y: 8,  rot: 0 },   // 保险丝
  { d: 'RV1', code: 'C49072860',   x: 28, y: 8,  rot: 0 },   // 压敏
  { d: 'U5',  code: 'C55020127',   x: 21, y: 32, rot: 0 },   // AC-DC 隔离电源（39×25mm）
  { d: 'K1',  code: 'C35449',      x: 32, y: 58, rot: 0 },   // 继电器
  { d: 'J2',  code: 'C430594',     x: 8,  y: 58, rot: 0 },   // 灯输出端子
  // 弱电区：电源与去耦
  { d: 'U4',  code: 'C6186',       x: 59.5, y: 8,  rot: 0 },
  { d: 'C2',  code: 'C48543691',   x: 67, y: 8,  rot: 0 },
  { d: 'C3',  code: 'C19704',      x: 72, y: 8,  rot: 0 },
  { d: 'C5',  code: 'C396737',     x: 77, y: 8,  rot: 0 },
  { d: 'C6',  code: 'C2918557',    x: 82, y: 8,  rot: 0 },
  { d: 'C1',  code: 'C342974',     x: 60, y: 15, rot: 0 },
  { d: 'C4',  code: 'C2918557',    x: 66, y: 15, rot: 0 },
  // 弱电区：USB 与串口
  { d: 'J1',  code: 'C9900216560', x: 58.5, y: 44, rot: 0 },   // Type-C
  { d: 'R8',  code: 'C5123587',    x: 63, y: 40, rot: 0 },
  { d: 'R9',  code: 'C269696',     x: 66, y: 40, rot: 0 },
  { d: 'U2',  code: 'C84681',      x: 69, y: 22, rot: 0 },   // CH340C
  { d: 'R4',  code: 'C2073738',    x: 56, y: 22, rot: 0 },
  { d: 'R5',  code: 'C5879572',    x: 60, y: 22, rot: 0 },
  // 弱电区：主控
  { d: 'U1',  code: 'C82891',      x: 82, y: 30, rot: 0 },   // ESP-12F（天线朝右，keepout x≥94）
  // 弱电区：光耦驱动
  { d: 'U3',  code: 'C3025164',    x: 58.5, y: 30, rot: 0 },
  { d: 'R1',  code: 'C705897',     x: 65, y: 30, rot: 0 },
  { d: 'R2',  code: 'C705897',     x: 56, y: 36, rot: 0 },
  { d: 'R3',  code: 'C5879572',    x: 60, y: 36, rot: 0 },
  { d: 'Q1',  code: 'C2150',       x: 66, y: 44, rot: 0 },
  { d: 'D1',  code: 'C3014005',    x: 56, y: 50, rot: 0 },
  { d: 'R6',  code: 'C705897',     x: 66, y: 50, rot: 0 },
  { d: 'LED1', code: 'C9900020303', x: 70, y: 50, rot: 0 },
  { d: 'R7',  code: 'C705897',     x: 74, y: 50, rot: 0 },
  { d: 'LED2', code: 'C9900003727', x: 78, y: 50, rot: 0 },
];

// 关掉实时 DRC 的干扰，先纯摆件（该接口是同步的，返回值不是 Promise）
try { eda.pcb_Drc.stopRealTimeDrc(); } catch (e) { /* 忽略：有的版本需要先 start 才允许 stop */ }

const placed = [];
const failed = [];
for (const p of LAYOUT) {
  let dev = null, via = '';
  try {
    const r = await eda.lib_Device.getByLcscIds(p.code, LIB, true);
    dev = Array.isArray(r) ? r[0] : r;
    via = 'getByLcscIds';
  } catch (e) { failed.push({ d: p.d, code: p.code, err: 'resolve:' + String(e && e.message || e) }); continue; }
  if (!dev) { failed.push({ d: p.d, code: p.code, err: 'not found' }); continue; }
  try {
    // 顶层（1 = Top Layer 按 EPCB_LayersOfComponent 常规取值）
    const comp = await eda.pcb_PrimitiveComponent.create(dev, 1, mm(p.x), mm(p.y), p.rot || 0, false);
    if (!comp) { failed.push({ d: p.d, code: p.code, err: 'create undefined' }); continue; }
    if (comp.setState_Designator) { comp.setState_Designator(p.d); if (comp.done) await comp.done(); }
    placed.push({ d: p.d, code: p.code, x: mm(p.x), y: mm(p.y), designator: comp.getState_Designator ? comp.getState_Designator() : null, pid: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : null });
  } catch (e) { failed.push({ d: p.d, code: p.code, err: String(e && e.message || e) }); }
}
if (failed.length) throw new Error('ASSERT_FAIL PCB_PLACE ' + JSON.stringify(failed));
if (placed.length !== LAYOUT.length) throw new Error('ASSERT_FAIL PCB_PLACE_COUNT expected=' + LAYOUT.length + ' actual=' + placed.length);

const badDes = placed.filter((x) => x.designator !== x.d);
if (badDes.length) throw new Error('ASSERT_FAIL PCB_DESIGNATOR ' + JSON.stringify(badDes.map((x) => ({ d: x.d, got: x.designator }))));

const ids = await eda.pcb_PrimitiveComponent.getAllPrimitiveId();
return {
  stage: 'pcb-place', ok: true,
  placedCount: placed.length,
  boardOutlineMm: { w: 100, h: 70 },
  zones: { acMaxX: 42, keepoutMinX: 42, keepoutMaxX: 50, dcMinX: 52, antennaKeepoutX: 94 },
  placed, componentIdsOnBoard: (ids || []).length,
};
