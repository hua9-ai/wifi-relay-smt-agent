// stage-5 / 30：加载既有工程 → 打开正确文档 → 出基线快照（增量改版第一步）
// 调用：lceda-pro open --path <旧 eprj3> 之后，invoke 本脚本
// 入参：__CLI__.args = { tag: 'before'|'after', expect_components: 30 }
// 说明：本脚本只读，不改任何图元；PCB 文档会被激活，供后续 31/09/10/11 直接使用。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const TAG = A.tag || 'snapshot';
const EXPECT = typeof A.expect_components === 'number' ? A.expect_components : null;
const MIL = 39.3701;
const toMm = (v) => Math.round((v / MIL) * 1000) / 1000;

// 刚 open 的工程要等一会才登记文档：轮询到页面列表非空为止（实测约 1~5s）
let pages = [];
for (let i = 0; i < 20 && pages.length === 0; i++) {
  await eda.dmt_Project.waitForReady().catch(() => false);
  pages = (await eda.dmt_Schematic.getAllSchematicPagesInfo().catch(() => [])) || [];
  if (!pages.length) await new Promise((r) => setTimeout(r, 700));
}
const pageSnaps = [];
for (const p of pages) {
  const tabId = await eda.dmt_EditorControl.openDocument(p.uuid).catch(() => null);
  if (!tabId) continue;
  await eda.dmt_EditorControl.waitForDocumentReady(tabId, 20000).catch(() => false);
  await eda.dmt_EditorControl.activateDocument(tabId).catch(() => false);
  const comps = (await eda.sch_PrimitiveComponent.getAll().catch(() => [])) || [];
  pageSnaps.push({ uuid: p.uuid, name: p.name, tabId, compCount: comps.length, comps });
}
if (!pageSnaps.length) throw new Error('ASSERT_FAIL INCR_NO_SCHEMATIC_PAGE');

const mainPage = pageSnaps.reduce((a, b) => (b.compCount > a.compCount ? b : a), pageSnaps[0]);
const propsCode = (c) => {
  const op = c.otherProperty || {};
  return String(op['Supplier Part'] || op['LCSC Part'] || c.supplierId || '').trim();
};
const components = [];
for (const c of mainPage.comps) {
  const d = c.getState_Designator ? c.getState_Designator() : (c.designator || '');
  if (!d) continue;
  components.push({ d, code: propsCode(c), name: c.name || '' });
}
components.sort((a, b) => (a.d < b.d ? -1 : 1));

if (EXPECT !== null && components.length !== EXPECT) {
  throw new Error('ASSERT_FAIL INCR_COMPONENT_COUNT expected=' + EXPECT + ' actual=' + components.length);
}

// 网表抽取依赖“当前激活的图页”：先切回主原理图页，否则会抽到别的空页
await eda.dmt_EditorControl.activateDocument(mainPage.tabId).catch(() => false);

// ---- 网络：用 EDA 自己抽的 Protel2 网表做指纹（改版前后逐字比对即可判定“哪些网络变了”） ----
const netText = (await eda.sch_Netlist.getNetlist('Protel2').catch(() => '')) || '';
// 网络计数：Protel2 网表里每个网络以单独一行 "(" 开头（04_netlist 的口径）
const netCount = netText.split(/\r?\n/).filter((l) => l.trim() === '(').length;
const fnv = (s) => {
  let h = 0x811c9dc5;
  for (let i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i);
    h = (h + ((h << 1) + (h << 4) + (h << 7) + (h << 8) + (h << 24))) >>> 0;
  }
  return ('0000000' + h.toString(16)).slice(-8);
};
const netFingerprint = netText ? fnv(netText) : 'EMPTY';
const netChars = netText.length;

// ---- PCB：激活板文档（后续打补丁与三段校验都在这个画布上跑） ----
let pcbs = [];
for (let i = 0; i < 20 && pcbs.length === 0; i++) {
  pcbs = (await eda.dmt_Pcb.getAllPcbsInfo().catch(() => [])) || [];
  if (!pcbs.length) await new Promise((r) => setTimeout(r, 700));
}
const pcb = (pcbs || []).find((p) => p && p.uuid);
if (!pcb) throw new Error('ASSERT_FAIL INCR_NO_PCB');
const pcbTab = await eda.dmt_EditorControl.openDocument(pcb.uuid).catch(() => null);
if (!pcbTab) throw new Error('ASSERT_FAIL INCR_OPEN_PCB');
await eda.dmt_EditorControl.waitForDocumentReady(pcbTab, 30000).catch(() => false);
const activated = await eda.dmt_EditorControl.activateDocument(pcbTab).catch(() => false);

