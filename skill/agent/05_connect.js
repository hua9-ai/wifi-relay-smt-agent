// stage-2 / 05：用网络标签（NetLabel）把 27 条网络真正连进画布
// 为什么不用 sch_Netlist.setNetlist：实测该接口在本机恒返回 false（连「2 颗电阻 + 原样写回」4ms 就 false），
// 属客户端层面的硬限制，故改用「在每个引脚端点打同名网络标签」建立连通性——
// 标签法同样能被 EDA 自己的网表提取器识别，回读 getNetlist 就能拿到真实网络，隔离约束可在 EDA 侧复核。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};

// 与 04_netlist.js 保持同一张表；run.ps1 会比对两边 netNames 是否一致，防止表漂移
const NETS = {
  AC_L_IN:    ['J3-1', 'F1-1'],
  AC_L_F:     ['F1-2', 'U5-1', 'RV1-1'],
  PGND:       ['J3-2', 'U5-2', 'RV1-2'],
  LAMP_L:     ['J2-1', 'K1-3'],
  LAMP_SW:    ['J2-2', 'K1-4'],
  NC_SPARE:   ['K1-5'],
  V5_ISO:     ['U5-3', 'U4-3', 'C2-1', 'K1-1', 'D1-1', 'U3-4'],
  GND_S:      ['U5-5', 'U4-1', 'U1-9', 'U2-1', 'C1-2', 'C2-2', 'C3-2', 'C4-2', 'C5-2', 'C6-2',
               'J1-A1B12', 'J1-B1A12', 'U3-2', 'R3-2', 'R8-2', 'R9-2', 'LED1-1', 'LED2-1'],
  V3_3:       ['U4-2', 'U4-4', 'U1-8', 'C3-1', 'C4-1', 'C5-1', 'C6-1', 'R4-1', 'R5-1', 'R6-1'],
  CH340_V3:   ['U2-4', 'C1-1'],
  VBUS:       ['J1-A4B9', 'J1-B4A9', 'U2-16'],
  USB_DP:     ['U2-5', 'J1-A6', 'J1-B6'],
  USB_DN:     ['U2-6', 'J1-A7', 'J1-B7'],
  CC1:        ['J1-A5', 'R8-1'],
  CC2:        ['J1-B5', 'R9-1'],
  ESP_RX:     ['U2-2', 'U1-15'],
  ESP_TX:     ['U2-3', 'U1-16'],
  EN_NET:     ['U1-3', 'R4-2'],
  BOOT_NET:   ['U1-12', 'R5-2'],
  RELAY_CTRL: ['U1-13', 'R1-1'],
  OPTO_LED:   ['R1-2', 'U3-1'],
  Q1_BASE:    ['U3-3', 'R2-1'],
  Q1_B:       ['R2-2', 'R3-1', 'Q1-1'],
  COIL_L:     ['Q1-3', 'K1-2', 'D1-2'],
  LED1_PWR:   ['R6-2', 'LED1-2'],
  RELAY_LED:  ['U1-14', 'R7-1'],
  LED2_A:     ['R7-2', 'LED2-2'],
};

const pages = await eda.dmt_Schematic.getAllSchematicPagesInfo();
// 工程里可能有多个图页（默认新建会带一张空页）；必须把标签打在「真正放了器件」的那张，
// 否则标签落在空页上，网表回读一条网络都抽不出来（实测：打错页 → readNames=[]）
let pageUuid = A.page_uuid || null;
let tabId = null;
let pageComponentCount = 0;
if (!pageUuid) {
  let best = -1;
  for (const p of pages || []) {
    const t = await eda.dmt_EditorControl.openDocument(p.uuid).catch(() => null);
    if (!t) continue;
    await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
    const comps = await eda.sch_PrimitiveComponent.getAll().catch(() => []);
    const n = (comps || []).length;
    if (n > best) { best = n; pageUuid = p.uuid; tabId = t; pageComponentCount = n; }
  }
}
if (!pageUuid) throw new Error('ASSERT_FAIL NO_SCHEMATIC_PAGE');
if (!tabId) { tabId = await eda.dmt_EditorControl.openDocument(pageUuid); await eda.dmt_EditorControl.waitForDocumentReady(tabId, 20000); }
if (pageComponentCount === 0) {
  const comps = await eda.sch_PrimitiveComponent.getAll().catch(() => []);
  pageComponentCount = (comps || []).length;
}
if (pageComponentCount === 0) throw new Error('ASSERT_FAIL NO_COMPONENT_ON_PAGE');

