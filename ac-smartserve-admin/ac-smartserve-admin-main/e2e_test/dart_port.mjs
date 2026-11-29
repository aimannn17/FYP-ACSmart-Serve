// =====================================================
// The phone / admin app's Firestore writes, ported line by line from
// ac_shared (Dart) to the Firebase JS client SDK, so the e2e tests send
// EXACTLY what the apps send (same fields, same transaction grouping and
// reads) and the REAL security rules decide.
//
//   request_service.dart      RequestService.*
//   care_service.dart         CareService.ensureSettings / activateManually / nextPeriod
//   billing_service.dart      BillingService.recordServicePayment
//   maintenance_service.dart  MaintenanceService.notifyIfDue
//   notification_service.dart NotificationService.addToTransaction
//   photo_service.dart        PhotoService.upload / photoData
//   models/*.dart             Subscription, QuoteCalculator, CareSettings
//
// Dates use the device clock in local time like the Dart app; the
// harness runs with TZ=Asia/Kuala_Lumpur (the app's users are in Malaysia).
// =====================================================

import {
  doc, collection, getDoc, getDocs, query, where, runTransaction, writeBatch,
  serverTimestamp, arrayUnion, increment, Timestamp, deleteField, setDoc, addDoc,
} from 'firebase/firestore';

export class ActionNotAllowed extends Error {}

// ---------------- formatters.dart / subscription.dart ----------------

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const pad2 = (n) => String(n).padStart(2, '0');
export const asText = (v, fallback = '') => {
  const s = (v ?? '').toString().trim();
  return s === '' ? fallback : s;
};
const asInt = (v, f = 0) => (typeof v === 'number' ? Math.trunc(v) : typeof v === 'string' && /^-?\d+$/.test(v) ? parseInt(v, 10) : f);
const asSen = (v, f = 0) => (Number.isInteger(v) ? v : typeof v === 'number' ? Math.round(v) : typeof v === 'string' && /^-?\d+$/.test(v) ? parseInt(v, 10) : f);
export const asDate = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : v instanceof Date ? v : typeof v === 'number' ? new Date(v) : null);

export const formatDateEn = (d) => `${d.getDate()} ${MONTHS[d.getMonth()]} ${d.getFullYear()}`;
export const formatTimeEn = (d) => {
  const h = d.getHours() % 12 === 0 ? 12 : d.getHours() % 12;
  return `${h}:${pad2(d.getMinutes())} ${d.getHours() < 12 ? 'AM' : 'PM'}`;
};
export const formatDateTimeEn = (d) => `${formatDateEn(d)}, ${formatTimeEn(d)}`;
export function parseDateLabel(text) {
  const w = String(text || '').trim().split(/\s+/);
  if (w.length !== 3) return null;
  const day = parseInt(w[0], 10);
  const m = MONTHS.findIndex((x) => x.toLowerCase() === w[1].slice(0, 3).toLowerCase());
  const y = parseInt(w[2], 10);
  if (!day || m < 0 || !y) return null;
  return new Date(y, m, day);
}
export function formatRM(sen) {
  const s = Math.abs(sen);
  return `${sen < 0 ? '-' : ''}RM${Math.floor(s / 100).toLocaleString('en-US')}.${pad2(s % 100)}`;
}
export const formatRMShort = (sen) => (sen % 100 === 0 ? `RM${sen / 100}` : formatRM(sen));

/** subscription.dart yearKeyOf (local date). */
export const yearKeyOf = (d) => `${String(d.getFullYear()).padStart(4, '0')}-${pad2(d.getMonth() + 1)}-${pad2(d.getDate())}`;

/** subscription.dart addMonths (local time, drops milliseconds; months >= 0). */
export function addMonths(d, months) {
  const y = d.getFullYear() + Math.trunc((d.getMonth() + months) / 12);
  const m = ((d.getMonth() + months) % 12) + 1;
  const lastDay = new Date(y, m, 0).getDate();
  return new Date(y, m - 1, d.getDate() > lastDay ? lastDay : d.getDate(), d.getHours(), d.getMinutes(), d.getSeconds());
}

// ---------------- care_plan.dart ----------------

const PLAN_IDS = ['basic', 'standard', 'premium'];
const planIdFromName = (name) => {
  const n = String(name || '').toLowerCase();
  if (n.includes('premium')) return 'premium';
  if (n.includes('standard')) return 'standard';
  if (n.includes('basic')) return 'basic';
  return '';
};

const DEFAULT_PLANS = {
  basic: { name: 'Basic Care', priceSen: 1500, freeServicesPerYear: 1, discountPercent: 5, freeTransport: false, reServiceDays: 14, priority: 0, intervalMonths: 12, sameTechnician: false, gasCheck: false, detailedHistory: false, fastVisitTarget: false },
  standard: { name: 'Standard Care', priceSen: 2500, freeServicesPerYear: 2, discountPercent: 10, freeTransport: true, reServiceDays: 30, priority: 1, intervalMonths: 6, sameTechnician: true, gasCheck: false, detailedHistory: false, fastVisitTarget: false },
  premium: { name: 'Premium Care', priceSen: 4000, freeServicesPerYear: 4, discountPercent: 15, freeTransport: true, reServiceDays: 30, priority: 2, intervalMonths: 3, sameTechnician: true, gasCheck: true, detailedHistory: true, fastVisitTarget: true },
};
const DEFAULT_TERMS = {
  generalService: 'A free general service is a standard cleaning of ONE covered AC unit: washing the air filters, cleaning the indoor coil and blower fan without taking the unit apart, flushing the drain tray and drain pipe, rinsing the outdoor unit, and a basic check of cooling, airflow and power.',
  exclusions: 'Not included and charged separately: spare parts, refrigerant (gas) top-ups, chemical overhaul (taking the unit apart), major repairs, installation or moving of units, and any work on AC units that are not covered by your plan.',
  reService: "If the same problem comes back within your plan's re-service period after a completed job, the technician fixes it again with no labour or service charge. Spare parts, gas, new faults, misuse, power problems and units worked on by others are not covered.",
  allowance: 'Free general services are counted for each covered AC unit and each subscription year (12 months from the plan start). Unused free services do not roll over to the next year. A free service is only used when the job is completed, never for an unfinished visit or a return visit for the same job.',
  priority: 'Priority decides the booking order only. The visit time still depends on technician availability, distance and the appointment you choose. Same-day or next-day visits for Premium Care are a target, not a promise.',
  discount: 'The plan discount applies to repair labour and spare parts on jobs completed while the plan is active. It does not apply to general service fees, gas top-ups, transport or other charges, and it is never added twice.',
  renewal: 'Each payment covers one month. There is no automatic charge: before the month ends we remind you to renew. If you do not renew, the plan stops at the end of the paid month and its benefits stop too. Changing to another plan starts a new month on the new plan straight away; the unused days of the old plan are not refunded.',
};
/** CareSettings.defaults.toMap() */
export const DEFAULT_SETTINGS_MAP = {
  plans: DEFAULT_PLANS,
  generalServiceFeeSen: 8000,
  transportFeeSen: 3000,
  serviceAreaStates: ['Selangor', 'W.P. Kuala Lumpur', 'W.P. Putrajaya'],
  maxUnits: 5,
  renewDays: 30,
  terms: DEFAULT_TERMS,
};

