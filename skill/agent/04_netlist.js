// stage-2 / 04：生成 Protel2 网表 → 隔离自检 → 尝试灌入原理图（飞线）→ 回读
// 设计要点：
//   1) 网表是本脚本按「位号-脚号」生成的唯一事实来源，先做隔离/短路自检，坏网表不进工程；
//   2) 灌入用 RATLINE（只画飞线、不生导线），导线交给后续走线阶段，避免自动连线连穿隔离带；
//   3) 灌入失败不等于设计错误：EDA 客户端可能因工程库绑定/窗口占用拒绝写回，
//      此时如实返回 importApplied=false，由 run.ps1 记为 WIP 并在验收表里单列，不冒充 PASS。
const A = (typeof __CLI__ !== 'undefined' && __CLI__ && __CLI__.args) || {};

// 引脚号全部取自 02_pinmap 实测：
// ESP U1 3=EN/8=VCC/9=GND/12=GPIO0/13=GPIO4/14=GPIO5/15=RXD0/16=TXD0
// CH340 U2 1=GND/2=TXD/3=RXD/4=V3/5=D+/6=D-/16=VCC
// HAW6 U5 1=ACL/2=ACN/3=+VO/5=-VO ；AMS1117 U4 1=GND/2=VOUT/3=VIN/4=VOUT
// 继电器 K1 1/2=线圈、3=COM、4=NO、5=NC（触点脚序为装配前实测项，见 docs/smt-bom.md 第六节）
// SS8050 Q1 1=B/2=E/3=C ；PC817 U3 1=LED+/2=LED-/3=E/4=C ；SS14 D1 1=K/2=A
// Type-C J1 A4B9,B4A9=VBUS / A1B12,B1A12=GND / A5=CC1 / B5=CC2 / A6,B6=D+ / A7,B7=D-
// 端子 J2/J3 1/2 ；保险丝 F1 1/2 ；压敏 RV1 1/2 ；LED1 2=A 1=K ；LED2 2=+ 1=-

const NETS = {
  // AC 强电侧（PGND 只出现在 AC 侧三条网络里）
  AC_L_IN:    ['J3-1', 'F1-1'],
  AC_L_F:     ['F1-2', 'U5-1', 'RV1-1'],
  PGND:       ['J3-2', 'U5-2', 'RV1-2'],
  LAMP_L:     ['J2-1', 'K1-3'],
  LAMP_SW:    ['J2-2', 'K1-4'],
  NC_SPARE:   ['K1-5'],

  // 隔离后的弱电侧
  V5_ISO:     ['U5-3', 'U4-3', 'C2-1', 'K1-1', 'D1-1', 'U3-4'],
  GND_S:      ['U5-5', 'U4-1', 'U1-9', 'U2-1', 'C1-2', 'C2-2', 'C3-2', 'C4-2', 'C5-2', 'C6-2',
               'J1-A1B12', 'J1-B1A12', 'U3-2', 'R3-2', 'R8-2', 'R9-2', 'LED1-1', 'LED2-1'],
  V3_3:       ['U4-2', 'U4-4', 'U1-8', 'C3-1', 'C4-1', 'C5-1', 'C6-1', 'R4-1', 'R5-1', 'R6-1'],
  CH340_V3:   ['U2-4', 'C1-1'],

  // USB 侧（VBUS 与板内 5V 严格分开）
  VBUS:       ['J1-A4B9', 'J1-B4A9', 'U2-16'],
  USB_DP:     ['U2-5', 'J1-A6', 'J1-B6'],
  USB_DN:     ['U2-6', 'J1-A7', 'J1-B7'],
  CC1:        ['J1-A5', 'R8-1'],
  CC2:        ['J1-B5', 'R9-1'],

  // 串口 / 启动
  ESP_RX:     ['U2-2', 'U1-15'],
  ESP_TX:     ['U2-3', 'U1-16'],
  EN_NET:     ['U1-3', 'R4-2'],
  BOOT_NET:   ['U1-12', 'R5-2'],

  // 光耦 → 三极管 → 继电器
  RELAY_CTRL: ['U1-13', 'R1-1'],
  OPTO_LED:   ['R1-2', 'U3-1'],
  Q1_BASE:    ['U3-3', 'R2-1'],
  Q1_B:       ['R2-2', 'R3-1', 'Q1-1'],
  COIL_L:     ['Q1-3', 'K1-2', 'D1-2'],

 // 指示灯
  LED1_PWR:   ['R6-2', 'LED1-2'],
  RELAY_LED:  ['U1-14', 'R7-1'],
  LED2_A:     ['R7-2', 'LED2-2'],
};

