// stage-1 / 01：按立创料号放置 13 颗主器件
// 坐标单位 10mil，首版只做占位与网表依据，精修布局在第 2 版。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};

const PARTS = [
  { d: 'U1',  code: 'C82891',    ref: 'ESP-12F' },
  { d: 'U2',  code: 'C84681',    ref: 'CH340C' },
  { d: 'U3',  code: 'C3025164',  ref: 'PC817C' },
  { d: 'U4',  code: 'C6186',     ref: 'AMS1117-3.3' },
  { d: 'U5',  code: 'C55020127', ref: 'HAW6-220S05B2' },
  { d: 'K1',  code: 'C35449',    ref: 'SRD-05VDC-SL-C' },
  { d: 'Q1',  code: 'C2150',     ref: 'SS8050' },
  { d: 'J1',  code: 'C9900216560', ref: 'Type-C-16P', q: 'TYPE-C-16P' },   // USB-C-SMD_GT-USB-7010E 卧贴 16P，本地库命中实测
  { d: 'J2',  code: 'C430594',   ref: 'DB129V-5.08-2P' },
  { d: 'J3',  code: 'C430594',   ref: 'DB129V-5.08-2P' },
  { d: 'D1',  code: 'C3014005',  ref: 'SS14' },
  { d: 'F1',  code: 'C19712546', ref: 'SCT6125 T1A/250V' },
  { d: 'RV1', code: 'C49072860', ref: '07D471K' },
];

const placed = [], missing = [];
let col = 0, row = 0;

for (const p of PARTS) {
  const x = 400 + col * 160, y = 400 + row * 220;
  col++; if (col >= 5) { col = 0; row++; }

  let hit = null;
  try {
    let list = await eda.lib_Device.search(p.code);
    if ((!list || !list.length) && p.q) list = await eda.lib_Device.search(p.q);   // 料号检索不到时按器件名兜底
    hit = (list && list.length) ? list[0] : null;
  } catch (e) { console.log('[place] search-fail ' + p.code + ': ' + String(e)); }
  if (!hit) { missing.push(p); continue; }

  // create(component, x, y, subPartName, rotation, mirror, addIntoBom, addIntoPcb)
  const comp = await eda.sch_PrimitiveComponent.create(hit, x, y, undefined, 0, false, true, true);
  if (!comp) { missing.push(p); continue; }

  placed.push({
    d: p.d, code: p.code, ref: p.ref, x, y,
    primitiveId: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : undefined,
    designator: comp.getState_Designator ? comp.getState_Designator() : undefined,
    name: comp.getState_Name ? comp.getState_Name() : undefined,
  });
}

if (missing.length) throw new Error('ASSERT_FAIL LIB_NOT_FOUND ' + JSON.stringify(missing));
if (placed.length !== PARTS.length) {
  throw new Error('ASSERT_FAIL PLACE_COUNT expected=' + PARTS.length + ' actual=' + placed.length);
}

return { stage: 'place', ok: true, expected: PARTS.length, placedCount: placed.length, placed };
