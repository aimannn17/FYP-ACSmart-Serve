// =====================================================
// AC SMART SERVE – Cloud Functions (server code)
//
// This code runs on Google's servers, NOT in the app. That is why the
// ToyyibPay Secret Key can live here safely: no customer can read it.
// (Cloud Functions need the Firebase Blaze plan.)
//
// TWO KINDS OF PAYMENT (payments/{id}.kind)
//   'subscription'  one month of an AC Care plan
//                   app -> createToyyibBill({ planId, unitIds, channel })
//   'service'       the final quotation of a COMPLETED job
//                   app -> createServiceBill({ requestId, channel })
//
// HOW A PAYMENT WORKS
//   1. The app asks for a bill. The PRICE IS WORKED OUT HERE:
//        plan month   = plan price (settings/plans) x covered AC units
//        service job  = totalSen of quotations/{requestId}, which the
//                       security rules already checked when the
//                       technician completed the job
//      We save payments/{id} = pending, ask ToyyibPay for a bill and
//      return the payment page link. If the same bill (same payment
//      method) is still open we return it again instead of making a
//      second one.
//   2. The customer pays on the ToyyibPay page.
//   3. ToyyibPay calls toyyibCallback (server to server) and sends the
//      customer's browser to toyyibReturn.
//   4. Both call verifyPayment(): we ASK ToyyibPay again
//      (getBillTransactions) instead of trusting what was sent to us.
//      Only if ToyyibPay says "paid" with the right amount do we, in ONE
//      transaction, mark the payment 'paid' and
//        * plan month  -> switch the subscription on (same period rules
//                         as CareService.nextPeriod in the app)
//        * service job -> mark the quotation and the request Paid
//      A payment that is already paid is never processed again.
//   5. checkToyyibPayment lets the app re-check (button in the app).
//   6. dailyChecks (every morning): bills nobody paid, renewal and
//      expiry reminders, next maintenance reminders.
//
// Settings (see PAYMENT_SETUP.md):
//   TOYYIB_SECRET_KEY    – secret, set with `firebase functions:secrets:set`
//   TOYYIB_CATEGORY_CODE – in functions/.env
//   TOYYIB_BASE_URL      – in functions/.env (sandbox or real)
// =====================================================

