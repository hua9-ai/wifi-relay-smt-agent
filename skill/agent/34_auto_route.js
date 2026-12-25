// 34_auto_route.js — PCB 自动布线（ULTRA_FAST 作业模型，轮询到 completed 才落几何）
// 前置：焊盘已按网表挂网（33_pcb_assign_nets.js 走 modify 变更管线，重开后 padsWithNet=88 / nets=27）
// 入参：__CLI__.args = { pollSec?: 个, maxWaitSec?: 秒, save?: bool, clearFirst?: bool, dry?: bool }
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};
const POLL = A.pollSec || 3;
const MAXWAIT = A.maxWaitSec || 540;
const DO_SAVE = A.save !== false;

async function main() {
  const out = { stage: 'pcb-auto-route', ok: false };
  const pcbs = await eda.dmt_Pcb.getAllPcbsInfo();
  if (!pcbs.length) { out.error = 'NO_PCB'; return out; }
  const tabId = await eda.dmt_EditorControl.openDocument(pcbs[0].uuid);
  if (!tabId || !(await eda.dmt_EditorControl.waitForDocumentReady(tabId))) { out.error = 'PCB_NOT_READY'; return out; }
  await eda.dmt_EditorControl.activateDocument(tabId);

  // 环境体检：必须有网、无走线才值得布
  const pads = await eda.pcb_PrimitivePad.getAll();
  const netOf = (p) => { try { const v = p.getState_Net(); return (v && v.net) ? v.net : (v || ''); } catch (e) { return ''; } };
  const padNets = pads.map(netOf).filter(Boolean);
  out.padCount = pads.length; out.padsWithNet = padNets.length;
  out.netCount = new Set(padNets).size;
  const before = {
    tracks: (await eda.pcb_PrimitivePolyline.getAll()).length,
    vias: (await eda.pcb_PrimitiveVia.getAll()).length,
  };
  out.before = before;
  if (out.netCount === 0) { out.error = 'NO_NET_ON_PAD'; return out; }
  if (before.tracks > 2) out.warning_existing_tracks = '板内已有走线，existingPrimitiveMode=REMOVE 会覆盖';
  if (A.dry) { out.ok = true; out.dry = true; return out; }

  if (A.clearFirst) out.cleared = await eda.pcb_Document.clearRouting('all').catch((e) => 'ERR:' + e.message);

  // 叠层：只用启用中的信号层，两面板 = Top(1) / Bottom(2)，互相正交方向最多 45 度偏角
  const layers = await eda.pcb_Layer.getAllLayers();
  const signals = layers.filter((l) => l.type === 'SIGNAL' && l.layerStatus === 1).sort((a, b) => a.id - b.id);
  out.signalLayers = signals.map((l) => ({ id: l.id, name: l.name || l.layerName }));
  if (!signals.length) { out.error = 'NO_SIGNAL_LAYER'; return out; }

  // 线宽口径（ULTRA_FAST 的 width 单位是 mil）：1mil = 0.0254mm
  // 220V 侧 40mil≈1.02mm，弱电电源 25mil≈0.635mm，信号 12mil≈0.30mm
  const HV = ['AC_L_IN', 'AC_L_F', 'LAMP_L', 'LAMP_SW', 'PGND'];
  const PWR = ['V5_ISO', 'COIL_L', 'GND_S', 'V3_3', 'VBUS', 'CH340_V3', 'LED1_PWR', 'RELAY_LED', 'LED2_A', 'NC_SPARE'];
  const allNets = Array.from(new Set(padNets));
  const signalsNets = allNets.filter((n) => !HV.includes(n) && !PWR.includes(n));
  const classes = [
    { name: 'HV_AC', nets: HV.filter((n) => allNets.includes(n)), width: 40, priority: 40 },
    { name: 'PWR_LV', nets: PWR.filter((n) => allNets.includes(n)), width: 25, priority: 30 },
    { name: 'SIG', nets: signalsNets, width: 12, priority: 10 },
  ].filter((c) => c.nets.length > 0);
  out.classes = classes.map((c) => ({ name: c.name, count: c.nets.length, width: c.width }));

  const OPT_NAME = A.optimization || 'COMPLETION';
  const OPT = EPCB_AutoRoutingOptimization[OPT_NAME] !== undefined ? EPCB_AutoRoutingOptimization[OPT_NAME] : EPCB_AutoRoutingOptimization.COMPLETION;
  out.optimization = { name: OPT_NAME, value: OPT };
  const props = {
    optimization: OPT,
    existingPrimitiveMode: EPCB_AutoRoutingExistingPrimitiveMode.REMOVE,
    layers: signals.map((l) => l.id),
  };
  if (OPT !== EPCB_AutoRoutingOptimization.ULTRA_FAST) {
    // 非极速档才认 RoutingNets / layers / ignoreNets，也才会读板内规则与槽
    props.engineConfig = undefined;
  } else {
    props.engineConfig = { layers: signals.map((l, i) => ({ id: l.id, dir: i === 0 ? 'V' : 'H' })), classes };
  }
  if (Array.isArray(A.routingNets)) props.RoutingNets = A.routingNets;
  if (Array.isArray(A.ignoreNets)) props.ignoreNets = A.ignoreNets;

  const job = await eda.pcb_Document.startAutoRouting(props);
  out.jobId = job && (job.jobId || job.id);
  if (!out.jobId) { out.error = 'NO_JOB_ID'; out.jobRaw = job; return out; }

  let status = null; let waited = 0; const trace = [];
  while (waited < MAXWAIT) {
    status = await eda.pcb_Document.getAutoJobStatus(out.jobId).catch((e) => ({ error: e.message }));
    trace.push({ t: waited, state: status && (status.state || status.status), progress: status && status.progress });
    const st = String((status && (status.state || status.status)) || '');
    if (/complet|done|finish|success/i.test(st)) break;
    if (/fail|error|cancel/i.test(st)) { out.error = 'JOB_' + st; break; }
    await new Promise((r) => setTimeout(r, POLL * 1000));
    waited += POLL;
  }
  out.status = status;
  out.trace = trace.slice(-8);
  out.waitedSec = waited;

  const log = await eda.pcb_Document.getAutoJobLog(out.jobId).catch((e) => 'ERR:' + e.message);
  out.jobLog = log;

  const after = {
    tracks: (await eda.pcb_PrimitivePolyline.getAll()).length,
    vias: (await eda.pcb_PrimitiveVia.getAll()).length,
  };
  out.after = after;

  // 飞线/未布通度量：仍同网络但未连通的连接数由 DRC/几何侧再核，这里先给走线数与网络长度
  const netsInfo = await eda.pcb_Net.getAllNets().catch(() => []);
  out.netsWithLength = Array.isArray(netsInfo) ? netsInfo.filter((n) => Number(n.length) > 0).length : null;
  out.netsTotal = Array.isArray(netsInfo) ? netsInfo.length : null;

  let saved = null;
  if (DO_SAVE && after.tracks > 0) saved = await eda.pcb_Document.save();
  out.saved = saved;
  out.ok = after.tracks > 0;
  return out;
}
return await main();
