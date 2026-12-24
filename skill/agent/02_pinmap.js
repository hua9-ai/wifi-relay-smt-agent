// stage-1 / 02：导出真实引脚表（器件 + 引脚号 + 引脚名）
// 说明：引脚对象是「纯数据对象」，字段 pinNumber / pinName / pinType / primitiveId，无 net 字段；
// 网络归属要在灌网表之后用 sch_Netlist.getNetlist 单独取，本阶段只固化引脚编号依据，杜绝后续猜引脚号。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const EXPECT_COMPONENTS = Number(A.expect_components || 13);

const comps = await eda.sch_PrimitiveComponent.getAll();
if (!comps || !comps.length) throw new Error('ASSERT_FAIL NO_COMPONENT');

const pinmap = [];
const anomalies = [];
for (const c of comps) {
  const pid = c.getState_PrimitiveId();
  const des = (c.getState_Designator && c.getState_Designator()) || '';
  const name = (c.getState_Name && c.getState_Name()) || '';
  let pins = [];
  try { pins = (await eda.sch_PrimitiveComponent.getAllPinsByPrimitiveId(pid)) || []; } catch (e) {
    console.log('[pinmap] pins-fail ' + pid + ': ' + String(e));
  }

  const entry = {
    designator: des, name, primitiveId: pid, pinCount: pins.length,
    pins: pins.map((p) => ({ number: p.pinNumber, name: p.pinName, type: p.pinType })),
  };

  if (!pins.length) { anomalies.push({ primitiveId: pid, designator: des, name, reason: 'pinCount=0' }); continue; }
  pinmap.push(entry);
}

if (pinmap.length !== EXPECT_COMPONENTS) {
  throw new Error('ASSERT_FAIL COMPONENT_COUNT expected=' + EXPECT_COMPONENTS + ' withPins=' + pinmap.length + ' anomalies=' + JSON.stringify(anomalies));
}

const emptyPins = pinmap.filter((x) => x.pins.some((p) => !p.number)).map((x) => x.designator);
if (emptyPins.length) throw new Error('ASSERT_FAIL PIN_NUMBER_MISSING ' + JSON.stringify(emptyPins));

return {
  stage: 'pinmap', ok: true,
  componentCount: comps.length,
  componentsWithPins: pinmap.length,
  anomalies, pinmap,
};