/** CareSettings.fromMap (null = defaults, exists false). */
export function careSettings(m) {
  const exists = !!m;
  m = m || DEFAULT_SETTINGS_MAP;
  const raw = m.plans && typeof m.plans === 'object' ? m.plans : {};
  const plans = {};
  for (const id of PLAN_IDS) {
    const f = DEFAULT_PLANS[id];
    const p = raw[id] && typeof raw[id] === 'object' ? raw[id] : null;
    const b = (k) => (p && typeof p[k] === 'boolean' ? p[k] : f[k]);
    plans[id] = p
      ? {
          id, name: asText(p.name, f.name), priceSen: asSen(p.priceSen, f.priceSen),
          freeServicesPerYear: asInt(p.freeServicesPerYear, f.freeServicesPerYear), discountPercent: asInt(p.discountPercent, f.discountPercent),
          freeTransport: b('freeTransport'), reServiceDays: asInt(p.reServiceDays, f.reServiceDays), priority: asInt(p.priority, f.priority),
          intervalMonths: asInt(p.intervalMonths, f.intervalMonths), sameTechnician: b('sameTechnician'), gasCheck: b('gasCheck'),
          detailedHistory: b('detailedHistory'), fastVisitTarget: b('fastVisitTarget'),
        }
      : { id, ...f };
  }
  const states = Array.isArray(m.serviceAreaStates) ? m.serviceAreaStates.map(String).filter((s) => s.trim()) : DEFAULT_SETTINGS_MAP.serviceAreaStates;
  return {
    exists, plans,
    generalServiceFeeSen: asSen(m.generalServiceFeeSen, 8000),
    transportFeeSen: asSen(m.transportFeeSen, 3000),
    serviceAreaStates: states,
    maxUnits: asInt(m.maxUnits, 5),
    renewDays: asInt(m.renewDays, 30),
    plan(id) { return this.plans[id] || null; },
    inServiceArea(state) { return !!state && this.serviceAreaStates.includes(state); },
  };
}

// ---------------- subscription.dart ----------------

export class Subscription {
  constructor(uid, d) {
    d = d || {};
    this.uid = uid;
    this.raw = d;
    this.planName = asText(d.plan, 'AC Care');
    this.planId = asText(d.planId) || planIdFromName(asText(d.plan));
    this.status = asText(d.status, 'Active');
    this.startedAt = asDate(d.startedAt) || parseDateLabel(asText(d.startDate));
    this.periodStart = asDate(d.periodStart);
    this._expiresAt = asDate(d.expiresAt);
    this.legacyNextPayment = parseDateLabel(asText(d.nextPaymentDate ?? d.renewal));
    this.yearStart = asDate(d.yearStart);
    this.yearKey = asText(d.yearKey);
    this._savedYearEnd = asDate(d.yearEnd);
    this.nextYearKey = asText(d.nextYearKey);
    this.autoRenew = d.autoRenew !== false;
    this.coveredUnits = (Array.isArray(d.coveredUnits) ? d.coveredUnits : [])
      .filter((m) => m && typeof m === 'object')
      .map((m) => ({ id: asText(m.id), name: asText(m.name, 'AC unit') }))
      .filter((u) => u.id);
    this.allowance = {};
    for (const [k, v] of Object.entries(d.allowance || {})) {
      if (v && typeof v === 'object') this.allowance[k] = { yearKey: asText(v.yearKey), used: asInt(v.used) };
    }
    this.lastServiceAt = {};
    for (const [k, v] of Object.entries(d.unitService || {})) {
      if (v && typeof v === 'object' && asDate(v.lastServiceAt)) this.lastServiceAt[k] = asDate(v.lastServiceAt);
    }
  }
  get expiresAt() { return this._expiresAt || this.legacyNextPayment; }
  get hasServerDates() { return this._expiresAt != null && this.yearKey !== ''; }
  isActiveAt(now) { return this.status === 'Active' && !!this.expiresAt && this.expiresAt > now; }
  benefitsActiveAt(now) { return this.isActiveAt(now) && this.hasServerDates; }
  covers(acId) { return !!acId && this.coveredUnits.some((u) => u.id === acId); }
  yearRolledAt(now) { return this._savedYearEnd != null && this.nextYearKey !== '' && !(now < this._savedYearEnd); }
  effectiveYearKey(now = new Date()) { return this.yearRolledAt(now) ? this.nextYearKey : this.yearKey; }
  usedFor(acId, { now } = {}) {
    const a = this.allowance[acId];
    if (!a || a.yearKey !== this.effectiveYearKey(now || new Date())) return 0;
    return a.used;
  }
  remainingFor(acId, plan, { now } = {}) {
    if (!this.covers(acId)) return 0;
    const left = plan.freeServicesPerYear - this.usedFor(acId, { now });
    return left < 0 ? 0 : left;
  }
  nextServiceFor(acId, plan) {
    const last = this.lastServiceAt[acId];
    if (last) return addMonths(last, plan.intervalMonths);
    return this.startedAt || this.periodStart;
  }
}

// ---------------- quotation.dart (QuoteCalculator) ----------------

export function quoteInputProblems(i) {
  const out = [];
  if (i.generalQty < 0 || i.generalQty > 10) out.push('General service units must be 0 to 10.');
  for (const v of [i.generalUnitSen, i.labourSen, i.gasSen, i.otherSen]) if (v < 0 || v > 1000000) out.push('Each amount must be RM0 to RM10,000.');
  for (const t of [i.labourNote, i.gasNote, i.otherNote]) if (t.length > 100) out.push('Keep each description under 100 letters.');
  if (i.otherSen > 0 && !i.otherNote.trim()) out.push('Describe the other charge.');
  if (i.parts.length > 8) out.push('Add at most 8 spare parts.');
  for (const p of i.parts) {
    if (!p.description.trim()) out.push('Name each spare part.');
    else if (p.description.length > 100) out.push('Keep each name under 100 letters.');
    else if (p.qty < 1 || p.qty > 99) out.push('Quantity must be 1 to 99.');
    else if (p.unitSen < 0 || p.unitSen > 1000000) out.push('Price must be RM0 to RM10,000.');
  }
  return [...new Set(out)];
}

/** QuoteInput with the Dart defaults. parts: [{description, qty, unitSen}] */
export const quoteInput = (c = {}) => ({
  generalQty: 0, generalUnitSen: 0, labourSen: 0, labourNote: '', parts: [], gasSen: 0, gasNote: '', otherSen: 0, otherNote: '', transportApplies: false, ...c,
});