const { onCall, onRequest, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { setGlobalOptions } = require('firebase-functions/v2');
const { defineSecret, defineString } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');
const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const crypto = require('node:crypto');

initializeApp();
const db = getFirestore();

const REGION = 'asia-southeast1'; // Singapore, closest to Malaysia
setGlobalOptions({ region: REGION, maxInstances: 5 });

const TOYYIB_SECRET_KEY = defineSecret('TOYYIB_SECRET_KEY');
const TOYYIB_CATEGORY_CODE = defineString('TOYYIB_CATEGORY_CODE');
const TOYYIB_BASE_URL = defineString('TOYYIB_BASE_URL', { default: 'https://dev.toyyibpay.com' });

// ToyyibPay billPaymentChannel: 0 = FPX online banking, 1 = card.
const CHANNELS = { fpx: '0', card: '1' };

// ToyyibPay billpaymentStatus values.
const PAID = '1';
const FAILED = '3';

// An open bill is given again (not made twice) for this long. ToyyibPay
// closes our bills after 1 day (billExpiryDays below).
const REUSE_BILL_MS = 20 * 60 * 60 * 1000;
// A bill still unpaid after this long is marked failed by dailyChecks.
const STALE_BILL_MS = 2 * 24 * 60 * 60 * 1000;

const RENEW_REMIND_DAYS = 3; // CareService.renewRemindDays
const MAINTENANCE_REMIND_DAYS = 7; // MaintenanceService.remindDaysBefore

// Dates (Malaysia time), money text and the plan period rules live in
// period.js so they can be tested without Firebase (test/period.test.js).
const {
  PLAN_IDS, yearKeyOf, formatDateEn, daysUntil, toDate, formatRM, planIdFromName, nextPeriod,
  isSameActive, coveredIdsOf, sameUnitIds, unitDueDates, unitsToRemind,
} = require('./period');

// ---------------- ToyyibPay ----------------

function projectId() {
  if (process.env.GCLOUD_PROJECT) return process.env.GCLOUD_PROJECT;
  if (process.env.GOOGLE_CLOUD_PROJECT) return process.env.GOOGLE_CLOUD_PROJECT;
  try {
    return JSON.parse(process.env.FIREBASE_CONFIG || '{}').projectId;
  } catch (_) {
    return undefined;
  }
}

function functionUrl(name) {
  return `https://${REGION}-${projectId()}.cloudfunctions.net/${name}`;
}

function baseUrl() {
  return TOYYIB_BASE_URL.value().replace(/\/+$/, '');
}

const isSandbox = () => baseUrl().includes('dev.');

// ToyyibPay only accepts letters, numbers, spaces and _ in bill names.
function clean(text, max) {
  return String(text || '').replace(/[^A-Za-z0-9 _]/g, '').trim().slice(0, max);
}

async function toyyibPost(path, fields) {
  const res = await fetch(`${baseUrl()}/index.php/api/${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams(fields).toString(),
  });
  const text = await res.text();
  try {
    return JSON.parse(text);
  } catch (_) {
    // ToyyibPay answers errors as plain text (e.g. "[KEY-DID-NOT-EXIST]").
    throw new Error(`ToyyibPay ${path} answered: ${text.slice(0, 200)}`);
  }
}

/** Asks ToyyibPay for a bill. Returns the payment page link. */
async function createBill(paymentRef, { billName, billDescription, amountSen, payer, channel, thanks }) {
  let result;
  try {
    result = await toyyibPost('createBill', {
      userSecretKey: TOYYIB_SECRET_KEY.value(),
      categoryCode: TOYYIB_CATEGORY_CODE.value(),
      billName: clean(billName, 30),
      billDescription: clean(billDescription, 100),
      billPriceSetting: '1',
      billPayorInfo: '1',
      billAmount: String(amountSen), // in sen
      billReturnUrl: functionUrl('toyyibReturn'),
      billCallbackUrl: functionUrl('toyyibCallback'),
      billExternalReferenceNo: paymentRef.id,
      billTo: payer.name,
      billEmail: payer.email,
      billPhone: payer.phone,
      billSplitPayment: '0',
      billSplitPaymentArgs: '',
      billPaymentChannel: channel,
      billContentEmail: thanks,
      billChargeToCustomer: '',
      billExpiryDays: '1',
    });
  } catch (e) {
    logger.error('createBill failed', e);
    await markFailed(paymentRef, 'Could not create the bill.', NOT_STARTED);
    throw new HttpsError('unavailable', 'ToyyibPay could not create the bill. Please try again later.');
  }
  const billCode = Array.isArray(result) && result[0] && result[0].BillCode;
  if (!billCode) {
    logger.error('createBill unexpected answer', result);
    await markFailed(paymentRef, 'ToyyibPay did not return a bill.', NOT_STARTED);
    throw new HttpsError('unavailable', 'ToyyibPay did not return a bill. Check the Category Code and Secret Key.');
  }
  const paymentUrl = `${baseUrl()}/${billCode}`;
  await paymentRef.update({ billCode, paymentUrl });
  return paymentUrl;
}

// ---------------- shared reads ----------------

/** settings/plans, written by the admin app. */
async function loadSettings(tx) {
  const ref = db.collection('settings').doc('plans');
  const snap = tx ? await tx.get(ref) : await ref.get();
  if (!snap.exists) {
    throw new HttpsError('failed-precondition', 'The AC Care plans are not set up yet. The admin must open the admin app once.');
  }
  const s = snap.data() || {};
  return {
    plans: s.plans || {},
    maxUnits: Number.isInteger(s.maxUnits) ? s.maxUnits : 5,
    renewDays: Number.isInteger(s.renewDays) ? s.renewDays : 30,
  };
}

/** The signed-in customer, with what ToyyibPay needs on the bill. */
async function payerFor(request) {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Please log in first.');
  const userSnap = await db.collection('users').doc(uid).get();
  const user = userSnap.data() || {};
  if ((user.role || 'customer') !== 'customer') {
    throw new HttpsError('permission-denied', 'Only customers can pay here.');
  }
  const name = clean(user.name, 60) || 'Customer';
  const email = String(user.email || request.auth.token.email || '').trim();
  const phone = String(user.phone || '').replace(/[^0-9+]/g, '');
  if (!email) throw new HttpsError('failed-precondition', 'Your account has no email address.');
  if (!phone) throw new HttpsError('failed-precondition', 'Please add your phone number in Settings first.');
  return { uid, name, fullName: String(user.name || name), email, phone };
}

function channelOf(request) {
  const key = String((request.data && request.data.channel) || 'fpx');
  const channel = CHANNELS[key];
  if (channel === undefined) throw new HttpsError('invalid-argument', 'Unknown payment method.');
  return { key, channel };
}

/** An open bill made recently for the same thing, or null. */
function reusable(p, now) {
  if (!p || p.status !== 'pending' || !p.paymentUrl) return null;
  const made = toDate(p.createdAt);
  return made && now - made < REUSE_BILL_MS ? p : null;
}

/** Dates of a nextPeriod() result as Firestore Timestamps. */
function withTimestamps(period) {
  const out = { ...period };
  for (const k of ['startedAt', 'periodStart', 'expiresAt', 'yearStart', 'yearEnd']) out[k] = Timestamp.fromDate(period[k]);
  return out;
}

/** Server notification, same format as NotificationService in the app. */
function notify(tx, id, recipientId, title, body, type, extra = {}) {
  tx.set(db.collection('notifications').doc(id), {
    recipientId,
    title,
    body,
    type,
    category: extra.category || 'account',
    requestId: extra.requestId || '',
    requestCode: extra.requestCode || '',
    read: false,
    createdAt: FieldValue.serverTimestamp(),
    createdBy: 'server',
  });
}

// -----------------------------------------------------
// 1a. Plan month bill (customer app, My Subscription)
// -----------------------------------------------------
exports.createToyyibBill = onCall({ secrets: [TOYYIB_SECRET_KEY] }, async (request) => {
  const payer = await payerFor(request);
  const { key: channelKey, channel } = channelOf(request);
  const data = request.data || {};
  const settings = await loadSettings();

  // planId ('basic' ...). Older app versions sent the plan name.
  let planId = String(data.planId || '');
  if (!planId && data.plan) planId = planIdFromName(data.plan);
  const plan = settings.plans[planId];
  if (!PLAN_IDS.includes(planId) || !plan || !Number.isInteger(plan.priceSen) || plan.priceSen <= 0) {
    throw new HttpsError('invalid-argument', 'Unknown plan.');
  }

  // The AC units the plan covers: the customer's own units only.
  const unitIds = Array.isArray(data.unitIds) ? [...new Set(data.unitIds.map(String))] : [];
  if (unitIds.length === 0) throw new HttpsError('invalid-argument', 'Choose at least one AC unit for the plan.');
  if (unitIds.length > settings.maxUnits) {
    throw new HttpsError('invalid-argument', `A plan can cover at most ${settings.maxUnits} AC units.`);
  }
  const units = [];
  for (const id of unitIds) {
    if (!/^[A-Za-z0-9_-]{1,64}$/.test(id)) throw new HttpsError('invalid-argument', 'Unknown AC unit.');
    const ac = await db.collection('airConditioners').doc(id).get();
    if (!ac.exists || ac.data().ownerId !== payer.uid) throw new HttpsError('permission-denied', 'You can only cover your own AC units.');
    units.push({ id, name: String(ac.data().name || 'AC unit').slice(0, 60) });
  }
  const amountSen = plan.priceSen * units.length;
  const now = new Date();

  // Renewing the same plan early adds a month AFTER the current one, so
  // the covered units must stay the same (the admin can change them).
  const subSnap = await db.collection('subscriptions').doc(payer.uid).get();
  const existing = subSnap.exists ? subSnap.data() : null;
  if (isSameActive(existing, planId, now) && !sameUnitIds(coveredIdsOf(existing), unitIds)) {
    throw new HttpsError(
      'failed-precondition',
      `To change the covered AC units, wait until your current month ends on ${formatDateEn(toDate(existing.expiresAt))}, or ask the admin.`,
    );
  }

  // The same open bill again, if the customer pressed Pay twice with the
  // same payment method.
  const open = await db
    .collection('payments')
    .where('customerId', '==', payer.uid)
    .where('status', '==', 'pending')
    .get();
  for (const doc of open.docs) {
    const p = reusable(doc.data(), now);
    if (
      p &&
      (p.kind || 'subscription') === 'subscription' &&
      p.planId === planId &&
      p.amountSen === amountSen &&
      p.channel === channelKey &&
      JSON.stringify([...(p.unitIds || [])].sort()) === JSON.stringify([...unitIds].sort())
    ) {
      return { paymentId: doc.id, paymentUrl: p.paymentUrl, sandbox: !!p.sandbox, reused: true };
    }
  }

  const paymentRef = db.collection('payments').doc();
  await paymentRef.set({
    kind: 'subscription',
    customerId: payer.uid,
    customerName: payer.fullName,
    email: payer.email,
    plan: String(plan.name || planId),
    planId,
    unitCount: units.length,
    unitIds,
    units,
    amountSen,
    amount: amountSen / 100,
    amountText: formatRM(amountSen),
    channel: channelKey,
    gateway: 'ToyyibPay',
    sandbox: isSandbox(),
    status: 'pending',
    createdAt: FieldValue.serverTimestamp(),
  });
  const paymentUrl = await createBill(paymentRef, {
    billName: `AC Smart ${plan.name}`,
    billDescription: `${plan.name} for ${units.length} AC unit${units.length === 1 ? '' : 's'} ${payer.name}`,
    amountSen,
    payer,
    channel,
    thanks: 'Thank you for subscribing to AC Smart.',
  });
  return { paymentId: paymentRef.id, paymentUrl, sandbox: isSandbox(), reused: false };
});

// -----------------------------------------------------
// 1b. Service job bill (customer app, request details)
// -----------------------------------------------------
exports.createServiceBill = onCall({ secrets: [TOYYIB_SECRET_KEY] }, async (request) => {
  const payer = await payerFor(request);
  const { key: channelKey, channel } = channelOf(request);
  const requestId = String((request.data && request.data.requestId) || '');
  if (!/^[A-Za-z0-9]{10,40}$/.test(requestId)) throw new HttpsError('invalid-argument', 'Unknown request.');

  const reqRef = db.collection('serviceRequests').doc(requestId);
  const quoteRef = db.collection('quotations').doc(requestId);
  const paymentRef = db.collection('payments').doc();
  const now = new Date();

  // One transaction: two presses of "Pay" can never make two bills.
  const bill = await db.runTransaction(async (tx) => {
    const [rSnap, qSnap] = await Promise.all([tx.get(reqRef), tx.get(quoteRef)]);
    if (!rSnap.exists || !qSnap.exists) throw new HttpsError('not-found', 'This job has no final quotation yet.');
    const r = rSnap.data();
    const q = qSnap.data();
    if (r.customerId !== payer.uid || q.customerId !== payer.uid) throw new HttpsError('permission-denied', 'This is not your job.');
    if (r.status !== 'Completed') throw new HttpsError('failed-precondition', 'You can pay only after the job is completed.');
    if (q.status === 'Paid' || r.paymentStatus === 'Paid') throw new HttpsError('already-exists', 'This job is already paid.');
    if (q.status === 'Refunded') throw new HttpsError('failed-precondition', 'The payment for this job was refunded. Please contact us.');
    if (!Number.isInteger(q.totalSen) || q.totalSen <= 0) throw new HttpsError('failed-precondition', 'There is nothing to pay for this job.');

    // The open bill again, unless the amount or the payment method
    // changed (then a new bill replaces it).
    if (q.pendingPaymentId) {
      const old = await tx.get(db.collection('payments').doc(q.pendingPaymentId));
      const p = old.exists ? reusable(old.data(), now) : null;
      if (p && p.amountSen === q.totalSen && p.channel === channelKey) {
        return { reuse: { paymentId: old.id, paymentUrl: p.paymentUrl, sandbox: !!p.sandbox, reused: true } };
      }
    }
    tx.set(paymentRef, {
      kind: 'service',
      customerId: payer.uid,
      customerName: payer.fullName,
      email: payer.email,
      requestId,
      requestCode: String(q.requestCode || r.requestCode || ''),
      amountSen: q.totalSen,
      amount: q.totalSen / 100,
      amountText: formatRM(q.totalSen),
      channel: channelKey,
      gateway: 'ToyyibPay',
      sandbox: isSandbox(),
      status: 'pending',
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(quoteRef, { pendingPaymentId: paymentRef.id, status: 'Processing', updatedAt: FieldValue.serverTimestamp() });
    tx.update(reqRef, { paymentStatus: 'Processing', updatedAt: FieldValue.serverTimestamp() });
    return { code: String(q.requestCode || ''), amountSen: q.totalSen };
  });
  if (bill.reuse) return bill.reuse;

  const paymentUrl = await createBill(paymentRef, {
    billName: `AC Smart ${bill.code}`,
    billDescription: `Service ${bill.code} for ${payer.name}`,
    amountSen: bill.amountSen,
    payer,
    channel,
    thanks: 'Thank you for using AC Smart.',
  });
  return { paymentId: paymentRef.id, paymentUrl, sandbox: isSandbox(), reused: false };
});

// -----------------------------------------------------
// Shared: ask ToyyibPay what really happened
// -----------------------------------------------------
async function verifyPayment(paymentId) {
  const ref = db.collection('payments').doc(paymentId);
  const snap = await ref.get();
  if (!snap.exists) return 'missing';
  const p = snap.data();
  if (p.status === 'paid') return 'paid';
  if (!p.billCode) return p.status;

  // Older plan payments saved the amount in RM only.
  const amountSen = Number.isInteger(p.amountSen) ? p.amountSen : Math.round(Number(p.amount || 0) * 100);
  // ToyyibPay only lists a bill's transactions for the account that owns
  // it, so the Secret Key is sent too (server to server, never the app).
  const list = await toyyibPost('getBillTransactions', { billCode: p.billCode, userSecretKey: TOYYIB_SECRET_KEY.value() });
  // A transaction that names another payment as its reference is ignored.
  const txs = (Array.isArray(list) ? list : []).filter(
    (t) => !t.billExternalReferenceNo || String(t.billExternalReferenceNo) === paymentId,
  );
  const paid = txs.find(
    (t) => String(t.billpaymentStatus) === PAID && Math.round(parseFloat(t.billpaymentAmount) * 100) === amountSen,
  );

  if (!paid) {
    const failed = txs.length > 0 && txs.every((t) => String(t.billpaymentStatus) === FAILED);
    if (failed && p.status === 'pending') {
      await markFailed(ref, 'The payment did not go through.', DECLINED);
      return 'failed';
    }
    return p.status;
  }

  return db.runTransaction(async (tx) => {
    const fresh = await tx.get(ref);
    const f = fresh.data();
    if (f.status === 'paid') return 'paid';
    if ((f.kind || 'subscription') === 'service') return servicePaid(tx, ref, f, paid);
    return planPaid(tx, ref, f, paid);
  });
}

/** What ToyyibPay told us about the successful transaction. */
function paidDetails(paidTx) {
  const invoiceNo = String(paidTx.billpaymentInvoiceNo || '');
  return {
    invoiceNo,
    transactionId: invoiceNo,
    paymentMethod: String(paidTx.billpaymentChannel || '').slice(0, 40),
    gatewayPaidAt: String(paidTx.billPaymentDate || '').slice(0, 40),
  };
}

/** Plan month paid: switch the subscription on. */
async function planPaid(tx, ref, p, paidTx) {
  const settings = await loadSettings(tx);
  const subRef = db.collection('subscriptions').doc(p.customerId);
  const subSnap = await tx.get(subRef);
  const planId = p.planId || planIdFromName(p.plan);
  const plan = settings.plans[planId] || { name: p.plan || 'AC Care', priceSen: Number.isInteger(p.amountSen) ? p.amountSen : 0 };
  const existing = subSnap.exists ? subSnap.data() : null;
  // Older payments have no unit list: keep the units already covered.
  const units = Array.isArray(p.units) && p.units.length > 0 ? p.units : (existing && existing.coveredUnits) || [];
  const period = withTimestamps(nextPeriod(existing, plan, planId, units, new Date(), settings.renewDays));

  tx.update(ref, {
    status: 'paid',
    paidAt: FieldValue.serverTimestamp(),
    ...paidDetails(paidTx),
    error: FieldValue.delete(),
  });
  tx.set(
    subRef,
    {
      ...period,
      customerId: p.customerId,
      customerName: p.customerName,
      paymentId: ref.id,
      paidVia: 'ToyyibPay',
      sandbox: !!p.sandbox,
      updatedAt: FieldValue.serverTimestamp(),
    },
    { merge: true },
  );
  const test = p.sandbox ? ' (test payment)' : '';
  const until = formatDateEn(period.expiresAt.toDate());
  notify(tx, `pay_${ref.id}_${p.customerId}`, p.customerId, 'Subscription activated',
    `We received ${p.amountText}${test}. Your ${period.plan} plan is active until ${until}.`, 'subscription_activated');
  notify(tx, `pay_${ref.id}_admins`, 'admins', 'New subscription payment',
    `${p.customerName} paid ${p.amountText}${test} for ${period.plan} (${units.length} AC unit${units.length === 1 ? '' : 's'}).`,
    'subscription_activated');
  return 'paid';
}

/** Service job paid: mark the quotation and the request Paid, once. */
async function servicePaid(tx, ref, p, paidTx) {
  const quoteRef = db.collection('quotations').doc(p.requestId);
  const reqRef = db.collection('serviceRequests').doc(p.requestId);
  const [qSnap, rSnap] = await Promise.all([tx.get(quoteRef), tx.get(reqRef)]);
  const q = qSnap.exists ? qSnap.data() : {};
  const r = rSnap.exists ? rSnap.data() : {};
  const test = p.sandbox ? ' (test payment)' : '';
  const extra = { requestId: p.requestId, requestCode: p.requestCode };

  const paidFields = {
    status: 'paid',
    paidAt: FieldValue.serverTimestamp(),
    ...paidDetails(paidTx),
    error: FieldValue.delete(),
  };

  // The job was already paid another way (e.g. cash recorded by the
  // admin, or a second bill). The money was really taken, so the record
  // stays, marked as a duplicate for the admin to refund.
  if (q.status === 'Paid' && q.paymentId && q.paymentId !== ref.id) {
    tx.update(ref, { ...paidFields, duplicateOf: q.paymentId });
    notify(tx, `pay_${ref.id}_admins`, 'admins', `Duplicate payment for ${p.requestCode}`,
      `${p.customerName} paid ${p.amountText}${test} but ${p.requestCode} was already paid. Please refund this payment.`,
      'payment_duplicate', extra);
    return 'paid';
  }

  tx.update(ref, paidFields);
  if (qSnap.exists) {
    tx.update(quoteRef, {
      status: 'Paid',
      paymentId: ref.id,
      pendingPaymentId: FieldValue.delete(),
      paidAt: FieldValue.serverTimestamp(),
      paidVia: 'ToyyibPay',
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  if (rSnap.exists) {
    tx.update(reqRef, {
      paymentStatus: 'Paid',
      paymentId: ref.id,
      paidAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
      timeline: FieldValue.arrayUnion({
        action: 'Payment received',
        byUid: 'server',
        byName: 'ToyyibPay',
        byRole: 'system',
        at: Timestamp.now(),
        note: `${p.amountText}${test}`,
      }),
    });
  }
  notify(tx, `pay_${ref.id}_${p.customerId}`, p.customerId, `Payment received for ${p.requestCode}`,
    `We received ${p.amountText}${test}. Your receipt is in Payment History.`, 'payment_paid', extra);
  if (r.technicianId) {
    notify(tx, `pay_${ref.id}_${r.technicianId}`, r.technicianId, `Payment received for ${p.requestCode}`,
      `The customer paid ${p.amountText}${test}.`, 'payment_paid', { ...extra, category: 'requests' });
  }
  notify(tx, `pay_${ref.id}_admins`, 'admins', `Service payment ${p.requestCode}`,
    `${p.customerName} paid ${p.amountText}${test}.`, 'payment_paid', extra);
  return 'paid';
}

// Why a bill ended without money:
const NOT_STARTED = 'not_started'; // ToyyibPay could not make the bill
const DECLINED = 'declined'; //       ToyyibPay says the payment failed
const EXPIRED = 'expired'; //         nobody paid before the bill closed

/**
 * A bill that ended without money. The payment record becomes 'failed'
 * and the customer can pay again with a new bill:
 *   * service job: the request shows Failed (declined) or Pending
 *     Payment again (bill not made / expired)
 *   * plan month: nothing changes on the subscription
 * The customer is told when a real payment attempt failed or expired,
 * but not when the job or the plan was paid another way since (a newer
 * bill, or cash recorded by the admin): then only the record changes.
 */
async function markFailed(ref, error, why) {
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) return;
    const p = snap.data();
    if (p.status !== 'pending') return;
    const isService = (p.kind || 'subscription') === 'service';
    let quoteRef = null;
    let stillOpen = false;
    if (isService) {
      quoteRef = db.collection('quotations').doc(p.requestId);
      const q = await tx.get(quoteRef);
      stillOpen = q.exists && q.data().status !== 'Paid' && q.data().pendingPaymentId === ref.id;
    }
    const paidSince = !isService && why !== NOT_STARTED && (await planPaidAfter(tx, p));
    // A bill nobody paid before it closed is 'cancelled'; one ToyyibPay
    // could not make or the bank declined is 'failed'.
    tx.update(ref, {
      status: why === EXPIRED ? 'cancelled' : 'failed',
      failReason: why,
      error,
      checkedAt: FieldValue.serverTimestamp(),
    });
    if (stillOpen) {
      const shown = why === DECLINED ? 'Failed' : 'Pending Payment';
      tx.update(quoteRef, { status: shown, pendingPaymentId: FieldValue.delete(), updatedAt: FieldValue.serverTimestamp() });
      tx.update(db.collection('serviceRequests').doc(p.requestId), {
        paymentStatus: shown,
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    if (why === NOT_STARTED) return; // the app already showed the error
    // Already paid another way, or a newer bill took over: telling the
    // customer to pay again would be wrong.
    if ((isService && !stillOpen) || paidSince) return;
    const extra = isService ? { requestId: p.requestId, requestCode: p.requestCode } : {};
    const what = why === DECLINED ? 'did not go through' : 'was not completed before the bill closed';
    notify(
      tx,
      `fail_${ref.id}_${p.customerId}`,
      p.customerId,
      isService ? `Payment not completed for ${p.requestCode}` : 'Subscription payment failed',
      isService
        ? `Your payment of ${p.amountText} ${what}. No money was taken. You can pay again from the request.`
        : `Your payment of ${p.amountText} for ${p.plan} ${what}. Your plan was not changed. You can try again in My Subscription.`,
      isService ? 'payment_failed' : 'subscription_payment_failed',
      extra,
    );
  });
}

/**
 * true = the customer's plan was paid (with another bill, or by the
 * admin) after plan bill [p] was made. Reads only, inside [tx].
 */
async function planPaidAfter(tx, p) {
  const made = toDate(p.createdAt);
  const sub = await tx.get(db.collection('subscriptions').doc(p.customerId));
  const paymentId = sub.exists ? String(sub.data().paymentId || '') : '';
  if (!made || !paymentId) return false;
  const last = await tx.get(db.collection('payments').doc(paymentId));
  if (!last.exists || last.data().status !== 'paid') return false;
  const paidAt = toDate(last.data().paidAt) || toDate(last.data().createdAt);
  return !!paidAt && paidAt > made;
}

// -----------------------------------------------------
// 2. ToyyibPay -> our server (after the customer pays)
// -----------------------------------------------------
exports.toyyibCallback = onRequest({ secrets: [TOYYIB_SECRET_KEY] }, async (req, res) => {
  const body = req.body || {};
  const paymentId = String(body.order_id || req.query.order_id || '');
  if (!/^[A-Za-z0-9]{10,40}$/.test(paymentId)) {
    res.status(400).send('Bad request');
    return;
  }
  // 1. The message must really come from ToyyibPay: they sign it with
  //    MD5(userSecretKey + status + order_id + refno + "ok").
  if (!callbackHashOk(body, paymentId)) {
    logger.warn('callback refused: bad hash', { paymentId });
    res.status(403).send('Forbidden');
    return;
  }
  try {
    // 2. It must be about OUR bill for this payment.
    const snap = await db.collection('payments').doc(paymentId).get();
    const billcode = String(body.billcode || '');
    if (snap.exists && snap.data().billCode && billcode && billcode !== snap.data().billCode) {
      logger.warn('callback refused: bill code does not match', { paymentId, billcode });
      res.status(403).send('Forbidden');
      return;
    }
    if (snap.exists && body.refno) {
      await snap.ref.update({ callbackRefNo: String(body.refno).slice(0, 60), callbackAt: FieldValue.serverTimestamp() });
    }
    // 3. Even a signed message is not trusted: verifyPayment asks
    //    ToyyibPay again (getBillTransactions) and checks the amount.
    const status = await verifyPayment(paymentId);
    logger.info('callback', { paymentId, status });
    res.status(200).send('OK');
  } catch (e) {
    logger.error('callback failed', e);
    res.status(500).send('Error');
  }
});

/** true when the callback's hash matches (constant-time compare). */
function callbackHashOk(body, paymentId) {
  const got = String(body.hash || '').toLowerCase();
  if (!/^[0-9a-f]{32}$/.test(got)) return false;
  const status = String(body.status ?? body.status_id ?? '');
  const refno = String(body.refno ?? '');
  const want = crypto
    .createHash('md5')
    .update(`${TOYYIB_SECRET_KEY.value()}${status}${paymentId}${refno}ok`)
    .digest('hex');
  return crypto.timingSafeEqual(Buffer.from(got), Buffer.from(want));
}

// -----------------------------------------------------
// 3. The customer's browser comes back here after paying
// -----------------------------------------------------
exports.toyyibReturn = onRequest({ secrets: [TOYYIB_SECRET_KEY] }, async (req, res) => {
  const paymentId = String(req.query.order_id || '');
  let status = 'unknown';
  let kind = 'subscription';
  if (/^[A-Za-z0-9]{10,40}$/.test(paymentId)) {
    try {
      status = await verifyPayment(paymentId);
      const snap = await db.collection('payments').doc(paymentId).get();
      if (snap.exists) kind = snap.data().kind || 'subscription';
    } catch (e) {
      logger.error('return check failed', e);
    }
  }
  const done = kind === 'service' ? 'Your service payment is confirmed. The receipt is in the app.' : 'Your plan is now active.';
  const message =
    status === 'paid'
      ? ['Payment successful', done]
      : status === 'failed'
        ? ['Payment not completed', 'No money was taken. You can try again in the app.']
        : ['Payment is being checked', 'Please go back to the app and press "Check payment".'];
  res
    .status(200)
    .set('Content-Type', 'text/html; charset=utf-8')
    .send(
      `<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">` +
        `<title>AC Smart</title></head>` +
        `<body style="font-family:sans-serif;text-align:center;padding:48px 16px;background:#eef4ff;color:#0f2a4a">` +
        `<h1>${message[0]}</h1><p>${message[1]}</p>` +
        `<p style="margin-top:32px">You can close this page and go back to the AC Smart app.</p>` +
        `</body></html>`,
    );
});

