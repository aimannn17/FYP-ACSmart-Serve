// =====================================================
// AC SMART SERVE – end-to-end acceptance tests A–G (spec section 13)
//
//   * Firestore emulator (port 8086) with the REAL firestore.rules
//   * the REAL payment server (functions/index.js + period.js) running
//     in this process against the emulator; ToyyibPay is a fake that
//     answers createBill / getBillTransactions
//   * every app write is the Dart app's write (dart_port.mjs), sent by a
//     signed-in test user (customer A..., technician T1/T2, admin)
//
// Run: npm test   (see README.md)
// =====================================================

import { createRequire } from 'node:module';
import { readFileSync, writeFileSync, appendFileSync } from 'node:fs';
import { format } from 'node:util';
import { createHash } from 'node:crypto';

// ---------- payment server environment (before index.js is loaded) ----------
process.env.GCLOUD_PROJECT = 'ac-smart-serve-test';
process.env.GOOGLE_CLOUD_PROJECT = 'ac-smart-serve-test';
process.env.FIRESTORE_EMULATOR_HOST = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8086';
process.env.TOYYIB_SECRET_KEY = 'test-secret-key';
process.env.TOYYIB_CATEGORY_CODE = 'testcat';
process.env.TOYYIB_BASE_URL = 'https://dev.toyyibpay.com';
const LOG = 'server.log';
writeFileSync(LOG, '');
for (const k of ['debug', 'info', 'warn', 'error']) console[k] = (...a) => appendFileSync(LOG, `[${k}] ${format(...a)}\n`);

// ---------- fake ToyyibPay ----------
const BASE = process.env.TOYYIB_BASE_URL;
const realFetch = globalThis.fetch;
const toyyib = { bills: new Map(), seq: 0, calls: [] };
globalThis.fetch = async (url, init = {}) => {
  const u = String(url);
  if (!u.startsWith(BASE)) return realFetch(url, init);
  const fields = Object.fromEntries(new URLSearchParams(String(init.body || '')));
  const path = u.slice(BASE.length);
  toyyib.calls.push({ path, fields });
  if (path === '/index.php/api/createBill') {
    if (fields.userSecretKey !== 'test-secret-key' || fields.categoryCode !== 'testcat') return new Response('[KEY-DID-NOT-EXIST]');
    const code = `tb${String(++toyyib.seq).padStart(5, '0')}k`;
    toyyib.bills.set(code, { fields, txs: [] });
    return new Response(JSON.stringify([{ BillCode: code }]));
  }
  if (path === '/index.php/api/getBillTransactions') {
    const b = toyyib.bills.get(fields.billCode);
    // Like ToyyibPay: no transactions without the owner's Secret Key.
    if (fields.userSecretKey !== 'test-secret-key') return new Response(JSON.stringify([]));
    return new Response(JSON.stringify(b ? b.txs : []));
  }
  return new Response('Not found', { status: 404 });
};
/** The bank's answer for the bill of [paymentId]: '1' paid, '2' pending, '3' failed. */
function bank(paymentId, status, amountRM) {
  const hit = [...toyyib.bills].find(([, b]) => b.fields.billExternalReferenceNo === paymentId);
  if (!hit) throw new Error(`no ToyyibPay bill for payment ${paymentId}`);
  const [code, b] = hit;
  b.txs.push({
    billName: b.fields.billName, billpaymentStatus: status,
    billpaymentAmount: amountRM ?? (Number(b.fields.billAmount) / 100).toFixed(2),
    billpaymentInvoiceNo: status === '1' ? `TP${code.toUpperCase()}${b.txs.length}` : '',
    billpaymentChannel: b.fields.billPaymentChannel === '1' ? 'Credit Card' : 'FPX', billPaymentDate: new Date().toISOString(),
    billExternalReferenceNo: paymentId,
  });
  return { code, fields: b.fields };
}
const billOf = (paymentId) => [...toyyib.bills.values()].find((b) => b.fields.billExternalReferenceNo === paymentId);

// ---------- the real server code ----------
const require = createRequire(import.meta.url);
const SERVER_DIR = process.env.E2E_SERVER_DIR || '.';
const fns = require(`${SERVER_DIR}/index.js`);
const period = require(`${SERVER_DIR}/period.js`);
const { getFirestore, Timestamp: ATs, FieldValue: AFV } = require('firebase-admin/firestore');
const adb = getFirestore();

const { initializeTestEnvironment } = await import('@firebase/rules-unit-testing');
const fs = await import('firebase/firestore');
const { doc, getDoc, getDocs, setDoc, updateDoc, collection, query, where, writeBatch, runTransaction, serverTimestamp, arrayUnion, Timestamp } = fs;
const app = await import('./dart_port.mjs');
const { ActionNotAllowed } = app;

const env = await initializeTestEnvironment({
  projectId: 'ac-smart-serve-test',
  firestore: { rules: readFileSync(process.env.E2E_RULES || 'firestore.rules', 'utf8'), host: '127.0.0.1', port: 8086 },
});
// (a run right after another one in the same emulator can see a cancelled stream once)
for (let i = 1; ; i++) {
  try { await env.clearFirestore(); break; } catch (e) { if (i >= 6) throw e; await new Promise((r) => setTimeout(r, 1000 * i)); }
}