export function computeQuote(input, c) {
  const s = c.settings;
  const general = input.generalQty * input.generalUnitSen;
  const parts = input.parts.reduce((a, p) => a + p.qty * p.unitSen, 0);
  const labour = input.labourSen;
  const transport = input.transportApplies ? s.transportFeeSen : 0;
  const notes = [];
  const sub = c.subscription;
  const active = !!sub && sub.benefitsActiveAt(c.now);
  const plan = active ? s.plan(sub.planId) : null;
  if (sub && !active) {
    notes.push(sub.isActiveAt(c.now)
      ? 'The plan is waiting for the admin to update it, so no plan benefits were applied.'
      : "The customer's plan is not active, so no plan benefits were applied.");
  }
  const pct = plan ? plan.discountPercent : 0;
  const eligible = (c.reService ? 0 : labour) + parts;
  const discount = Math.trunc((eligible * pct) / 100);
  let free = false;
  if (plan && general > 0 && !c.reService) {
    if (!sub.covers(c.acId)) {
      notes.push(!c.acId ? 'This job is not linked to an AC unit, so no free service could be used.' : 'This AC unit is not covered by the plan, so the general service is charged.');
    } else if (sub.remainingFor(c.acId, plan, { now: c.now }) <= 0) {
      notes.push('No free general services are left for this AC unit this year.');
    } else {
      free = true;
    }
  }
  const coveredGeneral = free ? (general < s.generalServiceFeeSen ? general : s.generalServiceFeeSen) : 0;
  if (free) notes.push('One free general service from the plan was used for this AC unit.');
  const coveredWork = c.reService ? labour + general - coveredGeneral : 0;
  if (c.reService) notes.push('Workmanship re-service: labour and service charges are covered.');
  const inArea = s.inServiceArea(c.serviceState);
  const waived = plan && plan.freeTransport && inArea ? transport : 0;
  if (plan && plan.freeTransport && transport > 0 && !inArea) notes.push('The address is outside the free transport area, so the transport fee is charged.');
  const subtotal = general + labour + parts + input.gasSen + input.otherSen + transport;
  const benefits = coveredGeneral + coveredWork + discount + waived;
  const q = {
    planId: plan ? plan.id : '', freeService: free, generalSen: general, totalSen: subtotal - benefits, notes,
    amountsMap: {
      generalQty: input.generalQty, generalUnitSen: input.generalUnitSen, generalSen: general,
      labourSen: labour, labourNote: input.labourNote.trim(),
      parts: input.parts.map((p) => ({ description: p.description, qty: p.qty, unitSen: p.unitSen, amountSen: p.qty * p.unitSen })),
      partsSen: parts, gasSen: input.gasSen, gasNote: input.gasNote.trim(), otherSen: input.otherSen, otherNote: input.otherNote.trim(),
      transportApplies: input.transportApplies, transportSen: transport,
      planId: plan ? plan.id : '', planName: plan ? plan.name : '', discountPercent: pct, discountSen: discount, freeService: free,
      coveredGeneralSen: coveredGeneral, yearKey: free ? sub.effectiveYearKey(c.now) : '', reService: c.reService,
      coveredWorkmanshipSen: coveredWork, transportWaivedSen: waived, totalSen: subtotal - benefits, acId: c.acId,
      reServiceDays: plan ? plan.reServiceDays : 0,
    },
  };
  return q;
}

// ---------------- service_request.dart (typed view) ----------------

const normStatus = (raw) => {
  const s = String(raw ?? '').trim().toLowerCase();
  if (s === 'approved' || s === 'assigned') return 'Assigned';
  if (['in progress', 'inprogress', 'in_progress'].includes(s)) return 'In Progress';
  if (['on hold', 'onhold', 'on_hold', 'incomplete'].includes(s)) return 'On Hold';
  if (s === 'completed' || s === 'done') return 'Completed';
  if (s === 'cancelled' || s === 'canceled') return 'Cancelled';
  return 'Pending';
};
function reqView(snap) {
  const d = snap.data();
  const requestNo = typeof d.requestNo === 'number' ? Math.trunc(d.requestNo) : null;
  const rc = asText(d.requestCode);
  return {
    id: snap.id, ref: snap.ref, raw: d,
    code: rc || (requestNo != null ? `SR-${requestNo}` : `#${snap.id.slice(0, 6)}`.toUpperCase()),
    customerId: asText(d.customerId), customerName: asText(d.customerName, 'Customer'),
    issue: asText(d.issue, 'Service'), location: asText(d.location),
    status: normStatus(d.status),
    technicianId: asText(d.technicianId) || null, technicianName: asText(d.technicianName) || null,
    technicianResponse: asText(d.technicianResponse),
    startedAt: asDate(d.startedAt), preferredAt: asDate(d.preferredAt), completedAt: asDate(d.completedAt),
    airConditionerId: asText(d.airConditionerId), airConditionerName: asText(d.airConditionerName),
    visitCount: typeof d.visitCount === 'number' ? Math.trunc(d.visitCount) : 1,
    isReService: asText(d.reServiceOf) !== '',
  };
}
const stateOf = (raw) => {
  const m = raw.locationDetails;
  if (m && typeof m === 'object') {
    const keys = ['unit', 'street', 'area', 'postcode', 'city', 'state'];
    if (keys.some((k) => asText(m[k]) !== '') || m.pin) return asText(m.state);
  }
  return '';
};

// ---------------- notification_service.dart ----------------

export const newEventId = (db) => doc(collection(db, 'notifications')).id;
const noteData = (n, createdBy) => ({
  recipientId: n.recipientId, title: n.title, body: n.body, type: n.type, category: n.category || 'requests',
  requestId: n.requestId || '', requestCode: n.requestCode || '', read: false, createdAt: serverTimestamp(), createdBy,
});
function unique(list, createdBy) {
  const seen = new Set();
  return list.filter((n) => n.recipientId && n.recipientId !== createdBy && !seen.has(n.recipientId) && seen.add(n.recipientId));
}
function addToTx(db, tx, eventId, createdBy, list) {
  for (const n of unique(list, createdBy)) tx.set(doc(db, 'notifications', `${eventId}_${n.recipientId}`), noteData(n, createdBy));
}
function addToBatch(db, b, eventId, createdBy, list) {
  for (const n of unique(list, createdBy)) b.set(doc(db, 'notifications', `${eventId}_${n.recipientId}`), noteData(n, createdBy));
}
const note = (to, r, type, title, body, category = 'requests') => ({ recipientId: to, title, body, type, category, requestId: r.id, requestCode: r.code });
const toAdmins = (a, r, type, title, body, category = 'requests') => (a.role === 'admin' ? [] : [note('admins', r, type, title, body, category)]);
const timeline = (a, action, noteText = '') => ({ action, byUid: a.uid, byName: a.name, byRole: a.role, at: Timestamp.now(), note: noteText });

function clip(s, max) {
  if (s.length <= max) return s;
  let end = max - 1;
  if ((s.charCodeAt(end - 1) & 0xfc00) === 0xd800) end--;
  return `${s.substring(0, end)}…`;
}

// ---------------- account / technician / AC units ----------------

/** AccountService.createProfile (sign-up transaction). */
export async function createProfile(db, { uid, name, email, phone, role, address = null }) {
  const userRef = doc(db, 'users', uid);
  const techRef = doc(db, 'technicians', uid);
  return runTransaction(db, async (tx) => {
    const existing = await tx.get(userRef);
    if (existing.exists()) return false;
    const card = role === 'technician' ? await tx.get(techRef) : null;
    tx.set(userRef, {
      name: name.trim(), email: email.trim(), phone: phone.trim(), role,
      ...(address && role === 'customer' ? { address: addressText(address), addressDetails: address } : {}),
      createdAt: serverTimestamp(),
    });
    if (card && !card.exists()) {
      tx.set(techRef, { name, role: 'AC Technician', status: 'Available', userId: uid, email, phone, approvalStatus: 'pending', appliedAt: serverTimestamp(), skills: [], serviceAreas: [] });
    }
    return true;
  });
}
export const addressText = (a) => [a.unit, a.street, a.area, [a.postcode, a.city].filter(Boolean).join(' '), a.state].filter(Boolean).join(', ');

