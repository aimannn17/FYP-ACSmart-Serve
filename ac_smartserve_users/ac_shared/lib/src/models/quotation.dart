import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';
import 'care_plan.dart';
import 'subscription.dart';

// =====================================================
// FINAL QUOTATION  (document: quotations/{serviceRequest id})
//
// The technician writes it together with the service report when the
// job is COMPLETED (never for an unfinished visit). The document id is
// the request id, so a job can only ever have ONE final quotation.
//
// Charges: general service (units x price), repair labour, spare parts
// (up to 8 lines), gas top-up, one other charge, transport fee.
//
// The amounts are calculated by QuoteCalculator below. The Firestore
// security rules repeat the SAME calculation on Google's server (from
// the plan settings and the customer's subscription), so a changed app
// cannot give itself a bigger discount or a wrong total. The payment
// Cloud Function then bills exactly this saved total.
//
// All money is in sen (RM1.00 = 100).
// =====================================================

/// Limits for the technician's form (the security rules check the same).
class QuoteLimits {
  QuoteLimits._();
  static const int maxParts = 8;
  static const int maxQty = 99;
  static const int maxGeneralQty = 10;

  /// RM10,000 for one price or one charge.
  static const int maxAmountSen = 1000000;
  static const int maxText = 100;
}

/// One spare part on the quotation.
class QuotePart {
  const QuotePart({required this.description, required this.qty, required this.unitSen});

  final String description;
  final int qty;
  final int unitSen;

  int get amountSen => qty * unitSen;

  factory QuotePart.fromMap(Map<String, dynamic> m) =>
      QuotePart(description: asText(m['description']), qty: asInt(m['qty'], 1), unitSen: asSen(m['unitSen']));

  Map<String, dynamic> toMap() => {'description': description, 'qty': qty, 'unitSen': unitSen, 'amountSen': amountSen};

  /// null = fine. English texts (screens translate them).
  String? problem() {
    if (description.trim().isEmpty) return 'Name each spare part.';
    if (description.length > QuoteLimits.maxText) return 'Keep each name under 100 letters.';
    if (qty < 1 || qty > QuoteLimits.maxQty) return 'Quantity must be 1 to 99.';
    if (unitSen < 0 || unitSen > QuoteLimits.maxAmountSen) return 'Price must be RM0 to RM10,000.';
    return null;
  }
}

/// What the technician enters when the job is completed.
class QuoteInput {
  const QuoteInput({
    this.generalQty = 0,
    this.generalUnitSen = 0,
    this.labourSen = 0,
    this.labourNote = '',
    this.parts = const [],
    this.gasSen = 0,
    this.gasNote = '',
    this.otherSen = 0,
    this.otherNote = '',
    this.transportApplies = false,
  });

  /// General service: how many AC units were serviced x the price of one.
  final int generalQty;
  final int generalUnitSen;

  final int labourSen;
  final String labourNote;
  final List<QuotePart> parts;

  /// Gas (refrigerant) top-up.
  final int gasSen;
  final String gasNote;

  /// Any other charge ("additional charges").
  final int otherSen;
  final String otherNote;

  final bool transportApplies;

  /// English problems (empty = fine).
  List<String> problems() {
    final out = <String>[];
    if (generalQty < 0 || generalQty > QuoteLimits.maxGeneralQty) out.add('General service units must be 0 to 10.');
    for (final v in [generalUnitSen, labourSen, gasSen, otherSen]) {
      if (v < 0 || v > QuoteLimits.maxAmountSen) out.add('Each amount must be RM0 to RM10,000.');
    }
    for (final t in [labourNote, gasNote, otherNote]) {
      if (t.length > QuoteLimits.maxText) out.add('Keep each description under 100 letters.');
    }
    if (otherSen > 0 && otherNote.trim().isEmpty) out.add('Describe the other charge.');
    if (parts.length > QuoteLimits.maxParts) out.add('Add at most 8 spare parts.');
    for (final p in parts) {
      final x = p.problem();
      if (x != null) out.add(x);
    }
    return out.toSet().toList();
  }
}