// -----------------------------------------------------
// 4. The app asks "is my payment done yet?"
// -----------------------------------------------------
exports.checkToyyibPayment = onCall({ secrets: [TOYYIB_SECRET_KEY] }, async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Please log in first.');
  const paymentId = String((request.data && request.data.paymentId) || '');
  if (!/^[A-Za-z0-9]{10,40}$/.test(paymentId)) throw new HttpsError('invalid-argument', 'Unknown payment.');

  const snap = await db.collection('payments').doc(paymentId).get();
  if (!snap.exists || snap.data().customerId !== uid) throw new HttpsError('not-found', 'Payment not found.');
  try {
    return { status: await verifyPayment(paymentId) };
  } catch (e) {
    logger.error('check failed', e);
    throw new HttpsError('unavailable', 'Could not reach ToyyibPay. Please try again.');
  }
});

// -----------------------------------------------------
// 4b. The admin records a refund (admin app, Payments)
//   ToyyibPay has no refund API: the admin returns the money outside
//   the app (ToyyibPay dashboard or bank transfer) and records it here.
//   Only a PAID payment can be refunded; nothing is ever marked paid.
//     * duplicate payment  -> only the record changes
//     * service job        -> the quotation and the job show 'Refunded'
//     * plan month         -> the plan is NOT changed here; the admin
//                             cancels it in Subscriptions if needed
// -----------------------------------------------------
exports.recordRefund = onCall(async (request) => {
  const uid = request.auth && request.auth.uid;
  if (!uid) throw new HttpsError('unauthenticated', 'Please log in first.');
  const admin = (await db.collection('users').doc(uid).get()).data() || {};
  if (admin.role !== 'admin') throw new HttpsError('permission-denied', 'Only an admin can record a refund.');
  const data = request.data || {};
  const paymentId = String(data.paymentId || '');
  if (!/^[A-Za-z0-9]{10,40}$/.test(paymentId)) throw new HttpsError('invalid-argument', 'Unknown payment.');
  const reference = String(data.reference || '').trim().slice(0, 80);
  const note = String(data.note || '').trim().slice(0, 300);
  if (!reference) throw new HttpsError('invalid-argument', 'Enter the refund reference (bank or ToyyibPay).');

  const ref = db.collection('payments').doc(paymentId);
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError('not-found', 'Payment not found.');
    const p = snap.data();
    if (p.status === 'refunded') return { status: 'refunded', already: true };
    if (p.status !== 'paid') throw new HttpsError('failed-precondition', 'Only a paid payment can be refunded.');
    const isService = (p.kind || 'subscription') === 'service';

    // Reads first (Firestore transactions need all reads before writes).
    let quoteRef = null;
    let mainJobPayment = false;
    if (isService && !p.duplicateOf && p.requestId) {
      quoteRef = db.collection('quotations').doc(p.requestId);
      const q = await tx.get(quoteRef);
      mainJobPayment = q.exists && q.data().paymentId === paymentId;
    }

    const adminName = String(admin.name || 'Admin').slice(0, 60);
    tx.update(ref, {
      status: 'refunded',
      refundedAt: FieldValue.serverTimestamp(),
      refundedBy: uid,
      refundedByName: adminName,
      refundReference: reference,
      refundNote: note,
    });
    if (mainJobPayment) {
      tx.update(quoteRef, { status: 'Refunded', updatedAt: FieldValue.serverTimestamp() });
      tx.update(db.collection('serviceRequests').doc(p.requestId), {
        paymentStatus: 'Refunded',
        updatedAt: FieldValue.serverTimestamp(),
        timeline: FieldValue.arrayUnion({
          action: 'Payment refunded',
          byUid: uid,
          byName: adminName,
          byRole: 'admin',
          at: Timestamp.now(),
          note: `${p.amountText || formatRM(p.amountSen || 0)} – ${reference}`,
        }),
      });
    }
    const what = isService ? `for ${p.requestCode}` : `for ${p.plan || 'your plan'}`;
    notify(tx, `refund_${paymentId}_${p.customerId}`, p.customerId, 'Payment refunded',
      `Your payment of ${p.amountText || formatRM(p.amountSen || 0)} ${what} was refunded (reference ${reference}).`,
      'payment_refunded', isService ? { requestId: p.requestId, requestCode: p.requestCode } : {});
    return { status: 'refunded', already: false };
  });
});