/** TechnicianService.approve */
export async function approveTechnician(db, admin, techId) {
  const b = writeBatch(db);
  b.update(doc(db, 'technicians', techId), { approvalStatus: 'approved', approvalReason: '', reviewedAt: serverTimestamp(), reviewedBy: admin.uid });
  addToBatch(db, b, newEventId(db), admin.uid, [{ recipientId: techId, title: 'Your technician account is approved', body: 'Welcome! You can now receive and accept jobs.', type: 'tech_approved', category: 'account' }]);
  await b.commit();
}

/** AcControlService.addUnit -> the new AC unit id. */
export async function addUnit(db, owner, { name, location = '', brand = '' }) {
  const ref = await addDoc(collection(db, 'airConditioners'), {
    name: name.trim(), location: location.trim(), brand: brand.trim(), ownerId: owner.uid, customerName: owner.name, status: 'Operational',
    simulated: true, power: false, setTemperature: 24, fanSpeed: 'Auto', mode: 'Cool', temperature: 28.0, commandStatus: 'idle',
    lastSeen: serverTimestamp(), createdAt: serverTimestamp(),
  });
  return ref.id;
}

// ---------------- CareService ----------------

export async function loadSettings(db) {
  const d = await getDoc(doc(db, 'settings', 'plans'));
  return careSettings(d.exists() ? d.data() : null);
}

export async function ensureSettings(db, admin) {
  const ref = doc(db, 'settings', 'plans');
  return runTransaction(db, async (tx) => {
    const snap = await tx.get(ref);
    if (snap.exists()) return false;
    tx.set(ref, { ...DEFAULT_SETTINGS_MAP, updatedAt: serverTimestamp(), updatedBy: admin.uid });
    return true;
  });
}

export const isSameActive = (existing, planId, now) => !!existing && existing.hasServerDates && existing.isActiveAt(now) && existing.planId === planId;
const sameUnitIds = (a, b) => {
  const x = new Set(a), y = new Set(b);
  return x.size === y.size && [...y].every((v) => x.has(v));
};

/** CareService.nextPeriod (dates as Timestamps, like the Dart map). */
export function nextPeriod({ existing, plan, units, now, settings }) {
  const sameActive = isSameActive(existing, plan.id, now);
  const periodStart = sameActive ? existing.expiresAt : now;
  const expiresAt = new Date(periodStart.getTime() + settings.renewDays * 864e5);
  let yearStart = (existing && (existing.yearStart || existing.startedAt)) || now;
  if (yearStart > now) yearStart = now;
  while (!(addMonths(yearStart, 12) > now)) yearStart = addMonths(yearStart, 12);
  const yearEnd = addMonths(yearStart, 12);
  const count = units.length === 0 ? 1 : units.length;
  const first = (existing && existing.startedAt) || now;
  return {
    planId: plan.id, plan: plan.name, price: formatRMShort(plan.priceSen), monthlySen: plan.priceSen * count,
    coveredUnits: units.map((u) => ({ id: u.id, name: u.name })), coveredUnitIds: units.map((u) => u.id),
    status: 'Active', startedAt: Timestamp.fromDate(first), startDate: formatDateEn(first),
    periodStart: Timestamp.fromDate(periodStart), expiresAt: Timestamp.fromDate(expiresAt), nextPaymentDate: formatDateEn(expiresAt),
    yearStart: Timestamp.fromDate(yearStart), yearKey: yearKeyOf(yearStart), yearEnd: Timestamp.fromDate(yearEnd), nextYearKey: yearKeyOf(yearEnd),
    autoRenew: existing ? existing.autoRenew : true,
  };
}

export const MANUAL_METHODS = ['Cash', 'Bank transfer', 'DuitNow QR', 'Card terminal'];

/** CareService.activateManually (admin records cash for a plan month). */
export async function activateManually(db, admin, { customerId, customerName, planId, units, method, reference = '' }) {
  if (admin.role !== 'admin') throw new ActionNotAllowed('Only the admin can record payments.');
  if (!MANUAL_METHODS.includes(method)) throw new ActionNotAllowed('Choose how the customer paid.');
  const settings = await loadSettings(db);
  const plan = settings.plan(planId);
  if (!plan) throw new ActionNotAllowed('Unknown plan.');
  if (units.length === 0) throw new ActionNotAllowed('Choose at least one AC unit for the plan.');
  if (units.length > settings.maxUnits) throw new ActionNotAllowed(`A plan can cover at most ${settings.maxUnits} AC units.`);
  const payRef = doc(collection(db, 'payments'));
  const subRef = doc(db, 'subscriptions', customerId);
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const snap = await tx.get(subRef);
    const existing = snap.exists() ? new Subscription(customerId, snap.data()) : null;
    const now = new Date();
    if (isSameActive(existing, plan.id, now) && !sameUnitIds(existing.coveredUnits.map((u) => u.id), units.map((u) => u.id))) {
      throw new ActionNotAllowed(`This ${plan.name} plan is still active until ${formatDateEn(existing.expiresAt)}, so an early renewal must cover the same AC units. Use "Change covered units" first, or record the payment after the current month ends.`);
    }
    const period = nextPeriod({ existing, plan, units, now, settings });
    const amount = plan.priceSen * units.length;
    tx.set(payRef, {
      kind: 'subscription', customerId, customerName, plan: plan.name, planId: plan.id, unitCount: units.length, unitIds: units.map((u) => u.id),
      amountSen: amount, amount: amount / 100, amountText: formatRM(amount), gateway: 'Manual', method, reference: reference.trim(),
      status: 'paid', sandbox: false, recordedBy: admin.uid, recordedByName: admin.name, createdAt: serverTimestamp(), paidAt: serverTimestamp(),
    });
    tx.set(subRef, { ...period, customerId, customerName, paymentId: payRef.id, paidVia: `Manual (${method})`, sandbox: false, updatedAt: serverTimestamp() }, { merge: true });
    addToTx(db, tx, eventId, admin.uid, [{
      recipientId: customerId, title: 'Subscription activated',
      body: `Your ${plan.name} plan is active until ${formatDateEn(period.expiresAt.toDate())}. Payment of ${formatRM(amount)} (${method}) was recorded by the admin.`,
      type: 'subscription_activated', category: 'account',
    }]);
  });
  return payRef.id;
}

// ---------------- RequestService ----------------

async function readReq(tx, db, id) {
  const snap = await tx.get(doc(db, 'serviceRequests', id));
  if (!snap.exists()) throw new ActionNotAllowed('This request no longer exists.');
  return reqView(snap);
}
function mustBeAssignedTo(tech, r) {
  if (tech.role === 'admin') return;
  if (r.technicianId !== tech.uid) throw new ActionNotAllowed('This job is no longer assigned to you.');
  if (r.status === 'Cancelled') throw new ActionNotAllowed('This job was cancelled by the customer.');
}

