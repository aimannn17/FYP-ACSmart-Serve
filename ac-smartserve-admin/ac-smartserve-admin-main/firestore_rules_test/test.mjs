import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { readFileSync } from 'node:fs';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, query, where, getDocs, writeBatch, runTransaction, Timestamp, GeoPoint, serverTimestamp, deleteField, arrayUnion, increment } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'ac-smart-serve-test',
  firestore: { rules: readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8085 },
});

let pass = 0, fail = 0;
async function t(name, p) {
  try { await p; pass++; console.log('  ok  ', name); }
  catch (e) { fail++; console.log('  FAIL', name, '-', e.message.split('\n')[0]); }
}
const future = () => Timestamp.fromMillis(Date.now() + 3 * 864e5);
const past = () => Timestamp.fromMillis(Date.now() - 864e5);
const tl = (n) => Array.from({ length: n }, (_, i) => ({ action: 'x' + i }));
// A service address as the app saves it (ServiceAddress.toMap()).
const addr = (extra = {}) => ({ unit: 'No. 12', street: 'Jalan Mawar 3', area: 'Taman Bunga Raya', postcode: '43000', city: 'Kajang', state: 'Selangor', ...extra });
const addrText = 'No. 12, Jalan Mawar 3, Taman Bunga Raya, 43000 Kajang, Selangor';
// A Before / After Service photo as the app saves it (PhotoService.photoData()).
const jpeg = Buffer.from(Array.from({ length: 3000 }, (_, i) => (i * 7) % 256)).toString('base64');
const photo = (reqId, kind, extra = {}) => ({ kind, requestId: reqId, requestCode: 'SR-2001', customerId: 'cust1', technicianId: 'tech1', technicianName: 'Tariq',
  imageBase64: jpeg, contentType: 'image/jpeg', sizeBytes: 3000, width: 1280, height: 960, uploadedAt: serverTimestamp(), ...extra });
const photoRef = (reqId, kind) => ({ path: `serviceRequests/${reqId}/reportPhotos/${kind}`, technicianId: 'tech1', sizeBytes: 3000 });

// ---- AC Care plans: the same calculation as QuoteCalculator (Dart) ----
const PLANS = {
  basic: { name: 'Basic Care', priceSen: 1500, freeServicesPerYear: 1, discountPercent: 5, freeTransport: false, reServiceDays: 14, priority: 0, intervalMonths: 12 },
  standard: { name: 'Standard Care', priceSen: 2500, freeServicesPerYear: 2, discountPercent: 10, freeTransport: true, reServiceDays: 30, priority: 1, intervalMonths: 6 },
  premium: { name: 'Premium Care', priceSen: 4000, freeServicesPerYear: 4, discountPercent: 15, freeTransport: true, reServiceDays: 30, priority: 2, intervalMonths: 3 },
};
const SETTINGS = { plans: PLANS, generalServiceFeeSen: 8000, transportFeeSen: 3000, serviceAreaStates: ['Selangor', 'W.P. Kuala Lumpur', 'W.P. Putrajaya'], maxUnits: 5, renewDays: 30 };

