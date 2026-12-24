// 通用连通性脚本（case02 / case03 复用）：在每个引脚端点打同名网络标签，再用 EDA 自己的网表回读复核
// 入参 --args：{ nets: { VDD_3V3: ['U1-24','C3-1'], ... }, isolation?: [['NET_A','NET_B']] }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const NETS = A.nets || {};
if (!Object.keys(NETS).length) throw new Error('ASSERT_FAIL NETS_EMPTY');

const pages = await eda.dmt_Schematic.getAllSchematicPagesInfo();
let pageUuid = null, tabId = null;
let best = -1;
for (const p of pages || []) {
  const t = await eda.dmt_EditorControl.openDocument(p.uuid).catch(() => null);
  if (!t) continue;
  await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
  const comps = await eda.sch_PrimitiveComponent.getAll().catch(() => []);
  const n = (comps || []).length;
  if (n > best) { best = n; pageUuid = p.uuid; tabId = t; }
}
if (!pageUuid) throw new Error('ASSERT_FAIL NO_SCHEMATIC_PAGE');

const index = {}, pinPage = {}, anomalies = [];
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

const wanted = [], missingDes = [], missingPin = [];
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

let created = 0; const failed = [];
const byPage = {};
for (const w of wanted) { (byPage[w.page] = byPage[w.page] || []).push(w); }
for (const [pg, list] of Object.entries(byPage)) {
  const t = await eda.dmt_EditorControl.openDocument(pg).catch(() => null);
  if (!t) { failed.push({ page: pg, err: 'openDocument failed' }); continue; }
  await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {});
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

const parseNets = (text) => {
  const out = {};
  const lines = (text || '').split(/\r?\n/);
  let cur = null, inBracket = false, inNet = false;
  for (const line of lines) {
    const t = line.trim();
    if (t === '[') { inBracket = true; inNet = false; cur = null; continue; }
    if (t === ']') { inBracket = false; inNet = false; cur = null; continue; }
    if (inBracket) continue;
    if (t === '(') { inNet = true; cur = null; continue; }
    if (!inNet) continue;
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
    await eda.dmt_EditorControl.activateDocument(t).catch(() => false);
  }
}
let raw = '', readNets = {};
for (let i = 0; i < 15; i++) {
  await new Promise((r) => setTimeout(r, 1000));
  raw = (await eda.sch_Netlist.getNetlist('Protel2').catch(() => '')) || '';
  readNets = parseNets(raw);
  const n = Object.keys(readNets).filter((k) => readNets[k].length).length;
  if (n >= Object.keys(NETS).length) break;
  if (firstPage && (i % 2 === 1)) {
    const t = await eda.dmt_EditorControl.openDocument(firstPage).catch(() => null);
    if (t) { await eda.dmt_EditorControl.waitForDocumentReady(t, 20000).catch(() => {}); await eda.dmt_EditorControl.activateDocument(t).catch(() => false); }
  }
}

const diffs = [];
for (const [net, refs] of Object.entries(NETS)) {
  const got = (readNets[net] || []).slice().sort();
  const want = refs.slice().sort();
  if (!got.length) { diffs.push({ net, problem: 'NET_MISSING' }); continue; }
  const miss = want.filter((r) => !got.includes(r));
  const extra = got.filter((r) => !want.includes(r));
  if (miss.length || extra.length) diffs.push({ net, miss, extra });
}
if (diffs.length) throw new Error('ASSERT_FAIL NET_PIN_MISMATCH ' + JSON.stringify({ diffs: diffs.slice(0, 8), created, failed: failed.slice(0, 4), readNames: Object.keys(readNets).slice(0, 30), readLen: (raw || '').length }));

// 可选：异网隔离复核（两条网络之间不得共用任何引脚）
const isoCheck = [];
for (const pair of (A.isolation || [])) {
  const [a, b] = pair;
  const netOfPin = {};
  for (const [net, refs] of Object.entries(readNets)) for (const r of refs) netOfPin[r] = net;
  const shared = (NETS[a] || []).filter((r) => netOfPin[r] === b);
  isoCheck.push({ pair: [a, b], sharedPins: shared.length, status: shared.length ? 'FAIL' : 'PASS' });
  if (shared.length) throw new Error('ASSERT_FAIL ISOLATION_SHORT ' + JSON.stringify({ pair, shared }));
}

return {
  stage: 'connect-nets', ok: true,
  pageUuid,
  labelPlanned: wanted.length, labelCreated: created, labelFailed: failed,
  designatorCount: Object.keys(index).length, anomalies,
  netCount: Object.keys(NETS).length,
  readbackNetCount: Object.keys(readNets).filter((n) => readNets[n].length).length,
  netNames: Object.keys(NETS), isolation: isoCheck,
};