async function planFieldsForBooking(db, customer, acId, original, now) {
  const out = {};
  let sub = null;
  try {
    const snap = await getDoc(doc(db, 'subscriptions', customer.uid));
    if (snap.exists()) sub = new Subscription(customer.uid, snap.data());
  } catch (_) {
    sub = null;
  }
  const settings = await loadSettings(db);
  const plan = sub && sub.benefitsActiveAt(now) ? settings.plan(sub.planId) : null;
  if (plan) {
    out.subscriberPlan = { planId: plan.id, planName: plan.name };
    if (plan.sameTechnician && acId) {
      const mine = await getDocs(query(collection(db, 'serviceRequests'), where('customerId', '==', customer.uid)));
      let last = null;
      for (const d of mine.docs) {
        const r = reqView(d);
        if (r.status !== 'Completed' || r.airConditionerId !== acId || r.technicianId == null) continue;
        if (!last || (r.completedAt || new Date(2000, 0)) > (last.completedAt || new Date(2000, 0))) last = r;
      }
      if (last) {
        out.preferredTechnicianId = last.technicianId;
        out.preferredTechnicianName = last.technicianName || 'Technician';
      }
    }
  }
  if (original) throw new Error('re-service bookings are not used in these tests');
  return out;
}

/** RequestService.create -> { id, code } */
export async function createRequest(db, customer, { phone, issue, location, description = '', preferredAt, preferredNote = '', airConditionerId = '', airConditionerName = '', address = null, extraOverride = null }) {
  const now = new Date();
  if (!(preferredAt > now)) throw new ActionNotAllowed('Please choose a date and time in the future.');
  const extra = extraOverride || (await planFieldsForBooking(db, customer, airConditionerId, null, now));
  const ref = doc(collection(db, 'serviceRequests'));
  const eventId = newEventId(db);
  const counter = doc(db, 'counters', 'serviceRequests');
  return runTransaction(db, async (tx) => {
    const c = await tx.get(counter);
    const cur = c.exists() ? c.data().next : undefined;
    const no = typeof cur === 'number' ? Math.trunc(cur) : 1001;
    const code = `SR-${no}`;
    tx.set(counter, { next: no + 1 });
    tx.set(ref, {
      requestId: ref.id, requestNo: no, requestCode: code, customerId: customer.uid, customerName: customer.name, phone, issue, location,
      ...(address ? { locationDetails: address } : {}),
      description, imageBase64: '', airConditionerId, airConditionerName, ...extra,
      status: 'Pending', technicianId: null, technicianName: null, technicianResponse: '',
      preferredAt: Timestamp.fromDate(preferredAt), preferredNote, scheduleStatus: 'Preferred', date: formatDateEn(preferredAt), time: '',
      timeline: [timeline(customer, 'Request submitted', `Preferred: ${formatDateTimeEn(preferredAt)}`)],
      createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    const plan = extra.subscriberPlan ? ` [${extra.subscriberPlan.planName}]` : '';
    addToTx(db, tx, eventId, customer.uid, [{
      recipientId: 'admins', title: `New request ${code}${plan}`, body: `${customer.name} booked "${issue}" for ${formatDateTimeEn(preferredAt)}.`,
      type: 'request_created', requestId: ref.id, requestCode: code,
    }]);
    return { id: ref.id, code };
  });
}

/** RequestService.assign (admin) */
export async function assign(db, admin, requestId, { technicianId, technicianName }) {
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    if (r.status === 'Completed' || r.status === 'Cancelled') throw new ActionNotAllowed(`A ${r.status.toLowerCase()} request cannot be reassigned.`);
    if (technicianId === r.technicianId) return;
    if (technicianId == null) {
      const onHold = r.status === 'On Hold';
      tx.update(r.ref, {
        technicianId: null, technicianName: null, technicianResponse: '', workStage: '', status: onHold ? 'On Hold' : 'Pending',
        updatedAt: serverTimestamp(), timeline: arrayUnion(timeline(admin, 'Technician removed')),
      });
      addToTx(db, tx, eventId, admin.uid, r.technicianId ? [note(r.technicianId, r, 'request_unassigned', `${r.code} removed`, 'The admin moved this job away from you.')] : []);
      return;
    }
    tx.update(r.ref, {
      technicianId, technicianName: technicianName ?? 'Technician', technicianResponse: '', workStage: '',
      status: r.status === 'Pending' ? 'Assigned' : r.status, assignedAt: serverTimestamp(), updatedAt: serverTimestamp(),
      timeline: arrayUnion(timeline(admin, `Assigned to ${technicianName ?? 'technician'}`)),
    });
    addToTx(db, tx, eventId, admin.uid, [
      note(technicianId, r, 'request_assigned', `New job ${r.code}`, `"${r.issue}" at ${r.location || 'the customer location'}. Please accept or reject it.`),
      note(r.customerId, r, 'request_assigned', `Technician assigned to ${r.code}`, `${technicianName ?? 'A technician'} will handle your "${r.issue}" request.`),
      ...(r.technicianId ? [note(r.technicianId, r, 'request_unassigned', `${r.code} reassigned`, 'The admin gave this job to another technician.')] : []),
    ]);
  });
}

/** RequestService.accept (technician) */
export async function accept(db, tech, requestId) {
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    mustBeAssignedTo(tech, r);
    if (r.technicianResponse === 'Accepted') return;
    tx.update(r.ref, { technicianResponse: 'Accepted', acceptedAt: serverTimestamp(), updatedAt: serverTimestamp(), timeline: arrayUnion(timeline(tech, 'Job accepted')) });
    addToTx(db, tx, eventId, tech.uid, [
      note(r.customerId, r, 'request_accepted', `${r.code} accepted`, `${tech.name} accepted your job.`),
      ...toAdmins(tech, r, 'request_accepted', `${r.code} accepted`, `${tech.name} accepted the job.`),
    ]);
  });
}

const ADMIN_STATUSES = ['Pending', 'Assigned', 'In Progress'];
export function adminStatusProblem(from, to) {
  if (from === to) return null;
  if (from === 'Completed' || from === 'Cancelled') return `A ${from.toLowerCase()} request cannot change its status.`;
  if (to === 'Cancelled') return 'Use Cancel so a reason is saved.';
  if (to === 'Completed') return 'Only the technician can complete a job, by submitting the service report and final quotation.';
  if (to === 'On Hold') return 'Only the technician can put a job on hold, with the Service Incomplete form.';
  if (from === 'On Hold') return 'This job is on hold. The assigned technician continues it with "Resume work".';
  if (!ADMIN_STATUSES.includes(from) || !ADMIN_STATUSES.includes(to)) return 'That status change is not allowed.';
  return null;
}
const statusMessage = (s, r) =>
  s === 'In Progress' ? `Your technician has started working on "${r.issue}".`
    : s === 'Completed' ? 'Your service is complete. You can now view the report and rate the technician.'
      : s === 'Assigned' ? 'A technician is assigned to your request.' : 'Your request is waiting for a technician.';