// ---------- tiny test kit ----------
const results = [];
let section = '';
async function check(name, fn) {
  try {
    const extra = await fn();
    results.push({ section, name, ok: true });
    console.log(`PASS ${section} ${name}${typeof extra === 'string' ? ` (${extra})` : ''}`);
  } catch (e) {
    results.push({ section, name, ok: false, why: e.message });
    console.log(`FAIL ${section} ${name} — ${String(e.message).split('\n')[0].slice(0, 400)}`);
  }
}
const ok = (c, msg) => { if (!c) throw new Error(msg); };
const eq = (a, b, what) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${what}: expected ${JSON.stringify(b)}, got ${JSON.stringify(a)}`); };
async function denied(p) {
  try { await p; } catch (e) {
    if (e.code === 'permission-denied' || /PERMISSION_DENIED/.test(e.message)) return 'rules refused';
    throw new Error(`expected PERMISSION_DENIED, got ${e.code || e.name}: ${e.message}`);
  }
  throw new Error('expected PERMISSION_DENIED but the write/read was ALLOWED');
}
async function refusedByServer(p, code, re) {
  try { await p; } catch (e) {
    if (e.code !== code) throw new Error(`expected HttpsError ${code}, got ${e.code}: ${e.message}`);
    if (re && !re.test(e.message)) throw new Error(`unexpected message: ${e.message}`);
    return `${code}: ${e.message}`;
  }
  throw new Error(`expected HttpsError ${code} but the call succeeded`);
}
async function notAllowed(p, re) {
  try { await p; } catch (e) {
    if (!(e instanceof ActionNotAllowed)) throw new Error(`expected ActionNotAllowed, got ${e.code || e.name}: ${e.message}`);
    if (re && !re.test(e.message)) throw new Error(`unexpected message: ${e.message}`);
    return e.message;
  }
  throw new Error('expected ActionNotAllowed but it succeeded');
}
const A_ = async (path) => { const s = await adb.doc(path).get(); return s.exists ? s.data() : null; };
const ms = (t) => (t && typeof t.toMillis === 'function' ? t.toMillis() : t instanceof Date ? t.getTime() : null);
const DAY = 864e5;
const later = (days) => new Date(Date.now() + days * DAY);

// ---------- people ----------
const ADMIN = { uid: 'admin1', name: 'Admin Siti', role: 'admin' };
const A = { uid: 'custA', name: 'Aina', role: 'customer' };
const B = { uid: 'custB', name: 'Ben', role: 'customer' };
const C = { uid: 'custC', name: 'Chong', role: 'customer' };
const D = { uid: 'custD', name: 'Devi', role: 'customer' };
const E = { uid: 'custE', name: 'Ezra', role: 'customer' };
const Y = { uid: 'custY', name: 'Yusof', role: 'customer' };
const M = { uid: 'custM', name: 'Mei', role: 'customer' };
const N = { uid: 'custN', name: 'Nora', role: 'customer' };
const O = { uid: 'custO', name: 'Omar', role: 'customer' };
const T1 = { uid: 'tech1', name: 'Tariq', role: 'technician' };
const T2 = { uid: 'tech2', name: 'Umar', role: 'technician' };
const email = (uid) => `${uid}@example.com`;
const db = {};
for (const p of [ADMIN, A, B, C, D, E, Y, M, N, O, T1, T2]) db[p.uid] = env.authenticatedContext(p.uid, { email: email(p.uid) }).firestore();
const call = (fn, who, data) => fns[fn].run({ data, auth: { uid: who.uid, token: { email: email(who.uid) } }, rawRequest: { headers: {} } });
function fakeRes() {
  return { statusCode: 200, headersSent: false, body: '', headers: {}, status(c) { this.statusCode = c; return this; }, set(k, v) { this.headers[k] = v; return this; }, send(b) { this.body = b; this.headersSent = true; return this; }, on() {} };
}
/** ToyyibPay's callback hash: MD5(secret + status + order_id + refno + 'ok'). */
const toyyibHash = (status, orderId, refno, secret = 'test-secret-key') => createHash('md5').update(`${secret}${status}${orderId}${refno}ok`).digest('hex');
async function callback(paymentId, over = {}) {
  const res = fakeRes();
  const code = ([...toyyib.bills].find(([, b]) => b.fields.billExternalReferenceNo === paymentId) || [''])[0];
  const body = { refno: 'TP1', status: '1', reason: 'Approved', order_id: paymentId, billcode: code, amount: '', ...over };
  if (!('hash' in over)) body.hash = toyyibHash(body.status, paymentId, body.refno);
  await fns.toyyibCallback({ method: 'POST', body, query: {}, headers: {}, get: () => undefined, header: () => undefined }, res);
  return res;
}
async function returnPage(paymentId) {
  const res = fakeRes();
  await fns.toyyibReturn({ method: 'GET', body: {}, query: { order_id: paymentId, status_id: '1' }, headers: {}, get: () => undefined, header: () => undefined }, res);
  return res;
}
const daily = () => fns.dailyChecks.run({ scheduleTime: new Date().toISOString(), jobName: 'dailyChecks' });

const SEL = { unit: 'No. 12', street: 'Jalan Mawar 3', area: 'Taman Bunga Raya', postcode: '43000', city: 'Kajang', state: 'Selangor' };
const KL = { unit: 'A-3-5', street: 'Jalan Ampang', area: 'Ampang Hilir', postcode: '55000', city: 'Kuala Lumpur', state: 'W.P. Kuala Lumpur' };
const JHR = { unit: 'No. 5', street: 'Jalan Bakar Batu', area: 'Taman Sentosa', postcode: '80150', city: 'Johor Bahru', state: 'Johor' };
const addressOf = { custA: SEL, custB: SEL, custC: SEL, custD: JHR, custE: SEL, custY: KL, custM: KL, custN: KL, custO: SEL };
const jpeg = (n = 3000) => Uint8Array.from({ length: n }, (_, i) => (i === 0 ? 0xff : i === 1 ? 0xd8 : (i * 7) % 256));

let settings; // Dart CareSettings view of settings/plans
const ac = {}; // AC unit ids by label

// ---------- job helpers (the screens' button presses) ----------
async function book(cust, acLabel, issue = 'General service + repair', extra = {}) {
  const acId = ac[acLabel];
  const acName = (await A_(`airConditioners/${acId}`)).name;
  const address = extra.address || addressOf[cust.uid];
  return app.createRequest(db[cust.uid], cust, {
    phone: '0123456789', issue, location: app.addressText(address), description: 'Not cold, noisy fan', preferredAt: later(2),
    airConditionerId: acId, airConditionerName: acName, address, extraOverride: extra.extraOverride || null,
  });
}
async function assignAndStart(reqId, tech = T1, { photos = true } = {}) {
  await app.assign(db.admin1, ADMIN, reqId, { technicianId: tech.uid, technicianName: tech.name });
  await app.accept(db[tech.uid], tech, reqId);
  await app.setStatus(db[tech.uid], tech, reqId, 'In Progress');
  if (photos) await uploadPhotos(reqId, tech);
}
async function uploadPhotos(reqId, tech = T1) {
  const r = await app.readRequest(db[tech.uid], reqId);
  await app.uploadPhoto(db[tech.uid], tech, r, 'before', jpeg(3000));
  await app.uploadPhoto(db[tech.uid], tech, r, 'after', jpeg(3200));
}
async function complete(reqId, chargeFields, tech = T1, hooks = {}) {
  const charges = app.quoteInput(chargeFields);
  const r = await app.readRequest(db[tech.uid], reqId);
  return app.completeService(db[tech.uid], tech, reqId, { reportData: app.reportDataFor(r, charges), charges, hooks });
}
/** A modified app: claim plan benefits the customer does not have, totals kept consistent. */
function claim(mut) {
  return (q, ctx) => {
    mut(q.amountsMap, ctx);
    const m = q.amountsMap;
    m.totalSen = m.generalSen + m.labourSen + m.partsSen + m.gasSen + m.otherSen + m.transportSen - m.coveredGeneralSen - m.coveredWorkmanshipSen - m.discountSen - m.transportWaivedSen;
    q.totalSen = m.totalSen;
    q.planId = m.planId;
    q.freeService = m.freeService;
  };
}
const notesFor = async (who) => (await getDocs(query(collection(db[who.uid], 'notifications'), where('recipientId', '==', who.uid)))).docs.map((d) => ({ id: d.id, ...d.data() }));
/** A seeded subscription document as the payment server would have saved it after a payment at [payAt]. */
async function seedSub(cust, planId, units, payAt, { existing = null, extra = {} } = {}) {
  const plan = settings.plan(planId);
  const p = period.nextPeriod(existing, { name: plan.name, priceSen: plan.priceSen }, planId, units, payAt, 30);
  const data = { ...p, customerId: cust.uid, customerName: cust.name, paymentId: `seed_${cust.uid}`, paidVia: 'ToyyibPay', sandbox: true, ...extra };
  for (const k of ['startedAt', 'periodStart', 'expiresAt', 'yearStart', 'yearEnd']) data[k] = ATs.fromDate(p[k]);
  await adb.doc(`subscriptions/${cust.uid}`).set(data);
  return p;
}

// =====================================================================
section = 'SETUP';
// =====================================================================
await env.withSecurityRulesDisabled(async (ctx) => {
  // Admin accounts are made in the Firebase console (nobody can sign up as admin).
  await setDoc(doc(ctx.firestore(), 'users/admin1'), { role: 'admin', name: ADMIN.name, email: email('admin1'), phone: '0300000000' });
});
await check('admin app start-up saves the default plans (CareService.ensureSettings)', async () => {
  eq(await app.ensureSettings(db.admin1, ADMIN), true, 'created');
  eq(await app.ensureSettings(db.admin1, ADMIN), false, 'second start');
  settings = await app.loadSettings(db.custA);
  ok(settings.exists, 'settings/plans missing');
});
await check('customers and technicians sign up (AccountService.createProfile), admin approves T1/T2', async () => {
  for (const p of [A, B, C, D, E, Y, M, N, O]) ok(await app.createProfile(db[p.uid], { uid: p.uid, name: p.name, email: email(p.uid), phone: '012-3456789', role: 'customer', address: addressOf[p.uid] }), p.uid);
  for (const t of [T1, T2]) ok(await app.createProfile(db[t.uid], { uid: t.uid, name: t.name, email: email(t.uid), phone: '019-8765432', role: 'technician' }), t.uid);
  await denied(getDocs(query(collection(db.tech1, 'serviceRequests'), where('technicianId', '==', 'tech1'))));
  await app.approveTechnician(db.admin1, ADMIN, 'tech1');
  await app.approveTechnician(db.admin1, ADMIN, 'tech2');
  eq((await A_('technicians/tech1')).approvalStatus, 'approved', 'tech1');
});
await check('customers add their AC units (AcControlService.addUnit)', async () => {
  const units = [[A, 'A1', 'Living room'], [A, 'A2', 'Bedroom'], [B, 'B1', 'Office'], [C, 'C1', 'Master bedroom'], [D, 'D1', 'Hall'], [D, 'D2', 'Kitchen'],
    [E, 'E1', 'Study'], [Y, 'Y1', 'Lounge'], [M, 'M1', 'Room 1'], [M, 'M2', 'Room 2'], [N, 'N1', 'Room 1'], [N, 'N2', 'Room 2'], [O, 'O1', 'Hall']];
  for (const [p, label, name] of units) ac[label] = await app.addUnit(db[p.uid], p, { name, location: 'Home', brand: 'Daikin' });
  return `${units.length} units`;
});

// =====================================================================
section = 'A';
// =====================================================================
let payA1, subA, jobA1, jobA2, doneA1, doneA2;
await check('A1 customer subscribes to Basic: createToyyibBill makes a pending RM15.00 FPX bill (price from settings, not the app)', async () => {
  const r = await call('createToyyibBill', A, { planId: 'basic', unitIds: [ac.A1], channel: 'fpx' });
  payA1 = r.paymentId;
  eq(r.reused, false, 'reused');
  const p = await A_(`payments/${payA1}`);
  eq([p.kind, p.status, p.amountSen, p.planId, p.unitIds, p.channel, p.gateway], ['subscription', 'pending', 1500, 'basic', [ac.A1], 'fpx', 'ToyyibPay'], 'payment');
  const bill = billOf(payA1);
  eq([bill.fields.billAmount, bill.fields.billPaymentChannel, bill.fields.billTo, bill.fields.billEmail], ['1500', '0', 'Aina', email('custA')], 'ToyyibPay createBill');
  eq(r.paymentUrl, `${BASE}/${p.billCode}`, 'paymentUrl');
  ok(!(await A_(`subscriptions/${A.uid}`)), 'plan must NOT be active before payment');
});
await check('A2 pressing Pay again with the same method gives the SAME open bill', async () => {
  const r = await call('createToyyibBill', A, { planId: 'basic', unitIds: [ac.A1], channel: 'fpx' });
  eq([r.paymentId, r.reused], [payA1, true], 'reuse');
});
await check('A3 checkToyyibPayment while the bank still shows pending -> pending, no plan', async () => {
  bank(payA1, '2');
  eq((await call('checkToyyibPayment', A, { paymentId: payA1 })).status, 'pending', 'status');
  ok(!(await A_(`subscriptions/${A.uid}`)), 'plan must not exist');
});
await check('A4 ToyyibPay pays -> toyyibCallback verifies -> plan Active with correct period, year and units', async () => {
  bank(payA1, '1', '15.00');
  const res = await callback(payA1);
  eq([res.statusCode, res.body], [200, 'OK'], 'callback answer');
  const p = await A_(`payments/${payA1}`);
  eq(p.status, 'paid', 'payment status');
  ok(p.invoiceNo, 'invoiceNo');
  subA = await A_(`subscriptions/${A.uid}`);
  eq([subA.status, subA.planId, subA.plan, subA.monthlySen, subA.coveredUnitIds, subA.paymentId, subA.paidVia], ['Active', 'basic', 'Basic Care', 1500, [ac.A1], payA1, 'ToyyibPay'], 'subscription');
  const start = subA.periodStart.toDate();
  eq(ms(subA.expiresAt) - ms(subA.periodStart), 30 * DAY, 'expiresAt - periodStart');
  ok(Math.abs(Date.now() - start.getTime()) < 60e3, 'periodStart is now');
  // The Dart CareService.nextPeriod gives exactly the same fields (C1).
  const dart = app.nextPeriod({ existing: null, plan: settings.plan('basic'), units: [{ id: ac.A1, name: 'Living room' }], now: start, settings });
  for (const k of ['planId', 'plan', 'price', 'monthlySen', 'coveredUnits', 'coveredUnitIds', 'status', 'startDate', 'nextPaymentDate', 'yearKey', 'nextYearKey', 'autoRenew']) eq(subA[k], dart[k], `${k} (server vs Dart)`);
  for (const k of ['startedAt', 'periodStart', 'expiresAt', 'yearStart', 'yearEnd']) eq(ms(subA[k]), ms(dart[k]), `${k} (server vs Dart)`);
  eq(subA.yearKey, period.yearKeyOf(start), 'yearKey');
  eq(ms(subA.yearEnd), period.addMonths(start, 12).getTime(), 'yearEnd = yearStart + 12 months');
  eq(subA.nextYearKey, period.yearKeyOf(subA.yearEnd.toDate()), 'nextYearKey');
  const n = await A_(`notifications/pay_${payA1}_custA`);
  eq(n && n.type, 'subscription_activated', 'customer notice');
  ok(await A_(`notifications/pay_${payA1}_admins`), 'admin notice');
  return `periodStart ${subA.periodStart.toDate().toISOString()}, yearKey ${subA.yearKey}, nextYearKey ${subA.nextYearKey}`;
});
await check('A5 checkToyyibPayment + a repeated callback after payment change nothing (no second month)', async () => {
  eq((await call('checkToyyibPayment', A, { paymentId: payA1 })).status, 'paid', 'status');
  await callback(payA1);
  const s = await A_(`subscriptions/${A.uid}`);
  eq([ms(s.expiresAt), ms(s.updatedAt)], [ms(subA.expiresAt), ms(subA.updatedAt)], 'unchanged');
  const page = await returnPage(payA1);
  ok(/Payment successful/.test(page.body), 'return page');
});
await check('A6 booking saves the plan (subscriberPlan Basic) and the admin sees the Basic badge', async () => {
  jobA1 = (await book(A, 'A1')).id;
  const r = (await getDoc(doc(db.admin1, 'serviceRequests', jobA1))).data();
  eq(r.subscriberPlan, { planId: 'basic', planName: 'Basic Care' }, 'subscriberPlan');
  eq(settings.plan(r.subscriberPlan.planId).priority, 0, 'priority (normal queue)');
});
await check('A7 completed eligible job: 5% discount on labour + parts, free general service used (RM180 -> RM95)', async () => {
  await assignAndStart(jobA1);
  doneA1 = await complete(jobA1, { generalQty: 1, generalUnitSen: 8000, labourSen: 6000, labourNote: 'Replace fan motor', parts: [{ description: 'Capacitor 35uF', qty: 1, unitSen: 4000 }] });
  const q = await A_(`quotations/${jobA1}`);
  eq([q.planId, q.discountPercent, q.discountSen, q.freeService, q.coveredGeneralSen, q.yearKey, q.totalSen, q.status],
    ['basic', 5, 500, true, 8000, subA.yearKey, 9500, 'Pending Payment'], 'quotation');
  const r = await A_(`serviceRequests/${jobA1}`);
  eq([r.status, r.paymentStatus, r.quotationTotalSen, r.reportId], ['Completed', 'Pending Payment', 9500, doneA1.reportId], 'request');
});
await check('A8 allowance counted on the subscription: {yearKey, used: 1} + last service date of the unit', async () => {
  const s = await A_(`subscriptions/${A.uid}`);
  eq(s.allowance[ac.A1], { yearKey: subA.yearKey, used: 1 }, 'allowance');
  eq(s.unitService[ac.A1].requestId, jobA1, 'unitService.requestId');
  ok(s.unitService[ac.A1].lastServiceAt, 'lastServiceAt');
  eq(new app.Subscription(A.uid, s).remainingFor(ac.A1, settings.plan('basic')), 0, 'remaining (Dart Subscription.remainingFor)');
});
await check('A9 no second free service in the same year: a modified app claiming it is refused, the honest quote charges it', async () => {
  jobA2 = (await book(A, 'A1', 'General service')).id;
  await assignAndStart(jobA2);
  const charges = { generalQty: 1, generalUnitSen: 8000, labourSen: 2000, labourNote: 'Drain pipe' };
  const why = await denied(complete(jobA2, charges, T1, { quote: claim((m, { sub, now }) => { m.freeService = true; m.coveredGeneralSen = 8000; m.yearKey = sub.effectiveYearKey(now); }) }));
  doneA2 = await complete(jobA2, charges);
  const q = await A_(`quotations/${jobA2}`);
  eq([q.freeService, q.coveredGeneralSen, q.discountSen, q.totalSen], [false, 0, 100, 9900], 'quotation');
  ok(q.notes.includes('No free general services are left for this AC unit this year.'), 'note shown to customer');
  eq((await A_(`subscriptions/${A.uid}`)).allowance[ac.A1].used, 1, 'allowance still 1');
  return why;
});
let jobY, subYseed;
await check('A10 after the anniversary (inside a paid month) the free service is available again, counted in nextYearKey', async () => {
  // Basic plan renewed 10 days ago; the subscription year ended 5 days ago (anniversary inside the paid month).
  const payAt = new Date(Date.now() - 10 * DAY);
  const anniversary = new Date(Date.now() - 5 * DAY);
  const ys = period.addMonths(anniversary, -12);
  const existing = { planId: 'basic', plan: 'Basic Care', status: 'Active', startedAt: ATs.fromDate(ys), yearStart: ATs.fromDate(ys), yearKey: period.yearKeyOf(ys), expiresAt: ATs.fromDate(new Date(payAt.getTime() + 60e3)) };
  subYseed = await seedSub(Y, 'basic', [{ id: ac.Y1, name: 'Lounge' }], payAt, { existing, extra: { allowance: { [ac.Y1]: { yearKey: period.yearKeyOf(ys), used: 1 } } } });
  ok(subYseed.yearKey === period.yearKeyOf(ys) && subYseed.nextYearKey === period.yearKeyOf(subYseed.yearEnd) && subYseed.yearEnd < new Date() && subYseed.expiresAt > new Date(), 'seed shape (year ended inside the paid month)');
  const sY = new app.Subscription(Y.uid, await A_(`subscriptions/${Y.uid}`));
  eq([sY.effectiveYearKey(new Date()), sY.usedFor(ac.Y1), sY.usedFor(ac.Y1, { now: new Date(Date.now() - 6 * DAY) })], [subYseed.nextYearKey, 0, 1], 'Dart usedFor before/after the anniversary');
  eq(period.effectiveYearKey(await A_(`subscriptions/${Y.uid}`), new Date()), subYseed.nextYearKey, 'period.js effectiveYearKey');
  jobY = (await book(Y, 'Y1', 'General service')).id;
  await assignAndStart(jobY);
  const charges = { generalQty: 1, generalUnitSen: 8000 };
  // A modified app that still counts it in the OLD year is refused.
  await denied(complete(jobY, charges, T1, { quote: claim((m) => { m.yearKey = subYseed.yearKey; }), sub: (u) => ({ ...u, [`allowance.${ac.Y1}`]: { yearKey: subYseed.yearKey, used: 2 } }) }));
  await complete(jobY, charges);
  const q = await A_(`quotations/${jobY}`);
  eq([q.freeService, q.yearKey, q.totalSen], [true, subYseed.nextYearKey, 0], 'quotation');
  eq((await A_(`subscriptions/${Y.uid}`)).allowance[ac.Y1], { yearKey: subYseed.nextYearKey, used: 1 }, 'allowance in the new year');
  eq((await A_(`serviceRequests/${jobY}`)).paymentStatus, 'No Payment Needed', 'RM0 job');
  return `old year ${subYseed.yearKey} -> new year ${subYseed.nextYearKey}`;
});
await check('A11 an OLD plan document (no yearEnd / nextYearKey) keeps counting in yearKey (rolls only at a payment)', async () => {
  // Same seed as A10 but saved the old way: without yearEnd / nextYearKey.
  const payAt = new Date(Date.now() - 10 * DAY);
  const ys = period.addMonths(new Date(Date.now() - 5 * DAY), -12);
  const existing = { planId: 'basic', plan: 'Basic Care', status: 'Active', startedAt: ATs.fromDate(ys), yearStart: ATs.fromDate(ys), yearKey: period.yearKeyOf(ys), expiresAt: ATs.fromDate(new Date(payAt.getTime() + 60e3)) };
  await seedSub(O, 'basic', [{ id: ac.O1, name: 'Hall' }], payAt, { existing, extra: { allowance: { [ac.O1]: { yearKey: period.yearKeyOf(ys), used: 1 } } } });
  await adb.doc(`subscriptions/${O.uid}`).update({ yearEnd: AFV.delete(), nextYearKey: AFV.delete() });
  const j = (await book(O, 'O1', 'General service')).id;
  await assignAndStart(j);
  await complete(j, { generalQty: 1, generalUnitSen: 8000 });
  const q = await A_(`quotations/${j}`);
  eq([q.planId, q.freeService, q.totalSen], ['basic', false, 8000], 'quotation (no free service left in the stored year)');
  eq((await A_(`subscriptions/${O.uid}`)).allowance[ac.O1].used, 1, 'allowance');
});

// =====================================================================
section = 'B';
// =====================================================================
let subC, payD, subD, jobB_B, jobB_A, jobB_C, jobB_D, jobE;
await check('B1 settings/plans: intervals 12/6/3, discounts 5/10/15%, free services 1/2/4, free transport Std+Prem, priority 0/1/2', async () => {
  const s = await A_('settings/plans');
  const pick = (k) => ['basic', 'standard', 'premium'].map((id) => s.plans[id][k]);
  eq(pick('intervalMonths'), [12, 6, 3], 'intervalMonths');
  eq(pick('discountPercent'), [5, 10, 15], 'discountPercent');
  eq(pick('freeServicesPerYear'), [1, 2, 4], 'freeServicesPerYear');
  eq(pick('freeTransport'), [false, true, true], 'freeTransport');
  eq(pick('priority'), [0, 1, 2], 'priority');
  eq(pick('priceSen'), [1500, 2500, 4000], 'priceSen');
  eq(pick('detailedHistory'), [false, false, true], 'detailedHistory');
  eq(s.serviceAreaStates, ['Selangor', 'W.P. Kuala Lumpur', 'W.P. Putrajaya'], 'serviceAreaStates');
});
await check('B2 Standard by cash (admin CareService.activateManually): Active, same period fields as period.js nextPeriod', async () => {
  const payId = await app.activateManually(db.admin1, ADMIN, { customerId: C.uid, customerName: C.name, planId: 'standard', units: [{ id: ac.C1, name: 'Master bedroom' }], method: 'Cash', reference: 'R-001' });
  subC = await A_(`subscriptions/${C.uid}`);
  eq([subC.status, subC.planId, subC.monthlySen, subC.paidVia, subC.paymentId], ['Active', 'standard', 2500, 'Manual (Cash)', payId], 'subscription');
  const js = period.nextPeriod(null, settings.plan('standard'), 'standard', [{ id: ac.C1, name: 'Master bedroom' }], subC.periodStart.toDate(), 30);
  for (const k of ['yearKey', 'nextYearKey', 'startDate', 'nextPaymentDate', 'price', 'monthlySen']) eq(subC[k], js[k], `${k} (Dart vs period.js)`);
  for (const k of ['expiresAt', 'yearStart', 'yearEnd']) eq(ms(subC[k]), js[k].getTime(), `${k} (Dart vs period.js)`);
  const p = await A_(`payments/${payId}`);
  eq([p.gateway, p.status, p.recordedBy, p.kind], ['Manual', 'paid', 'admin1', 'subscription'], 'manual payment');
});
await check('B3 Premium for 2 units by card: createToyyibBill RM80.00 -> paid -> checkToyyibPayment activates', async () => {
  const r = await call('createToyyibBill', D, { planId: 'premium', unitIds: [ac.D1, ac.D2], channel: 'card' });
  payD = r.paymentId;
  eq([billOf(payD).fields.billAmount, billOf(payD).fields.billPaymentChannel], ['8000', '1'], 'bill');
  bank(payD, '1', '80.00');
  eq((await call('checkToyyibPayment', D, { paymentId: payD })).status, 'paid', 'status');
  subD = await A_(`subscriptions/${D.uid}`);
  eq([subD.status, subD.planId, subD.monthlySen, subD.coveredUnitIds], ['Active', 'premium', 8000, [ac.D1, ac.D2]], 'subscription');
});
await check('B4 bookings save the real plan; a faked plan badge is refused (no plan / Basic claiming Premium)', async () => {
  jobB_B = (await book(B, 'B1', 'Repair')).id;
  jobB_A = (await book(A, 'A2', 'Inspection')).id;
  jobB_C = (await book(C, 'C1')).id;
  jobB_D = (await book(D, 'D1')).id;
  const plans = [];
  for (const id of [jobB_B, jobB_A, jobB_C, jobB_D]) plans.push(((await A_(`serviceRequests/${id}`)).subscriberPlan || {}).planId || '');
  eq(plans, ['', 'basic', 'standard', 'premium'], 'subscriberPlan saved');
  await denied(book(B, 'B1', 'Repair', { extraOverride: { subscriberPlan: { planId: 'premium', planName: 'Premium Care' } } }));
  await denied(book(A, 'A1', 'Repair', { extraOverride: { subscriberPlan: { planId: 'premium', planName: 'Premium Care' } } }));
});
await check('B5 admin request list sorts by plan priority: Premium, Standard, then Basic / no plan by booking time', async () => {
  // Same order as requests_page.dart _sorted (open first, priority desc, oldest first).
  const all = (await getDocs(collection(db.admin1, 'serviceRequests'))).docs.map((d) => ({ id: d.id, ...d.data() }));
  const open = (r) => ['Pending', 'Assigned', 'In Progress', 'On Hold'].includes(r.status);
  const pri = (r) => (r.subscriberPlan ? settings.plan(r.subscriberPlan.planId)?.priority ?? 0 : 0);
  all.sort((a, b) => (open(b) - open(a)) || (pri(b) - pri(a)) || (ms(a.createdAt) - ms(b.createdAt)));
  const mine = all.map((r) => r.id).filter((id) => [jobB_B, jobB_A, jobB_C, jobB_D].includes(id));
  eq(mine, [jobB_D, jobB_C, jobB_B, jobB_A], 'order');
});
await check('B6 Standard job in Selangor: 10% discount, free service, free transport (in service area)', async () => {
  await assignAndStart(jobB_C);
  const charges = { generalQty: 1, generalUnitSen: 8000, labourSen: 10000, labourNote: 'Repair PCB', parts: [{ description: 'Gas valve', qty: 1, unitSen: 5000 }], transportApplies: true };
  await denied(complete(jobB_C, charges, T1, { quote: claim((m) => { m.discountPercent = 15; m.discountSen = 2250; }) }));
  await complete(jobB_C, charges);
  const q = await A_(`quotations/${jobB_C}`);
  eq([q.planId, q.discountPercent, q.discountSen, q.freeService, q.coveredGeneralSen, q.transportSen, q.transportWaivedSen, q.totalSen], ['standard', 10, 1500, true, 8000, 3000, 3000, 13500], 'quotation');
  eq((await A_(`subscriptions/${C.uid}`)).allowance[ac.C1].used, 1, 'allowance');
});
await check('B7 Premium job in Johor (outside the area): 15% discount, free service, transport CHARGED; claiming free transport is refused', async () => {
  await assignAndStart(jobB_D);
  const charges = { generalQty: 1, generalUnitSen: 8000, labourSen: 2000, parts: [{ description: 'Fan blade', qty: 2, unitSen: 1500 }], gasSen: 5000, gasNote: 'R32 top-up', transportApplies: true };
  await denied(complete(jobB_D, charges, T1, { quote: claim((m) => { m.transportWaivedSen = 3000; }) }));
  await complete(jobB_D, charges);
  const q = await A_(`quotations/${jobB_D}`);
  eq([q.planId, q.discountPercent, q.discountSen, q.freeService, q.coveredGeneralSen, q.transportSen, q.transportWaivedSen, q.totalSen, q.serviceState], ['premium', 15, 750, true, 8000, 3000, 0, 12250, 'Johor'], 'quotation');
  ok(q.notes.includes('The address is outside the free transport area, so the transport fee is charged.'), 'transport note');
});
await check('B8 maintenance intervals differ by plan: next service = last service + 12 / 6 / 3 months', async () => {
  const out = [];
  for (const [cust, planId, label, months] of [[A, 'basic', 'A1', 12], [C, 'standard', 'C1', 6], [D, 'premium', 'D1', 3]]) {
    const s = await A_(`subscriptions/${cust.uid}`);
    const last = s.unitService[ac[label]].lastServiceAt.toDate();
    const due = period.unitDueDates(s, settings.plan(planId).intervalMonths).find((u) => u.id === ac[label]).due;
    eq(due.getTime(), period.addMonths(last, months).getTime(), `${planId} server due date`);
    eq(new app.Subscription(cust.uid, s).nextServiceFor(ac[label], settings.plan(planId)).getTime(), period.addMonths(last, months).getTime(), `${planId} app due date`);
    out.push(`${planId} ${period.yearKeyOf(due)}`);
  }
  return out.join(', ');
});
await check('B9 expired subscription: no badge on booking, a faked badge is refused, a quotation applying Basic benefits is refused', async () => {
  // Basic paid 40 days ago (month ended 10 days ago); the daily job has not run yet, so status is still 'Active'.
  await seedSub(E, 'basic', [{ id: ac.E1, name: 'Study' }], new Date(Date.now() - 40 * DAY));
  jobE = (await book(E, 'E1', 'Repair')).id;
  ok(!(await A_(`serviceRequests/${jobE}`)).subscriberPlan, 'no subscriberPlan');
  await denied(book(E, 'E1', 'Repair', { extraOverride: { subscriberPlan: { planId: 'basic', planName: 'Basic Care' } } }));
  await assignAndStart(jobE);
  const charges = { labourSen: 10000, labourNote: 'Repair' };
  const why = await denied(complete(jobE, charges, T1, { quote: claim((m) => { Object.assign(m, { planId: 'basic', planName: 'Basic Care', discountPercent: 5, discountSen: 500, reServiceDays: 14 }); }) }));
  await complete(jobE, charges);
  const q = await A_(`quotations/${jobE}`);
  eq([q.planId, q.discountSen, q.totalSen], ['', 0, 10000], 'quotation');
  ok(q.notes.includes("The customer's plan is not active, so no plan benefits were applied."), 'note');
  return why;
});
await check('B10 dailyChecks marks the ended plan Expired and tells the customer once', async () => {
  await daily();
  const s = await A_(`subscriptions/${E.uid}`);
  eq(s.status, 'Expired', 'status');
  const key = `expired-${period.yearKeyOf(s.expiresAt.toDate())}`;
  eq((await A_(`notifications/plan_custE_${key}`))?.type, 'subscription_expired', 'notice');
  eq((await A_('users/custE')).lastPlanReminder, key, 'lastPlanReminder');
  await daily();
  eq((await notesFor(E)).filter((n) => n.type === 'subscription_expired').length, 1, 'only one notice');
});
await check('B11 maintenance reminders per AC unit (C3): customer app writes them, the daily job does not send them again', async () => {
  const startM = new Date(Date.now() - 5 * DAY);
  const lastM1 = new Date(period.addMonths(new Date(), -3).getTime() + 3 * DAY); // due in 3 days
  await seedSub(M, 'premium', [{ id: ac.M1, name: 'Room 1' }, { id: ac.M2, name: 'Room 2' }], startM, { extra: { unitService: { [ac.M1]: { lastServiceAt: ATs.fromDate(lastM1), requestId: 'old' } } } });
  const sM = new app.Subscription(M.uid, await A_(`subscriptions/${M.uid}`));
  const dues = app.unitDues(sM, settings.plan('premium'));
  const sent = await app.notifyIfDue(db.custM, M.uid, dues);
  eq(sent.sort(), [ac.M1, ac.M2].sort(), 'customer app reminded both units');
  const map = (await A_('users/custM')).maintenanceReminders;
  eq(Object.keys(map).sort(), [ac.M1, ac.M2].sort(), 'maintenanceReminders map');
  await daily();
  eq((await notesFor(M)).filter((n) => n.type === 'maintenance_reminder').length, 2, 'no repeat from the server');
  eq(await app.notifyIfDue(db.custM, M.uid, dues), [], 'no repeat from the app');
});
await check('B12 maintenance reminders per AC unit (C3): dailyChecks sends one per unit (incl. a never-serviced one), once', async () => {
  const lastN1 = new Date(period.addMonths(new Date(), -3).getTime() + 2 * DAY);
  await seedSub(N, 'premium', [{ id: ac.N1, name: 'Room 1' }, { id: ac.N2, name: 'Room 2' }], new Date(Date.now() - 5 * DAY), { extra: { unitService: { [ac.N1]: { lastServiceAt: ATs.fromDate(lastN1), requestId: 'old' } } } });
  await daily();
  await daily();
  const list = (await notesFor(N)).filter((n) => n.type === 'maintenance_reminder');
  eq(list.length, 2, 'reminders');
  const s = await A_('subscriptions/custN');
  const want = period.unitDueDates(s, 3).map((u) => `maintenance_custN_${u.id}_${period.yearKeyOf(u.due)}`).sort();
  eq(list.map((n) => n.id).sort(), want, 'notification ids');
  eq(Object.keys((await A_('users/custN')).maintenanceReminders).sort(), [ac.N1, ac.N2].sort(), 'map');
  await denied(updateDoc(doc(db.custN, 'users/custN'), { maintenanceReminders: { x: 'not a date' } }));
  await denied(updateDoc(doc(db.custN, 'users/custN'), { maintenanceReminders: Object.fromEntries(Array.from({ length: 21 }, (_, i) => [`u${i}`, '2026-10-01'])) }));
});

// =====================================================================
section = 'C';
// =====================================================================
let payC;
await check('C1 completion = ONE app transaction (reads request, 2 photos, subscription; NO quotation read) -> report + quotation saved', async () => {
  ok(doneA1 && doneA1.reportId, 'A7 completion did not commit');
  const rep = (await getDoc(doc(db.custA, 'serviceReports', doneA1.reportId))).data();
  eq([rep.requestId, rep.customerId, rep.technicianId, rep.visitCount, rep.beforePhoto.path, rep.afterPhoto.path],
    [jobA1, A.uid, T1.uid, 1, `serviceRequests/${jobA1}/reportPhotos/before`, `serviceRequests/${jobA1}/reportPhotos/after`], 'report');
  ok(rep.findings && rep.recommendation, 'findings + recommendation saved');
});
await check('C2 customer is notified that payment is required (and the admin)', async () => {
  const n = (await getDoc(doc(db.custA, 'notifications', `${doneA1.eventId}_custA`))).data();
  eq(n.type, 'request_completed', 'type');
  ok(n.body.includes('Final amount: RM95.00') && n.body.includes('(0 left this year)'), `body: ${n.body}`);
  ok(await A_(`notifications/${doneA1.eventId}_admins`), 'admin notice');
});
await check('C3 customer sees the quotation breakdown', async () => {
  const q = (await getDoc(doc(db.custA, 'quotations', jobA1))).data();
  eq([q.generalSen, q.labourSen, q.partsSen, q.coveredGeneralSen, q.discountSen, q.totalSen], [8000, 6000, 4000, 8000, 500, 9500], 'breakdown');
});
await check('C4 createServiceBill: RM95.00 bill, quotation + request show Processing', async () => {
  const r = await call('createServiceBill', A, { requestId: jobA1, channel: 'fpx' });
  payC = r.paymentId;
  const p = await A_(`payments/${payC}`);
  eq([p.kind, p.status, p.amountSen, p.requestId, p.requestCode], ['service', 'pending', 9500, jobA1, (await A_(`serviceRequests/${jobA1}`)).requestCode], 'payment');
  eq(billOf(payC).fields.billAmount, '9500', 'bill amount');
  const q = await A_(`quotations/${jobA1}`);
  eq([q.status, q.pendingPaymentId, (await A_(`serviceRequests/${jobA1}`)).paymentStatus], ['Processing', payC, 'Processing'], 'processing');
});
await check('C5 admin cannot record cash while the online payment is Processing (BillingService, ported check)', async () => {
  return notAllowed(app.recordServicePayment(db.admin1, ADMIN, { requestId: jobA1, method: 'Cash' }), /online payment is in progress/);
});
await check('C6 ToyyibPay pays -> callback verifies -> payment, quotation and request Paid', async () => {
  bank(payC, '1', '95.00');
  eq((await callback(payC)).statusCode, 200, 'callback');
  const p = await A_(`payments/${payC}`);
  const q = await A_(`quotations/${jobA1}`);
  const r = await A_(`serviceRequests/${jobA1}`);
  eq([p.status, q.status, q.paymentId, q.pendingPaymentId, q.paidVia, r.paymentStatus, r.paymentId], ['paid', 'Paid', payC, undefined, 'ToyyibPay', 'Paid', payC], 'paid');
  ok(r.timeline.some((t) => t.action === 'Payment received'), 'timeline');
  for (const to of ['custA', 'tech1', 'admins']) ok(await A_(`notifications/pay_${payC}_${to}`), `notice to ${to}`);
});
await check('C7 receipt: the customer reads the payment with invoice no., bill code, amount, method, paid time', async () => {
  const p = (await getDoc(doc(db.custA, 'payments', payC))).data();
  ok(p.invoiceNo && p.billCode && p.paidAt && p.amountText === 'RM95.00' && p.channel === 'fpx' && p.gateway === 'ToyyibPay' && p.requestCode, JSON.stringify(p));
  return `invoice ${p.invoiceNo}`;
});
await check('C8 transaction history keeps plan and service payments apart (kind)', async () => {
  const list = (await getDocs(query(collection(db.custA, 'payments'), where('customerId', '==', A.uid)))).docs.map((d) => d.data());
  ok(list.some((p) => p.kind === 'subscription' && p.status === 'paid') && list.some((p) => p.kind === 'service' && p.status === 'paid'), JSON.stringify(list.map((p) => [p.kind, p.status])));
});
await check('C9 the allowance is used ONCE (payment and a repeated callback do not touch it); service history lists both reports', async () => {
  await callback(payC);
  eq((await A_(`subscriptions/${A.uid}`)).allowance[ac.A1], { yearKey: subA.yearKey, used: 1 }, 'allowance');
  eq((await A_(`payments/${payC}`)).status, 'paid', 'still paid');
  const reps = (await getDocs(query(collection(db.custA, 'serviceReports'), where('customerId', '==', A.uid)))).docs.map((d) => d.data().requestId).sort();
  eq(reps, [jobA1, jobA2].sort(), 'reports');
});

// =====================================================================
section = 'D';
// =====================================================================
let jobD, visit1, hold1;
await check('D0 Premium customer books a repair for the 2nd unit; technician starts', async () => {
  jobD = (await book(D, 'D2', 'Not cooling – compressor')).id;
  await assignAndStart(jobD, T1, { photos: false });
  eq((await A_(`serviceRequests/${jobD}`)).status, 'In Progress', 'status');
});
await check('D1 createServiceBill is refused for an In Progress job', () => refusedByServer(call('createServiceBill', D, { requestId: jobD, channel: 'fpx' }), 'not-found', /no final quotation/));
await check('D2 Service Incomplete (Spare parts unavailable + missing parts + photo) -> On Hold with a visit record', async () => {
  hold1 = await app.markIncomplete(db.tech1, T1, jobD, {
    reason: 'Spare parts unavailable', details: 'Capacitor burnt, none in the van', progress: 'Diagnosed the fault, cleaned the filters',
    missingParts: [{ name: 'Compressor capacitor 35uF', qty: 1 }, { name: 'Fan motor', qty: 0 }], expectedReturnAt: later(3), nextVisitNotes: 'Bring the capacitor',
  }, { photos: [{ jpeg: jpeg(2000) }] });
  visit1 = hold1.visitId;
  const r = await A_(`serviceRequests/${jobD}`);
  eq([r.status, r.holdReason, r.missingParts.length, r.lastVisitId, r.visitCount ?? 1], ['On Hold', 'Spare parts unavailable', 2, visit1, 1], 'request');
  ok(r.expectedReturnAt, 'expected return date');
  const v = await A_(`serviceRequests/${jobD}/visits/${visit1}`);
  eq([v.visitNo, v.outcome, v.reason, v.photoCount], [1, 'Incomplete', 'Spare parts unavailable', 1], 'visit');
  ok(await A_(`serviceRequests/${jobD}/visitPhotos/${visit1}_1`), 'visit photo');
});
await check('D3 customer and admin are notified (reason + missing parts)', async () => {
  const c = (await getDoc(doc(db.custD, 'notifications', `${hold1.eventId}_custD`))).data();
  ok(c.type === 'request_on_hold' && c.body.includes('Waiting for: Compressor capacitor 35uF × 1, Fan motor.'), c.body);
  const a = (await getDoc(doc(db.admin1, 'notifications', `${hold1.eventId}_admins`))).data();
  ok(a.body.includes('Missing parts:') && a.body.includes('Expected return:'), a.body);
});
await check('D4 no final payment: no quotation, createServiceBill refused for On Hold, no payment record', async () => {
  ok(!(await A_(`quotations/${jobD}`)), 'quotation must not exist');
  ok(!(await A_(`serviceRequests/${jobD}`)).paymentStatus, 'paymentStatus must be empty');
  const why = await refusedByServer(call('createServiceBill', D, { requestId: jobD, channel: 'fpx' }), 'not-found', /no final quotation/);
  eq((await adb.collection('payments').where('requestId', '==', jobD).get()).size, 0, 'payments');
  return why;
});
await check('D5 no free service used for the unfinished visit', async () => {
  const s = await A_(`subscriptions/${D.uid}`);
  ok(!(s.allowance || {})[ac.D2] && !(s.unitService || {})[ac.D2], JSON.stringify(s.allowance));
});
await check('D6 the technician cannot complete while On Hold (app and rules)', async () => {
  await notAllowed(complete(jobD, { labourSen: 1000 }), /Start the service first/);
  return denied(updateDoc(doc(db.tech1, 'serviceRequests', jobD), { status: 'Completed', reportId: 'x', quotationTotalSen: 0, paymentStatus: 'No Payment Needed', timeline: arrayUnion({ action: 'x' }) }));
});

// =====================================================================
section = 'E';
// =====================================================================
let visit2, reqCountD;
await check('E1 admin confirms the return date -> customer (and technician) get the update', async () => {
  const at = later(2);
  const ev = await app.scheduleReturnVisit(db.admin1, ADMIN, jobD, at, { noteText: 'Capacitor arrived' });
  const r = await A_(`serviceRequests/${jobD}`);
  eq([r.status, r.scheduleStatus, ms(r.returnVisitAt)], ['On Hold', 'Confirmed', at.getTime()], 'request');
  const n = (await getDoc(doc(db.custD, 'notifications', `${ev}_custD`))).data();
  ok(n.type === 'return_scheduled' && n.body.includes('Capacitor arrived'), n.body);
  ok(await A_(`notifications/${ev}_tech1`), 'technician notice');
});
await check('E2 technician resumes the SAME request (visitCount 2), no new booking', async () => {
  reqCountD = (await getDocs(query(collection(db.custD, 'serviceRequests'), where('customerId', '==', D.uid)))).size;
  await app.resume(db.tech1, T1, jobD);
  const r = await A_(`serviceRequests/${jobD}`);
  eq([r.status, r.visitCount], ['In Progress', 2], 'request');
  eq((await getDocs(query(collection(db.custD, 'serviceRequests'), where('customerId', '==', D.uid)))).size, reqCountD, 'requests of the customer');
});
await check('E3 previous notes and photos stay available (customer + technician)', async () => {
  for (const who of [D, T1]) {
    const v = (await getDoc(doc(db[who.uid], `serviceRequests/${jobD}/visits/${visit1}`))).data();
    ok(v.nextVisitNotes === 'Bring the capacitor', `${who.uid} visit`);
    ok((await getDoc(doc(db[who.uid], `serviceRequests/${jobD}/visitPhotos/${visit1}_1`))).exists(), `${who.uid} photo`);
  }
});
await check('E4 a second incomplete report is allowed (Other + 900-character explanation + 10 long part names)', async () => {
  const longText = `${'Customer asked to stop the work because the power keeps tripping in the house. '.repeat(12).slice(0, 899)}.`;
  const parts = Array.from({ length: 10 }, (_, i) => ({ name: `Replacement part number ${i + 1} `.padEnd(90, 'x'), qty: 1 }));
  const h = await app.markIncomplete(db.tech1, T1, jobD, { reason: 'Other', details: longText, progress: 'Installed the capacitor, tested the fan', missingParts: parts, expectedReturnAt: later(5) });
  visit2 = h.visitId;
  const v = await A_(`serviceRequests/${jobD}/visits/${visit2}`);
  eq([v.visitNo, v.details.length, v.missingParts.length], [2, 900, 10], 'visit 2');
  eq((await A_(`serviceRequests/${jobD}`)).lastVisitId, visit2, 'lastVisitId');
  const bodies = [(await A_(`notifications/${h.eventId}_custD`)).body, (await A_(`notifications/${h.eventId}_admins`)).body];
  ok(bodies.every((b) => b.length <= 1000), `body lengths ${bodies.map((b) => b.length)}`);
  return `notification bodies ${bodies.map((b) => b.length).join('/')} chars`;
});
await check('E5 admin reschedules, technician resumes again (visit 3)', async () => {
  await app.scheduleReturnVisit(db.admin1, ADMIN, jobD, later(1));
  await app.resume(db.tech1, T1, jobD);
  eq((await A_(`serviceRequests/${jobD}`)).visitCount, 3, 'visitCount');
});
await check('E6 putting the job On Hold again while reusing an OLD visit id (no new visit record) is refused', async () => {
  const ref = doc(db.tech1, 'serviceRequests', jobD);
  return denied(runTransaction(db.tech1, async (tx) => {
    await tx.get(ref);
    tx.update(ref, { status: 'On Hold', holdReason: 'Customer unavailable', holdDetails: '', workProgress: 'Waiting', missingParts: [], expectedReturnAt: null, returnVisitAt: null,
      heldAt: serverTimestamp(), lastVisitId: visit1, workStage: '', updatedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Service incomplete – on hold', at: Timestamp.now() }) });
  }));
});

// =====================================================================
section = 'F';
// =====================================================================
let doneF, payF;
await check('F1 technician completes after the return visits: Premium 15% discount + free service on the final quotation', async () => {
  await uploadPhotos(jobD);
  doneF = await complete(jobD, { generalQty: 1, generalUnitSen: 8000, labourSen: 12000, labourNote: 'Replace capacitor + re-gas', parts: [{ description: 'Compressor capacitor 35uF', qty: 1, unitSen: 6000 }] });
  const q = await A_(`quotations/${jobD}`);
  eq([q.planId, q.discountPercent, q.discountSen, q.freeService, q.coveredGeneralSen, q.totalSen], ['premium', 15, 2700, true, 8000, 15300], 'quotation');
  const rep = await A_(`serviceReports/${doneF.reportId}`);
  eq(rep.visitCount, 3, 'report visitCount');
});
await check('F2 the free service is counted ONCE for the whole job (3 visits)', async () => {
  const s = await A_(`subscriptions/${D.uid}`);
  eq(s.allowance[ac.D2], { yearKey: subD.yearKey, used: 1 }, 'allowance');
  eq(s.unitService[ac.D2].requestId, jobD, 'unitService');
});
await check('F3 customer pays the correct amount (RM153.00, card) -> verified -> Paid with receipt', async () => {
  const r = await call('createServiceBill', D, { requestId: jobD, channel: 'card' });
  payF = r.paymentId;
  eq([billOf(payF).fields.billAmount, billOf(payF).fields.billPaymentChannel], ['15300', '1'], 'bill');
  bank(payF, '1', '153.00');
  eq((await call('checkToyyibPayment', D, { paymentId: payF })).status, 'paid', 'status');
  const p = (await getDoc(doc(db.custD, 'payments', payF))).data();
  eq([p.status, p.amountText, (await A_(`quotations/${jobD}`)).status, (await A_(`serviceRequests/${jobD}`)).paymentStatus], ['paid', 'RM153.00', 'Paid', 'Paid'], 'paid');
  ok(p.invoiceNo, 'invoice');
});
await check('F4 records finalized: 2 visit records + final report kept, allowance still 1 after payment', async () => {
  const visits = (await getDocs(collection(db.custD, `serviceRequests/${jobD}/visits`))).docs.map((d) => d.data().visitNo).sort();
  eq(visits, [1, 2], 'visits');
  eq((await A_(`subscriptions/${D.uid}`)).allowance[ac.D2].used, 1, 'allowance');
  eq((await getDocs(query(collection(db.custD, 'serviceRequests'), where('customerId', '==', D.uid)))).size, reqCountD, 'still the same bookings');
});

// =====================================================================
section = 'G';
// =====================================================================
await check("G1 customer B cannot read A's request, quotation, payment, subscription, report, or D's visit", async () => {
  const b = db.custB;
  await denied(getDoc(doc(b, 'serviceRequests', jobA1)));
  await denied(getDoc(doc(b, 'quotations', jobA1)));
  await denied(getDoc(doc(b, 'payments', payC)));
  await denied(getDoc(doc(b, 'subscriptions', A.uid)));
  await denied(getDoc(doc(b, 'serviceReports', doneA1.reportId)));
  await denied(getDoc(doc(b, `serviceRequests/${jobD}/visits/${visit1}`)));
  await denied(getDocs(query(collection(b, 'payments'), where('customerId', '==', A.uid))));
  await denied(getDocs(query(collection(b, 'quotations'), where('customerId', '==', A.uid))));
});
await check('G2 technician completing WITHOUT photos is refused (app check + rules)', async () => {
  await assignAndStart(jobB_B, T1, { photos: false });
  await notAllowed(complete(jobB_B, { labourSen: 15000, labourNote: 'Repair' }), /Before Service photo/);
  // A modified app that skips the photo check: same writes, no photos.
  const s = settings;
  const q = app.computeQuote(app.quoteInput({ labourSen: 15000, labourNote: 'Repair' }), { settings: s, subscription: null, now: new Date(), acId: ac.B1, serviceState: 'Selangor', reService: false });
  const t = db.tech1;
  const repId = doc(collection(t, 'serviceReports')).id;
  const r = (await getDoc(doc(t, 'serviceRequests', jobB_B))).data();
  const bt = writeBatch(t);
  bt.set(doc(t, 'serviceReports', repId), { requestId: jobB_B, customerId: B.uid, technicianId: T1.uid, beforePhoto: { path: 'x' }, afterPhoto: { path: 'y' }, createdAt: serverTimestamp() });
  bt.set(doc(t, 'quotations', jobB_B), { ...q.amountsMap, requestId: jobB_B, requestCode: r.requestCode, customerId: B.uid, customerName: 'Ben', technicianId: T1.uid, technicianName: T1.name, acName: 'Office', serviceState: 'Selangor', reportId: repId, status: 'Pending Payment', paymentId: '', note: '', notes: [], createdAt: serverTimestamp() });
  bt.update(doc(t, 'serviceRequests', jobB_B), { status: 'Completed', completedAt: serverTimestamp(), technicianResponse: 'Accepted', workStage: '', reportId: repId, paymentStatus: 'Pending Payment', quotationTotalSen: q.totalSen, updatedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Completed' }) });
  return denied(bt.commit());
});
await check("G3 technician T2 cannot complete T1's job (cannot read it, raw writes refused, cannot add photos)", async () => {
  await uploadPhotos(jobB_B, T1);
  await denied(complete(jobB_B, { labourSen: 15000 }, T2));
  const t = db.tech2;
  const repId = doc(collection(t, 'serviceReports')).id;
  const bt = writeBatch(t);
  bt.set(doc(t, 'serviceReports', repId), { requestId: jobB_B, customerId: B.uid, technicianId: T2.uid, beforePhoto: { path: 'x' }, afterPhoto: { path: 'y' } });
  bt.update(doc(t, 'serviceRequests', jobB_B), { status: 'Completed', reportId: repId, paymentStatus: 'Pending Payment', quotationTotalSen: 15000, timeline: arrayUnion({ action: 'Completed' }) });
  await denied(bt.commit());
  await denied(setDoc(doc(t, `serviceRequests/${jobB_B}/reportPhotos/before`), { kind: 'before', requestId: jobB_B, requestCode: 'x', customerId: B.uid, technicianId: T2.uid, technicianName: T2.name, imageBase64: 'x'.repeat(200), contentType: 'image/jpeg', sizeBytes: 150, width: 1, height: 1, uploadedAt: serverTimestamp() }));
  await complete(jobB_B, { labourSen: 15000, labourNote: 'Repair' }); // the real technician still can
  eq((await A_(`quotations/${jobB_B}`)).totalSen, 15000, 'T1 completed');
});
await check('G4 expired subscription cannot get a discount (see B9: rules refused the quotation)', async () => {
  const b9 = results.find((r) => r.name.startsWith('B9'));
  ok(b9 && b9.ok, 'B9 failed');
  eq((await A_(`quotations/${jobE}`)).discountSen, 0, 'saved discount');
});
let P1, P2;
await check('G5 reused service bill only when the channel matches (same FPX -> same bill, card -> new bill)', async () => {
  P1 = (await call('createServiceBill', B, { requestId: jobB_B, channel: 'fpx' })).paymentId;
  const again = await call('createServiceBill', B, { requestId: jobB_B, channel: 'fpx' });
  eq([again.paymentId, again.reused], [P1, true], 'same channel');
  const card = await call('createServiceBill', B, { requestId: jobB_B, channel: 'card' });
  P2 = card.paymentId;
  ok(P2 !== P1 && card.reused === false, 'new bill for card');
  eq((await A_(`quotations/${jobB_B}`)).pendingPaymentId, P2, 'pendingPaymentId');
});
await check('G6 two paid bills for one job -> ONE successful payment, the other marked duplicateOf (admin told to refund)', async () => {
  bank(P1, '1', '150.00');
  bank(P2, '1', '150.00');
  eq((await call('checkToyyibPayment', B, { paymentId: P2 })).status, 'paid', 'P2');
  await callback(P1);
  const p1 = await A_(`payments/${P1}`);
  eq([p1.status, p1.duplicateOf], ['paid', P2], 'P1');
  const q = await A_(`quotations/${jobB_B}`);
  eq([q.status, q.paymentId], ['Paid', P2], 'quotation');
  const good = (await adb.collection('payments').where('requestId', '==', jobB_B).where('status', '==', 'paid').get()).docs.filter((d) => !d.data().duplicateOf);
  eq(good.length, 1, 'successful payments');
  eq((await A_(`notifications/pay_${P1}_admins`))?.type, 'payment_duplicate', 'admin refund notice');
  ok(!(await A_(`notifications/pay_${P1}_custB`)), 'no second "payment received" to the customer');
});
let payUp;
await check('G7 failed plan payment (status 3): plan NOT changed, customer told it failed', async () => {
  const before = await A_(`subscriptions/${A.uid}`);
  payUp = (await call('createToyyibBill', A, { planId: 'premium', unitIds: [ac.A1, ac.A2], channel: 'fpx' })).paymentId; // a plan change may pick other units
  bank(payUp, '3', '80.00');
  eq((await call('checkToyyibPayment', A, { paymentId: payUp })).status, 'failed', 'status');
  const s = await A_(`subscriptions/${A.uid}`);
  eq([s.planId, s.paymentId, ms(s.expiresAt), s.coveredUnitIds], [before.planId, before.paymentId, ms(before.expiresAt), before.coveredUnitIds], 'subscription');
  eq((await A_(`payments/${payUp}`)).status, 'failed', 'payment');
  eq((await A_(`notifications/fail_${payUp}_custA`))?.type, 'subscription_payment_failed', 'notice');
  ok(/Payment not completed/.test((await returnPage(payUp)).body), 'return page');
});
await check('G8 early renewal paid by a 2nd bill; the 1st bill then fails -> no misleading "failed" notice, renewal kept', async () => {
  const before = await A_(`subscriptions/${D.uid}`);
  const R1 = (await call('createToyyibBill', D, { planId: 'premium', unitIds: [ac.D2, ac.D1], channel: 'fpx' })).paymentId;
  const R2 = (await call('createToyyibBill', D, { planId: 'premium', unitIds: [ac.D1, ac.D2], channel: 'card' })).paymentId;
  ok(R1 !== R2, 'two bills');
  bank(R2, '1', '80.00');
  await callback(R2);
  const s = await A_(`subscriptions/${D.uid}`);
  eq([ms(s.periodStart), ms(s.expiresAt), s.yearKey, s.paymentId], [ms(before.expiresAt), ms(before.expiresAt) + 30 * DAY, before.yearKey, R2], 'renewal adds a month after the current one');
  eq(s.allowance[ac.D2].used, 1, 'allowance kept on renewal');
  bank(R1, '3', '80.00');
  eq((await call('checkToyyibPayment', D, { paymentId: R1 })).status, 'failed', 'R1');
  ok(!(await A_(`notifications/fail_${R1}_custD`)), 'no "Subscription payment failed" notice after the plan was paid');
  eq(ms((await A_(`subscriptions/${D.uid}`)).expiresAt), ms(s.expiresAt), 'unchanged');
});
let S1, S2, S3;
await check('G9 failed service bill (status 3): job NOT Paid (shows Failed), customer told; paying again works', async () => {
  S1 = (await call('createServiceBill', C, { requestId: jobB_C, channel: 'fpx' })).paymentId;
  bank(S1, '3', '135.00');
  eq((await call('checkToyyibPayment', C, { paymentId: S1 })).status, 'failed', 'status');
  eq([(await A_(`quotations/${jobB_C}`)).status, (await A_(`serviceRequests/${jobB_C}`)).paymentStatus], ['Failed', 'Failed'], 'shown status');
  eq((await A_(`notifications/fail_${S1}_custC`))?.type, 'payment_failed', 'notice');
  S2 = (await call('createServiceBill', C, { requestId: jobB_C, channel: 'fpx' })).paymentId;
  ok(S2 !== S1, 'new bill');
  S3 = (await call('createServiceBill', C, { requestId: jobB_C, channel: 'card' })).paymentId;
  bank(S2, '2');
  bank(S3, '1', '135.00');
  await callback(S3);
  eq((await A_(`quotations/${jobB_C}`)).status, 'Paid', 'paid with the card bill');
});
await check('G10 an older bill that expires after the job was paid (dailyChecks) -> cancelled quietly, job stays Paid', async () => {
  await adb.doc(`payments/${S2}`).update({ createdAt: ATs.fromDate(new Date(Date.now() - 3 * DAY)) });
  await daily();
  const p = await A_(`payments/${S2}`);
  eq([p.status, p.failReason, p.error], ['cancelled', 'expired', 'The bill expired before it was paid.'], 'S2');
  eq([(await A_(`quotations/${jobB_C}`)).status, (await A_(`serviceRequests/${jobB_C}`)).paymentStatus], ['Paid', 'Paid'], 'still Paid');
  ok(!(await A_(`notifications/fail_${S2}_custC`)), 'no "pay again" notice');
});
await check('G11 the client can never set Paid (quotation, request, payment, subscription)', async () => {
  await denied(updateDoc(doc(db.custA, 'quotations', jobA2), { status: 'Paid', paymentId: 'x' }));
  await denied(updateDoc(doc(db.custA, 'serviceRequests', jobA2), { paymentStatus: 'Paid' }));
  await denied(setDoc(doc(db.custA, 'payments', 'fakePaid1'), { kind: 'service', customerId: A.uid, requestId: jobA2, status: 'paid', gateway: 'Manual', recordedBy: A.uid, amountSen: 9900 }));
  await denied(updateDoc(doc(db.custA, 'payments', payUp), { status: 'paid' }));
  await denied(updateDoc(doc(db.tech1, 'quotations', jobA2), { status: 'Paid' }));
  await denied(updateDoc(doc(db.custA, 'subscriptions', A.uid), { planId: 'premium', expiresAt: Timestamp.fromDate(later(300)) }));
  eq((await A_(`quotations/${jobA2}`)).status, 'Pending Payment', 'still unpaid');
});
await check('G12 createServiceBill refused for In Progress and On Hold jobs (see D1, D4)', async () => {
  ok(results.find((r) => r.name.startsWith('D1')).ok && results.find((r) => r.name.startsWith('D4')).ok, 'D1/D4 failed');
});
await check('G13 same-plan EARLY renewal with a different unit set is refused (server); same units allowed', async () => {
  const s = await A_(`subscriptions/${A.uid}`);
  const date = period.formatDateEn(s.expiresAt.toDate());
  const why = await refusedByServer(call('createToyyibBill', A, { planId: 'basic', unitIds: [ac.A1, ac.A2], channel: 'fpx' }), 'failed-precondition',
    new RegExp(`^To change the covered AC units, wait until your current month ends on ${date}, or ask the admin\\.$`));
  const r = await call('createToyyibBill', A, { planId: 'basic', unitIds: [ac.A1], channel: 'fpx' });
  ok(r.paymentId && r.reused === false, 'same units: new bill');
  await notAllowed(app.activateManually(db.admin1, ADMIN, { customerId: A.uid, customerName: A.name, planId: 'basic', units: [{ id: ac.A1, name: 'x' }, { id: ac.A2, name: 'y' }], method: 'Cash' }), /early renewal must cover the same AC units/);
  return why;
});
await check('G14 reused plan bill only when the channel matches (same FPX -> same bill, card -> new bill)', async () => {
  const fpx1 = await call('createToyyibBill', B, { planId: 'standard', unitIds: [ac.B1], channel: 'fpx' });
  const fpx2 = await call('createToyyibBill', B, { planId: 'standard', unitIds: [ac.B1], channel: 'fpx' });
  const card = await call('createToyyibBill', B, { planId: 'standard', unitIds: [ac.B1], channel: 'card' });
  eq([fpx2.paymentId === fpx1.paymentId, fpx2.reused, card.paymentId !== fpx1.paymentId, card.reused], [true, true, true, false], 'reuse');
});
await check('G15 invalid transition: customer moves own request Pending -> Completed / In Progress (refused)', async () => {
  await denied(updateDoc(doc(db.custA, 'serviceRequests', jobB_A), { status: 'Completed' }));
  await denied(updateDoc(doc(db.custA, 'serviceRequests', jobB_A), { status: 'In Progress', timeline: arrayUnion({ action: 'x' }) }));
});
let jobG16;
await check('G16 invalid transition: technician sets Completed without report / quotation (refused)', async () => {
  jobG16 = (await book(A, 'A2', 'Check')).id;
  await assignAndStart(jobG16);
  await denied(updateDoc(doc(db.tech1, 'serviceRequests', jobG16), { status: 'Completed', completedAt: serverTimestamp(), timeline: arrayUnion({ action: 'x' }) }));
});
await check('G16b a quotation whose part line amount is not qty x unit price (hidden overcharge) is refused', async () => {
  const charges = { labourSen: 1000, labourNote: 'Check', parts: [{ description: 'Capacitor', qty: 1, unitSen: 100 }] };
  await denied(complete(jobG16, charges, T1, { quote: claim((m) => { m.parts[0].amountSen = 3000; m.partsSen = 3000; m.discountSen = Math.trunc(((m.labourSen + 3000) * m.discountPercent) / 100); }) }));
  await complete(jobG16, charges);
  eq((await A_(`quotations/${jobG16}`)).partsSen, 100, 'honest quote saved');
});
await check('G17 fake service report after completion (own job, or filed under another customer) is refused', async () => {
  const fake = (cust) => setDoc(doc(collection(db.tech1, 'serviceReports')), { requestId: jobA1, customerId: cust, technicianId: T1.uid, workDone: 'Replaced compressor – pay RM2000 cash', beforePhoto: { path: 'x' }, afterPhoto: { path: 'y' } });
  await denied(fake(A.uid));
  await denied(fake(C.uid));
});
await check('G18 a second quotation for a completed job is refused', () => denied(setDoc(doc(db.tech1, 'quotations', jobA1), { totalSen: 1 })));
await check('G19 hold reusing an old visit id is refused (see E6)', async () => ok(results.find((r) => r.name.startsWith('E6')).ok, 'E6 failed'));
await check('G20 a bill paid with the WRONG amount is not accepted (plan not activated)', async () => {
  const r = await call('createToyyibBill', B, { planId: 'basic', unitIds: [ac.B1], channel: 'fpx' });
  bank(r.paymentId, '1', '1.00');
  eq((await call('checkToyyibPayment', B, { paymentId: r.paymentId })).status, 'pending', 'status');
  eq((await A_(`payments/${r.paymentId}`)).status, 'pending', 'payment');
  ok(!(await A_(`subscriptions/${B.uid}`)), 'no plan');
});
await check("G21 a customer cannot check, pay or bill another customer's payment / job", async () => {
  await refusedByServer(call('checkToyyibPayment', B, { paymentId: payC }), 'not-found');
  await refusedByServer(call('createServiceBill', B, { requestId: jobA2, channel: 'fpx' }), 'permission-denied');
  await refusedByServer(call('createToyyibBill', B, { planId: 'basic', unitIds: [ac.A2], channel: 'fpx' }), 'permission-denied');
  await refusedByServer(call('createServiceBill', T1, { requestId: jobA2, channel: 'fpx' }), 'permission-denied');
});
await check('G22 a callback with a bad / unknown order id does nothing', async () => {
  const bad = fakeRes();
  await fns.toyyibCallback({ method: 'POST', body: { order_id: '../x' }, query: {}, headers: {}, get: () => undefined, header: () => undefined }, bad);
  eq(bad.statusCode, 400, 'bad id');
  eq((await callback('AAAAAAAAAAAAAAAAAAAA')).statusCode, 200, 'unknown id answered OK (missing)');
});

section = 'H';
let hPay;
await check('H1 a callback with a wrong or missing hash is refused (403) and pays nothing', async () => {
  const id = (await call('createServiceBill', E, { requestId: jobE, channel: 'fpx' })).paymentId;
  bank(id, '1', '100.00');
  eq((await callback(id, { hash: 'x'.repeat(32) })).statusCode, 403, 'wrong hash');
  eq((await callback(id, { hash: undefined })).statusCode, 403, 'missing hash');
  const forged = toyyibHash('1', id, 'TP1', 'not-the-secret');
  eq((await callback(id, { hash: forged })).statusCode, 403, 'hash made with another key');
  eq((await A_(`payments/${id}`)).status, 'pending', 'still pending');
  hPay = id;
});
await check('H2 a signed callback naming another bill code is refused', async () => {
  eq((await callback(hPay, { billcode: 'tb99999k' })).statusCode, 403, 'other bill');
  eq((await A_(`payments/${hPay}`)).status, 'pending', 'still pending');
});
await check('H3 the real signed callback pays it once; method, transaction id and refno are saved', async () => {
  eq((await callback(hPay)).statusCode, 200, 'ok');
  eq((await callback(hPay)).statusCode, 200, 'repeat ok');
  const p = await A_(`payments/${hPay}`);
  eq([p.status, p.paymentMethod, p.callbackRefNo, !!p.transactionId], ['paid', 'FPX', 'TP1', true], 'payment');
  eq((await A_(`quotations/${jobE}`)).status, 'Paid', 'job paid');
  const last = toyyib.calls.filter((c) => c.path.endsWith('getBillTransactions')).pop();
  eq(last.fields.userSecretKey, 'test-secret-key', 'getBillTransactions sends the Secret Key');
});
await check('H4 only an admin can record a refund, only for a paid payment, and it needs a reference', async () => {
  await refusedByServer(call('recordRefund', E, { paymentId: hPay, reference: 'R1' }), 'permission-denied');
  await refusedByServer(call('recordRefund', T1, { paymentId: hPay, reference: 'R1' }), 'permission-denied');
  await refusedByServer(call('recordRefund', ADMIN, { paymentId: hPay, reference: '' }), 'invalid-argument');
  await refusedByServer(call('recordRefund', ADMIN, { paymentId: payUp, reference: 'R1' }), 'failed-precondition');
  await denied(updateDoc(doc(db.admin1, 'payments', hPay), { status: 'refunded' }));
});
await check('H5 admin refund of a job payment: payment refunded, job shows Refunded, customer told; twice = once', async () => {
  eq((await call('recordRefund', ADMIN, { paymentId: hPay, reference: 'FPX-REF-77', note: 'Customer complaint' })).status, 'refunded', 'result');
  eq((await call('recordRefund', ADMIN, { paymentId: hPay, reference: 'FPX-REF-77' })).already, true, 'second time');
  const p = await A_(`payments/${hPay}`);
  eq([p.status, p.refundReference, p.refundedBy], ['refunded', 'FPX-REF-77', ADMIN.uid], 'payment');
  eq([(await A_(`quotations/${jobE}`)).status, (await A_(`serviceRequests/${jobE}`)).paymentStatus], ['Refunded', 'Refunded'], 'job');
  eq((await A_(`notifications/refund_${hPay}_${E.uid}`))?.type, 'payment_refunded', 'notice');
  await refusedByServer(call('createServiceBill', E, { requestId: jobE, channel: 'fpx' }), 'failed-precondition');
});


try {
  await getDoc(doc(db.tech2, 'subscriptions', N.uid));
  console.log('INFO  technician T2 (no job for custN) CAN read subscriptions/custN (firestore.rules "allow get: if isApprovedTech();" on subscriptions)');
} catch (e) {
  console.log(`INFO  technician without a job cannot read another customer's subscription (${e.code})`);
}

// =====================================================================
const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length} passed, ${failed.length} failed (server log: ${LOG})`);
for (const f of failed) console.log(`  FAIL ${f.section} ${f.name}: ${f.why}`);
await env.cleanup();
await adb.terminate();
process.exit(failed.length ? 1 : 0);
