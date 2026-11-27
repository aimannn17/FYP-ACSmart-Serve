// =====================================================
// Dates (Malaysia time), money text and the AC Care plan period rules.
// Plain JavaScript with no Firebase, so test/period.test.js can check
// it with `node --test`. The app has the same rules in Dart:
//   addMonths / yearKeyOf   ac_shared/lib/src/models/subscription.dart
//   effectiveYearKey        (the year Subscription.usedFor counts in)
//   unitDueDates            Subscription.nextServiceFor
//   nextPeriod              ac_shared/lib/src/services/care_service.dart
//   unitsToRemind           ac_shared/lib/src/services/maintenance_service.dart
// =====================================================

const PLAN_IDS = ['basic', 'standard', 'premium'];

const MYT_MS = 8 * 60 * 60 * 1000; // Malaysia is UTC+8 all year
const DAY_MS = 24 * 60 * 60 * 1000;
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const pad = (n) => String(n).padStart(2, '0');

/** The same moment shifted to Malaysia time: read it with getUTC*(). */
const local = (d) => new Date(d.getTime() + MYT_MS);
const fromLocal = (y, m, day, h, mi, s) => new Date(Date.UTC(y, m, day, h, mi, s) - MYT_MS);

/** Same as addMonths() in the app (31 Jan + 1 month = 28/29 Feb). */
function addMonths(d, months) {
  const t = local(d);
  const total = t.getUTCMonth() + months;
  const y = t.getUTCFullYear() + Math.floor(total / 12);
  const m = ((total % 12) + 12) % 12;
  const lastDay = new Date(Date.UTC(y, m + 1, 0)).getUTCDate();
  return fromLocal(y, m, Math.min(t.getUTCDate(), lastDay), t.getUTCHours(), t.getUTCMinutes(), t.getUTCSeconds());
}

const addDays = (d, days) => new Date(d.getTime() + days * DAY_MS);

/** '2026-10-16' – the key of a subscription year (yearKeyOf in the app). */
function yearKeyOf(d) {
  const t = local(d);
  return `${t.getUTCFullYear()}-${pad(t.getUTCMonth() + 1)}-${pad(t.getUTCDate())}`;
}

/** '16 Oct 2026' (formatDateEn in the app). */
function formatDateEn(d) {
  const t = local(d);
  return `${t.getUTCDate()} ${MONTHS[t.getUTCMonth()]} ${t.getUTCFullYear()}`;
}

/** Whole days from [now]'s date to [d]'s date in Malaysia (negative = past). */
function daysUntil(d, now) {
  const day = (x) => {
    const t = local(x);
    return Date.UTC(t.getUTCFullYear(), t.getUTCMonth(), t.getUTCDate());
  };
  return Math.round((day(d) - day(now)) / DAY_MS);
}

/** Old text dates such as '16 Oct 2026' (parseDateLabel in the app). */
function parseDateLabel(text) {
  const words = String(text || '').trim().split(/\s+/);
  if (words.length !== 3) return null;
  const day = parseInt(words[0], 10);
  const month = MONTHS.findIndex((m) => m.toLowerCase() === words[1].slice(0, 3).toLowerCase());
  const year = parseInt(words[2], 10);
  if (!day || month < 0 || !year) return null;
  return fromLocal(year, month, day, 0, 0, 0);
}

/** A Firestore Timestamp (or anything with toDate) as a Date. */
const toDate = (v) => (v && typeof v.toDate === 'function' ? v.toDate() : v instanceof Date ? v : null);

/** 2500 -> 'RM25.00', 125000 -> 'RM1,250.00' (formatRM in the app). */
function formatRM(sen) {
  const s = Math.abs(sen);
  const ringgit = Math.floor(s / 100).toLocaleString('en-US');
  return `${sen < 0 ? '-' : ''}RM${ringgit}.${pad(s % 100)}`;
}

/** 2500 -> 'RM25', 2550 -> 'RM25.50' (formatRMShort in the app). */
const formatRMShort = (sen) => (sen % 100 === 0 ? `RM${sen / 100}` : formatRM(sen));

/** 'basic' / 'standard' / 'premium' from an old plan NAME ('Standard Care'). */
function planIdFromName(name) {
  const n = String(name || '').toLowerCase();
  return PLAN_IDS.find((id) => n.includes(id)) || '';
}

/**
 * true = paying for [planId] renews the SAME plan while it is still
 * active, so the new month is added after the current one.
 */
function isSameActive(existing, planId, now) {
  const expires = existing ? toDate(existing.expiresAt) : null;
  const existingPlanId = existing ? existing.planId || planIdFromName(existing.plan) : '';
  return (
    !!existing &&
    !!expires &&
    !!existing.yearKey &&
    (existing.status || 'Active') === 'Active' &&
    expires > now &&
    existingPlanId === planId
  );
}

/** The AC unit ids a subscription covers now. */
function coveredIdsOf(sub) {
  if (!sub) return [];
  if (Array.isArray(sub.coveredUnitIds)) return sub.coveredUnitIds.map(String);
  return (Array.isArray(sub.coveredUnits) ? sub.coveredUnits : []).map((u) => String((u && u.id) || ''));
}

/** true = both lists hold the same AC unit ids (order does not matter). */
function sameUnitIds(a, b) {
  const key = (list) => JSON.stringify([...new Set(list)].sort());
  return key(a) === key(b);
}