/** RequestService.setStatus (technician: Start service; admin: limited moves) */
export async function setStatus(db, actor, requestId, newStatus) {
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    if (r.status === newStatus) return;
    if (actor.role !== 'admin') {
      mustBeAssignedTo(actor, r);
      if (!(r.status === 'Assigned' && newStatus === 'In Progress')) throw new ActionNotAllowed('That status change is not allowed. Submit the service report to complete a job.');
    } else {
      const problem = adminStatusProblem(r.status, newStatus);
      if (problem) throw new ActionNotAllowed(problem);
      if (newStatus !== 'Pending' && r.technicianId == null) throw new ActionNotAllowed(`Please assign a technician to ${r.code} first.`);
    }
    tx.update(r.ref, {
      status: newStatus,
      ...(newStatus === 'In Progress' ? { startedAt: serverTimestamp(), technicianResponse: 'Accepted', delayedUntil: null } : {}),
      ...(newStatus === 'Completed' ? { completedAt: serverTimestamp() } : {}),
      ...(newStatus === 'Pending' ? { technicianId: null, technicianName: null } : {}),
      workStage: '', updatedAt: serverTimestamp(), timeline: arrayUnion(timeline(actor, `Status: ${newStatus}`)),
    });
    addToTx(db, tx, eventId, actor.uid, [
      note(r.customerId, r, newStatus === 'Completed' ? 'request_completed' : 'status_changed', `${r.code} is now ${newStatus}`, statusMessage(newStatus, r)),
      ...(actor.role === 'admin' && r.technicianId && newStatus !== 'Pending' ? [note(r.technicianId, r, 'status_changed', `${r.code} is now ${newStatus}`, 'The admin changed the status.')] : []),
      ...toAdmins(actor, r, 'status_changed', `${r.code} is now ${newStatus}`, `Updated by ${actor.name}.`),
    ]);
  });
}

/** PhotoService.upload (Before / After Service photo). */
export async function uploadPhoto(db, tech, r, kind, jpeg, width = 1280, height = 960) {
  if (!['before', 'after'].includes(kind)) throw new ActionNotAllowed('Unknown photo type.');
  if (r.technicianId !== tech.uid) throw new ActionNotAllowed('This job is no longer assigned to you.');
  if (r.status !== 'In Progress') throw new ActionNotAllowed('Start the service first (Job Details → Start service), then add the photos.');
  await setDoc(doc(db, `serviceRequests/${r.id}/reportPhotos/${kind}`), photoData(tech, r, kind, jpeg, width, height));
}
const photoData = (tech, r, kind, jpeg, width, height) => ({
  kind, requestId: r.id, requestCode: r.code, customerId: r.customerId, technicianId: tech.uid, technicianName: tech.name,
  imageBase64: Buffer.from(jpeg).toString('base64'), contentType: 'image/jpeg', sizeBytes: jpeg.length, width, height, uploadedAt: serverTimestamp(),
});
/** The typed request, read outside a transaction (what the screens hold). */
export async function readRequest(db, id) {
  return reqView(await getDoc(doc(db, 'serviceRequests', id)));
}

const REASONS = ['Spare parts unavailable', 'Additional parts required', 'Further diagnosis required', 'Equipment or technical issue', 'Customer unavailable', 'Other'];
const PARTS_REASONS = ['Spare parts unavailable', 'Additional parts required'];
function incompleteProblems(rep, now = new Date()) {
  const out = [];
  if (!REASONS.includes(rep.reason)) out.push('Choose why the service is not complete.');
  if (rep.reason === 'Other' && !rep.details.trim()) out.push('Explain the reason (you chose Other).');
  if (PARTS_REASONS.includes(rep.reason) && rep.missingParts.length === 0) out.push('Add the spare part that is missing.');
  if (!rep.progress.trim()) out.push('Describe the work done so far.');
  if (rep.missingParts.length > 10) out.push('Add at most 10 spare parts.');
  for (const p of rep.missingParts) {
    if (!p.name.trim() || p.name.length > 100) out.push('Each spare part needs a name (under 100 letters).');
    if (p.qty < 0 || p.qty > 99) out.push('Spare part quantity must be 0 to 99.');
  }
  for (const t of [rep.details, rep.progress, rep.nextVisitNotes]) if (t.length > 1000) out.push('Keep each text under 1000 letters.');
  if (rep.expectedReturnAt && !(rep.expectedReturnAt > now)) out.push('The expected return date must be in the future.');
  return [...new Set(out)];
}
const partLabel = (p) => (p.qty > 0 ? `${p.name} × ${p.qty}` : p.name);

/** RequestService.markIncomplete -> the new visit id. report: {reason, details, missingParts:[{name,qty}], progress, expectedReturnAt, nextVisitNotes} */
export async function markIncomplete(db, tech, requestId, report, { photos = [] } = {}) {
  const rep = { details: '', missingParts: [], progress: '', expectedReturnAt: null, nextVisitNotes: '', ...report };
  const problems = incompleteProblems(rep);
  if (problems.length) throw new ActionNotAllowed(problems[0]);
  if (photos.length > 2) throw new ActionNotAllowed('Add at most 2 photos.');
  const eventId = newEventId(db);
  const visitRef = doc(collection(db, `serviceRequests/${requestId}/visits`));
  await runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    mustBeAssignedTo(tech, r);
    if (r.status !== 'In Progress') throw new ActionNotAllowed('Only a job that is in progress can be marked incomplete.');
    const details = rep.details.trim();
    const why = details ? `${rep.reason} – ${details}` : rep.reason;
    const parts = rep.missingParts.map(partLabel).join(', ');
    const back = rep.expectedReturnAt;
    tx.set(visitRef, {
      visitNo: r.visitCount, outcome: 'Incomplete', reason: rep.reason, details, progress: rep.progress.trim(), nextVisitNotes: rep.nextVisitNotes.trim(),
      workDone: '', missingParts: rep.missingParts.map((p) => ({ name: p.name, qty: p.qty })), expectedReturnAt: back ? Timestamp.fromDate(back) : null,
      technicianId: tech.uid, technicianName: tech.name, startedAt: r.startedAt ? Timestamp.fromDate(r.startedAt) : null,
      photoCount: photos.length, createdAt: serverTimestamp(),
    });
    photos.forEach((p, i) => {
      tx.set(doc(db, `serviceRequests/${r.id}/visitPhotos/${visitRef.id}_${i + 1}`), { ...photoData(tech, r, 'visit', p.jpeg, p.width ?? 800, p.height ?? 600), visitId: visitRef.id });
    });
    tx.update(r.ref, {
      status: 'On Hold', holdReason: rep.reason, holdDetails: details, workProgress: rep.progress.trim(),
      missingParts: rep.missingParts.map((p) => ({ name: p.name, qty: p.qty })), expectedReturnAt: back ? Timestamp.fromDate(back) : null,
      returnVisitAt: null, heldAt: serverTimestamp(), lastVisitId: visitRef.id, workStage: '', updatedAt: serverTimestamp(),
      timeline: arrayUnion(timeline(tech, 'Service incomplete – on hold', why)),
    });
    const shortWhy = clip(why, 300);
    const shortParts = clip(parts, 300);
    addToTx(db, tx, eventId, tech.uid, [
      note(r.customerId, r, 'request_on_hold', `${r.code} is on hold`,
        `The technician could not finish today: ${shortWhy}.${parts ? ` Waiting for: ${shortParts}.` : ''} We will confirm the return visit with you. You pay only when the job is completed.`),
      note('admins', r, 'request_on_hold', `${r.code} on hold – return visit needed`,
        `${tech.name}: ${shortWhy}.${parts ? ` Missing parts: ${shortParts}.` : ''}${back ? ` Expected return: ${formatDateEn(back)}.` : ''}`),
    ]);
  });
  return { visitId: visitRef.id, eventId };
}