/// Everything the calculator needs to know about the job.
class QuoteContext {
  const QuoteContext({
    required this.settings,
    required this.subscription,
    required this.now,
    required this.acId,
    required this.serviceState,
    required this.reService,
  });

  final CareSettings settings;

  /// The customer's subscription (null = none).
  final Subscription? subscription;
  final DateTime now;

  /// The AC unit this job is for ('' = not linked to a unit).
  final String acId;

  /// State of the service address (for free transport).
  final String serviceState;

  /// The job is a workmanship re-service of an earlier job (checked
  /// when it was booked).
  final bool reService;
}

/// One line for showing a quotation.
class QuoteLine {
  const QuoteLine(this.label, this.detail, this.amountSen);

  /// English label (screens translate it).
  final String label;

  /// Free text the technician typed, or "2 × RM45.00".
  final String detail;
  final int amountSen;
}

class Quote {
  const Quote({
    required this.input,
    required this.generalSen,
    required this.partsSen,
    required this.transportSen,
    required this.planId,
    required this.planName,
    required this.discountPercent,
    required this.eligibleSen,
    required this.discountSen,
    required this.freeService,
    required this.coveredGeneralSen,
    required this.yearKey,
    required this.reService,
    required this.coveredWorkmanshipSen,
    required this.transportWaivedSen,
    required this.acId,
    required this.reServiceDays,
    required this.notes,
  });

  final QuoteInput input;

  final int generalSen;
  final int partsSen;
  final int transportSen;
  int get labourSen => input.labourSen;
  int get gasSen => input.gasSen;
  int get otherSen => input.otherSen;
  bool get transportApplies => input.transportApplies;

  /// '' when the customer has no active plan.
  final String planId;
  final String planName;
  final int discountPercent;

  /// Repair labour + spare parts that get the plan discount.
  final int eligibleSen;
  final int discountSen;

  /// One free general service (allowance) is used for [acId].
  final bool freeService;
  final int coveredGeneralSen;

  /// The subscription year the free service is counted in.
  final String yearKey;

  /// Workmanship re-service: labour and service charges are covered.
  final bool reService;
  final int coveredWorkmanshipSen;

  final int transportWaivedSen;
  final String acId;

  /// Workmanship re-service period this job gets (the plan's days, 0
  /// without an active plan). Counted from the completion time.
  final int reServiceDays;

  /// Why benefits were (not) applied, in English (shown translated).
  final List<String> notes;

  int get subtotalSen => generalSen + labourSen + partsSen + gasSen + otherSen + transportSen;

  int get benefitsSen => coveredGeneralSen + coveredWorkmanshipSen + discountSen + transportWaivedSen;

  int get totalSen => subtotalSen - benefitsSen;

  /// The charges, for showing (lines with RM0 are left out).
  List<QuoteLine> get lines => [
        if (generalSen > 0)
          QuoteLine('General service', '${input.generalQty} × ${formatRM(input.generalUnitSen)}', generalSen),
        if (labourSen > 0) QuoteLine('Repair labour', input.labourNote, labourSen),
        for (final p in input.parts)
          QuoteLine('Spare part', p.qty > 1 ? '${p.description} (${p.qty} × ${formatRM(p.unitSen)})' : p.description, p.amountSen),
        if (gasSen > 0) QuoteLine('Gas (refrigerant) top-up', input.gasNote, gasSen),
        if (otherSen > 0) QuoteLine('Other charge', input.otherNote, otherSen),
        if (transportSen > 0) QuoteLine('Transport fee', '', transportSen),
      ];

  /// Benefit lines (negative amounts), for showing.
  List<QuoteLine> get benefitLines => [
        if (coveredGeneralSen > 0) QuoteLine('Free general service (plan)', '', -coveredGeneralSen),
        if (coveredWorkmanshipSen > 0) QuoteLine('Workmanship re-service (no labour charge)', '', -coveredWorkmanshipSen),
        if (discountSen > 0) QuoteLine('Plan discount ({p}%)', '', -discountSen),
        if (transportWaivedSen > 0) QuoteLine('Free transport (plan)', '', -transportWaivedSen),
      ];