/**
 * The year key free services are counted in at [t]
 * (Subscription.usedFor in the app, usedThisYear in the rules):
 * from yearEnd on it is nextYearKey, so the year changes at the
 * anniversary even in the middle of a paid month. Old subscriptions
 * without yearEnd keep using yearKey.
 */
function effectiveYearKey(sub, t) {
  const yearEnd = sub ? toDate(sub.yearEnd) : null;
  if (yearEnd && sub.nextYearKey && !(t < yearEnd)) return String(sub.nextYearKey);
  return String((sub && sub.yearKey) || '');
}

/**
 * The NEXT paid month after a confirmed plan payment
 * (CareService.nextPeriod in the app):
 *   * same plan, still active -> the new month starts when the current
 *     one ends (renewal, no days lost)
 *   * otherwise (new, expired, or a different plan) -> starts now
 *   * the subscription year (free services) starts at the first
 *     activation and moves forward one year at each anniversary.
 *     yearEnd / nextYearKey say when the next year starts, because the
 *     anniversary can fall inside the paid month (see effectiveYearKey).
 * Dates are returned as Date objects.
 */
function nextPeriod(existing, plan, planId, units, now, renewDays) {
  const startedAt = existing ? toDate(existing.startedAt) || parseDateLabel(existing.startDate) : null;
  const sameActive = isSameActive(existing, planId, now);
  const periodStart = sameActive ? toDate(existing.expiresAt) : now;
  const expiresAt = addDays(periodStart, renewDays);
  // The free-service year in force at the moment of payment. If the paid
  // month crosses the next anniversary, the effective year key
  // (yearEnd / nextYearKey) moves on by itself on that day.
  let yearStart = (existing && toDate(existing.yearStart)) || startedAt || now;
  if (yearStart > now) yearStart = now;
  while (!(addMonths(yearStart, 12) > now)) yearStart = addMonths(yearStart, 12);
  const yearEnd = addMonths(yearStart, 12);
  const first = startedAt || now;
  return {
    planId,
    plan: String(plan.name || planId),
    price: formatRMShort(plan.priceSen),
    monthlySen: plan.priceSen * Math.max(units.length, 1),
    coveredUnits: units,
    coveredUnitIds: units.map((u) => u.id),
    status: 'Active',
    startedAt: first,
    startDate: formatDateEn(first),
    periodStart,
    expiresAt,
    nextPaymentDate: formatDateEn(expiresAt),
    yearStart,
    yearKey: yearKeyOf(yearStart),
    yearEnd,
    nextYearKey: yearKeyOf(yearEnd),
    autoRenew: existing ? existing.autoRenew !== false : true,
  };
}

/**
 * Next maintenance of each covered AC unit (Subscription.nextServiceFor
 * in the app): the last qualifying service + the plan interval. A unit
 * with no service yet is due from the plan start (book the first free
 * service). Returns [{ id, name, due, first }].
 */
function unitDueDates(sub, intervalMonths) {
  const seen = new Set();
  const out = [];
  for (const u of Array.isArray(sub.coveredUnits) ? sub.coveredUnits : []) {
    const id = String((u && u.id) || '');
    if (!id || seen.has(id)) continue;
    seen.add(id);
    const service = sub.unitService && sub.unitService[id];
    const last = service ? toDate(service.lastServiceAt) : null;
    const due = last ? addMonths(last, intervalMonths) : toDate(sub.startedAt) || toDate(sub.periodStart);
    if (due) out.push({ id, name: String(u.name || ''), due, first: !last });
  }
  return out;
}

/** The old single reminder key in users.lastMaintenanceReminder ('2026-1-5'). */
function oldMaintenanceKey(d) {
  const t = local(d);
  return `${t.getUTCFullYear()}-${t.getUTCMonth() + 1}-${t.getUTCDate()}`;
}

/**
 * The units to remind now (MaintenanceService in the app): due within
 * [remindDays] days or overdue, and not reminded yet for that due date.
 *   reminded  users/{uid}.maintenanceReminders = {acId: 'yyyy-mm-dd'}
 *   oldKey    users/{uid}.lastMaintenanceReminder. Before reminders were
 *             kept per unit, only the unit due first was reminded. If
 *             that was already done, the unit is only written into the
 *             map (alreadySent: true), not reminded again.
 * Returns [{ id, name, due, first, key, alreadySent }].
 */
function unitsToRemind(dues, reminded, oldKey, now, remindDays) {
  let earliest = null;
  for (const d of dues) if (!earliest || d.due < earliest.due) earliest = d;
  const out = [];
  for (const d of dues) {
    if (daysUntil(d.due, now) > remindDays) continue;
    const key = yearKeyOf(d.due);
    if (reminded[d.id] === key) continue;
    const alreadySent = reminded[d.id] === undefined && d === earliest && !!oldKey && oldKey === oldMaintenanceKey(d.due);
    out.push({ ...d, key, alreadySent });
  }
  return out;
}

module.exports = {
  PLAN_IDS,
  local,
  addMonths,
  addDays,
  yearKeyOf,
  formatDateEn,
  daysUntil,
  parseDateLabel,
  toDate,
  formatRM,
  formatRMShort,
  planIdFromName,
  isSameActive,
  coveredIdsOf,
  sameUnitIds,
  effectiveYearKey,
  nextPeriod,
  unitDueDates,
  oldMaintenanceKey,
  unitsToRemind,
};
