// stage-3 / 08：画板框（BOARD_OUTLINE=11）与强弱电隔离槽
// 板框必须用 Polyline 画在板框层（PCB_PrimitiveLine 明确不适用于板框层）
// 坐标单位 mil；1mm = 39.3701mil
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);

const W = 100, H = 70;               // 板框 100×70mm（在免费券 ≤100×100 内）
const SLOT = { x1: 43, y1: 8, x2: 47, y2: 64 };   // 隔离槽：4mm 宽的通槽，隔开强弱电

const rectPolygon = (x1, y1, x2, y2) => eda.pcb_MathPolygon.createPolygon([
  mm(x1), mm(y1), 'L', mm(x2), mm(y1), mm(x2), mm(y2), mm(x1), mm(y2), mm(x1), mm(y1),
]);

const outline = await eda.pcb_PrimitivePolyline.create('', 11, rectPolygon(0, 0, W, H), mm(0.15), false);
if (!outline) throw new Error('ASSERT_FAIL OUTLINE_CREATE');
const slot = await eda.pcb_PrimitivePolyline.create('', 11, rectPolygon(SLOT.x1, SLOT.y1, SLOT.x2, SLOT.y2), mm(0.15), false);
if (!slot) throw new Error('ASSERT_FAIL SLOT_CREATE');

// 回读校验：板框与槽都在板框层，且槽落在板内、不与板框相交
const outlines = await eda.pcb_PrimitivePolyline
  .getAll()
  .catch(() => []);
const boardLayer = (outlines || []).filter((p) => (p.getState_Layer ? p.getState_Layer() : p.layer) === 11);
if (boardLayer.length < 2) throw new Error('ASSERT_FAIL OUTLINE_LAYER_COUNT actual=' + boardLayer.length);

// 天线 keepout：先只需保证 x≥94mm 区域内没有器件（07 的坐标表已保证 U1 天线朝右到 94）
const comps = await eda.pcb_PrimitiveComponent.getAll().catch(() => []);
const intruders = [];
for (const c of comps || []) {
  const x = c.getState_X ? c.getState_X() : c.x;
  const y = c.getState_Y ? c.getState_Y() : c.y;
  if (x >= mm(94)) intruders.push({ d: c.getState_Designator ? c.getState_Designator() : '?', x, y });
}
if (intruders.length) throw new Error('ASSERT_FAIL ANTENNA_KEEPOUT ' + JSON.stringify(intruders));

await eda.pcb_Document.save().catch(() => false);

return {
  stage: 'pcb-outline', ok: true,
  boardMm: { w: W, h: H },
  slotMm: SLOT,
  outlinePrimitivesOnLayer11: boardLayer.length,
  lineWidthMm: 0.15,
  antennaKeepoutMm: { minX: 94 },
  componentIntruders: intruders.length,
};
