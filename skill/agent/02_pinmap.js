// stage-1 / 02：导出真实引脚表（号 + 名 + 所属网络）
// 下一轮 Agent 依据本文件生成网表常量，杜绝猜引脚号。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};

const comps = await eda.sch_PrimitiveComponent.getAll();
if (!comps || !comps.length) throw new Error('ASSERT_FAIL NO_COMPONENT');

const pinmap = [];
for (const c of comps) {
  const pid = c.getState_PrimitiveId();
  const des = c.getState_Designator ? c.getState_Designator() : pid;
  const name = c.getState_Name ? c.getState_Name() : '';
  const pins = await eda.sch_PrimitiveComponent.getAllPinsByPrimitiveId(pid);

  pinmap.push({
    designator: des,
    name: name,
    pins: (pins || []).map(p => ({
      number: p.getState_PinNumber ? p.getState_PinNumber() : (p.getState_Number ? p.getState_Number() : undefined),
      name:   p.getState_PinName   ? p.getState_PinName()   : (p.getState_Name   ? p.getState_Name()   : undefined),
      net:    p.getState_Net      ? p.getState_Net()        : undefined,
    })),
  });
}

const empty = pinmap.filter(x => !x.pins.length).map(x => x.designator);
if (empty.length) throw new Error('ASSERT_FAIL EMPTY_PIN_LIST ' + JSON.stringify(empty));

return { stage: 'pinmap', ok: true, componentCount: pinmap.length, pinmap };