// -----------------------------------------------------
// 5. Every morning (Malaysia time)
//   * bills still unpaid after 2 days: ask ToyyibPay one last time,
//     then mark them failed so the customer can pay again
//   * plan ends in 3 days (reminders on) / plan has ended
//   * next maintenance of a covered AC unit is 7 days away
// The notification ids are the same ones the app uses, so a reminder
// is never sent twice.
// -----------------------------------------------------
exports.dailyChecks = onSchedule(
  { schedule: 'every day 08:00', timeZone: 'Asia/Kuala_Lumpur', secrets: [TOYYIB_SECRET_KEY] },
  async () => {
    const now = new Date();

    const pending = await db.collection('payments').where('status', '==', 'pending').get();
    for (const doc of pending.docs) {
      const made = toDate(doc.data().createdAt);
      if (!made || now - made < STALE_BILL_MS) continue;
      try {
        const status = await verifyPayment(doc.id);
        if (status === 'pending') await markFailed(doc.ref, 'The bill expired before it was paid.', EXPIRED);
      } catch (e) {
        logger.error('stale bill check failed', { id: doc.id, e });
      }
    }

    let settings = null;
    try {
      settings = await loadSettings();
    } catch (_) {
      settings = null;
    }
    const subs = await db.collection('subscriptions').get();
    for (const doc of subs.docs) {
      try {
        try {
          await planReminders(doc, now, settings);
        } catch (e) {
          // Nothing was written (one batch). Usually the plan changed
          // after we read it, e.g. it was renewed a moment ago, so the
          // 'Expired' write was refused. Check once more with fresh data.
          logger.info('plan reminder retried', { id: doc.id, e: String(e) });
          await planReminders(await doc.ref.get(), now, settings);
        }
      } catch (e) {
        logger.error('plan reminder failed', { id: doc.id, e });
      }
    }
  },
);

