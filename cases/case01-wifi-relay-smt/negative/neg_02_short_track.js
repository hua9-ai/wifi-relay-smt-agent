// 负面测试 N2：故意在隔离带里拉一条铜走线，并让它与另一条走线交叉
// 期望：10_geom_check.js 独立几何自检报 G6（走线进隔离带）+ G7（同层交叉），流程终止、不导出制造文件
const MIL = 39.3701;
const mm = (v) => Math.round(v * MIL);

// 线 1：从弱电区 x=55 拉回强电区 x=40，横穿 42–50mm 隔离带（挂 AC_L_F 网名）
const t1 = await eda.pcb_PrimitiveLine.create('AC_L_F', 1, mm(55), mm(35), mm(40), mm(35), mm(0.5), false);
// 线 2：竖直穿过线 1 的中点（x=47.5 正在隔离带中央），制造同层交叉（挂 GND_S 网名）
const t2 = await eda.pcb_PrimitiveLine.create('GND_S', 1, mm(47.5), mm(30), mm(47.5), mm(40), mm(0.5), false);
if (!t1 || !t2) throw new Error('ASSERT_FAIL NEG_TRACK_CREATE');

await eda.pcb_Document.save().catch(() => false);

return {
  stage: 'neg-short-track',
  ok: true,
  intent: '故意构造隔离带跨线与同层交叉（CL-13/CL-17/NG-02/NG-04）',
  tracks: [
    { id: t1.getState_PrimitiveId ? t1.getState_PrimitiveId() : null, from: [55, 35], to: [40, 35] },
    { id: t2.getState_PrimitiveId ? t2.getState_PrimitiveId() : null, from: [47.5, 30], to: [47.5, 40] },
  ],
};