// ---- 1 隔离约束自检（CL-15 / NG-09），坏网表根本不该进工程 ----
const set = (n) => new Set(NETS[n]);
const PGND = set('PGND'), GNDS = set('GND_S');
const inter = [...PGND].filter((p) => GNDS.has(p));
if (inter.length) throw new Error('ASSERT_FAIL CL15_PGND_GND_SHORT ' + JSON.stringify(inter));
const vbusShort = [...set('VBUS')].filter((p) => set('V5_ISO').has(p));
if (vbusShort.length) throw new Error('ASSERT_FAIL NG09_VBUS_V5_SHORT ' + JSON.stringify(vbusShort));

// ---- 2 同一引脚不得出现在两个网络（短路）----
const seen = new Map(), dupPin = [];
for (const [name, list] of Object.entries(NETS)) {
  for (const p of list) {
    if (seen.has(p)) dupPin.push(p + ' in ' + seen.get(p) + ' & ' + name);
    else seen.set(p, name);
  }
}
if (dupPin.length) throw new Error('ASSERT_FAIL PIN_IN_TWO_NETS ' + JSON.stringify(dupPin));

// ---- 3 生成 Protel2 网络段 ----
const netBlocks = Object.entries(NETS)
  .map(([name, list]) => '(\r\n' + name + '\r\n' + list.join('\r\n') + '\r\n)')
  .join('\r\n') + '\r\n';
const pinRefCount = Object.values(NETS).reduce((a, b) => a + b.length, 0);

// ---- 4 组装完整网表：沿用工程导出的器件段（含 Unique ID / 封装 / 料号），只替换网络段 ----
let base = '';
let importApplied = false;
let importStatus = 'NOT_ATTEMPTED';
let importDetail = null;
try {
  const raw = await eda.sch_Netlist.getNetlist('Protel2');
  if (raw && raw.length) {
    const lines = raw.split(/\r?\n/);
    let last = -1;
    for (let i = 0; i < lines.length; i++) { if (lines[i].trim() === ']') last = i; }
    base = last >= 0 ? lines.slice(0, last + 1).join('\r\n') : '';
  }
} catch (e) { importDetail = 'getNetlist: ' + String(e && e.message || e); }

const fullText = base ? base + '\r\n' + netBlocks : netBlocks;

if (!base) {
  importStatus = 'SKIPPED_NO_COMPONENT_SECTION';
} else {
  try {
    importApplied = await eda.sch_Netlist.setNetlist('Protel2', fullText, ESCH_NetlistImportNetType.RATLINE);
    importStatus = importApplied ? 'APPLIED' : 'REJECTED_BY_CLIENT';
  } catch (e) {
    importStatus = 'ERROR';
    importDetail = String(e && e.message || e);
  }
}

// ---- 5 回读（仅在灌入成功时作为证据；失败时保留说明）----
let readbackNetCount = 0;
if (importApplied) {
  await new Promise((r) => setTimeout(r, 1200));
  const after = await eda.sch_Netlist.getNetlist('Protel2').catch(() => '');
  readbackNetCount = ((after || '').match(/^\(\r?\n/gm) || []).length;
}

return {
  stage: 'netlist', ok: true,
  netCount: Object.keys(NETS).length,
  pinRefCount,
  netNames: Object.keys(NETS),
  isolation: { pgndPins: PGND.size, gndSPins: GNDS.size, intersection: 0, cl15: 'PASS', ng09: 'PASS' },
  importApplied, importStatus, importDetail,
  readbackNetCount,
  componentSectionBytes: base.length,
  netlistText: fullText,
};
