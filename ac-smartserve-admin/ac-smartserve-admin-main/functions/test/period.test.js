// Run with:  node --test   (inside the functions folder)
// Checks that the server uses the same plan period rules as the app
// (CareService.nextPeriod, addMonths, yearKeyOf in ac_shared), and the
// per-unit maintenance reminders (MaintenanceService).
const test = require('node:test');
const assert = require('node:assert');
const p = require('../period');

// A Malaysia-time moment (UTC+8).
const myt = (y, m, d, h = 10, mi = 0) => new Date(Date.UTC(y, m - 1, d, h - 8, mi));
const PLAN = { name: 'Standard Care', priceSen: 2500 };
const UNITS = [{ id: 'ac1', name: 'Living room' }, { id: 'ac2', name: 'Bedroom' }];

test('addMonths keeps the day, or uses the last day of a short month', () => {
  assert.deepStrictEqual(p.addMonths(myt(2026, 1, 31), 1), myt(2026, 2, 28));
  assert.deepStrictEqual(p.addMonths(myt(2028, 1, 31), 1), myt(2028, 2, 29));
  assert.deepStrictEqual(p.addMonths(myt(2026, 10, 16), 12), myt(2027, 10, 16));
  assert.deepStrictEqual(p.addMonths(myt(2026, 11, 30), 3), myt(2027, 2, 28));
});

test('dates use Malaysia time, not the server clock', () => {
  // 11:30 pm on 16 Oct in Malaysia is still 16 Oct, although it is 3:30 pm UTC.
  assert.strictEqual(p.yearKeyOf(myt(2026, 10, 16, 23, 30)), '2026-10-16');
  assert.strictEqual(p.yearKeyOf(myt(2026, 10, 17, 0, 30)), '2026-10-17');
  assert.strictEqual(p.formatDateEn(myt(2026, 10, 16)), '16 Oct 2026');
  assert.strictEqual(p.daysUntil(myt(2026, 10, 23, 1), myt(2026, 10, 16, 23)), 7);
  assert.deepStrictEqual(p.parseDateLabel('16 Oct 2026'), myt(2026, 10, 16, 0));
});

test('money text matches the app', () => {
  assert.strictEqual(p.formatRM(2500), 'RM25.00');
  assert.strictEqual(p.formatRM(125050), 'RM1,250.50');
  assert.strictEqual(p.formatRMShort(4000), 'RM40');
  assert.strictEqual(p.formatRMShort(2550), 'RM25.50');
});

test('a new subscription starts now, priced per covered unit', () => {
  const now = myt(2026, 10, 16);
  const n = p.nextPeriod(null, PLAN, 'standard', UNITS, now, 30);
  assert.deepStrictEqual(n.periodStart, now);
  assert.deepStrictEqual(n.expiresAt, myt(2026, 11, 15));
  assert.strictEqual(n.monthlySen, 5000);
  assert.strictEqual(n.price, 'RM25');
  assert.strictEqual(n.yearKey, '2026-10-16');
  assert.deepStrictEqual(n.coveredUnitIds, ['ac1', 'ac2']);
  assert.strictEqual(n.status, 'Active');
  assert.strictEqual(n.autoRenew, true);
});

test('renewing the same active plan adds a month after the current one (no days lost)', () => {
  const existing = {
    planId: 'standard', status: 'Active', yearKey: '2026-10-16', autoRenew: false,
    startedAt: myt(2026, 10, 16), yearStart: myt(2026, 10, 16), expiresAt: myt(2026, 11, 15),
  };
  const n = p.nextPeriod(existing, PLAN, 'standard', UNITS, myt(2026, 11, 12), 30);
  assert.deepStrictEqual(n.periodStart, myt(2026, 11, 15));
  assert.deepStrictEqual(n.expiresAt, myt(2026, 12, 15));
  assert.strictEqual(n.yearKey, '2026-10-16');
  assert.strictEqual(n.autoRenew, false);
  assert.deepStrictEqual(n.startedAt, myt(2026, 10, 16));
});