  Map<String, dynamic> amountsMap() => {
        'generalQty': input.generalQty,
        'generalUnitSen': input.generalUnitSen,
        'generalSen': generalSen,
        'labourSen': labourSen,
        'labourNote': input.labourNote.trim(),
        'parts': [for (final p in input.parts) p.toMap()],
        'partsSen': partsSen,
        'gasSen': gasSen,
        'gasNote': input.gasNote.trim(),
        'otherSen': otherSen,
        'otherNote': input.otherNote.trim(),
        'transportApplies': transportApplies,
        'transportSen': transportSen,
        'planId': planId,
        'planName': planName,
        'discountPercent': discountPercent,
        'discountSen': discountSen,
        'freeService': freeService,
        'coveredGeneralSen': coveredGeneralSen,
        'yearKey': yearKey,
        'reService': reService,
        'coveredWorkmanshipSen': coveredWorkmanshipSen,
        'transportWaivedSen': transportWaivedSen,
        'totalSen': totalSen,
        'acId': acId,
        'reServiceDays': reServiceDays,
      };
}

class QuoteCalculator {
  QuoteCalculator._();

  /// The one calculation used by the technician's form, the customer's
  /// quotation, the admin app and (copied in rules + Cloud Function)
  /// the server.
  static Quote compute({required QuoteInput input, required QuoteContext context}) {
    final c = context;
    final s = c.settings;
    final general = input.generalQty * input.generalUnitSen;
    final parts = input.parts.fold(0, (a, p) => a + p.amountSen);
    final labour = input.labourSen;
    final transport = input.transportApplies ? s.transportFeeSen : 0;
    final notes = <String>[];

    final sub = c.subscription;
    final active = sub != null && sub.benefitsActiveAt(c.now);
    final plan = active ? s.plan(sub.planId) : null;
    if (sub != null && !active) {
      notes.add(sub.isActiveAt(c.now)
          ? 'The plan is waiting for the admin to update it, so no plan benefits were applied.'
          : 'The customer\'s plan is not active, so no plan benefits were applied.');
    }

    final pct = plan?.discountPercent ?? 0;
    final eligible = (c.reService ? 0 : labour) + parts;
    final discount = eligible * pct ~/ 100;

    // Free general service from the yearly allowance.
    var free = false;
    if (plan != null && general > 0 && !c.reService) {
      if (!sub!.covers(c.acId)) {
        notes.add(c.acId.isEmpty
            ? 'This job is not linked to an AC unit, so no free service could be used.'
            : 'This AC unit is not covered by the plan, so the general service is charged.');
      } else if (sub.remainingFor(c.acId, plan, now: c.now) <= 0) {
        notes.add('No free general services are left for this AC unit this year.');
      } else {
        free = true;
      }
    }
    final coveredGeneral = free ? (general < s.generalServiceFeeSen ? general : s.generalServiceFeeSen) : 0;
    if (free) notes.add('One free general service from the plan was used for this AC unit.');

    final coveredWork = c.reService ? labour + general - coveredGeneral : 0;
    if (c.reService) notes.add('Workmanship re-service: labour and service charges are covered.');

    final inArea = s.inServiceArea(c.serviceState);
    final waived = (plan != null && plan.freeTransport && inArea) ? transport : 0;
    if (plan != null && plan.freeTransport && transport > 0 && !inArea) {
      notes.add('The address is outside the free transport area, so the transport fee is charged.');
    }

    return Quote(
      input: input,
      generalSen: general,
      partsSen: parts,
      transportSen: transport,
      planId: plan?.id ?? '',
      planName: plan?.name ?? '',
      discountPercent: pct,
      eligibleSen: eligible,
      discountSen: discount,
      freeService: free,
      coveredGeneralSen: coveredGeneral,
      // The year in force at c.now (it can change mid-month at the
      // anniversary, see Subscription.effectiveYearKey).
      yearKey: free ? sub!.effectiveYearKey(c.now) : '',
      reService: c.reService,
      coveredWorkmanshipSen: coveredWork,
      transportWaivedSen: waived,
      acId: c.acId,
      reServiceDays: plan?.reServiceDays ?? 0,
      notes: notes,
    );
  }
}

