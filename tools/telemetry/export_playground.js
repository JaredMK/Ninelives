// TelemetryDeck → local export, run INSIDE the dashboard's Playground page.
//
// Why this exists: TelemetryDeck's HTTP API (and personal access tokens) are
// paid-plan only, but the dashboard's Explore → Playground runs the same
// `scan` query type for free. This script drives the Playground's JSON
// editor, pages through every raw signal for the app, and puts a compact
// dictionary-encoded dump on the clipboard. Nothing but signal rows leaves
// the tab; the session token is never read.
//
// HOW TO RUN (≈2–3 minutes for ~10k signals):
//   1. Chrome, logged into https://dashboard.telemetrydeck.com →
//      shoulda said same → Explore → Playground → click "JSON Editor".
//      Keep this tab VISIBLE in the foreground the whole time (Chrome throttles
//      timers in hidden tabs to once a minute and the export crawls).
//   2. DevTools (⌥⌘I) → Console → paste this whole file → Enter.
//   3. Watch `tdExport.status()` — when it prints "done", an orange
//      COPY EXPORT button sits top-left of the page. Click it.
//   4. In a terminal:
//        pbpaste > tools/telemetry/data/export_$(date +%F).enc.txt
//        python3 tools/telemetry/load.py
//        python3 tools/telemetry/report.py > tools/telemetry/reports/report_$(date +%F).md
//
// Adjust FROM below if the app ever moves off the 2026-08-01 epoch (keep it
// fixed otherwise — every export is a full dump from the epoch and the loader
// replaces the table wholesale, so the files stay comparable).
(async function () {
  const APP_ID = '8FC986B9-0F2C-44AA-8ED2-F95676B952FE';
  const FROM = '2026-08-01T00:00:00.000';
  const TO = new Date(Date.now() + 86400000).toISOString().slice(0, 10) + 'T23:59:59.';
  const PAGE = 1000;
  const COLS = ['__time', 'clientUser', 'sessionID', 'type', 'count', 'payload',
    'TelemetryDeck.AppInfo.versionAndBuildNumber', 'TelemetryDeck.RunContext.isTestFlight',
    'TelemetryDeck.RunContext.isDebug', 'TelemetryDeck.RunContext.isSimulator',
    'TelemetryDeck.Device.modelName', 'TelemetryDeck.Device.systemVersion',
    'TelemetryDeck.Retention.distinctDaysUsed'];
  // Payload keys the SDK adds on every signal — dropped; the ones we need
  // ride the dedicated columns above.
  const SDK = new Set(['TelemetryDeck.API.Ingest.version', 'telemetryAPIVersion', 'type', '_platform',
    '_telemetryClientVersion', 'appLanguage', 'appVersion', 'architecture', 'buildNumber', 'isAppStore',
    'isDebug', 'isSimulator', 'isTestFlight', 'locale', 'majorSystemVersion', 'majorMinorSystemVersion',
    'modelName', 'operatingSystem', 'preferredLanguage', 'region', 'systemVersion', 'targetEnvironment',
    'dataSource', 'sessionID', 'clientUser', 'appID', 'receivedAt', 'isTestMode']);

  // --- the CodeMirror 6 editor behind the JSON tab -------------------------
  const content = document.querySelector('.cm-content');
  if (!content) throw new Error('open Explore → Playground → JSON Editor first');
  const findView = (o, d, seen) => {
    if (!o || typeof o !== 'object' || d > 4 || seen.has(o)) return null;
    seen.add(o);
    if (typeof o.dispatch === 'function' && o.state && o.state.doc) return o;
    for (const k of Object.keys(o)) { const r = findView(o[k], d + 1, seen); if (r) return r; }
    return null;
  };
  const view = findView(content.cmTile || content.cmView, 0, new Set());
  if (!view) throw new Error('could not reach the editor view (CodeMirror changed?)');
  const setDoc = (t) => view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: t } });

  // The Playground renders every row into a table; 1000 rows × 13 columns
  // freezes the tab for tens of seconds. Hide it — we read the response.
  const css = document.createElement('style');
  css.textContent = 'table{display:none !important}';
  document.head.appendChild(css);

  // --- intercept the Playground's own fetch to read scan responses ---------
  const waiters = [];
  const of = window.fetch;
  window.fetch = async function (u, o) {
    const r = await of.apply(this, arguments);
    try {
      if (String(u).includes('/query/tql')) {
        const body = o && typeof o.body === 'string' ? JSON.parse(o.body) : null;
        if (body && body.queryType === 'scan') {
          r.clone().json().then(j => { for (const w of waiters.splice(0)) w({ q: body, res: j }); }).catch(() => {});
        }
      }
    } catch (e) {}
    return r;
  };

  // The Playground caches identical queries (no fetch on a repeat), so every
  // query gets a unique end-millisecond.
  let nonce = 0;
  const runScan = (offset, testMode) => {
    nonce++;
    const interval = FROM + '/' + TO + String(999 - (nonce % 900)).padStart(3, '0');
    const q = { queryType: 'scan', columns: COLS, limit: PAGE, offset, order: 'ascending', granularity: 'all',
      filter: { type: 'selector', dimension: 'appID', value: APP_ID }, intervals: [interval], testMode };
    const match = x => x.q.offset === offset && x.q.limit === PAGE && x.q.testMode === testMode
      && x.q.intervals && x.q.intervals[0] === interval && x.q.columns && x.q.columns.length === COLS.length;
    const p = new Promise(res => { const w = x => { if (match(x)) res(x); else waiters.push(w); }; waiters.push(w); });
    setDoc(JSON.stringify(q));
    return p.then(x => {
      if (x.res && x.res.error) throw new Error(x.res.reason);
      return (Array.isArray(x.res) ? x.res : []).flatMap(s => s.events || []);
    });
  };

  // --- collect every page, both test-mode halves ----------------------------
  const st = window.tdExport = { phase: 'starting', log: [], rows: 0, status() { console.log(this.phase, this.log.slice(-3)); } };
  const pages = {};
  for (const tm of [false, true]) {
    for (let offset = 0; ; offset += PAGE) {
      st.phase = `testMode=${tm} offset=${offset}`;
      const rows = await runScan(offset, tm);
      pages[`${tm}:${offset}`] = rows;
      st.log.push({ tm, offset, n: rows.length });
      st.rows += rows.length;
      if (rows.length < PAGE) break;
    }
  }
  setDoc(JSON.stringify({ queryType: 'scan', columns: ['type'], limit: 1, granularity: 'all',
    intervals: [FROM + '/' + TO + '999'], testMode: true }));

  // --- encode: td-scan-enc-v1 (header line + one JSON array per row) --------
  const dict = [], idx = new Map();
  const D = s => { s = s == null ? '' : String(s); let i = idx.get(s); if (i === undefined) { i = dict.length; dict.push(s); idx.set(s, i); } return i; };
  const users = [], uidx = new Map(), sess = [], sidx = new Map(), runs = [], ridx = new Map(), rows = [];
  for (const key of Object.keys(pages)) {
    const tm = key.startsWith('true') ? 1 : 0;
    for (const r of pages[key]) {
      let u = uidx.get(r.clientUser); if (u === undefined) { u = users.length; users.push(String(r.clientUser)); uidx.set(r.clientUser, u); }
      let s = sidx.get(r.sessionID); if (s === undefined) { s = sess.length; sess.push(String(r.sessionID)); sidx.set(r.sessionID, s); }
      const pl = [];
      for (const kv of (r.payload || [])) {
        const i = kv.indexOf(':'); const k = i < 0 ? kv : kv.slice(0, i); let v = i < 0 ? '' : kv.slice(i + 1);
        if (SDK.has(k) || k.startsWith('TelemetryDeck.')) continue;
        if (k === 'run_id' && v !== 'none') { let ri = ridx.get(v); if (ri === undefined) { ri = runs.length; runs.push(v); ridx.set(v, ri); } v = 'r' + ri; }
        pl.push(D(k), D(v));
      }
      rows.push([Math.round((r.__time - Date.parse(FROM + 'Z')) / 3600000), u, s, D(r.type), r.count == null ? 1 : r.count, tm,
        D(r['TelemetryDeck.AppInfo.versionAndBuildNumber']), D(r['TelemetryDeck.RunContext.isTestFlight']),
        D(r['TelemetryDeck.RunContext.isDebug']), D(r['TelemetryDeck.RunContext.isSimulator']),
        D(r['TelemetryDeck.Device.modelName']), D(r['TelemetryDeck.Device.systemVersion']),
        D(r['TelemetryDeck.Retention.distinctDaysUsed']), pl]);
    }
  }
  rows.sort((a, b) => a[0] - b[0] || a[1] - b[1] || a[2] - b[2]);
  const header = { format: 'td-scan-enc-v1', exportedAt: new Date().toISOString(), appID: APP_ID,
    epoch: FROM + 'Z', dict, users, sess, runs };
  const text = JSON.stringify(header) + '\n' + rows.map(r => JSON.stringify(r)).join('\n');

  // --- the copy button (execCommand needs a real click) ---------------------
  document.querySelectorAll('#tdcopy').forEach(e => e.remove());
  const b = document.createElement('button');
  b.id = 'tdcopy'; b.textContent = `COPY EXPORT (${rows.length} rows)`;
  Object.assign(b.style, { position: 'fixed', left: '0', top: '0', zIndex: 999999, width: '260px', height: '60px',
    background: '#f60', color: '#fff', fontSize: '18px' });
  b.onclick = () => {
    const ta = document.createElement('textarea'); ta.value = text; ta.style.position = 'fixed';
    document.body.appendChild(ta); ta.focus(); ta.select();
    const ok = document.execCommand('copy'); ta.remove();
    b.textContent = ok ? `COPIED ${text.length} chars — now pbpaste` : 'COPY FAILED (tab must be focused)';
  };
  document.body.appendChild(b);
  st.phase = 'done';
  console.log(`export ready: ${rows.length} rows, ${users.length} installs, ${runs.length} runs → click COPY EXPORT`);
})();