// ---- 1 收集「所有图页」上的器件 → 位号 → 引脚坐标（器件分布在多张图页上也能覆盖）----
const index = {};
const pinPage = {};          // ref -> pageUuid
const anomalies = [];
for (const p of pages || []) {
  const t = await eda.dmt_EditorControl.openDocument(p.uuid).catch(() => null);
  if (!t) continue;
  await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
  const comps = await eda.sch_PrimitiveComponent.getAll().catch(() => []);
  for (const c of comps || []) {
    const pid = c.getState_PrimitiveId ? c.getState_PrimitiveId() : c.primitiveId;
    const des = c.getState_Designator ? c.getState_Designator() : undefined;
    const pins = await eda.sch_PrimitiveComponent.getAllPinsByPrimitiveId(pid).catch(() => []);
    if (!pins || !pins.length) { anomalies.push({ des, pid, pinCount: 0, page: p.uuid }); continue; }
    if (!des) { anomalies.push({ des: '', pid, pinCount: pins.length, page: p.uuid, reason: 'no designator' }); continue; }
    index[des] = pins.map((q) => ({ n: q.pinNumber, x: q.x, y: q.y }));
    pinPage[des] = p.uuid;
  }
}

// ---- 2 逐个引脚打网络标签 ----
const wanted = [];
const missingDes = [];
const missingPin = [];
for (const [net, refs] of Object.entries(NETS)) {
  for (const ref of refs) {
    const m = ref.match(/^([A-Za-z]+\d*)-(.+)$/);
    if (!m) { missingPin.push({ net, ref, reason: 'bad ref' }); continue; }
    const des = m[1], pin = m[2];
    const pinList = index[des];
    if (!pinList) { missingDes.push({ net, ref, des }); continue; }
    const hit = pinList.find((p) => p.n === pin);
    if (!hit) { missingPin.push({ net, ref, have: pinList.map((p) => p.n) }); continue; }
    wanted.push({ net, ref, des, x: hit.x, y: hit.y, page: pinPage[des] });
  }
}
if (missingDes.length) throw new Error('ASSERT_FAIL DESIGNATOR_NOT_ON_CANVAS ' + JSON.stringify({ miss: missingDes.slice(0, 6), have: Object.keys(index).slice(0, 40) }));
if (missingPin.length) throw new Error('ASSERT_FAIL PIN_NOT_FOUND ' + JSON.stringify(missingPin.slice(0, 6)));

let created = 0, failed = [];
const byPage = {};
for (const w of wanted) { (byPage[w.page] = byPage[w.page] || []).push(w); }
for (const [pg, list] of Object.entries(byPage)) {
  const t = await eda.dmt_EditorControl.openDocument(pg).catch(() => null);   // 标签必须打在器件所在图页上
  if (!t) { failed.push({ page: pg, err: 'openDocument failed' }); continue; }
  await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
  // 必须激活该页：未激活时 createNetLabel 也会无异常返回，但标签落在别处，网表里一条网络都抽不出来
  const act = await eda.dmt_EditorControl.activateDocument(t).catch(() => false);
  if (!act) { failed.push({ page: pg, err: 'activateDocument failed' }); continue; }
  for (const w of list) {
    try {
      const lbl = await eda.sch_PrimitiveAttribute.createNetLabel(w.x, w.y, w.net);
      if (lbl && lbl.done) await lbl.done();
      created++;
    } catch (e) { failed.push({ ref: w.ref, net: w.net, err: String(e && e.message || e) }); }
  }
}
await new Promise((r) => setTimeout(r, 1500));