/** RequestService.scheduleReturnVisit (admin) -> eventId */
export async function scheduleReturnVisit(db, admin, requestId, at, { noteText = '' } = {}) {
  if (admin.role !== 'admin') throw new ActionNotAllowed('Only the admin can schedule the return visit.');
  if (!(at > new Date())) throw new ActionNotAllowed('The return visit must be in the future.');
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    if (r.status !== 'On Hold') throw new ActionNotAllowed('Only a job that is on hold needs a return visit.');
    if (r.technicianId == null) throw new ActionNotAllowed('Assign a technician first.');
    const extra = noteText.trim() ? ` ${noteText.trim()}` : '';
    tx.update(r.ref, {
      returnVisitAt: Timestamp.fromDate(at), confirmedAt: Timestamp.fromDate(at), confirmedBy: admin.uid, confirmedByRole: admin.role,
      scheduleStatus: 'Confirmed', date: formatDateEn(at), time: formatTimeEn(at), returnVisitNote: noteText.trim(), updatedAt: serverTimestamp(),
      timeline: arrayUnion(timeline(admin, 'Return visit scheduled', `${formatDateTimeEn(at)}${extra}`)),
    });
    addToTx(db, tx, eventId, admin.uid, [
      note(r.customerId, r, 'return_scheduled', `Return visit for ${r.code}`, `Your technician will come back on ${formatDateTimeEn(at)} to finish the job.${extra}`, 'schedule'),
      note(r.technicianId, r, 'return_scheduled', `Return visit for ${r.code}`, `Go back to ${r.customerName} on ${formatDateTimeEn(at)} to finish the job.${extra}`, 'schedule'),
    ]);
  });
  return eventId;
}

/** RequestService.resume (technician) */
export async function resume(db, tech, requestId) {
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    mustBeAssignedTo(tech, r);
    if (r.status !== 'On Hold') throw new ActionNotAllowed('This job is not on hold.');
    const visit = r.visitCount + 1;
    tx.update(r.ref, {
      status: 'In Progress', technicianResponse: 'Accepted', visitCount: visit, resumedAt: serverTimestamp(), workStage: '', updatedAt: serverTimestamp(),
      timeline: arrayUnion(timeline(tech, 'Work resumed', `Visit ${visit}`)),
    });
    addToTx(db, tx, eventId, tech.uid, [
      note(r.customerId, r, 'request_resumed', `${r.code}: work resumed`, `${tech.name} is back to continue your "${r.issue}" job (visit ${visit}).`),
      note('admins', r, 'request_resumed', `${r.code}: work resumed`, `${tech.name} started visit ${visit}.`),
    ]);
  });
}

/** reportData as create_service_report_screen.dart builds it. */
export const reportDataFor = (r, input, { workDone = 'Cleaned filters and coil, replaced capacitor', findings = 'Capacitor weak', recommendation = 'Service again in 3 months' } = {}) => ({
  service: r.issue, date: formatDateEn(new Date()), workDone, findings,
  componentConditions: [{ title: 'Filter', condition: 'Good', warning: false }, { title: 'Capacitor', condition: 'Replaced', warning: true }],
  partsUsed: input.parts.map((p) => (p.qty > 1 ? `${p.description} × ${p.qty}` : p.description)),
  recommendation,
});

/**
 * RequestService.completeService. ONE transaction: reads the request, both
 * photos and the subscription (no quotation read), then writes the report,
 * the quotation, the request, the subscription bookkeeping and 2 notifications.
 * Returns { quote, reportId, eventId }.
 */
export async function completeService(db, tech, requestId, { reportData, charges, noteText = '', hooks = {} }) {
  const problems = quoteInputProblems(charges);
  if (problems.length) throw new ActionNotAllowed(problems[0]);
  const settings = await loadSettings(db);
  if (!settings.exists) throw new ActionNotAllowed('The AC Care plan settings are not set up yet. Ask the admin to open the admin app once.');
  const eventId = newEventId(db);
  const reportRef = doc(collection(db, 'serviceReports'));
  const quoteRef = doc(db, 'quotations', requestId);
  return runTransaction(db, async (tx) => {
    const r = await readReq(tx, db, requestId);
    mustBeAssignedTo(tech, r);
    if (r.status === 'Completed') throw new ActionNotAllowed('This job is already completed.');
    if (r.status === 'Cancelled') throw new ActionNotAllowed('This job was cancelled.');
    if (r.status !== 'In Progress') throw new ActionNotAllowed('Start the service first (Job Details → Start service), then add the photos.');
    const photos = {};
    for (const kind of ['before', 'after']) {
      const snap = await tx.get(doc(db, `serviceRequests/${r.id}/reportPhotos/${kind}`));
      const label = kind === 'before' ? 'Before Service' : 'After Service';
      if (!snap.exists()) throw new ActionNotAllowed(`Add the ${label} photo before submitting.`);
      const data = snap.data() || {};
      if (tech.role !== 'admin' && data.technicianId !== tech.uid) throw new ActionNotAllowed(`The ${label} photo was taken by another technician. Please take it again.`);
      photos[kind] = { path: `serviceRequests/${r.id}/reportPhotos/${kind}`, technicianId: data.technicianId, uploadedAt: data.uploadedAt, sizeBytes: data.sizeBytes };
    }
    const subSnap = await tx.get(doc(db, 'subscriptions', r.customerId));
    const sub = subSnap.exists() ? new Subscription(r.customerId, subSnap.data()) : null;
    const state = stateOf(r.raw);
    const now = new Date();
    const quote = computeQuote(charges, { settings, subscription: sub, now, acId: r.airConditionerId, serviceState: state, reService: r.isReService });
    // Tests only: a MODIFIED app that changes the amounts (the rules must refuse it).
    if (hooks.quote) hooks.quote(quote, { sub, now, settings });
    const total = quote.totalSen;
    const paid = total > 0 ? 'Pending Payment' : 'No Payment Needed';
    tx.set(reportRef, {
      ...reportData, beforePhoto: photos.before, afterPhoto: photos.after, requestId: r.id, requestCode: r.code, customerId: r.customerId,
      customer: r.customerName, technicianId: tech.uid, technicianName: tech.name, acId: r.airConditionerId, acName: r.airConditionerName,
      visitCount: r.visitCount, createdAt: serverTimestamp(),
    });
    tx.set(quoteRef, {
      ...quote.amountsMap, requestId: r.id, requestCode: r.code, customerId: r.customerId, customerName: r.customerName, technicianId: tech.uid,
      technicianName: tech.name, acName: r.airConditionerName, serviceState: state, reportId: reportRef.id,
      status: total > 0 ? 'Pending Payment' : 'No Payment Needed', paymentId: '', note: noteText.trim(), notes: quote.notes.slice(0, 10), createdAt: serverTimestamp(),
    });
    tx.update(r.ref, {
      status: 'Completed', completedAt: serverTimestamp(), technicianResponse: 'Accepted', workStage: '', reportId: reportRef.id,
      paymentStatus: paid, quotationTotalSen: total, updatedAt: serverTimestamp(),
      timeline: arrayUnion(timeline(tech, 'Completed – report and final quotation submitted', `Total ${formatRM(total)}`)),
    });
    const acId = r.airConditionerId;
    if (sub && quote.planId && sub.covers(acId) && quote.generalSen > 0) {
      const u = {
        [`unitService.${acId}`]: { lastServiceAt: serverTimestamp(), requestId: r.id },
        ...(quote.freeService ? { [`allowance.${acId}`]: { yearKey: sub.effectiveYearKey(now), used: sub.usedFor(acId, { now }) + 1 } } : {}),
        lastServiceRequestId: r.id, updatedAt: serverTimestamp(),
      };
      tx.update(subSnap.ref, hooks.sub ? hooks.sub(u) : u);
    }
    const plan = settings.plan(quote.planId);
    const left = quote.freeService && plan ? plan.freeServicesPerYear - sub.usedFor(acId, { now }) - 1 : 0;
    const freeText = quote.freeService ? ` One free general service from your plan was used (${left} left this year).` : '';
    addToTx(db, tx, eventId, tech.uid, [
      note(r.customerId, r, 'request_completed', `${r.code} completed`, total > 0
        ? `Your service is complete. Final amount: ${formatRM(total)}. Open the request to see the quotation and pay.${freeText}`
        : `Your service is complete and there is nothing to pay.${freeText} Please rate your technician.`),
      note('admins', r, 'request_completed', `${r.code} completed`, `${tech.name} submitted the report and final quotation (${formatRM(total)}).`),
    ]);
    return { quote, reportId: reportRef.id, eventId };
  });
}