async function planReminders(doc, now, settings) {
  const s = doc.data() || {};
  const uid = doc.id;
  const end = toDate(s.expiresAt);
  if (!end || s.status === 'Cancelled') return;
  const name = s.plan || 'AC Care';
  const userRef = db.collection('users').doc(uid);
  const user = (await userRef.get()).data() || {};
  const batch = db.batch();
  let changed = false;

  // Renewal / expiry (same key as CareService.remindIfNeeded).
  const expired = !(end > now);
  const soon = !expired && end - now <= RENEW_REMIND_DAYS * 24 * 60 * 60 * 1000;
  if (expired || (soon && s.autoRenew !== false)) {
    const key = `${expired ? 'expired' : 'renew'}-${yearKeyOf(end)}`;
    if (user.lastPlanReminder !== key) {
      batch.set(db.collection('notifications').doc(`plan_${uid}_${key}`), {
        recipientId: uid,
        title: expired ? 'Subscription expired' : 'Subscription renewal soon',
        body: expired
          ? `Your ${name} plan ended on ${formatDateEn(end)}. Plan benefits are paused until you renew.`
          : `Your ${name} plan ends on ${formatDateEn(end)}. Renew in My Subscription to keep your benefits.`,
        type: expired ? 'subscription_expired' : 'subscription_renewal',
        category: 'account',
        requestId: '',
        requestCode: '',
        read: false,
        createdAt: FieldValue.serverTimestamp(),
        createdBy: 'server',
      });
      batch.set(userRef, { lastPlanReminder: key }, { merge: true });
      changed = true;
    }
  }
  if (expired && s.status === 'Active') {
    // Only if the plan is unchanged since we read it: a renewal paid in
    // the meantime must stay Active (the batch then fails and is retried).
    batch.update(doc.ref, { status: 'Expired', updatedAt: FieldValue.serverTimestamp() }, { lastUpdateTime: doc.updateTime });
    changed = true;
  }

  // Next maintenance, one reminder per covered AC unit and due date (same
  // calculation and keys as MaintenanceService), remembered in
  // users/{uid}.maintenanceReminders = {acId: 'yyyy-mm-dd'}.
  const plan = settings && settings.plans[s.planId];
  if (!expired && plan && s.yearKey && Number.isInteger(plan.intervalMonths)) {
    const reminded = user.maintenanceReminders && typeof user.maintenanceReminders === 'object' ? user.maintenanceReminders : {};
    const due = unitsToRemind(unitDueDates(s, plan.intervalMonths), reminded, user.lastMaintenanceReminder, now, MAINTENANCE_REMIND_DAYS);
    if (due.length > 0) {
      const map = {};
      for (const u of due) {
        map[u.id] = u.key;
        if (u.alreadySent) continue;
        const days = daysUntil(u.due, now);
        const when = days < 0 ? `was due on ${formatDateEn(u.due)}` : days === 0 ? 'is due today' : `is due on ${formatDateEn(u.due)}`;
        const forUnit = u.name ? ` for ${u.name}` : '';
        batch.set(db.collection('notifications').doc(`maintenance_${uid}_${u.id}_${u.key}`), {
          recipientId: uid,
          title: 'AC service reminder',
          body: u.first
            ? `Your AC Care plan includes a free general service${forUnit}. Book it now.`
            : `Your next AC service${forUnit} ${when}. Book a service so your AC keeps running well.`,
          type: 'maintenance_reminder',
          category: 'schedule',
          requestId: '',
          requestCode: '',
          read: false,
          createdAt: FieldValue.serverTimestamp(),
          createdBy: 'server',
        });
      }
      // Units the plan no longer covers are dropped, so the map stays small.
      const covered = new Set(coveredIdsOf(s));
      for (const id of Object.keys(reminded)) if (!covered.has(id) && map[id] === undefined) map[id] = FieldValue.delete();
      batch.set(userRef, { maintenanceReminders: map }, { merge: true });
      changed = true;
    }
  }
  if (changed) await batch.commit();
}