// ---------- seed data (rules bypassed) ----------
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  await setDoc(doc(db, 'users/admin1'), { role: 'admin', name: 'Admin' });
  // the admin app creates settings/plans (AC Care plan prices) on first start
  await setDoc(doc(db, 'settings/plans'), SETTINGS);
  await setDoc(doc(db, 'payments/pay1'), { customerId: 'cust1', status: 'pending', amount: 25 });
  await setDoc(doc(db, 'subscriptions/cust1'), { customerId: 'cust1', status: 'Active' });
  await setDoc(doc(db, 'users/cust1'), { role: 'customer', name: 'Aina' });
  await setDoc(doc(db, 'users/cust2'), { role: 'customer', name: 'Ben' });
  await setDoc(doc(db, 'users/tech1'), { role: 'technician', name: 'Tariq' });
  await setDoc(doc(db, 'users/tech2'), { role: 'technician', name: 'Pending Pat' });
  await setDoc(doc(db, 'users/techOld'), { role: 'technician', name: 'Legacy Lee' });
  await setDoc(doc(db, 'technicians/tech1'), { name: 'Tariq', approvalStatus: 'approved', userId: 'tech1' });
  await setDoc(doc(db, 'technicians/tech2'), { name: 'Pat', approvalStatus: 'pending', userId: 'tech2' });
  await setDoc(doc(db, 'technicians/techOld'), { name: 'Lee', userId: 'techOld' }); // no approvalStatus
  await setDoc(doc(db, 'counters/serviceRequests'), { next: 1042 });
  const base = { customerId: 'cust1', customerName: 'Aina', issue: 'Repair', timeline: tl(1) };
  await setDoc(doc(db, 'serviceRequests/rPending'), { ...base, requestId: 'rPending', status: 'Pending', technicianId: null });
  await setDoc(doc(db, 'serviceRequests/rAssigned'), { ...base, requestId: 'rAssigned', status: 'Assigned', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rAssigned2'), { ...base, requestId: 'rAssigned2', status: 'Assigned', technicianId: 'tech2', technicianName: 'Pat' });
  await setDoc(doc(db, 'serviceRequests/rLegacy'), { ...base, requestId: 'rLegacy', status: 'Approved', technicianId: 'techOld', technicianName: 'Lee' });
  await setDoc(doc(db, 'serviceRequests/rProgress'), { ...base, requestId: 'rProgress', status: 'In Progress', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rDone'), { ...base, requestId: 'rDone', status: 'Completed', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rDone2'), { ...base, requestId: 'rDone2', status: 'Completed', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rOther'), { ...base, customerId: 'cust2', requestId: 'rOther', status: 'Pending' });
  await setDoc(doc(db, 'serviceRequests/rChat'), { ...base, requestId: 'rChat', status: 'Assigned', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rChatDone'), { ...base, requestId: 'rChatDone', status: 'Completed', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rChat/messages/m0'), { senderId: 'cust1', senderName: 'Aina', senderRole: 'customer', text: 'Hello', createdAt: Timestamp.now() });
  await setDoc(doc(db, 'airConditioners/ac1'), { ownerId: 'cust1', name: 'Living', simulated: true, power: false, setTemperature: 24 });
  await setDoc(doc(db, 'airConditioners/acReal'), { ownerId: 'cust1', name: 'Real', simulated: false });
  await setDoc(doc(db, 'notifications/n1'), { recipientId: 'cust1', title: 'Hi', body: '', read: false, createdBy: 'admin1' });
  await setDoc(doc(db, 'notifications/n2'), { recipientId: 'admins', title: 'New', body: '', read: false, createdBy: 'cust1' });
  await setDoc(doc(db, 'serviceReports/rep1'), { requestId: 'rDone', customerId: 'cust1', technicianId: 'tech1' });
  await setDoc(doc(db, 'serviceReports/repOld'), { requestId: 'rDone', technicianId: 'tech1' });
  await setDoc(doc(db, 'feedback/rDone2'), { requestId: 'rDone2', customerId: 'cust1', technicianId: 'tech1', rating: 4, comment: '' });
  // Before / After Service photos and service location
  for (const kind of ['before', 'after']) {
    await setDoc(doc(db, `serviceRequests/rProgress/reportPhotos/${kind}`), { ...photo('rProgress', kind), uploadedAt: Timestamp.now() });
  }
  await setDoc(doc(db, 'serviceRequests/rWork'), { ...base, requestId: 'rWork', requestCode: 'SR-2001', status: 'In Progress', technicianId: 'tech1', technicianName: 'Tariq' });
  await setDoc(doc(db, 'serviceRequests/rNoPhotos'), { ...base, requestId: 'rNoPhotos', status: 'In Progress', technicianId: 'tech1', technicianName: 'Tariq' });
  // re-assigned job: the photos were taken by the technician before
  await setDoc(doc(db, 'serviceRequests/rMoved'), { ...base, requestId: 'rMoved', status: 'In Progress', technicianId: 'tech1', technicianName: 'Tariq' });
  for (const kind of ['before', 'after']) {
    await setDoc(doc(db, `serviceRequests/rMoved/reportPhotos/${kind}`), { ...photo('rMoved', kind), technicianId: 'techOld', technicianName: 'Lee', uploadedAt: Timestamp.now() });
  }
  await setDoc(doc(db, 'serviceRequests/rLoc'), { ...base, requestId: 'rLoc', status: 'Assigned', technicianId: 'tech1', technicianName: 'Tariq', location: 'Old text address' });
});

const as = (uid) => env.authenticatedContext(uid).firestore();

// charges as the technician enters them: { general, generalQty, labour, parts: [[unitSen, qty]], gas, other }
function calc(c, { sub = null, acId = '', state = '', reService = false, transport = false }) {
  const generalQty = c.general ? (c.generalQty || 1) : 0, generalUnitSen = c.general || 0;
  const parts = (c.parts || []).map(([unitSen, qty = 1]) => ({ description: 'Part', qty, unitSen, amountSen: qty * unitSen }));
  const g = generalQty * generalUnitSen, l = c.labour || 0, pa = parts.reduce((a, x) => a + x.amountSen, 0), ga = c.gas || 0, o = c.other || 0;
  const tr = transport ? SETTINGS.transportFeeSen : 0;
  const active = sub && sub.status === 'Active' && sub.expiresAt.toMillis() > Date.now() && sub.yearKey;
  const planId = active ? sub.planId : '';
  const p = PLANS[planId];
  const pct = p ? p.discountPercent : 0;
  const eligible = (reService ? 0 : l) + pa;
  const discount = Math.floor(eligible * pct / 100);
  const covered = !!p && acId !== '' && (sub.coveredUnitIds || []).includes(acId);
  // the subscription year that counts now: it moves on at yearEnd (old documents have no yearEnd)
  const key = !sub ? '' : sub.nextYearKey && sub.yearEnd && Date.now() >= sub.yearEnd.toMillis() ? sub.nextYearKey : sub.yearKey;
  const use = covered ? ((sub.allowance || {})[acId] || {}) : {};
  const used = covered && use.yearKey === key ? use.used : 0;
  const free = covered && used < p.freeServicesPerYear && g > 0 && !reService;
  const coveredGeneral = free ? Math.min(g, SETTINGS.generalServiceFeeSen) : 0;
  const coveredWork = reService ? l + g - coveredGeneral : 0;
  const waived = p && p.freeTransport && SETTINGS.serviceAreaStates.includes(state) ? tr : 0;
  const subtotal = g + l + pa + ga + o + tr;
  return { generalQty, generalUnitSen, generalSen: g, labourSen: l, labourNote: '', parts, partsSen: pa, gasSen: ga, gasNote: '', otherSen: o, otherNote: o ? 'Other' : '',
    transportApplies: transport, transportSen: tr,
    planId, planName: p ? p.name : '', discountPercent: pct, discountSen: discount, freeService: free,
    coveredGeneralSen: coveredGeneral, yearKey: free ? key : '', reService, coveredWorkmanshipSen: coveredWork, transportWaivedSen: waived,
    totalSen: subtotal - coveredGeneral - coveredWork - discount - waived, acId, reServiceDays: p ? p.reServiceDays : 0, _used: used, _key: key };
}
// Report + final quotation + final visit + request + (plan bookkeeping), as RequestService.completeService writes them.
function finish(db, reqId, { cust, acId = '', state = '', charges, transport = false, reService = false, sub = null, tamper = (q) => q,
                              subUpdate = true, reqExtra = {}, quote = true, subTamper = (u) => u, reportExtra = {} }) {
  const base = calc(charges, { sub, acId, state, reService, transport });
  const { _used, _key, ...amounts } = base;
  const q = tamper({ ...amounts, requestId: reqId, requestCode: 'SR-' + reqId, customerId: cust, customerName: 'C', technicianId: 'tech1', technicianName: 'Tariq',
    acName: 'Living', serviceState: state, reportId: 'rep_' + reqId, status: base.totalSen > 0 ? 'Pending Payment' : 'No Payment Needed',
    paymentId: '', note: '', notes: [], createdAt: serverTimestamp() });
  const b = writeBatch(db);
  b.set(doc(db, 'serviceReports/rep_' + reqId), { requestId: reqId, customerId: cust, technicianId: 'tech1', beforePhoto: photoRef(reqId, 'before'), afterPhoto: photoRef(reqId, 'after'), ...reportExtra });
  if (quote) b.set(doc(db, 'quotations/' + reqId), q);
  b.update(doc(db, 'serviceRequests/' + reqId), { status: 'Completed', reportId: 'rep_' + reqId, completedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Done' }),
    paymentStatus: q.totalSen > 0 ? 'Pending Payment' : 'No Payment Needed', quotationTotalSen: q.totalSen, ...reqExtra });
  if (subUpdate && q.planId && sub && (sub.coveredUnitIds || []).includes(acId) && q.generalSen > 0) {
    b.update(doc(db, 'subscriptions/' + cust), subTamper({ [`unitService.${acId}`]: { lastServiceAt: serverTimestamp(), requestId: reqId },
      ...(q.freeService ? { [`allowance.${acId}`]: { yearKey: q.yearKey, used: _used + 1 } } : {}), lastServiceRequestId: reqId, updatedAt: serverTimestamp() }));
  }
  return b.commit();
}
const admin = as('admin1'), c1 = as('cust1'), c2 = as('cust2'), t1 = as('tech1'), t2 = as('tech2'), tOld = as('techOld'), anon = env.unauthenticatedContext().firestore();

console.log('USERS / ROLES');
await t('new user can register as customer', assertSucceeds(setDoc(doc(as('newbie'), 'users/newbie'), { role: 'customer', name: 'N' })));
await t('new user CANNOT register as admin', assertFails(setDoc(doc(as('evil'), 'users/evil'), { role: 'admin' })));
// The app saves a new profile in a transaction that first checks it is missing.
const signUp = (uid, role) => { const db = as(uid); return runTransaction(db, async (tx) => {
  const u = await tx.get(doc(db, `users/${uid}`));
  const card = role === 'technician' ? await tx.get(doc(db, `technicians/${uid}`)) : null;
  if (u.exists()) return;
  tx.set(doc(db, `users/${uid}`), { name: 'New', email: 'n@x.com', phone: '', role, createdAt: serverTimestamp() });
  if (card && !card.exists()) tx.set(doc(db, `technicians/${uid}`), { name: 'New', userId: uid, approvalStatus: 'pending', role: 'AC Technician' });
}); };
await t('sign-up transaction works for a customer', assertSucceeds(signUp('newCust', 'customer')));
await t('sign-up transaction works for a technician (pending card)', assertSucceeds(signUp('newTech', 'technician')));
await t('sign-up transaction CANNOT make an admin', assertFails(signUp('newEvil', 'admin')));
await t('customer CANNOT change own role', assertFails(updateDoc(doc(c1, 'users/cust1'), { role: 'admin' })));
await t('customer can edit own name', assertSucceeds(updateDoc(doc(c1, 'users/cust1'), { name: 'Aina Z', notificationPrefs: { iot: false } })));
await t('customer CANNOT read another user', assertFails(getDoc(doc(c1, 'users/cust2'))));
await t('signed-out user CANNOT read', assertFails(getDoc(doc(anon, 'users/cust1'))));

console.log('TECHNICIAN APPROVAL');
await t('technician can apply (pending)', assertSucceeds(setDoc(doc(as('tech3'), 'technicians/tech3'), { userId: 'tech3', approvalStatus: 'pending', name: 'T3' })));
await t('technician CANNOT create self as approved', assertFails(setDoc(doc(as('tech4'), 'technicians/tech4'), { userId: 'tech4', approvalStatus: 'approved' })));
await t('pending technician CANNOT approve self', assertFails(updateDoc(doc(t2, 'technicians/tech2'), { approvalStatus: 'approved' })));
await t('pending technician can edit skills', assertSucceeds(updateDoc(doc(t2, 'technicians/tech2'), { skills: ['Repair'], status: 'Available' })));
await t('pending technician CANNOT read assigned job', assertFails(getDoc(doc(t2, 'serviceRequests/rAssigned2'))));
await t('pending technician CANNOT list jobs', assertFails(getDocs(query(collection(t2, 'serviceRequests'), where('technicianId', '==', 'tech2')))));
await t('legacy technician (no approvalStatus) can read job', assertSucceeds(getDoc(doc(tOld, 'serviceRequests/rLegacy'))));
await t('admin approves technician', assertSucceeds(updateDoc(doc(admin, 'technicians/tech3'), { approvalStatus: 'approved', reviewedBy: 'admin1' })));
await t('admin rejects technician', assertSucceeds(updateDoc(doc(admin, 'technicians/tech3'), { approvalStatus: 'rejected', approvalReason: 'No certificate' })));
await t('rejected technician can re-apply', assertSucceeds(updateDoc(doc(as('tech3'), 'technicians/tech3'), { approvalStatus: 'pending', appliedAt: serverTimestamp() })));

console.log('REQUESTS: create with friendly number');
const mkReq = (db, id, no, extra = {}) => runTransaction(db, async (tx) => {
  const c = await tx.get(doc(db, 'counters/serviceRequests'));
  tx.set(doc(db, 'counters/serviceRequests'), { next: c.data().next + 1 });
  tx.set(doc(db, 'serviceRequests/' + id), { requestId: id, requestNo: no ?? c.data().next, requestCode: 'SR-' + (no ?? c.data().next),
    customerId: 'cust1', status: 'Pending', technicianId: null, preferredAt: future(), timeline: tl(1), ...extra });
});
await t('customer books with next number', assertSucceeds(mkReq(c1, 'new1')));
await t('customer CANNOT book with a made-up number', assertFails(mkReq(c1, 'new2', 5)));
await t('customer CANNOT book in the past', assertFails(mkReq(c1, 'new3', undefined, { preferredAt: past() })));
await t('customer CANNOT book for someone else', assertFails(mkReq(c1, 'new4', undefined, { customerId: 'cust2' })));
await t('customer CANNOT book pre-assigned', assertFails(mkReq(c1, 'new5', undefined, { technicianId: 'tech1' })));
await t('technician CANNOT create a request', assertFails(mkReq(t1, 'new6')));
await t('customer CANNOT skip the counter', assertFails(setDoc(doc(c1, 'counters/serviceRequests'), { next: 5000 })));

console.log('REQUESTS: read');
await t('customer reads own request', assertSucceeds(getDoc(doc(c1, 'serviceRequests/rPending'))));
await t("customer CANNOT read another's request", assertFails(getDoc(doc(c1, 'serviceRequests/rOther'))));
await t('customer lists own requests', assertSucceeds(getDocs(query(collection(c1, 'serviceRequests'), where('customerId', '==', 'cust1')))));
await t('customer CANNOT list all requests', assertFails(getDocs(collection(c1, 'serviceRequests'))));
await t('technician lists own jobs', assertSucceeds(getDocs(query(collection(t1, 'serviceRequests'), where('technicianId', '==', 'tech1')))));
await t('technician CANNOT read unassigned job', assertFails(getDoc(doc(t1, 'serviceRequests/rPending'))));
await t('admin lists all', assertSucceeds(getDocs(collection(admin, 'serviceRequests'))));

console.log('CANCEL');
const cancel = (db, id, extra = {}) => updateDoc(doc(db, 'serviceRequests/' + id), { status: 'Cancelled', cancelledBy: 'cust1', cancelledByRole: 'customer', cancelReason: 'x', cancelledAt: serverTimestamp(), timeline: arrayUnion({ action: 'Cancelled' }), ...extra });
await t('customer CANNOT cancel in-progress job', assertFails(cancel(c1, 'rProgress')));
await t('customer CANNOT change technician while cancelling', assertFails(cancel(c1, 'rPending', { technicianId: 'tech1' })));
await t('customer CANNOT wipe timeline', assertFails(cancel(c1, 'rPending', { timeline: [] })));
await t("customer CANNOT cancel another's request", assertFails(cancel(c2, 'rPending', { cancelledBy: 'cust2' })));
await t('customer CANNOT mark own request Completed', assertFails(updateDoc(doc(c1, 'serviceRequests/rAssigned'), { status: 'Completed' })));

console.log('TECHNICIAN ACTIONS');
await t('technician accepts', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { technicianResponse: 'Accepted', acceptedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Accepted' }) })));
await t('technician reports delay with future ETA', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { delayReason: 'Traffic', delayedUntil: future(), delayedAt: serverTimestamp(), delayCount: increment(1), timeline: arrayUnion({ action: 'Delay' }) })));
await t('technician CANNOT report delay in the past', assertFails(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { delayReason: 'Traffic', delayedUntil: past() })));
await t('technician CANNOT report delay without reason', assertFails(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { delayReason: '', delayedUntil: future() })));
await t('technician confirms appointment', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { confirmedAt: future(), confirmedBy: 'tech1', confirmedByRole: 'technician', scheduleStatus: 'Confirmed', date: '1 Jan', time: '10:00 AM' })));
await t('technician CANNOT complete without report', assertFails(updateDoc(doc(t1, 'serviceRequests/rProgress'), { status: 'Completed' })));
await t('technician CANNOT complete with a report but no final quotation', assertFails((async () => {
  const b = writeBatch(t1);
  b.set(doc(t1, 'serviceReports/repNew'), { requestId: 'rProgress', customerId: 'cust1', technicianId: 'tech1',
    beforePhoto: photoRef('rProgress', 'before'), afterPhoto: photoRef('rProgress', 'after') });
  b.update(doc(t1, 'serviceRequests/rProgress'), { status: 'Completed', reportId: 'repNew', completedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Done' }) });
  await b.commit();
})()));
await t('technician completes with report + quotation + visit in same batch', assertSucceeds(finish(t1, 'rProgress', { cust: 'cust1', charges: { labour: 5000 } })));
await t('technician CANNOT write report for job not theirs', assertFails(setDoc(doc(t1, 'serviceReports/repBad'), { requestId: 'rOther', technicianId: 'tech1' })));
await t('technician CANNOT reject without reason', assertFails(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { status: 'Pending', technicianId: null, technicianName: null, lastRejection: { reason: '' } })));
await t('technician CANNOT reassign job to a friend', assertFails(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { technicianId: 'tech9' })));
await t('technician rejects with reason', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/rAssigned'), { status: 'Pending', technicianId: null, technicianName: null, technicianResponse: '', lastRejection: { reason: 'Too far', technicianId: 'tech1' }, rejectedTechnicianIds: arrayUnion('tech1'), timeline: arrayUnion({ action: 'Rejected' }) })));
await t('after rejecting, technician can no longer read it', assertFails(getDoc(doc(t1, 'serviceRequests/rAssigned'))));
await t('customer cancels pending request', assertSucceeds(cancel(c1, 'rAssigned')));

console.log('REPORTS');
await t('customer reads own report (query)', assertSucceeds(getDocs(query(collection(c1, 'serviceReports'), where('customerId', '==', 'cust1')))));
await t('customer CANNOT read old report without customerId', assertFails(getDoc(doc(c1, 'serviceReports/repOld'))));
await t('technician lists own reports', assertSucceeds(getDocs(query(collection(t1, 'serviceReports'), where('technicianId', '==', 'tech1')))));

console.log('FEEDBACK');
const fb = (db, id, extra = {}) => setDoc(doc(db, 'feedback/' + id), { requestId: id, customerId: 'cust1', technicianId: 'tech1', rating: 5, comment: 'Great', ...extra });
await t('customer can check a rating does not exist yet', assertSucceeds(getDoc(doc(c1, 'feedback/rDone'))));
await t('customer CANNOT rate unfinished job', assertFails(fb(c1, 'rPending')));
await t('customer CANNOT give 6 stars', assertFails(fb(c1, 'rDone', { rating: 6 })));
await t('customer CANNOT rate a different technician', assertFails(fb(c1, 'rDone', { technicianId: 'techOld' })));
await t("other customer CANNOT rate someone else's job", assertFails(fb(c2, 'rDone', { customerId: 'cust2' })));
await t('customer rates completed job', assertSucceeds(fb(c1, 'rDone')));
await t('a second rating cannot silently replace the first', assertFails(fb(c1, 'rDone2', { rating: 1 })));
await t('customer edits own rating', assertSucceeds(updateDoc(doc(c1, 'feedback/rDone2'), { rating: 3, comment: 'ok', editedAt: serverTimestamp() })));
await t('technician CANNOT edit their rating', assertFails(updateDoc(doc(t1, 'feedback/rDone2'), { rating: 5 })));
await t('technician reads own ratings', assertSucceeds(getDocs(query(collection(t1, 'feedback'), where('technicianId', '==', 'tech1')))));
await t('customer CANNOT delete rating', assertFails(deleteDoc(doc(c1, 'feedback/rDone2'))));
await t('admin deletes rating', assertSucceeds(deleteDoc(doc(admin, 'feedback/rDone2'))));

console.log('AIR CONDITIONERS');
const cmd = (db, id, extra = {}) => updateDoc(doc(db, 'airConditioners/' + id), { desiredPower: true, desiredSetTemperature: 22, desiredFanSpeed: 'Auto', desiredMode: 'Cool', commandId: 'c1', commandStatus: 'pending', commandRequestedAt: serverTimestamp(), commandRequestedBy: 'cust1', commandError: '', ...extra });
await t('owner sends valid command', assertSucceeds(cmd(c1, 'ac1')));
await t('owner CANNOT send 40°C', assertFails(cmd(c1, 'ac1', { desiredSetTemperature: 40 })));
await t('other customer CANNOT control it', assertFails(cmd(c2, 'ac1', { commandRequestedBy: 'cust2' })));
await t('simulator confirms state on simulated unit', assertSucceeds(updateDoc(doc(c1, 'airConditioners/ac1'), { power: true, setTemperature: 22, commandStatus: 'success', commandAckAt: serverTimestamp(), lastSeen: serverTimestamp() })));
await t('app CANNOT fake state on a REAL device unit', assertFails(updateDoc(doc(c1, 'airConditioners/acReal'), { power: true, commandStatus: 'success' })));
await t('owner CANNOT switch off simulated mode', assertFails(updateDoc(doc(c1, 'airConditioners/ac1'), { simulated: false })));
await t('owner adds a unit (simulated)', assertSucceeds(setDoc(doc(c1, 'airConditioners/acNew'), { ownerId: 'cust1', name: 'Bed', simulated: true })));
await t('customer lists own units', assertSucceeds(getDocs(query(collection(c1, 'airConditioners'), where('ownerId', '==', 'cust1')))));
await t('customer CANNOT list all units', assertFails(getDocs(collection(c1, 'airConditioners'))));
await t('admin lists all units', assertSucceeds(getDocs(collection(admin, 'airConditioners'))));

console.log('NOTIFICATIONS');
await t('user reads own notifications', assertSucceeds(getDocs(query(collection(c1, 'notifications'), where('recipientId', '==', 'cust1')))));
await t("user CANNOT read others' notifications", assertFails(getDocs(query(collection(c2, 'notifications'), where('recipientId', '==', 'cust1')))));
await t('admin reads admins feed', assertSucceeds(getDocs(query(collection(admin, 'notifications'), where('recipientId', '==', 'admins')))));
await t('customer CANNOT read admins feed', assertFails(getDocs(query(collection(c1, 'notifications'), where('recipientId', '==', 'admins')))));
await t('user marks own as read', assertSucceeds(updateDoc(doc(c1, 'notifications/n1'), { read: true, readAt: serverTimestamp() })));
await t('user CANNOT edit text', assertFails(updateDoc(doc(c1, 'notifications/n1'), { title: 'hacked' })));
await t('user dismisses own', assertSucceeds(deleteDoc(doc(c1, 'notifications/n1'))));
await t('user CANNOT create notification as someone else', assertFails(setDoc(doc(c1, 'notifications/x'), { recipientId: 'cust2', createdBy: 'admin1', read: false, title: 't', body: 'b' })));

console.log('OTHER');
await t('customer CANNOT read quotations', assertFails(getDocs(collection(c1, 'quotations'))));
await t('customer CANNOT change app settings', assertFails(setDoc(doc(c1, 'settings/app'), { serviceCategories: ['x'] })));
await t('customer reads app settings', assertSucceeds(getDoc(doc(c1, 'settings/app'))));
await t('admin edits app settings', assertSucceeds(setDoc(doc(admin, 'settings/app'), { serviceCategories: ['Repair'] })));
await t('customer CANNOT activate own subscription (server only)', assertFails(setDoc(doc(c1, 'subscriptions/cust1'), { customerId: 'cust1', plan: 'Basic', status: 'Active' })));
await t('customer reads own subscription', assertSucceeds(getDoc(doc(c1, 'subscriptions/cust1'))));
await t('customer reads own payment', assertSucceeds(getDoc(doc(c1, 'payments/pay1'))));
await t('customer lists own payments', assertSucceeds(getDocs(query(collection(c1, 'payments'), where('customerId', '==', 'cust1')))));
await t("customer CANNOT read another's payment", assertFails(getDoc(doc(c2, 'payments/pay1'))));
await t('customer CANNOT mark a payment paid', assertFails(updateDoc(doc(c1, 'payments/pay1'), { status: 'paid' })));
await t('customer CANNOT create a payment', assertFails(setDoc(doc(c1, 'payments/fake'), { customerId: 'cust1', status: 'paid' })));
await t('admin reads all payments', assertSucceeds(getDocs(collection(admin, 'payments'))));
await t("customer CANNOT read another's subscription", assertFails(getDoc(doc(c1, 'subscriptions/cust2'))));

console.log('CHAT');
const msg = (uid, name, role, text = 'I am outside') => ({ senderId: uid, senderName: name, senderRole: role, text, createdAt: serverTimestamp() });
await t('customer reads own job chat', assertSucceeds(getDocs(collection(c1, 'serviceRequests/rChat/messages'))));
await t('assigned technician reads job chat', assertSucceeds(getDocs(collection(t1, 'serviceRequests/rChat/messages'))));
await t('admin reads job chat', assertSucceeds(getDocs(collection(admin, 'serviceRequests/rChat/messages'))));
await t("other customer CANNOT read chat", assertFails(getDocs(collection(c2, 'serviceRequests/rChat/messages'))));
await t('other technician CANNOT read chat', assertFails(getDocs(collection(t2, 'serviceRequests/rChat/messages'))));
await t('customer sends message', assertSucceeds(setDoc(doc(c1, 'serviceRequests/rChat/messages/m1'), msg('cust1', 'Aina', 'customer'))));
await t('technician sends message', assertSucceeds(setDoc(doc(t1, 'serviceRequests/rChat/messages/m2'), msg('tech1', 'Tariq', 'technician'))));
await t('admin sends message', assertSucceeds(setDoc(doc(admin, 'serviceRequests/rChat/messages/m3'), msg('admin1', 'Admin', 'admin'))));
await t('CANNOT send as someone else', assertFails(setDoc(doc(c1, 'serviceRequests/rChat/messages/m4'), msg('tech1', 'Tariq', 'technician'))));
await t('CANNOT fake role', assertFails(setDoc(doc(c1, 'serviceRequests/rChat/messages/m5'), msg('cust1', 'Aina', 'admin'))));
await t('CANNOT send empty message', assertFails(setDoc(doc(c1, 'serviceRequests/rChat/messages/m6'), msg('cust1', 'Aina', 'customer', ''))));
await t('CANNOT send >1000 characters', assertFails(setDoc(doc(c1, 'serviceRequests/rChat/messages/m7'), msg('cust1', 'Aina', 'customer', 'x'.repeat(1001)))));
await t('CANNOT send after job completed', assertFails(setDoc(doc(c1, 'serviceRequests/rChatDone/messages/m8'), msg('cust1', 'Aina', 'customer'))));
await t('can still read chat after completed', assertSucceeds(getDocs(collection(c1, 'serviceRequests/rChatDone/messages'))));
await t('other customer CANNOT post into chat', assertFails(setDoc(doc(c2, 'serviceRequests/rChat/messages/m9'), msg('cust2', 'Ben', 'customer'))));
await t('customer CANNOT edit a message', assertFails(updateDoc(doc(c1, 'serviceRequests/rChat/messages/m0'), { text: 'changed' })));
await t('customer CANNOT delete a message', assertFails(deleteDoc(doc(c1, 'serviceRequests/rChat/messages/m0'))));

console.log('MAINTENANCE REMINDER');
await t('customer saves which reminder was shown', assertSucceeds(setDoc(doc(c1, 'users/cust1'), { lastMaintenanceReminder: '2026-10-20' }, { merge: true })));
await t('customer adds own reminder notification', assertSucceeds(setDoc(doc(c1, 'notifications/maintenance_cust1_2026-10-20'), { recipientId: 'cust1', title: 'AC service reminder', body: 'Due', read: false, createdBy: 'cust1', createdAt: serverTimestamp() })));
// one reminder per covered AC unit: users/{uid}.maintenanceReminders = {acId: due date}
const unitReminder = (db, uid, acId, key) => { const b = writeBatch(db);
  b.set(doc(db, `notifications/maintenance_${uid}_${acId}_${key}`), { recipientId: uid, title: 'AC service reminder', body: `Your next AC service for ${acId} is due on ${key}. Book a service so your AC keeps running well.`,
    type: 'maintenance_reminder', category: 'schedule', requestId: '', requestCode: '', read: false, createdAt: serverTimestamp(), createdBy: uid });
  b.set(doc(db, `users/${uid}`), { maintenanceReminders: { [acId]: key } }, { merge: true });
  return b.commit(); };
await t('customer saves a unit reminder (notification + maintenanceReminders, like the app)', assertSucceeds(unitReminder(c1, 'cust1', 'ac1', '2026-10-20')));
await t('customer saves the reminder of a second unit', assertSucceeds(unitReminder(c1, 'cust1', 'acReal', '2026-10-24')));
await t('  ...both units are remembered', assertSucceeds((async () => {
  const m = (await getDoc(doc(c1, 'users/cust1'))).data().maintenanceReminders;
  if (m.ac1 !== '2026-10-20' || m.acReal !== '2026-10-24') throw new Error(JSON.stringify(m));
})()));
await t('customer moves a unit to its next due date', assertSucceeds(setDoc(doc(c1, 'users/cust1'), { maintenanceReminders: { ac1: '2027-01-20' } }, { merge: true })));
await t("customer CANNOT write another customer's maintenanceReminders", assertFails(setDoc(doc(c1, 'users/cust2'), { maintenanceReminders: { ac9: '2026-10-20' } }, { merge: true })));
await t('maintenanceReminders CANNOT hold more than 20 units', assertFails(updateDoc(doc(c1, 'users/cust1'),
  { maintenanceReminders: Object.fromEntries(Array.from({ length: 21 }, (_, i) => ['unit' + i, '2026-10-20'])) })));
await t('maintenanceReminders must be a map', assertFails(updateDoc(doc(c1, 'users/cust1'), { maintenanceReminders: '2026-10-20' })));
await t('maintenanceReminders values must be texts', assertFails(updateDoc(doc(c1, 'users/cust1'), { maintenanceReminders: { ac1: 20261020 } })));
await t('maintenanceReminders values must be due dates', assertFails(setDoc(doc(c1, 'users/cust1'), { maintenanceReminders: { ac1: 'x'.repeat(500) } }, { merge: true })));
await t('an old-style date key (no leading zeros) is still accepted', assertSucceeds(setDoc(doc(c1, 'users/cust1'), { maintenanceReminders: { acNew: '2026-11-2' } }, { merge: true })));
await t('a profile edit still works next to maintenanceReminders', assertSucceeds(updateDoc(doc(c1, 'users/cust1'), { name: 'Aina' })));

console.log('SERVICE LOCATION');
const signUpWithAddress = (uid, address) => setDoc(doc(as(uid), `users/${uid}`), { name: 'New', role: 'customer', address: addrText, addressDetails: address });
await t('customer signs up with a full address', assertSucceeds(signUpWithAddress('locCust1', addr())));
await t('customer signs up with a map pin', assertSucceeds(signUpWithAddress('locCust2', addr({ pin: new GeoPoint(2.99, 101.79) }))));
await t('sign-up CANNOT save a 4-number postcode', assertFails(signUpWithAddress('locBad1', addr({ postcode: '4300' }))));
await t('sign-up CANNOT save an address without street', assertFails(signUpWithAddress('locBad2', addr({ street: '' }))));
await t('sign-up CANNOT add unknown address parts', assertFails(signUpWithAddress('locBad3', addr({ gpsHistory: 'x' }))));
await t('sign-up CANNOT save a pin that is not a map point', assertFails(signUpWithAddress('locBad4', addr({ pin: 'here' }))));
await t('customer edits own address in profile', assertSucceeds(updateDoc(doc(c1, 'users/cust1'), { address: addrText, addressDetails: addr({ unit: 'No. 14' }) })));
await t('customer CANNOT save a half address in profile', assertFails(updateDoc(doc(c1, 'users/cust1'), { addressDetails: addr({ city: '' }) })));
await t('customer clears own address', assertSucceeds(updateDoc(doc(c1, 'users/cust1'), { address: '', addressDetails: deleteField() })));
await t('customer books with a structured address', assertSucceeds(mkReq(c1, 'newLoc1', undefined, { location: addrText, locationDetails: addr() })));
await t('customer CANNOT book with a half address', assertFails(mkReq(c1, 'newLoc2', undefined, { location: addrText, locationDetails: addr({ unit: '' }) })));
await t('old app can still book with only the text address', assertSucceeds(mkReq(c1, 'newLoc3', undefined, { location: 'Kajang' })));
const moveTo = (db, id, extra = {}) => updateDoc(doc(db, 'serviceRequests/' + id), { location: addrText, locationDetails: addr({ pin: new GeoPoint(2.99, 101.79) }), updatedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Address changed' }), ...extra });
await t('customer changes address of a pending request', assertSucceeds(moveTo(c1, 'rPending')));
await t('customer changes address of an assigned request', assertSucceeds(moveTo(c1, 'rLoc')));
await t('assigned technician sees the new address', assertSucceeds((async () => {
  const d = (await getDoc(doc(t1, 'serviceRequests/rLoc'))).data();
  if (d.location !== addrText || d.locationDetails.postcode !== '43000' || !(d.locationDetails.pin instanceof GeoPoint)) throw new Error('address not saved');
})()));
await t('admin sees the new address', assertSucceeds(getDoc(doc(admin, 'serviceRequests/rLoc'))));
await t('customer CANNOT change address after work started', assertFails(moveTo(c1, 'rWork')));
await t('customer CANNOT change status while changing address', assertFails(moveTo(c1, 'rLoc', { status: 'Completed' })));
await t('customer CANNOT change technician while changing address', assertFails(moveTo(c1, 'rLoc', { technicianId: 'tech9' })));
await t("customer CANNOT change another's address", assertFails(moveTo(c2, 'rLoc')));
await t('customer CANNOT save a half address on a request', assertFails(moveTo(c1, 'rLoc', { locationDetails: addr({ postcode: '' }) })));
await t('customer CANNOT wipe the timeline while changing address', assertFails(moveTo(c1, 'rLoc', { timeline: [] })));
await t('technician CANNOT change the address', assertFails(updateDoc(doc(t1, 'serviceRequests/rLoc'), { location: 'Somewhere', locationDetails: addr() })));

console.log('BEFORE / AFTER SERVICE PHOTOS');
const up = (db, reqId, kind, extra = {}) => setDoc(doc(db, `serviceRequests/${reqId}/reportPhotos/${kind}`), photo(reqId, kind, extra));
await t('assigned technician uploads Before Service photo', assertSucceeds(up(t1, 'rWork', 'before')));
await t('assigned technician uploads After Service photo', assertSucceeds(up(t1, 'rWork', 'after')));
await t('technician retakes (replaces) a photo', assertSucceeds(up(t1, 'rWork', 'before', { sizeBytes: 2900, width: 960, height: 1280 })));
await t('photo is linked to the job, technician and time', assertSucceeds((async () => {
  const d = (await getDoc(doc(t1, 'serviceRequests/rWork/reportPhotos/before'))).data();
  if (d.requestId !== 'rWork' || d.technicianId !== 'tech1' || !(d.uploadedAt instanceof Timestamp) || d.imageBase64 !== jpeg) throw new Error('photo data wrong');
})()));
await t('technician CANNOT upload before the work started', assertFails(up(t1, 'rChat', 'before')));
await t('technician CANNOT change photos after completed', assertFails(up(t1, 'rDone', 'before')));
await t('other technician CANNOT upload to the job', assertFails(up(tOld, 'rWork', 'before', { technicianId: 'techOld' })));
await t('pending technician CANNOT upload', assertFails(up(t2, 'rWork', 'before', { technicianId: 'tech2' })));
await t('CANNOT upload in the name of another technician', assertFails(up(t1, 'rWork', 'after', { technicianId: 'techOld' })));
await t('CANNOT use an unknown photo type', assertFails(up(t1, 'rWork', 'middle')));
await t('CANNOT save a photo under the wrong type', assertFails(up(t1, 'rWork', 'after', { kind: 'before' })));
await t('CANNOT link a photo to another job', assertFails(up(t1, 'rWork', 'after', { requestId: 'rOther' })));
await t('CANNOT save a photo that is too large', assertFails(up(t1, 'rWork', 'after', { imageBase64: 'A'.repeat(820004) })));
await t('CANNOT save an empty photo', assertFails(up(t1, 'rWork', 'after', { imageBase64: '' })));
await t('CANNOT save a file that is not JPEG', assertFails(up(t1, 'rWork', 'after', { contentType: 'text/html' })));
await t('CANNOT add extra fields (e.g. GPS)', assertFails(up(t1, 'rWork', 'after', { gps: new GeoPoint(3, 101) })));
await t('CANNOT fake the upload time', assertFails(up(t1, 'rWork', 'after', { uploadedAt: past() })));
await t('customer CANNOT upload or change photos', assertFails(up(c1, 'rWork', 'after', { technicianId: 'cust1' })));
await t('technician CANNOT delete a photo', assertFails(deleteDoc(doc(t1, 'serviceRequests/rWork/reportPhotos/after'))));
await t('customer sees the photos of own job', assertSucceeds(getDoc(doc(c1, 'serviceRequests/rWork/reportPhotos/before'))));
await t('customer can check a photo that is not there yet', assertSucceeds(getDoc(doc(c1, 'serviceRequests/rNoPhotos/reportPhotos/before'))));
await t('other customer CANNOT see the photos', assertFails(getDoc(doc(c2, 'serviceRequests/rWork/reportPhotos/before'))));
await t('other technician CANNOT see the photos', assertFails(getDoc(doc(tOld, 'serviceRequests/rWork/reportPhotos/before'))));
await t('signed-out user CANNOT see the photos', assertFails(getDoc(doc(anon, 'serviceRequests/rWork/reportPhotos/before'))));
await t('admin sees the photos', assertSucceeds(getDocs(collection(admin, 'serviceRequests/rWork/reportPhotos'))));
const complete = (db, reqId, reportId, extra = {}) => { const b = writeBatch(db);
  b.set(doc(db, 'serviceReports/' + reportId), { requestId: reqId, customerId: 'cust1', technicianId: 'tech1', beforePhoto: photoRef(reqId, 'before'), afterPhoto: photoRef(reqId, 'after'), ...extra });
  const q = calc({ labour: 1000 }, {});
  delete q._used; delete q._key;
  b.set(doc(db, 'quotations/' + reqId), { ...q, requestId: reqId, requestCode: 'SR', customerId: extra.customerId || 'cust1', customerName: 'C', technicianId: 'tech1',
    technicianName: 'Tariq', acName: '', serviceState: '', reportId, status: 'Pending Payment', paymentId: '', note: '', notes: [], createdAt: serverTimestamp() });
  b.update(doc(db, 'serviceRequests/' + reqId), { status: 'Completed', reportId, completedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Done' }),
    paymentStatus: 'Pending Payment', quotationTotalSen: 1000 });
  return b.commit(); };
await t('CANNOT complete without the photos', assertFails(complete(t1, 'rNoPhotos', 'repNoPhotos')));
await t('CANNOT complete with photos taken by another technician', assertFails(complete(t1, 'rMoved', 'repMoved')));
await t('CANNOT send a report without the photo references', assertFails(complete(t1, 'rWork', 'repNoRefs', { beforePhoto: null })));
await t("CANNOT complete a job with another job's report", assertFails((async () => {
  const b = writeBatch(t1);
  b.set(doc(t1, 'serviceReports/repSwap'), { requestId: 'rWork', customerId: 'cust1', technicianId: 'tech1', beforePhoto: photoRef('rWork', 'before'), afterPhoto: photoRef('rWork', 'after') });
  b.update(doc(t1, 'serviceRequests/rNoPhotos'), { status: 'Completed', reportId: 'repSwap', timeline: arrayUnion({ action: 'Done' }) });
  await b.commit();
})()));
await t('admin can still mark a job Completed (business rule)', assertSucceeds(updateDoc(doc(admin, 'serviceRequests/rMoved'), { status: 'Completed' })));
await t('admin can remove a wrong photo', assertSucceeds(deleteDoc(doc(admin, 'serviceRequests/rMoved/reportPhotos/after'))));

console.log('FULL WORKFLOW (sign-up -> booking -> photos -> report -> viewing)');
// The same steps the apps do, one after the other, with fresh logins at the end.
await t('1. customer signs up with address', assertSucceeds(signUpWithAddress('flowCust', addr({ pin: new GeoPoint(2.9935, 101.7871) }))));
const flow = as('flowCust');
await t('2. customer books using the saved address', assertSucceeds((async () => {
  const me = (await getDoc(doc(flow, 'users/flowCust'))).data();
  await runTransaction(flow, async (tx) => {
    const c = await tx.get(doc(flow, 'counters/serviceRequests'));
    const no = c.data().next;
    tx.set(doc(flow, 'counters/serviceRequests'), { next: no + 1 });
    tx.set(doc(flow, 'serviceRequests/rFlow'), { requestId: 'rFlow', requestNo: no, requestCode: 'SR-' + no, customerId: 'flowCust', customerName: 'New',
      status: 'Pending', technicianId: null, preferredAt: future(), location: me.address, locationDetails: me.addressDetails, timeline: tl(1) });
  });
})()));
await t('3. admin assigns the technician', assertSucceeds(updateDoc(doc(admin, 'serviceRequests/rFlow'), { status: 'Assigned', technicianId: 'tech1', technicianName: 'Tariq', timeline: arrayUnion({ action: 'Assigned to Tariq' }) })));
await t('4. technician sees the address and accepts', assertSucceeds((async () => {
  const d = (await getDoc(doc(t1, 'serviceRequests/rFlow'))).data();
  if (d.locationDetails.city !== 'Kajang' || d.locationDetails.pin.latitude !== 2.9935) throw new Error('address missing');
  await updateDoc(doc(t1, 'serviceRequests/rFlow'), { technicianResponse: 'Accepted', acceptedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Accepted' }) });
})()));
await t('5. technician CANNOT add photos before starting', assertFails(up(t1, 'rFlow', 'before', { customerId: 'flowCust' })));
await t('6. technician starts the service', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/rFlow'), { status: 'In Progress', startedAt: serverTimestamp(), workStage: '', timeline: arrayUnion({ action: 'Status: In Progress' }) })));
await t('7. customer can no longer change the address', assertFails(moveTo(flow, 'rFlow')));
await t('8. report is blocked while photos are missing', assertFails(complete(t1, 'rFlow', 'repFlowEarly', { customerId: 'flowCust' })));
await t('9. technician uploads Before Service photo', assertSucceeds(up(t1, 'rFlow', 'before', { customerId: 'flowCust' })));
await t('10. technician uploads After Service photo', assertSucceeds(up(t1, 'rFlow', 'after', { customerId: 'flowCust', imageBase64: jpeg.split('').reverse().join('') })));
await t('11. technician submits the report and completes (one transaction)', assertSucceeds(runTransaction(t1, async (tx) => {
  const refs = {};
  for (const kind of ['before', 'after']) {
    const p = await tx.get(doc(t1, `serviceRequests/rFlow/reportPhotos/${kind}`));
    if (!p.exists()) throw new Error('missing ' + kind);
    refs[kind] = { path: `serviceRequests/rFlow/reportPhotos/${kind}`, technicianId: p.data().technicianId, uploadedAt: p.data().uploadedAt, sizeBytes: p.data().sizeBytes };
  }
  const sub = await tx.get(doc(t1, 'subscriptions/flowCust'));
  if (sub.exists()) throw new Error('no plan expected');
  const q = calc({ general: 8000, parts: [[2500]] }, { transport: true, state: 'Selangor' });
  delete q._used; delete q._key;
  tx.set(doc(t1, 'serviceReports/repFlow'), { requestId: 'rFlow', customerId: 'flowCust', technicianId: 'tech1', technicianName: 'Tariq', findings: 'Gas low', beforePhoto: refs.before, afterPhoto: refs.after, createdAt: serverTimestamp() });
  tx.set(doc(t1, 'quotations/rFlow'), { ...q, requestId: 'rFlow', requestCode: 'SR-x', customerId: 'flowCust', customerName: 'New', technicianId: 'tech1', technicianName: 'Tariq',
    acName: '', serviceState: 'Selangor', reportId: 'repFlow', status: 'Pending Payment', paymentId: '', note: '', notes: [], createdAt: serverTimestamp() });
  tx.update(doc(t1, 'serviceRequests/rFlow'), { status: 'Completed', completedAt: serverTimestamp(), technicianResponse: 'Accepted', workStage: '', reportId: 'repFlow',
    paymentStatus: 'Pending Payment', quotationTotalSen: q.totalSen, updatedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Completed – report submitted' }) });
  tx.set(doc(t1, 'notifications/flow_c'), { recipientId: 'flowCust', title: 'done', body: 'b', read: false, createdBy: 'tech1', createdAt: serverTimestamp() });
  tx.set(doc(t1, 'notifications/flow_a'), { recipientId: 'admins', title: 'done', body: 'b', read: false, createdBy: 'tech1', createdAt: serverTimestamp() });
})));
await t('12. photos are locked after completion', assertFails(up(t1, 'rFlow', 'before', { customerId: 'flowCust' })));
const checkReport = async (db, who) => {
  const rep = (await getDoc(doc(db, 'serviceReports/repFlow'))).data();
  const before = (await getDoc(doc(db, rep.beforePhoto.path))).data();
  const after = (await getDoc(doc(db, rep.afterPhoto.path))).data();
  if (before.imageBase64 !== jpeg || after.imageBase64 === jpeg || before.kind !== 'before' || after.kind !== 'after') throw new Error(who + ' got wrong photos');
  const req = (await getDoc(doc(db, 'serviceRequests/rFlow'))).data();
  if (req.status !== 'Completed' || req.locationDetails.postcode !== '43000') throw new Error(who + ' got wrong request');
};
await t('13. customer opens the report with both photos', assertSucceeds(checkReport(flow, 'customer')));
await t('14. admin opens the report with both photos', assertSucceeds(checkReport(admin, 'admin')));
await t('15. technician opens own report with both photos', assertSucceeds(checkReport(t1, 'technician')));
await t('16. after logging in again everything is still there', assertSucceeds((async () => {
  const fresh = env.authenticatedContext('flowCust', { email: 'flow@x.com' }).firestore();
  await checkReport(fresh, 'fresh customer login');
  const me = (await getDoc(doc(fresh, 'users/flowCust'))).data();
  if (me.addressDetails.street !== 'Jalan Mawar 3') throw new Error('profile address lost');
})()));
await t('17. other customer still CANNOT see the report photos', assertFails(getDoc(doc(c2, 'serviceRequests/rFlow/reportPhotos/before'))));

console.log('AC CARE PLANS, FINAL QUOTATIONS, ON HOLD / RETURN VISITS');
const days = (n) => Timestamp.fromMillis(Date.now() + n * 864e5);
const YEAR = '2026-01-10';
// Newer plan documents also keep the end of the free-service year (CareService.nextPeriod):
// yearEnd = yearStart + 12 months, nextYearKey = the key of the year that starts there.
const keyOf = (ts) => new Date(ts.toMillis() + 8 * 36e5).toISOString().slice(0, 10); // yearKeyOf (Malaysia date)
const yearBefore = (ts) => { const d = new Date(ts.toMillis()); d.setUTCFullYear(d.getUTCFullYear() - 1); return Timestamp.fromMillis(d.getTime()); };
const yearUntil = (end) => ({ yearStart: yearBefore(end), yearKey: keyOf(yearBefore(end)), yearEnd: end, nextYearKey: keyOf(end) });
const bigYear = yearUntil(days(-1)); // anniversary yesterday, inside the paid month
const annYear = yearUntil(days(-3)); // anniversary 3 days ago, inside the paid month
const preYear = yearUntil(days(5)); // anniversary in 5 days, inside the paid month
const subs = {
  basicCust: { customerId: 'basicCust', planId: 'basic', plan: 'Basic Care', status: 'Active', expiresAt: days(20), yearKey: YEAR, coveredUnitIds: ['acB'], coveredUnits: [{ id: 'acB', name: 'Living' }], autoRenew: true },
  bigCust: { customerId: 'bigCust', planId: 'premium', plan: 'Premium Care', status: 'Active', expiresAt: days(20), ...bigYear, coveredUnitIds: ['acG'], coveredUnits: [{ id: 'acG', name: 'Big' }],
    allowance: { acG: { yearKey: bigYear.nextYearKey, used: 1 } } },
  // Basic (1 free service a year): last year's service was used, the new year began 3 days ago
  annCust: { customerId: 'annCust', planId: 'basic', plan: 'Basic Care', status: 'Active', expiresAt: days(20), ...annYear, coveredUnitIds: ['acA'], coveredUnits: [{ id: 'acA', name: 'Office' }],
    allowance: { acA: { yearKey: annYear.yearKey, used: 1 } } },
  // Standard (2 a year): one used this year, the new year only starts in 5 days
  preCust: { customerId: 'preCust', planId: 'standard', plan: 'Standard Care', status: 'Active', expiresAt: days(20), ...preYear, coveredUnitIds: ['acQ'], coveredUnits: [{ id: 'acQ', name: 'Kitchen' }],
    allowance: { acQ: { yearKey: preYear.yearKey, used: 1 } } },
  premCust: { customerId: 'premCust', planId: 'premium', plan: 'Premium Care', status: 'Active', expiresAt: days(20), yearKey: YEAR, coveredUnitIds: ['acP'], coveredUnits: [{ id: 'acP', name: 'Bedroom' }],
    allowance: { acP: { yearKey: YEAR, used: 4 } } },
  oldCust: { customerId: 'oldCust', planId: 'standard', plan: 'Standard Care', status: 'Active', expiresAt: days(-2), yearKey: YEAR, coveredUnitIds: ['acO'], coveredUnits: [{ id: 'acO', name: 'Hall' }] },
};
const jobIds = ['jBig', 'jBasic', 'jBasicBad1', 'jBasicBad2', 'jBasicBad3', 'jBasicBad4', 'jBasicBad5', 'jPrem', 'jPremBad', 'jPremJohor', 'jOld', 'jOldBad', 'jAssigned', 'jHold', 'jRe',
  'jAnn', 'jAnnBad1', 'jAnnBad2', 'jAnnBad3', 'jPre', 'jPre2', 'jPreBad', 'jPart', 'jPartBad1', 'jPartBad2', 'jRep', 'jHold2'];
const jobCust = { jBig: 'bigCust', jBasic: 'basicCust', jBasicBad1: 'basicCust', jBasicBad2: 'basicCust', jBasicBad3: 'basicCust', jBasicBad4: 'basicCust', jBasicBad5: 'basicCust',
  jPrem: 'premCust', jPremBad: 'premCust', jPremJohor: 'premCust', jOld: 'oldCust', jOldBad: 'oldCust', jAssigned: 'basicCust', jHold: 'basicCust', jRe: 'basicCust',
  jAnn: 'annCust', jAnnBad1: 'annCust', jAnnBad2: 'annCust', jAnnBad3: 'annCust', jPre: 'preCust', jPre2: 'preCust', jPreBad: 'preCust',
  jPart: 'partCust', jPartBad1: 'partCust', jPartBad2: 'partCust', jRep: 'partCust', jHold2: 'basicCust' };
const jobAc = { basicCust: 'acB', premCust: 'acP', oldCust: 'acO', bigCust: 'acG', annCust: 'acA', preCust: 'acQ', partCust: 'acZ' };
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  for (const [uid, d] of Object.entries(subs)) {
    await setDoc(doc(db, 'subscriptions/' + uid), d);
    await setDoc(doc(db, 'users/' + uid), { role: 'customer', name: uid });
  }
  for (const id of jobIds) {
    const cust = jobCust[id];
    await setDoc(doc(db, 'serviceRequests/' + id), { requestId: id, customerId: cust, customerName: cust, issue: 'Service', timeline: tl(1),
      status: id === 'jAssigned' ? 'Assigned' : 'In Progress', technicianId: 'tech1', technicianName: 'Tariq',
      airConditionerId: jobAc[cust], locationDetails: addr(id === 'jPremJohor' ? { state: 'Johor', city: 'Johor Bahru', postcode: '80000' } : {}) });
    for (const kind of ['before', 'after']) {
      await setDoc(doc(db, `serviceRequests/${id}/reportPhotos/${kind}`), { ...photo(id, kind), customerId: cust, uploadedAt: Timestamp.now() });
    }
  }
  // a customer with no plan (part line checks)
  await setDoc(doc(db, 'users/partCust'), { role: 'customer', name: 'partCust' });
  // jHold2 was put On Hold once (visit 1) and resumed: it is now visit 2
  await updateDoc(doc(db, 'serviceRequests/jHold2'), { visitCount: 2, lastVisitId: 'oldVisit', holdReason: 'Spare parts unavailable' });
  await setDoc(doc(db, 'serviceRequests/jHold2/visits/oldVisit'), { visitNo: 1, outcome: 'Incomplete', reason: 'Spare parts unavailable', details: '', progress: 'Found a bad capacitor',
    nextVisitNotes: '', workDone: '', missingParts: [], expectedReturnAt: null, technicianId: 'tech1', technicianName: 'Tariq', startedAt: null, photoCount: 0, createdAt: Timestamp.now() });
});
const cB = as('basicCust'), cP = as('premCust');
const fresh = async (uid) => { let d; await env.withSecurityRulesDisabled(async (ctx) => { d = (await getDoc(doc(ctx.firestore(), 'subscriptions/' + uid))).data(); }); return d; };

// --- subscriptions ---
await t('customer turns renewal reminders off', assertSucceeds(updateDoc(doc(cB, 'subscriptions/basicCust'), { autoRenew: false, updatedAt: serverTimestamp() })));
await t('customer CANNOT extend own plan', assertFails(updateDoc(doc(cB, 'subscriptions/basicCust'), { expiresAt: days(400) })));
await t('customer CANNOT upgrade own plan', assertFails(updateDoc(doc(cB, 'subscriptions/basicCust'), { planId: 'premium' })));
await t('customer CANNOT reset own free services', assertFails(updateDoc(doc(cP, 'subscriptions/premCust'), { 'allowance.acP': { yearKey: YEAR, used: 0 } })));
await t('technician reads one subscription by id', assertSucceeds(getDoc(doc(t1, 'subscriptions/basicCust'))));
await t('technician CANNOT list subscriptions', assertFails(getDocs(collection(t1, 'subscriptions'))));
await t('pending technician CANNOT read subscriptions', assertFails(getDoc(doc(t2, 'subscriptions/basicCust'))));
await t('technician CANNOT reset free services on its own', assertFails(updateDoc(doc(t1, 'subscriptions/premCust'), { 'allowance.acP': { yearKey: YEAR, used: 0 }, lastServiceRequestId: 'jPrem' })));

// --- booking with the plan ---
const book = (db, uid, id, extra = {}) => runTransaction(db, async (tx) => {
  const c = await tx.get(doc(db, 'counters/serviceRequests'));
  const no = c.data().next;
  tx.set(doc(db, 'counters/serviceRequests'), { next: no + 1 });
  tx.set(doc(db, 'serviceRequests/' + id), { requestId: id, requestNo: no, requestCode: 'SR-' + no, customerId: uid, customerName: uid, status: 'Pending',
    technicianId: null, preferredAt: future(), timeline: tl(1), airConditionerId: jobAc[uid] || '', ...extra });
});
await t('subscriber books with their real plan (admin priority)', assertSucceeds(book(cB, 'basicCust', 'bk1', { subscriberPlan: { planId: 'basic', planName: 'Basic Care' } })));
await t('customer CANNOT claim a plan they do not have', assertFails(book(c2, 'cust2', 'bk2', { subscriberPlan: { planId: 'premium', planName: 'Premium Care' } })));
await t('subscriber CANNOT claim a higher plan', assertFails(book(cB, 'basicCust', 'bk3', { subscriberPlan: { planId: 'premium', planName: 'Premium Care' } })));
await t('expired plan CANNOT be claimed', assertFails(book(as('oldCust'), 'oldCust', 'bk4', { subscriberPlan: { planId: 'standard', planName: 'Standard Care' } })));
await t('customer CANNOT book a request that is already Paid', assertFails(book(cB, 'basicCust', 'bk5', { paymentStatus: 'Paid' })));

// --- final quotation: the server repeats the calculation ---
const basicItems = { general: 8000, labour: 6000, parts: [[4000]] };
await t('Basic: free service + 5% discount, recorded once (RM100 eligible -> RM5 off)', assertSucceeds(
  finish(t1, 'jBasic', { cust: 'basicCust', acId: 'acB', state: 'Selangor', charges: basicItems, transport: true, sub: subs.basicCust })));
await t('  ...the free service was counted on the subscription', assertSucceeds((async () => {
  const d = await fresh('basicCust');
  if (d.allowance.acB.used !== 1 || d.allowance.acB.yearKey !== YEAR || d.unitService.acB.requestId !== 'jBasic') throw new Error(JSON.stringify(d.allowance));
  let q; await env.withSecurityRulesDisabled(async (ctx) => { q = (await getDoc(doc(ctx.firestore(), 'quotations/jBasic'))).data(); });
  if (q.discountSen !== 500 || q.coveredGeneralSen !== 8000 || q.totalSen !== 18000 + 3000 - 8000 - 500) throw new Error('total ' + q.totalSen);
})()));
const basicNow = { ...subs.basicCust, allowance: { acB: { yearKey: YEAR, used: 1 } } };
await t('biggest possible completion (8 parts, every charge, free service, transport, 2 notifications) fits the rules limit', assertSucceeds((async () => {
  const premNow = subs.bigCust;
  const charges = { general: 8000, generalQty: 2, labour: 9000, parts: [[100], [200, 2], [300], [400], [500], [600], [700], [800, 3]], gas: 15000, other: 2000 };
  const base = calc(charges, { sub: premNow, acId: 'acG', state: 'Selangor', transport: true });
  const { _used, _key, ...amounts } = base;
  const b = writeBatch(t1);
  b.set(doc(t1, 'serviceReports/rep_big'), { requestId: 'jBig', customerId: 'bigCust', technicianId: 'tech1', beforePhoto: photoRef('jBig', 'before'), afterPhoto: photoRef('jBig', 'after'),
    gasCheck: { pressurePsi: 120, leak: 'No leak found' }, recommendation: 'x'.repeat(900) });
  b.set(doc(t1, 'quotations/jBig'), { ...amounts, requestId: 'jBig', requestCode: 'SR-1234', customerId: 'bigCust', customerName: 'Big', technicianId: 'tech1', technicianName: 'Tariq',
    acName: 'Bedroom', serviceState: 'Selangor', reportId: 'rep_big', status: 'Pending Payment', paymentId: '', note: 'n'.repeat(400),
    notes: ['One free general service from the plan was used for this AC unit.'], createdAt: serverTimestamp() });
  b.update(doc(t1, 'serviceRequests/jBig'), { status: 'Completed', reportId: 'rep_big', completedAt: serverTimestamp(), technicianResponse: 'Accepted', workStage: '', updatedAt: serverTimestamp(),
    timeline: arrayUnion({ action: 'Done' }), paymentStatus: 'Pending Payment', quotationTotalSen: amounts.totalSen });
  // (the plan has a yearEnd that has passed: the most work for the rules)
  b.update(doc(t1, 'subscriptions/bigCust'), { 'unitService.acG': { lastServiceAt: serverTimestamp(), requestId: 'jBig' }, 'allowance.acG': { yearKey: bigYear.nextYearKey, used: 2 },
    lastServiceRequestId: 'jBig', updatedAt: serverTimestamp() });
  b.set(doc(t1, 'notifications/big_c'), { recipientId: 'bigCust', title: 'done', body: 'b', type: 'request_completed', category: 'requests', requestId: 'jBig', requestCode: 'SR-1234', read: false, createdBy: 'tech1', createdAt: serverTimestamp() });
  b.set(doc(t1, 'notifications/big_a'), { recipientId: 'admins', title: 'done', body: 'b', type: 'request_completed', category: 'requests', requestId: 'jBig', requestCode: 'SR-1234', read: false, createdBy: 'tech1', createdAt: serverTimestamp() });
  await b.commit();
  if (!amounts.freeService || amounts.transportWaivedSen !== 3000) throw new Error('benefits');
})()));
await t('the same free service CANNOT be used twice', assertFails(finish(t1, 'jBasicBad1', { cust: 'basicCust', acId: 'acB', state: 'Selangor', charges: basicItems,
  sub: subs.basicCust /* stale: still thinks 0 used */ })));
await t('a bigger discount is refused', assertFails(finish(t1, 'jBasicBad2', { cust: 'basicCust', acId: 'acB', charges: { labour: 10000 }, sub: basicNow,
  tamper: (q) => ({ ...q, discountSen: 1000, totalSen: 9000 }) })));
await t('a wrong total is refused', assertFails(finish(t1, 'jBasicBad3', { cust: 'basicCust', acId: 'acB', charges: { labour: 10000 }, sub: basicNow,
  tamper: (q) => ({ ...q, totalSen: q.totalSen - 100 }) })));
await t('spare parts that do not add up are refused', assertFails(finish(t1, 'jBasicBad4', { cust: 'basicCust', acId: 'acB', sub: basicNow,
  charges: { parts: [[5000, 2]] }, tamper: (q) => ({ ...q, partsSen: 5000, discountSen: 250, totalSen: 4750 }) })));
await t('a discount on the general service is refused', assertFails(finish(t1, 'jBasicBad5', { cust: 'basicCust', acId: 'acB', sub: basicNow,
  charges: { general: 8000 }, tamper: (q) => ({ ...q, discountSen: 400, totalSen: 7600 }) })));
await t('Premium with no free services left pays for the general service', assertSucceeds(finish(t1, 'jPrem', { cust: 'premCust', acId: 'acP', state: 'Selangor',
  charges: { general: 8000 }, transport: true, sub: subs.premCust })));
await t('  ...and the free transport inside the service area was given', assertSucceeds((async () => {
  let q; await env.withSecurityRulesDisabled(async (ctx) => { q = (await getDoc(doc(ctx.firestore(), 'quotations/jPrem'))).data(); });
  if (q.freeService || q.transportWaivedSen !== 3000 || q.totalSen !== 8000) throw new Error(JSON.stringify(q));
})()));
await t('Premium CANNOT claim a free service when none are left', assertFails(finish(t1, 'jPremBad', { cust: 'premCust', acId: 'acP', charges: { general: 8000 },
  sub: { ...subs.premCust, allowance: {} } })));
await t('free transport is refused outside the service area', assertFails(finish(t1, 'jPremJohor', { cust: 'premCust', acId: 'acP', state: 'Johor', charges: { labour: 1000 },
  transport: true, sub: subs.premCust, tamper: (q) => ({ ...q, transportWaivedSen: 3000, totalSen: q.totalSen - 3000 }) })));
await t('outside the area the transport fee is charged', assertSucceeds(finish(t1, 'jPremJohor', { cust: 'premCust', acId: 'acP', state: 'Johor', charges: { labour: 1000 },
  transport: true, sub: subs.premCust })));
await t('an expired plan CANNOT give a discount', assertFails(finish(t1, 'jOldBad', { cust: 'oldCust', acId: 'acO', charges: { labour: 10000 },
  sub: { ...subs.oldCust, expiresAt: days(5) } })));
await t('an expired plan pays the normal price', assertSucceeds(finish(t1, 'jOld', { cust: 'oldCust', acId: 'acO', state: 'Selangor', charges: { labour: 10000 }, sub: subs.oldCust })));
await t('CANNOT complete a job that was never started', assertFails(finish(t1, 'jAssigned', { cust: 'basicCust', acId: 'acB', charges: { labour: 1000 }, sub: basicNow })));
await t('CANNOT complete without the final quotation', assertFails(finish(t1, 'jHold', { cust: 'basicCust', acId: 'acB', charges: { labour: 1000 }, sub: basicNow, quote: false })));
await t('CANNOT complete as already Paid', assertFails(finish(t1, 'jHold', { cust: 'basicCust', acId: 'acB', charges: { labour: 1000 }, sub: basicNow,
  reqExtra: { paymentStatus: 'Paid' } })));
await t('a job CANNOT get a second quotation', assertFails(setDoc(doc(t1, 'quotations/jBasic'), { totalSen: 0 })));

// --- reading / paying ---
await t('customer reads own quotation', assertSucceeds(getDoc(doc(cB, 'quotations/jBasic'))));
await t('customer lists own quotations', assertSucceeds(getDocs(query(collection(cB, 'quotations'), where('customerId', '==', 'basicCust')))));
await t("other customer CANNOT read the quotation", assertFails(getDoc(doc(cP, 'quotations/jBasic'))));
await t('customer CANNOT mark a quotation paid', assertFails(updateDoc(doc(cB, 'quotations/jBasic'), { status: 'Paid' })));
await t('customer CANNOT mark the job paid', assertFails(updateDoc(doc(cB, 'serviceRequests/jBasic'), { paymentStatus: 'Paid' })));
await t('technician CANNOT mark the job paid', assertFails(updateDoc(doc(t1, 'serviceRequests/jBasic'), { paymentStatus: 'Paid' })));
await t('technician CANNOT create a payment', assertFails(setDoc(doc(t1, 'payments/fakeT'), { customerId: 'basicCust', status: 'paid', kind: 'service', amountSen: 1 })));
await t('admin records a cash payment (Manual)', assertSucceeds((async () => {
  const b = writeBatch(admin);
  b.set(doc(admin, 'payments/cash1'), { kind: 'service', customerId: 'basicCust', requestId: 'jBasic', amountSen: 12500, gateway: 'Manual', method: 'Cash', status: 'paid', recordedBy: 'admin1' });
  b.update(doc(admin, 'quotations/jBasic'), { status: 'Paid', paymentId: 'cash1' });
  b.update(doc(admin, 'serviceRequests/jBasic'), { paymentStatus: 'Paid' });
  await b.commit();
})()));
await t('customer sees the receipt', assertSucceeds(getDoc(doc(cB, 'payments/cash1'))));

// --- unfinished visit: On Hold, return visit, resume ---
const hold = (db, reqId, req = {}, visitData = {}, photos = 0) => {
  const b = writeBatch(db);
  const vid = 'vh_' + reqId + (req.lastVisitId ? '' : '');
  b.set(doc(db, `serviceRequests/${reqId}/visits/${vid}`), { visitNo: 1, outcome: 'Incomplete', reason: 'Spare parts unavailable', details: '', progress: 'Found a bad capacitor',
    nextVisitNotes: 'Bring 35uF', workDone: '', missingParts: [{ name: 'Capacitor 35uF', qty: 1 }], expectedReturnAt: days(3), technicianId: 'tech1', technicianName: 'Tariq',
    startedAt: null, photoCount: photos, createdAt: serverTimestamp(), ...visitData });
  for (let i = 1; i <= photos; i++) {
    b.set(doc(db, `serviceRequests/${reqId}/visitPhotos/${vid}_${i}`), { ...photo(reqId, 'visit'), customerId: 'basicCust', visitId: vid, uploadedAt: serverTimestamp() });
  }
  b.update(doc(db, 'serviceRequests/' + reqId), { status: 'On Hold', holdReason: 'Spare parts unavailable', holdDetails: '', workProgress: 'Found a bad capacitor',
    missingParts: [{ name: 'Capacitor 35uF', qty: 1 }], expectedReturnAt: days(3), returnVisitAt: null, heldAt: serverTimestamp(), lastVisitId: vid, workStage: '',
    timeline: arrayUnion({ action: 'Service incomplete – on hold' }), ...req });
  return b.commit();
};
await t('CANNOT go On Hold without the visit record', assertFails(updateDoc(doc(t1, 'serviceRequests/jHold'), { status: 'On Hold', holdReason: 'Other', holdDetails: 'x', workProgress: 'x',
  missingParts: [], expectedReturnAt: null, returnVisitAt: null, lastVisitId: 'nothing', timeline: arrayUnion({ action: 'x' }) })));
await t('"Other" needs an explanation', assertFails(hold(t1, 'jHold', { holdReason: 'Other' }, { reason: 'Other' })));
await t('a parts reason needs the missing part', assertFails(hold(t1, 'jHold', { missingParts: [] }, { missingParts: [] })));
await t('On Hold CANNOT ask for payment', assertFails(hold(t1, 'jHold', { paymentStatus: 'Pending Payment' })));
await t('a made-up reason is refused', assertFails(hold(t1, 'jHold', { holdReason: 'Went home early' })));
await t('technician marks the job incomplete with 2 photos (On Hold)', assertSucceeds(hold(t1, 'jHold', {}, {}, 2)));
await t('customer sees the visit and its photos', assertSucceeds((async () => {
  const v = await getDocs(collection(cB, 'serviceRequests/jHold/visits'));
  const p = await getDocs(query(collection(cB, 'serviceRequests/jHold/visitPhotos'), where('visitId', '==', 'vh_jHold')));
  if (v.size !== 1 || p.size !== 2) throw new Error(v.size + ' ' + p.size);
})()));
await t('other customer CANNOT see the visit', assertFails(getDocs(collection(cP, 'serviceRequests/jHold/visits'))));
await t('a visit photo CANNOT be added later on its own', assertFails(setDoc(doc(t1, 'serviceRequests/jHold/visitPhotos/vh_jHold_3'),
  { ...photo('jHold', 'visit'), customerId: 'basicCust', visitId: 'vh_jHold', uploadedAt: serverTimestamp() })));
await t('chat still works while On Hold', assertSucceeds(setDoc(doc(cB, 'serviceRequests/jHold/messages/h1'), msg('basicCust', 'Basic', 'customer'))));
await t('technician CANNOT complete an On Hold job (resume first)', assertFails(finish(t1, 'jHold', { cust: 'basicCust', acId: 'acB', charges: { labour: 1000 }, sub: basicNow })));
await t('technician changes the expected return date', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/jHold'), { expectedReturnAt: days(5), timeline: arrayUnion({ action: 'Expected' }) })));
await t('expected return date CANNOT be in the past', assertFails(updateDoc(doc(t1, 'serviceRequests/jHold'), { expectedReturnAt: past() })));
await t('admin schedules the return visit (Rescheduled)', assertSucceeds(updateDoc(doc(admin, 'serviceRequests/jHold'), { returnVisitAt: days(5), confirmedAt: days(5), scheduleStatus: 'Confirmed' })));
await t('customer CANNOT set the return visit', assertFails(updateDoc(doc(cB, 'serviceRequests/jHold'), { returnVisitAt: days(1) })));
await t('resume must be the next visit number', assertFails(updateDoc(doc(t1, 'serviceRequests/jHold'), { status: 'In Progress', technicianResponse: 'Accepted', visitCount: 3, timeline: arrayUnion({ action: 'r' }) })));
await t('technician resumes the SAME request (visit 2)', assertSucceeds(updateDoc(doc(t1, 'serviceRequests/jHold'), { status: 'In Progress', technicianResponse: 'Accepted', visitCount: 2,
  resumedAt: serverTimestamp(), workStage: '', timeline: arrayUnion({ action: 'Work resumed' }) })));
await t('...then completes it with ONE quotation (visit 2)', assertSucceeds((async () => {
  const b = writeBatch(t1);
  const q = calc({ parts: [[3500]], labour: 4000 }, { sub: basicNow, acId: 'acB', state: 'Selangor' });
  delete q._used; delete q._key;
  b.set(doc(t1, 'serviceReports/rep_jHold'), { requestId: 'jHold', customerId: 'basicCust', technicianId: 'tech1', beforePhoto: photoRef('jHold', 'before'), afterPhoto: photoRef('jHold', 'after') });
  b.set(doc(t1, 'quotations/jHold'), { ...q, requestId: 'jHold', requestCode: 'SR', customerId: 'basicCust', customerName: 'B', technicianId: 'tech1', technicianName: 'Tariq',
    acName: '', serviceState: 'Selangor', reportId: 'rep_jHold', status: 'Pending Payment', paymentId: '', note: '', notes: [], createdAt: serverTimestamp() });
  b.update(doc(t1, 'serviceRequests/jHold'), { status: 'Completed', reportId: 'rep_jHold', paymentStatus: 'Pending Payment', quotationTotalSen: q.totalSen,
    completedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Done' }) });
  await b.commit();
  if (q.discountSen !== 375 || q.freeService) throw new Error('discount ' + q.discountSen); // 5% of RM75
})()));

// --- workmanship re-service ---
await t('re-service booking inside the period, same unit', assertSucceeds(book(cB, 'basicCust', 'reOk', { reServiceOf: 'jBasic', reServiceOfCode: 'SR-jBasic' })));
await t('re-service CANNOT be for another AC unit', assertFails(book(cB, 'basicCust', 'reBad1', { reServiceOf: 'jBasic', reServiceOfCode: 'SR-jBasic', airConditionerId: 'acX' })));
await t("re-service CANNOT use someone else's job", assertFails(book(cP, 'premCust', 'reBad2', { reServiceOf: 'jBasic', reServiceOfCode: 'SR-jBasic' })));
await t('no re-service without a plan period', assertFails(book(as('oldCust'), 'oldCust', 'reBad3', { reServiceOf: 'jOld', reServiceOfCode: 'SR-jOld' })));
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  await updateDoc(doc(db, 'serviceRequests/jRe'), { reServiceOf: 'jBasic', reServiceOfCode: 'SR-jBasic' });
});
await t('re-service job: labour and service covered, parts charged', assertSucceeds(finish(t1, 'jRe', { cust: 'basicCust', acId: 'acB', state: 'Selangor', reService: true,
  charges: { labour: 5000, parts: [[2000]] }, sub: basicNow })));
await t('a normal job CANNOT pretend to be a re-service', assertFails(finish(t1, 'jHold', { cust: 'basicCust', acId: 'acB', reService: true, charges: { labour: 5000 }, sub: basicNow })));

console.log('COMPLETE SERVICE EXACTLY LIKE THE APP, FREE-SERVICE YEAR (anniversary)');
// RequestService.completeService: reads the request, both photos and the subscription (no quotation
// read), then writes the report (new id), the quotation, the request, the plan bookkeeping and 2 notifications.
const appComplete = (reqId, charges, { tamper = (q) => q } = {}) => runTransaction(t1, async (tx) => {
  const r = (await tx.get(doc(t1, 'serviceRequests/' + reqId))).data();
  if (r.status !== 'In Progress') throw new Error('not in progress');
  const photos = {};
  for (const kind of ['before', 'after']) {
    const p = await tx.get(doc(t1, `serviceRequests/${reqId}/reportPhotos/${kind}`));
    if (!p.exists()) throw new Error('missing ' + kind);
    photos[kind] = { path: `serviceRequests/${reqId}/reportPhotos/${kind}`, technicianId: p.data().technicianId, uploadedAt: p.data().uploadedAt, sizeBytes: p.data().sizeBytes };
  }
  const subSnap = await tx.get(doc(t1, 'subscriptions/' + r.customerId));
  const sub = subSnap.exists() ? subSnap.data() : null;
  const acId = r.airConditionerId, state = r.locationDetails.state, code = 'SR-' + reqId;
  const { _used, _key, ...amounts } = calc(charges, { sub, acId, state, transport: true });
  const q = tamper(amounts);
  const reportRef = doc(collection(t1, 'serviceReports'));
  tx.set(reportRef, { service: r.issue, date: '17 Oct 2026', workDone: 'Cleaned the filters and coil', findings: 'Dusty coil',
    componentConditions: [{ title: 'Filter', condition: 'Good', warning: false }], partsUsed: (q.parts || []).map((x) => x.description),
    recommendation: 'No specific recommendation was provided for this service.', beforePhoto: photos.before, afterPhoto: photos.after,
    requestId: reqId, requestCode: code, customerId: r.customerId, customer: r.customerName, technicianId: 'tech1', technicianName: 'Tariq',
    acId, acName: 'Office', visitCount: r.visitCount || 1, createdAt: serverTimestamp() });
  tx.set(doc(t1, 'quotations/' + reqId), { ...q, requestId: reqId, requestCode: code, customerId: r.customerId, customerName: r.customerName, technicianId: 'tech1', technicianName: 'Tariq',
    acName: 'Office', serviceState: state, reportId: reportRef.id, status: q.totalSen > 0 ? 'Pending Payment' : 'No Payment Needed', paymentId: '', note: '',
    notes: q.freeService ? ['One free general service from the plan was used for this AC unit.'] : [], createdAt: serverTimestamp() });
  tx.update(doc(t1, 'serviceRequests/' + reqId), { status: 'Completed', completedAt: serverTimestamp(), technicianResponse: 'Accepted', workStage: '', reportId: reportRef.id,
    paymentStatus: q.totalSen > 0 ? 'Pending Payment' : 'No Payment Needed', quotationTotalSen: q.totalSen, updatedAt: serverTimestamp(),
    timeline: arrayUnion({ action: 'Completed – report and final quotation submitted', by: 'tech1' }) });
  if (sub && q.planId && (sub.coveredUnitIds || []).includes(acId) && q.generalSen > 0) {
    tx.update(doc(t1, 'subscriptions/' + r.customerId), { [`unitService.${acId}`]: { lastServiceAt: serverTimestamp(), requestId: reqId },
      ...(q.freeService ? { [`allowance.${acId}`]: { yearKey: q.yearKey, used: _used + 1 } } : {}), lastServiceRequestId: reqId, updatedAt: serverTimestamp() });
  }
  const eventId = doc(collection(t1, 'notifications')).id;
  for (const to of [r.customerId, 'admins']) {
    tx.set(doc(t1, `notifications/${eventId}_${to}`), { recipientId: to, title: code + ' completed', body: 'Your service is complete. Final amount: RM' + (q.totalSen / 100).toFixed(2) + '.',
      type: 'request_completed', category: 'requests', requestId: reqId, requestCode: code, read: false, createdAt: serverTimestamp(), createdBy: 'tech1' });
  }
});
const saved = async (path) => { let d; await env.withSecurityRulesDisabled(async (ctx) => { d = (await getDoc(doc(ctx.firestore(), path))).data(); }); return d; };
const annItems = { general: 8000, labour: 3000 };
// after the anniversary (inside the paid month): the new year's free service applies
await t('after the anniversary the technician CANNOT charge the general service (the new year has a free one)', assertFails(finish(t1, 'jAnnBad1', { cust: 'annCust', acId: 'acA', state: 'Selangor',
  charges: annItems, transport: true, sub: subs.annCust, tamper: (q) => ({ ...q, freeService: false, coveredGeneralSen: 0, yearKey: '', totalSen: q.totalSen + 8000 }) })));
await t('after the anniversary the free service CANNOT be counted in the old year (quotation)', assertFails(finish(t1, 'jAnnBad2', { cust: 'annCust', acId: 'acA', state: 'Selangor',
  charges: annItems, transport: true, sub: subs.annCust, tamper: (q) => ({ ...q, yearKey: annYear.yearKey }) })));
await t('after the anniversary the free service CANNOT be counted in the old year (subscription)', assertFails(finish(t1, 'jAnnBad3', { cust: 'annCust', acId: 'acA', state: 'Selangor',
  charges: annItems, transport: true, sub: subs.annCust, subTamper: (u) => ({ ...u, 'allowance.acA': { yearKey: annYear.yearKey, used: 2 } }) })));
await t('app completion AFTER the anniversary: free service, counted under nextYearKey', assertSucceeds(appComplete('jAnn', annItems)));
await t('  ...saved under the new year (allowance + quotation)', assertSucceeds((async () => {
  const d = await saved('subscriptions/annCust'), q = await saved('quotations/jAnn'), r = await saved('serviceRequests/jAnn');
  if (d.allowance.acA.yearKey !== annYear.nextYearKey || d.allowance.acA.used !== 1 || d.unitService.acA.requestId !== 'jAnn') throw new Error(JSON.stringify(d.allowance));
  if (!q.freeService || q.yearKey !== annYear.nextYearKey || q.coveredGeneralSen !== 8000 || q.totalSen !== 3000 + 3000 - 150) throw new Error(JSON.stringify(q));
  const rep = await saved('serviceReports/' + r.reportId);
  if (rep.customerId !== 'annCust' || rep.requestId !== 'jAnn' || r.status !== 'Completed') throw new Error('report');
})()));
await t('the new year\'s only free service CANNOT be used twice', assertFails(finish(t1, 'jAnnBad2', { cust: 'annCust', acId: 'acA', state: 'Selangor',
  charges: annItems, transport: true, sub: subs.annCust /* stale: new year still unused */ })));
await t('  ...the next job pays for the general service', assertSucceeds(appComplete('jAnnBad2', annItems)));
// before the anniversary (inside the paid month): this year still counts
await t('before the anniversary the next year\'s free service CANNOT be used early', assertFails(finish(t1, 'jPreBad', { cust: 'preCust', acId: 'acQ', state: 'Selangor',
  charges: { general: 8000 }, sub: { ...subs.preCust, allowance: { acQ: { yearKey: preYear.yearKey, used: 2 } }, yearEnd: days(-1) } /* pretends the year ended */ })));
await t('app completion BEFORE the anniversary: free service, counted under yearKey', assertSucceeds(appComplete('jPre', { general: 8000, parts: [[1500, 2]] })));
await t('  ...saved under the current year', assertSucceeds((async () => {
  const d = await saved('subscriptions/preCust'), q = await saved('quotations/jPre');
  if (d.allowance.acQ.yearKey !== preYear.yearKey || d.allowance.acQ.used !== 2) throw new Error(JSON.stringify(d.allowance));
  if (!q.freeService || q.yearKey !== preYear.yearKey || q.partsSen !== 3000 || q.discountSen !== 300) throw new Error(JSON.stringify(q));
})()));
await t('before the anniversary, with this year used up, the next year\'s service CANNOT be claimed', assertFails(finish(t1, 'jPreBad', { cust: 'preCust', acId: 'acQ', state: 'Selangor',
  charges: { general: 8000 }, sub: { ...subs.preCust, allowance: { acQ: { yearKey: preYear.yearKey, used: 2 } }, yearEnd: days(-1) } })));
await t('  ...and pays for the general service', assertSucceeds(appComplete('jPre2', { general: 8000 })));
await t('admin saves the plan year end (activate / migrate / change units)', assertSucceeds(updateDoc(doc(admin, 'subscriptions/cust1'),
  { yearStart: days(-30), yearKey: keyOf(days(-30)), yearEnd: days(335), nextYearKey: keyOf(days(335)), coveredUnitIds: ['ac1'], updatedAt: serverTimestamp() })));
await t('customer CANNOT move own plan year forward', assertFails(updateDoc(doc(c1, 'subscriptions/cust1'), { yearEnd: past(), nextYearKey: '2099-01-01' })));
await t('technician CANNOT move the plan year while completing', assertFails(updateDoc(doc(t1, 'subscriptions/preCust'), { yearEnd: past(), lastServiceRequestId: 'jPre2' })));

console.log('QUOTATION PART LINES');
await t('spare parts: qty x price lines that add up are accepted', assertSucceeds(appComplete('jPart', { labour: 2000, parts: [[2500, 2], [1000], [99, 3]] })));
await t('a part line whose saved amount is not qty x price is refused (hidden RM29)', assertFails(finish(t1, 'jPartBad1', { cust: 'partCust', acId: 'acZ', state: 'Selangor', transport: true,
  charges: { labour: 1000, parts: [[100]] }, tamper: (q) => ({ ...q, parts: [{ description: 'Capacitor', qty: 1, unitSen: 100, amountSen: 3000 }], partsSen: 3000, totalSen: q.totalSen + 2900 }) })));
await t('a part line CANNOT hide part of its amount either', assertFails(finish(t1, 'jPartBad2', { cust: 'partCust', acId: 'acZ', state: 'Selangor', transport: true,
  charges: { parts: [[500, 2]] }, tamper: (q) => ({ ...q, parts: [{ description: 'Fan', qty: 2, unitSen: 500, amountSen: 500 }], partsSen: 500, totalSen: q.totalSen - 500 }) })));
await t('  ...the honest version of the same job is accepted', assertSucceeds(finish(t1, 'jPartBad2', { cust: 'partCust', acId: 'acZ', state: 'Selangor', transport: true, charges: { parts: [[500, 2]] } })));

console.log('SERVICE REPORTS ONLY WITH THE COMPLETION');
const fakeReport = (db, id, reqId, cust) => setDoc(doc(db, 'serviceReports/' + id), { requestId: reqId, customerId: cust, technicianId: 'tech1', findings: 'Replaced compressor – pay technician RM2000 cash',
  beforePhoto: photoRef(reqId, 'before'), afterPhoto: photoRef(reqId, 'after') });
await t('a fake report CANNOT be added after the job is completed', assertFails(fakeReport(t1, 'fake1', 'jBasic', 'basicCust')));
await t("a fake report CANNOT be filed into another customer's history", assertFails(fakeReport(t1, 'fake2', 'jBasic', 'premCust')));
await t('a report CANNOT be added on its own while the job is In Progress', assertFails(fakeReport(t1, 'fake3', 'jRep', 'partCust')));
await t('the completion report CANNOT name another customer', assertFails(finish(t1, 'jRep', { cust: 'partCust', acId: 'acZ', state: 'Selangor', charges: { labour: 1000 },
  reportExtra: { customerId: 'premCust' } })));
await t('  ...with the right customer it is accepted', assertSucceeds(finish(t1, 'jRep', { cust: 'partCust', acId: 'acZ', state: 'Selangor', charges: { labour: 1000 } })));
await t('premCust does not see any fake report', assertSucceeds((async () => {
  const list = await getDocs(query(collection(cP, 'serviceReports'), where('customerId', '==', 'premCust')));
  const ids = list.docs.map((d) => d.id);
  if (ids.some((id) => id.startsWith('fake')) || !ids.includes('rep_jPrem')) throw new Error(ids.join());
})()));

console.log('ON HOLD NEEDS A NEW VISIT RECORD');
const holdFields = (vid) => ({ status: 'On Hold', holdReason: 'Spare parts unavailable', holdDetails: '', workProgress: 'Fan motor checked', missingParts: [{ name: 'Fan motor', qty: 1 }],
  expectedReturnAt: days(3), returnVisitAt: null, heldAt: serverTimestamp(), lastVisitId: vid, workStage: '', updatedAt: serverTimestamp(), timeline: arrayUnion({ action: 'Service incomplete – on hold' }) });
const visitData = (no) => ({ visitNo: no, outcome: 'Incomplete', reason: 'Spare parts unavailable', details: '', progress: 'Fan motor checked', nextVisitNotes: 'Bring fan motor', workDone: '',
  missingParts: [{ name: 'Fan motor', qty: 1 }], expectedReturnAt: days(3), technicianId: 'tech1', technicianName: 'Tariq', startedAt: null, photoCount: 0, createdAt: serverTimestamp() });
await t('visit 2 CANNOT go On Hold by reusing the visit-1 record', assertFails(updateDoc(doc(t1, 'serviceRequests/jHold2'), holdFields('oldVisit'))));
await t('visit 2 CANNOT overwrite the visit-1 record', assertFails((async () => {
  const b = writeBatch(t1);
  b.set(doc(t1, 'serviceRequests/jHold2/visits/oldVisit'), visitData(2));
  b.update(doc(t1, 'serviceRequests/jHold2'), holdFields('oldVisit'));
  await b.commit();
})()));
await t('visit 2 goes On Hold like the app (new visit, 2 photos, 2 notifications)', assertSucceeds(runTransaction(t1, async (tx) => {
  const r = (await tx.get(doc(t1, 'serviceRequests/jHold2'))).data();
  const visitRef = doc(collection(t1, 'serviceRequests/jHold2/visits'));
  tx.set(visitRef, { ...visitData(r.visitCount), photoCount: 2 });
  for (const i of [1, 2]) {
    tx.set(doc(t1, `serviceRequests/jHold2/visitPhotos/${visitRef.id}_${i}`), { ...photo('jHold2', 'visit'), customerId: 'basicCust', visitId: visitRef.id, uploadedAt: serverTimestamp() });
  }
  tx.update(doc(t1, 'serviceRequests/jHold2'), holdFields(visitRef.id));
  const eventId = doc(collection(t1, 'notifications')).id;
  for (const to of ['basicCust', 'admins']) {
    tx.set(doc(t1, `notifications/${eventId}_${to}`), { recipientId: to, title: 'SR-jHold2 is on hold', body: 'The technician could not finish today: Spare parts unavailable. Waiting for: Fan motor ×1.',
      type: 'request_on_hold', category: 'requests', requestId: 'jHold2', requestCode: 'SR-jHold2', read: false, createdAt: serverTimestamp(), createdBy: 'tech1' });
  }
})));
await t('  ...both visits are in the history', assertSucceeds((async () => {
  const v = await getDocs(collection(cB, 'serviceRequests/jHold2/visits'));
  const nos = v.docs.map((d) => d.data().visitNo).sort().join();
  if (nos !== '1,2') throw new Error(nos);
})()));

console.log(`\n${pass} passed, ${fail} failed`);
await env.cleanup();
process.exit(fail ? 1 : 0);