// ---------------- BillingService ----------------

/** BillingService.recordServicePayment (admin: cash / bank transfer for a job) */
export async function recordServicePayment(db, admin, { requestId, method, reference = '' }) {
  if (admin.role !== 'admin') throw new ActionNotAllowed('Only the admin can record payments.');
  if (!MANUAL_METHODS.includes(method)) throw new ActionNotAllowed('Choose how the customer paid.');
  const payRef = doc(collection(db, 'payments'));
  const eventId = newEventId(db);
  await runTransaction(db, async (tx) => {
    const qSnap = await tx.get(doc(db, 'quotations', requestId));
    if (!qSnap.exists()) throw new ActionNotAllowed('This job has no final quotation yet.');
    const q = qSnap.data();
    const rSnap = await tx.get(doc(db, 'serviceRequests', requestId));
    if (!rSnap.exists()) throw new ActionNotAllowed('This request no longer exists.');
    const r = reqView(rSnap);
    const qStatus = asText(q.status, 'Pending Payment');
    if (r.status !== 'Completed') throw new ActionNotAllowed('Only completed jobs can be paid.');
    if (qStatus === 'Paid') throw new ActionNotAllowed('This quotation is already paid.');
    if (qStatus === 'Processing') throw new ActionNotAllowed('An online payment is in progress for this job. Wait until it finishes or expires (within 2 days), then record the cash payment.');
    const total = asSen(q.totalSen);
    if (total <= 0) throw new ActionNotAllowed('This job has nothing to pay.');
    const code = asText(q.requestCode);
    tx.set(payRef, {
      kind: 'service', customerId: asText(q.customerId), customerName: asText(q.customerName, 'Customer'), requestId, requestCode: code,
      amountSen: total, amount: total / 100, amountText: formatRM(total), gateway: 'Manual', method, reference: reference.trim(), status: 'paid',
      sandbox: false, recordedBy: admin.uid, recordedByName: admin.name, createdAt: serverTimestamp(), paidAt: serverTimestamp(),
    });
    tx.update(qSnap.ref, { status: 'Paid', paymentId: payRef.id, paidAt: serverTimestamp(), paidVia: `Manual (${method})`, updatedAt: serverTimestamp() });
    tx.update(rSnap.ref, {
      paymentStatus: 'Paid', paymentId: payRef.id, paidAt: serverTimestamp(), updatedAt: serverTimestamp(),
      timeline: arrayUnion({ action: 'Payment received', byUid: admin.uid, byName: admin.name, byRole: admin.role, at: Timestamp.now(), note: `${formatRM(total)} – ${method}${reference.trim() ? ` (${reference.trim()})` : ''}` }),
    });
    const techId = asText(q.technicianId);
    addToTx(db, tx, eventId, admin.uid, [
      { recipientId: asText(q.customerId), title: `Payment received for ${code}`, body: `We received ${formatRM(total)} (${method}). Your receipt is in Payment History.`, type: 'payment_paid', category: 'account', requestId, requestCode: code },
      ...(techId ? [{ recipientId: techId, title: `Payment received for ${code}`, body: `The customer paid ${formatRM(total)}.`, type: 'payment_paid', requestId, requestCode: code }] : []),
    ]);
  });
  return payRef.id;
}

// ---------------- MaintenanceService ----------------

const dayOnly = (d) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
const daysLeft = (due, now) => Math.round((dayOnly(due) - dayOnly(now)) / 864e5);
const oldReminderKey = (d) => `${d.getFullYear()}-${d.getMonth() + 1}-${d.getDate()}`;

/** MaintenanceService.unitDues */
export function unitDues(sub, plan) {
  const seen = new Set();
  const out = [];
  for (const u of sub.coveredUnits) {
    if (seen.has(u.id)) continue;
    seen.add(u.id);
    const due = sub.nextServiceFor(u.id, plan);
    if (!due) continue;
    out.push({ unitId: u.id, unitName: u.name, dueDate: due, lastService: sub.lastServiceAt[u.id] || null, key: yearKeyOf(due) });
  }
  return out;
}

/** MaintenanceService.notifyIfDue (plan with covered units). Returns the reminded unit ids. */
export async function notifyIfDue(db, uid, units, now = new Date()) {
  const userRef = doc(db, 'users', uid);
  const user = (await getDoc(userRef)).data() || {};
  const saved = user.maintenanceReminders;
  const reminded = saved && typeof saved === 'object' ? { ...saved } : {};
  const oldKey = asText(user.lastMaintenanceReminder);
  let earliest = null;
  for (const d of units) if (!earliest || d.dueDate < earliest.dueDate) earliest = d;
  const list = units
    .filter((d) => daysLeft(d.dueDate, now) <= 7 && reminded[d.unitId] !== d.key)
    .map((d) => ({ unit: d, alreadySent: !(d.unitId in reminded) && d === earliest && oldKey !== '' && oldKey === oldReminderKey(d.dueDate) }));
  if (list.length === 0) return [];
  const b = writeBatch(db);
  const map = {};
  for (const { unit: u, alreadySent } of list) {
    map[u.unitId] = u.key;
    if (alreadySent) continue;
    const days = daysLeft(u.dueDate, now);
    const when = days < 0 ? `was due on ${formatDateEn(u.dueDate)}` : days === 0 ? 'is due today' : `is due on ${formatDateEn(u.dueDate)}`;
    const forUnit = u.unitName ? ` for ${u.unitName}` : '';
    b.set(doc(db, 'notifications', `maintenance_${uid}_${u.unitId}_${u.key}`), {
      recipientId: uid, title: 'AC service reminder',
      body: !u.lastService ? `Your AC Care plan includes a free general service${forUnit}. Book it now.` : `Your next AC service${forUnit} ${when}. Book a service so your AC keeps running well.`,
      type: 'maintenance_reminder', category: 'schedule', requestId: '', requestCode: '', read: false, createdAt: serverTimestamp(), createdBy: uid,
    });
  }
  const covered = new Set(units.map((u) => u.unitId));
  for (const id of Object.keys(reminded)) if (!covered.has(id) && !(id in map)) map[id] = deleteField();
  b.set(userRef, { maintenanceReminders: map }, { merge: true });
  await b.commit();
  return list.filter((x) => !x.alreadySent).map((x) => x.unit.unitId);
}

export { increment };