test('a different plan, or an expired one, starts now', () => {
  const existing = {
    planId: 'basic', status: 'Active', yearKey: '2026-10-16',
    startedAt: myt(2026, 10, 16), yearStart: myt(2026, 10, 16), expiresAt: myt(2026, 11, 15),
  };
  const upgrade = p.nextPeriod(existing, PLAN, 'standard', UNITS, myt(2026, 11, 1), 30);
  assert.deepStrictEqual(upgrade.periodStart, myt(2026, 11, 1));
  const expired = p.nextPeriod({ ...existing, planId: 'standard' }, PLAN, 'standard', UNITS, myt(2026, 12, 1), 30);
  assert.deepStrictEqual(expired.periodStart, myt(2026, 12, 1));
  const cancelled = p.nextPeriod({ ...existing, planId: 'standard', status: 'Cancelled' }, PLAN, 'standard', UNITS, myt(2026, 11, 1), 30);
  assert.deepStrictEqual(cancelled.periodStart, myt(2026, 11, 1));
});

test('the subscription year moves forward at each anniversary (free services reset)', () => {
  const existing = {
    planId: 'standard', status: 'Expired', yearKey: '2025-01-10',
    startedAt: myt(2025, 1, 10), yearStart: myt(2025, 1, 10), expiresAt: myt(2025, 6, 1),
  };
  const n = p.nextPeriod(existing, PLAN, 'standard', UNITS, myt(2026, 3, 1), 30);
  assert.strictEqual(n.yearKey, '2026-01-10');
  assert.strictEqual(n.nextYearKey, '2027-01-10');
  assert.deepStrictEqual(n.startedAt, myt(2025, 1, 10));
});

test('old subscriptions with text dates keep their first start date', () => {
  const old = { plan: 'Premium Care', status: 'Active', startDate: '3 Feb 2026', nextPaymentDate: '3 Mar 2026' };
  const n = p.nextPeriod(old, { name: 'Premium Care', priceSen: 4000 }, 'premium', UNITS.slice(0, 1), myt(2026, 10, 16), 30);
  // No real expiry timestamp -> not "same active plan" -> starts now.
  assert.deepStrictEqual(n.periodStart, myt(2026, 10, 16));
  assert.strictEqual(n.yearKey, '2026-02-03');
  assert.strictEqual(n.startDate, '3 Feb 2026');
  assert.strictEqual(p.planIdFromName('Premium Care'), 'premium');
});

test('a new subscription year ends 12 months after it starts', () => {
  const n = p.nextPeriod(null, PLAN, 'standard', UNITS, myt(2026, 10, 16), 30);
  assert.deepStrictEqual(n.yearEnd, myt(2027, 10, 16));
  assert.strictEqual(n.nextYearKey, '2027-10-16');
  // 29 Feb + 12 months = 28 Feb (same addMonths as yearStart).
  const leap = p.nextPeriod(null, PLAN, 'standard', UNITS, myt(2028, 2, 29), 30);
  assert.deepStrictEqual(leap.yearEnd, myt(2029, 2, 28));
  assert.strictEqual(leap.nextYearKey, '2029-02-28');
});

test('anniversary inside a paid month: the free-service year changes on the anniversary', () => {
  // First activated 20 Oct 2026; renewed early on 13 Oct 2027 while the
  // month runs until 15 Oct 2027. The new month (15 Oct - 14 Nov) holds
  // the anniversary (20 Oct 2027).
  const existing = {
    planId: 'standard', status: 'Active', yearKey: '2026-10-20',
    startedAt: myt(2026, 10, 20), yearStart: myt(2026, 10, 20), expiresAt: myt(2027, 10, 15),
  };
  const n = p.nextPeriod(existing, PLAN, 'standard', UNITS, myt(2027, 10, 13), 30);
  assert.deepStrictEqual(n.periodStart, myt(2027, 10, 15));
  assert.deepStrictEqual(n.expiresAt, myt(2027, 11, 14));
  assert.strictEqual(n.yearKey, '2026-10-20');
  assert.deepStrictEqual(n.yearEnd, myt(2027, 10, 20));
  assert.strictEqual(n.nextYearKey, '2027-10-20');
  // The year the free services are counted in, at different times.
  assert.strictEqual(p.effectiveYearKey(n, myt(2027, 10, 19)), '2026-10-20');
  assert.strictEqual(p.effectiveYearKey(n, myt(2027, 10, 20, 9, 59)), '2026-10-20');
  assert.strictEqual(p.effectiveYearKey(n, myt(2027, 10, 20)), '2027-10-20');
  assert.strictEqual(p.effectiveYearKey(n, myt(2027, 10, 25)), '2027-10-20');
  // Saved as Firestore Timestamps: the same answer.
  const saved = { ...n, yearEnd: { toDate: () => n.yearEnd } };
  assert.strictEqual(p.effectiveYearKey(saved, myt(2027, 10, 25)), '2027-10-20');
});