const pcbComps = (await eda.pcb_PrimitiveComponent.getAll().catch(() => [])) || [];
let padCount = 0;
for (const c of pcbComps) {
  const pid = c.getState_PrimitiveId ? c.getState_PrimitiveId() : '';
  if (!pid) continue;
  const pins = (await eda.pcb_PrimitiveComponent.getAllPinsByPrimitiveId(pid).catch(() => [])) || [];
  padCount += pins.length;
}

// ---- 板框层（layer 11）图元：算每个折线的包围盒，面积最大的那条就是板框 ----
// 实测：pcb_MathPolygon.discretize 未实现（Not implemented）；几何点数据在 polygon.polygon 数组里，
// 形如 [x,y,'L',x,y,x,y,x,y,x,y]（绝对坐标，单位 mil）。用 calculateWidth/Height 交叉校验尺寸。
const polyObjs = (await eda.pcb_PrimitivePolyline.getAll().catch(() => [])) || [];
const calc = (fn, polygon) => { try { const v = eda.pcb_MathPolygon[fn](polygon); return typeof v === 'number' && isFinite(v) ? v : null; } catch (e) { return null; } };
const bboxOf = async (poly) => {
  const pid = poly.getState_PrimitiveId ? poly.getState_PrimitiveId() : '';
  let poly2 = poly;
  try { const g = await eda.pcb_PrimitivePolyline.get(pid); if (g) poly2 = g; } catch (e) {}
  const polygon = poly2.getState_Polygon ? poly2.getState_Polygon() : null;
  if (!polygon) return null;
  const flat = Array.isArray(polygon.polygon) ? polygon.polygon : null;
  if (!flat) return null;
  const nums = flat.filter((v) => typeof v === 'number' && isFinite(v));
  if (nums.length < 6) return null;
  let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
  for (let i = 0; i + 1 < nums.length; i += 2) {
    const x = nums[i], y = nums[i + 1];
    if (x < minX) minX = x; if (x > maxX) maxX = x;
    if (y < minY) minY = y; if (y > maxY) maxY = y;
  }
  const wMil = maxX - minX, hMil = maxY - minY;
  return {
    primitiveId: pid,
    layer: poly2.getState_Layer ? poly2.getState_Layer() : null,
    lineWidthMm: poly2.getState_LineWidth ? toMm(poly2.getState_LineWidth()) : null,
    minXMm: toMm(minX), minYMm: toMm(minY), maxXMm: toMm(maxX), maxYMm: toMm(maxY),
    wMm: toMm(wMil), hMm: toMm(hMil),
    areaMm2: Math.round(toMm(wMil) * toMm(hMil) * 100) / 100,
    calcWidthMm: calc('calculateWidth', polygon) === null ? null : toMm(calc('calculateWidth', polygon)),
    calcHeightMm: calc('calculateHeight', polygon) === null ? null : toMm(calc('calculateHeight', polygon)),
  };
};
const polys = [];
for (const p of polyObjs) {
  const b = await bboxOf(p);
  if (b) polys.push(b);
}
const boardPolys = polys.filter((p) => p.layer === 11);
if (boardPolys.length < 2) throw new Error('ASSERT_FAIL INCR_OUTLINE_COUNT actual=' + boardPolys.length);
boardPolys.sort((a, b) => b.areaMm2 - a.areaMm2);
const outline = boardPolys[0];
const slot = boardPolys[1];

const result = {
  stage: 'incr-open', ok: true, tag: TAG,
  mainPage: { uuid: mainPage.uuid, name: mainPage.name, compCount: mainPage.compCount, pagesScan: pageSnaps.length },
  componentCount: components.length,
  components,
  codeFingerprint: fnv(components.map((c) => c.d + ':' + c.code).join('|')),
  netCount, netFingerprint, netChars,
  pcb: {
    uuid: pcb.uuid, name: pcb.name, compCount: pcbComps.length, padCount,
    activated, boardOutlinePrimitives: boardPolys.length,
    outline, slot,
    boardMm: { w: outline.wMm, h: outline.hMm },
  },
};
console.log('[incr-open] ' + TAG + ' comps=' + components.length + ' nets=' + netCount + ' pad=' + padCount +
            ' board=' + outline.wMm + 'x' + outline.hMm + 'mm outlineId=' + outline.primitiveId);
return result;