class QuoteStatus {
  QuoteStatus._();
  static const String pendingPayment = 'Pending Payment';
  static const String processing = 'Processing';
  static const String paid = 'Paid';
  static const String failed = 'Failed';
  static const String noPayment = 'No Payment Needed';
  static const String refunded = 'Refunded';
}

/// A saved quotation (quotations/{requestId}).
class Quotation {
  Quotation._(this.id, Map<String, dynamic> d)
      : requestId = asText(d['requestId']),
        requestCode = asText(d['requestCode']),
        customerId = asText(d['customerId']),
        customerName = asText(d['customerName'], 'Customer'),
        technicianId = asText(d['technicianId']),
        technicianName = asText(d['technicianName'], 'Technician'),
        acName = asText(d['acName']),
        status = asText(d['status'], QuoteStatus.pendingPayment),
        paymentId = asText(d['paymentId']),
        paidAt = asDateTime(d['paidAt']),
        createdAt = asDateTime(d['createdAt']),
        note = asText(d['note']),
        isFinal = d['totalSen'] is num,
        legacyAmount = asText(d['amount']),
        quote = Quote(
          input: QuoteInput(
            generalQty: asInt(d['generalQty']),
            generalUnitSen: asSen(d['generalUnitSen']),
            labourSen: asSen(d['labourSen']),
            labourNote: asText(d['labourNote']),
            parts: ((d['parts'] as List?) ?? const [])
                .whereType<Map>()
                .map((m) => QuotePart.fromMap(Map<String, dynamic>.from(m)))
                .toList(),
            gasSen: asSen(d['gasSen']),
            gasNote: asText(d['gasNote']),
            otherSen: asSen(d['otherSen']),
            otherNote: asText(d['otherNote']),
            transportApplies: d['transportApplies'] == true,
          ),
          generalSen: asSen(d['generalSen']),
          partsSen: asSen(d['partsSen']),
          transportSen: asSen(d['transportSen']),
          planId: asText(d['planId']),
          planName: asText(d['planName']),
          discountPercent: asInt(d['discountPercent']),
          eligibleSen: (d['reService'] == true ? 0 : asSen(d['labourSen'])) + asSen(d['partsSen']),
          discountSen: asSen(d['discountSen']),
          freeService: d['freeService'] == true,
          coveredGeneralSen: asSen(d['coveredGeneralSen']),
          yearKey: asText(d['yearKey']),
          reService: d['reService'] == true,
          coveredWorkmanshipSen: asSen(d['coveredWorkmanshipSen']),
          transportWaivedSen: asSen(d['transportWaivedSen']),
          acId: asText(d['acId']),
          reServiceDays: asInt(d['reServiceDays']),
          notes: ((d['notes'] as List?) ?? const []).map((e) => e.toString()).toList(),
        ),
        savedTotalSen = asSen(d['totalSen']);

  factory Quotation.fromDoc(DocumentSnapshot doc) => Quotation._(doc.id, (doc.data() as Map<String, dynamic>?) ?? const {});

  final String id;
  final String requestId;
  final String requestCode;
  final String customerId;
  final String customerName;
  final String technicianId;
  final String technicianName;
  final String acName;
  final String status;
  final String paymentId;
  final DateTime? paidAt;
  final DateTime? createdAt;
  final String note;
  final Quote quote;
  final int savedTotalSen;

  /// false = an old sample quotation from before this update.
  final bool isFinal;
  final String legacyAmount;

  int get totalSen => savedTotalSen;

  /// Until when the customer can ask for a free workmanship re-service
  /// (null = no re-service period).
  DateTime? get reServiceUntil =>
      (createdAt == null || quote.reServiceDays <= 0) ? null : createdAt!.add(Duration(days: quote.reServiceDays));

  bool canReServiceAt(DateTime now) => reServiceUntil != null && reServiceUntil!.isAfter(now);
  bool get isPaid => status == QuoteStatus.paid;
  bool get needsPayment => totalSen > 0 && (status == QuoteStatus.pendingPayment || status == QuoteStatus.failed);
}
