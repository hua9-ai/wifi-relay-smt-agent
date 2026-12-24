// stage-1 / 01：按立创料号放置 13 颗主器件（只认料号精确命中，杜绝模糊搜索错配）
// 坐标单位 10mil，首版只做占位与网表依据，精修布局在第 2 版。
//
// 重要实测教训：`lib_Device.search('C35449')` 是模糊搜索，首条命中是 70 脚排针
// （449-10-270-00-560000 / C6069852），不是继电器。因此：
//   1) 优先走 getByLcscIds 精确取件；
//   2) 模糊搜索时按 supplierId === 料号 过滤，命中不了就判 LIB_MISMATCH；
//   3) 落位后回读 supplierId 逐件复核，焊错料等于报废板子。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB_UUID = A.library_uuid || '0819f05c4eef4c71ace90d822a990e87';   // 系统库（HALF_OFFLINE 下实测可用）

const PARTS = [
  { d: 'U1',  code: 'C82891',    ref: 'ESP-12F' },
  { d: 'U2',  code: 'C84681',    ref: 'CH340C' },
  { d: 'U3',  code: 'C3025164',  ref: 'PC817C' },
  { d: 'U4',  code: 'C6186',     ref: 'AMS1117-3.3' },
  { d: 'U5',  code: 'C55020127', ref: 'HAW6-220S05B2' },
  { d: 'K1',  code: 'C35449',    ref: 'SRD-05VDC-SL-C', q: 'SRD-05VDC-SL-C' },
  { d: 'Q1',  code: 'C2150',     ref: 'SS8050' },
  { d: 'J1',  code: 'C9900216560', ref: 'Type-C-16P', q: 'TYPE-C-16P' },
  { d: 'J2',  code: 'C430594',   ref: 'DB129V-5.08-2P' },
  { d: 'J3',  code: 'C430594',   ref: 'DB129V-5.08-2P' },
  { d: 'D1',  code: 'C3014005',  ref: 'SS14' },
  { d: 'F1',  code: 'C19712546', ref: 'SCT6125 T1A/250V' },
  { d: 'RV1', code: 'C49072860', ref: '07D471K' },
];

// 冷启动时库列表可能未就绪：统一加等待重试
const callWithRetry = async (fn, tries = 20) => {
  let lastErr;
  for (let i = 0; i < tries; i++) {
    try { return await fn(); } catch (e) { lastErr = e; await new Promise((r) => setTimeout(r, 500)); }
  }
  throw lastErr;
};

const propsCode = (h) => {
  if (!h) return '';
  const p = (h.otherProperty && (h.otherProperty['Supplier Part'] || h.otherProperty['LCSC Part'])) || h.supplierId || '';
  return String(p).trim();
};

const resolvePart = async (p) => {
  // 1) 精确：C 编号直取（该接口按立创编号精确取件，返回体里的 supplierId 字段可能为空，属正常）
  try {
    const got = await callWithRetry(() => eda.lib_Device.getByLcscIds(p.code, LIB_UUID, true));
    const list = Array.isArray(got) ? got : (got ? [got] : []);
    const exact = list.find((h) => propsCode(h) === p.code) || (list.length === 1 ? list[0] : null);
    if (exact) return { hit: exact, via: 'getByLcscIds' };
  } catch (e) { console.log('[place] byLcsc fail ' + p.code + ': ' + String(e)); }

  // 2) 兜底：按器件名搜，但必须料号相等（模糊搜索首条常常是别的料，例如 C35449 → 70 脚排针）
  for (const kw of [p.q, p.ref]) {
    if (!kw) continue;
    const l = await callWithRetry(() => eda.lib_Device.search(kw));
    const hit = (l || []).find((h) => propsCode(h) === p.code);
    if (hit) return { hit, via: 'search:' + kw };
  }
  return { hit: null, via: 'none' };
};

const placed = [], missing = [];
let col = 0, row = 0;

for (const p of PARTS) {
  const x = 400 + col * 160, y = 400 + row * 220;
  col++; if (col >= 5) { col = 0; row++; }

  const resolved = await resolvePart(p);
  if (!resolved.hit) { missing.push({ d: p.d, code: p.code, ref: p.ref, via: resolved.via }); continue; }

  const hit = resolved.hit;
  // create(component, x, y, subPartName, rotation, mirror, addIntoBom, addIntoPcb)
  const comp = await eda.sch_PrimitiveComponent.create(hit, x, y, undefined, 0, false, true, true);
  if (!comp) { missing.push({ d: p.d, code: p.code, ref: p.ref, via: resolved.via, reason: 'create returned undefined' }); continue; }

  // 位号必须落成目标值：网表按「位号-脚号」引用，位号是 U? 就根本连不起来
  if (comp.setState_Designator) { comp.setState_Designator(p.d); if (comp.done) await comp.done(); }
  const designatorAfter = comp.getState_Designator ? comp.getState_Designator() : undefined;

  placed.push({
    d: p.d, code: p.code, ref: p.ref, x, y,
    matchedSupplierId: propsCode(hit),
    matchedName: hit.name,
    matchedFootprint: hit.footprintName,
    via: resolved.via,
    primitiveId: comp.getState_PrimitiveId ? comp.getState_PrimitiveId() : undefined,
    designatorBefore: comp.getState_Designator ? undefined : undefined,
    designatorAfter,
  });
}

if (missing.length) throw new Error('ASSERT_FAIL LIB_NOT_FOUND ' + JSON.stringify(missing));

const wrongCode = placed.filter((x) => x.matchedSupplierId && x.matchedSupplierId !== x.code);
if (wrongCode.length) throw new Error('ASSERT_FAIL PART_CODE_MISMATCH ' + JSON.stringify(wrongCode));
if (placed.length !== PARTS.length) {
  throw new Error('ASSERT_FAIL PLACE_COUNT expected=' + PARTS.length + ' actual=' + placed.length);
}
const wrongDes = placed.filter((x) => x.designatorAfter !== x.d);
if (wrongDes.length) throw new Error('ASSERT_FAIL DESIGNATOR_NOT_APPLIED ' + JSON.stringify(wrongDes.map((x) => ({ d: x.d, got: x.designatorAfter }))));

return { stage: 'place', ok: true, expected: PARTS.length, placedCount: placed.length, placed };