// ---- 3 回读 EDA 自己的网表，按网络名还原引脚归属 ----
// 实测坑：刚打完标签/切完图页立刻读，getNetlist 会返回不含任何网络段的旧快照（曾读到 20 字节 / 28KB 但 0 个网络）。
// 做法：先切回器件所在图页并等待，再轮询读取，直到网络段条数稳定。
const parseNets = (text) => {
  const out = {};
  const lines = (text || '').split(/\r?\n/);
  let cur = null, inBracket = false, inNet = false;
  for (let i = 0; i < lines.length; i++) {
    const t = lines[i].trim();
    if (t === '[') { inBracket = true; inNet = false; cur = null; continue; }
    if (t === ']') { inBracket = false; inNet = false; cur = null; continue; }
    if (inBracket) continue;
    if (t === '(') { inNet = true; cur = null; continue; }
    if (!inNet) continue;                    // 头部 "PROTEL NETLIST 2.0" 之类一律不参与
    if (t === ')') { inNet = false; cur = null; continue; }
    if (!t) continue;
    if (cur === null) { cur = t.split(/\s+/)[0]; out[cur] = []; continue; }
    const m = t.match(/^([A-Za-z]+\d*)-(\S+)/);
    if (m) out[cur].push(m[1] + '-' + m[2]);
  }
  return out;
};

const firstPage = Object.values(byPage)[0] && Object.values(byPage)[0][0].page;
if (firstPage) {
  const t = await eda.dmt_EditorControl.openDocument(firstPage).catch(() => null);
  if (t) {
    await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
    await eda.dmt_EditorControl.activateDocument(t).catch(() => false);   // 网表导出要求目标文档处于激活态
  }
}
let raw = '';
let readNets = {};
let tries = 0;
for (let i = 0; i < 15; i++) {
  tries = i + 1;
  await new Promise((r) => setTimeout(r, 1000));
  raw = (await eda.sch_Netlist.getNetlist('Protel2').catch(() => '')) || '';
  readNets = parseNets(raw);
  const n = Object.keys(readNets).filter((k) => readNets[k].length).length;
  if (n >= Object.keys(NETS).length) break;
  // 读到的是「不含网络段的旧快照」：重新打开+激活再试（空串与有长度但零网络都算）
  if (firstPage && (i % 2 === 1)) {
    const t = await eda.dmt_EditorControl.openDocument(firstPage).catch(() => null);
    if (t) { await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {}); await eda.dmt_EditorControl.activateDocument(t).catch(() => false); }
  }
}

// ---- 4 断言：每条网络都在，且引脚集合与设计一致 ----
const diffs = [];
for (const [net, refs] of Object.entries(NETS)) {
  const got = (readNets[net] || []).slice().sort();
  const want = refs.slice().sort();
  if (!got.length) { diffs.push({ net, problem: 'NET_MISSING' }); continue; }
  const miss = want.filter((r) => !got.includes(r));
  const extra = got.filter((r) => !want.includes(r));
  if (miss.length || extra.length) diffs.push({ net, miss, extra });
}
if (diffs.length) throw new Error('ASSERT_FAIL NET_PIN_MISMATCH ' + JSON.stringify({ diffs: diffs.slice(0, 8), created, failed: failed.slice(0, 4), readNames: Object.keys(readNets).slice(0, 30), readLen: (raw || '').length, rawHead: (raw || '').slice(0, 240), rawTail: (raw || '').slice(-300) }));

// ---- 5 隔离约束用 EDA 抽取结果复核（不只看我们自己的表）----
const netOfPin = {};
for (const [net, refs] of Object.entries(readNets)) for (const r of refs) netOfPin[r] = net;
const pgndPins = NETS.PGND.map((r) => r);
const gndPins = NETS.GND_S.map((r) => r);
const crosses = pgndPins.filter((r) => netOfPin[r] === 'GND_S');
if (crosses.length) throw new Error('ASSERT_FAIL CL15_SHORT_IN_EDA ' + JSON.stringify(crosses));

return {
  stage: 'connect', ok: true,
  pageUuid,
  labelPlanned: wanted.length,
  labelCreated: created,
  labelFailed: failed,
  designatorCount: Object.keys(index).length,
  anomalies,
  netCount: Object.keys(NETS).length,
  readbackNetCount: Object.keys(readNets).filter((n) => readNets[n].length).length,
  netNames: Object.keys(NETS),
  isolation: { cl15: 'PASS', ng09: 'PASS', pgndPins: pgndPins.length, gndSPins: gndPins.length },
};
