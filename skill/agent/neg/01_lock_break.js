// 负面测试 / 01_lock_break.js：故意违反 constraint-lock（把主控 U1 换成 C8734）
// 只摆这一颗、跳过排版自检，目的纯粹是让 13_lock_check.js 面对「料号被替换」的真实设计状态。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const LIB = A.library_uuid || '0819f05c4eef4c71ace90d822a990e87';
const BAD = A.bad_code || 'C8734';     // 锁定值应为 C82891（ESP-12F）
const AT = { x: 500, y: 290 };          // 与正常版 U1 同一落点

const propsCode = (h) => String((h.otherProperty && (h.otherProperty['Supplier Part'] || h.otherProperty['LCSC Part'])) || h.supplierId || '').trim();
let dev = null;
for (let i = 0; i < 20 && !dev; i++) {
  try {
    const got = await eda.lib_Device.getByLcscIds(BAD, LIB, true);
    const list = Array.isArray(got) ? got : (got ? [got] : []);
    dev = list.find((h) => propsCode(h) === BAD) || list[0] || null;
  } catch (e) { /* 重试 */ }
  if (!dev) await new Promise((r) => setTimeout(r, 500));
}
if (!dev) throw new Error('ASSERT_FAIL NEG_BADPART_MISSING ' + BAD);

const comp = await eda.sch_PrimitiveComponent.create(dev, AT.x, AT.y, undefined, 0, false, true, true);
if (!comp) throw new Error('ASSERT_FAIL NEG_BADPART_PLACE ' + BAD);
comp.setState_Designator('U1'); if (comp.done) await comp.done();

return { stage: 'neg-lock-break', ok: true, designator: 'U1', placedCode: BAD, at: AT, note: '锁定应为 C82891，此处故意用 C8734' };