test('early renewal before the anniversary, current month ending after it: the year still changes on the anniversary', () => {
  // Paid until 25 Oct 2027; renewed on 13 Oct 2027. The anniversary
  // (20 Oct 2027) is between the payment and the start of the new month,
  // so the old year must stay in force until 20 Oct.
  const existing = {
    planId: 'standard', status: 'Active', yearKey: '2026-10-20', nextYearKey: '2027-10-20',
    startedAt: myt(2026, 10, 20), yearStart: myt(2026, 10, 20), yearEnd: myt(2027, 10, 20), expiresAt: myt(2027, 10, 25),
  };
  const n = p.nextPeriod(existing, PLAN, 'standard', UNITS, myt(2027, 10, 13), 30);
  assert.deepStrictEqual(n.periodStart, myt(2027, 10, 25));
  assert.strictEqual(n.yearKey, '2026-10-20');
  assert.deepStrictEqual(n.yearEnd, myt(2027, 10, 20));
  assert.strictEqual(n.nextYearKey, '2027-10-20');
  assert.strictEqual(p.effectiveYearKey(n, myt(2027, 10, 15)), '2026-10-20');
  assert.strictEqual(p.effectiveYearKey(n, myt(2027, 10, 21)), '2027-10-20');
});

test('early renewal after the anniversary keeps the year already in use', () => {
  // The paid month 1 Oct - 31 Oct 2027 holds the anniversary (20 Oct).
  // On 25 Oct free services already count under '2027-10-20'; renewing
  // then moves yearKey to that same key, so nothing is reset twice.
  const existing = {
    planId: 'standard', status: 'Active', yearKey: '2026-10-20', nextYearKey: '2027-10-20',
    startedAt: myt(2026, 10, 20), yearStart: myt(2026, 10, 20), yearEnd: myt(2027, 10, 20), expiresAt: myt(2027, 10, 31),
  };
  const now = myt(2027, 10, 25);
  assert.strictEqual(p.effectiveYearKey(existing, now), '2027-10-20');
  const n = p.nextPeriod(existing, PLAN, 'standard', UNITS, now, 30);
  assert.deepStrictEqual(n.periodStart, myt(2027, 10, 31));
  assert.strictEqual(n.yearKey, '2027-10-20');
  assert.deepStrictEqual(n.yearEnd, myt(2028, 10, 20));
  assert.strictEqual(n.nextYearKey, '2028-10-20');
  assert.strictEqual(p.effectiveYearKey(n, now), '2027-10-20');
});

test('renewal after expiry starts now in the current subscription year', () => {
  const existing = {
    planId: 'standard', status: 'Expired', yearKey: '2026-10-20', nextYearKey: '2027-10-20',
    startedAt: myt(2026, 10, 20), yearStart: myt(2026, 10, 20), yearEnd: myt(2027, 10, 20), expiresAt: myt(2027, 9, 1),
  };
  const now = myt(2027, 11, 5);
  const n = p.nextPeriod(existing, PLAN, 'standard', UNITS, now, 30);
  assert.deepStrictEqual(n.periodStart, now);
  assert.strictEqual(n.yearKey, '2027-10-20');
  assert.deepStrictEqual(n.yearEnd, myt(2028, 10, 20));
  assert.strictEqual(n.nextYearKey, '2028-10-20');
  assert.strictEqual(p.effectiveYearKey(n, now), '2027-10-20');
});

test('old subscriptions without yearEnd keep using yearKey', () => {
  const old = { yearKey: '2026-02-03' };
  assert.strictEqual(p.effectiveYearKey(old, myt(2030, 1, 1)), '2026-02-03');
  assert.strictEqual(p.effectiveYearKey({ yearKey: '2026-02-03', yearEnd: myt(2027, 2, 3), nextYearKey: '' }, myt(2030, 1, 1)), '2026-02-03');
  assert.strictEqual(p.effectiveYearKey(null, myt(2030, 1, 1)), '');
});

test('early renewal of the same active plan must keep the same covered units', () => {
  const active = {
    planId: 'standard', status: 'Active', yearKey: '2026-10-16', expiresAt: myt(2026, 11, 15),
    coveredUnits: [{ id: 'ac1', name: 'Living room' }, { id: 'ac2', name: 'Bedroom' }], coveredUnitIds: ['ac1', 'ac2'],
  };
  const now = myt(2026, 11, 1);
  assert.strictEqual(p.isSameActive(active, 'standard', now), true);
  assert.strictEqual(p.sameUnitIds(p.coveredIdsOf(active), ['ac2', 'ac1']), true);
  assert.strictEqual(p.sameUnitIds(p.coveredIdsOf(active), ['ac1']), false);
  assert.strictEqual(p.sameUnitIds(p.coveredIdsOf(active), ['ac1', 'ac2', 'ac3']), false);
  // Old documents with only coveredUnits.
  assert.deepStrictEqual(p.coveredIdsOf({ coveredUnits: [{ id: 'ac1' }] }), ['ac1']);
  // A different plan, or after expiry: any units may be chosen.
  assert.strictEqual(p.isSameActive(active, 'premium', now), false);
  assert.strictEqual(p.isSameActive(active, 'standard', myt(2026, 11, 16)), false);
  assert.strictEqual(p.isSameActive({ ...active, status: 'Cancelled' }, 'standard', now), false);
  assert.strictEqual(p.isSameActive(null, 'standard', now), false);
  assert.strictEqual(p.formatDateEn(active.expiresAt), '15 Nov 2026');
});

test('maintenance reminders are kept per AC unit', () => {
  // Premium (every 3 months), started 1 Jan. A was serviced on 5 Jan
  // (due 5 Apr); B was never serviced (due from the plan start).
  const sub = {
    startedAt: myt(2026, 1, 1),
    coveredUnits: [{ id: 'A', name: 'Living room' }, { id: 'B', name: 'Bedroom' }, { id: 'A', name: 'Living room' }],
    unitService: { A: { lastServiceAt: myt(2026, 1, 5) } },
  };
  const dues = p.unitDueDates(sub, 3);
  assert.deepStrictEqual(dues.map((d) => [d.id, p.yearKeyOf(d.due), d.first]), [['A', '2026-04-05', false], ['B', '2026-01-01', true]]);

  // 2 Jan: only B is due.
  let send = p.unitsToRemind(dues, {}, undefined, myt(2026, 1, 2), 7);
  assert.deepStrictEqual(send.map((u) => [u.id, u.key, u.alreadySent]), [['B', '2026-01-01', false]]);
  // B was reminded. On 30 Mar, A is due within 7 days and is reminded,
  // although B (never serviced) is still due earlier.
  const reminded = { B: '2026-01-01' };
  assert.deepStrictEqual(p.unitsToRemind(dues, reminded, undefined, myt(2026, 3, 1), 7), []);
  send = p.unitsToRemind(dues, reminded, undefined, myt(2026, 3, 30), 7);
  assert.deepStrictEqual(send.map((u) => [u.id, u.key]), [['A', '2026-04-05']]);
  // After A is serviced again, its new due date is reminded once more.
  const later = p.unitDueDates({ ...sub, unitService: { A: { lastServiceAt: myt(2026, 4, 6) } } }, 3);
  send = p.unitsToRemind(later, { A: '2026-04-05', B: '2026-01-01' }, undefined, myt(2026, 7, 1), 7);
  assert.deepStrictEqual(send.map((u) => [u.id, u.key]), [['A', '2026-07-06']]);
});

test('the old single maintenance reminder is not sent again per unit', () => {
  const sub = {
    startedAt: myt(2026, 1, 1),
    coveredUnits: [{ id: 'A', name: 'Living room' }, { id: 'B', name: 'Bedroom' }],
  };
  const dues = p.unitDueDates(sub, 3);
  assert.strictEqual(p.oldMaintenanceKey(myt(2026, 1, 1)), '2026-1-1');
  // The old reminder went out for A (the first unit due); B was never told.
  const send = p.unitsToRemind(dues, {}, '2026-1-1', myt(2026, 1, 3), 7);
  assert.deepStrictEqual(send.map((u) => [u.id, u.key, u.alreadySent]), [['A', '2026-01-01', true], ['B', '2026-01-01', false]]);
});
