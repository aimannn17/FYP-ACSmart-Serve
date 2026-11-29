import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../design/app_colors.dart';
import '../i18n/translator.dart';
import '../utils/formatters.dart';
import 'service_visit.dart';

// =====================================================
// REQUEST STATUS
// The ONE list of statuses all three apps use.
//   Pending     -> waiting for the admin to assign a technician
//   Assigned    -> a technician has the job
//   In Progress -> technician started the work
//   On Hold     -> the technician could not finish (e.g. a spare part
//                  is missing) and will come back to the SAME request
//   Completed   -> report + final quotation submitted
//   Cancelled   -> customer (or admin) cancelled it
// "Approved" was used by an older version and is read as Assigned.
// Payment after completion is a separate field (paymentStatus), so a
// Completed job can be Pending Payment, Paid or need no payment.
// =====================================================

class RequestStatus {
  RequestStatus._();

  static const String pending = 'Pending';
  static const String assigned = 'Assigned';
  static const String inProgress = 'In Progress';
  static const String onHold = 'On Hold';
  static const String completed = 'Completed';
  static const String cancelled = 'Cancelled';

  static const List<String> all = [pending, assigned, inProgress, onHold, completed, cancelled];
  static const List<String> active = [pending, assigned, inProgress, onHold];

  static String normalize(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    if (s == 'approved' || s == 'assigned') return assigned;
    if (s == 'in progress' || s == 'inprogress' || s == 'in_progress') return inProgress;
    if (s == 'on hold' || s == 'onhold' || s == 'on_hold' || s == 'incomplete') return onHold;
    if (s == 'completed' || s == 'done') return completed;
    if (s == 'cancelled' || s == 'canceled') return cancelled;
    return pending;
  }

  static Color color(String status) {
    switch (status) {
      case completed:
        return AppColors.statusCompleted;
      case inProgress:
        return AppColors.statusInProgress;
      case onHold:
        return AppColors.statusOnHold;
      case assigned:
        return AppColors.statusAssigned;
      case cancelled:
        return AppColors.statusCancelled;
      default:
        return AppColors.statusPending;
    }
  }

  static IconData icon(String status) {
    switch (status) {
      case completed:
        return LucideIcons.circleCheckBig;
      case inProgress:
        return LucideIcons.wrench;
      case onHold:
        return LucideIcons.circlePause;
      case assigned:
        return LucideIcons.hardHat;
      case cancelled:
        return LucideIcons.circleX;
      default:
        return LucideIcons.hourglass;
    }
  }
}

// =====================================================
// PAYMENT STATUS of a completed job (serviceRequests.paymentStatus)
// Set together with the final quotation, then ONLY by the payment
// server or the admin (security rules).
// =====================================================

class RequestPayment {
  RequestPayment._();
  static const String pending = 'Pending Payment';
  static const String processing = 'Processing';
  static const String paid = 'Paid';
  static const String failed = 'Failed';
  static const String none = 'No Payment Needed';

  /// The admin returned the money (payment server only).
  static const String refunded = 'Refunded';

  static Color color(String s) {
    switch (s) {
      case refunded:
        return AppColors.statusRefunded;
      case paid:
      case none:
        return AppColors.statusCompleted;
      case failed:
        return AppColors.statusRejected;
      case processing:
        return AppColors.statusInProgress;
      default:
        return AppColors.statusPending;
    }
  }

  static IconData icon(String s) {
    switch (s) {
      case refunded:
        return LucideIcons.undo2;
      case paid:
      case none:
        return LucideIcons.badgeCheck;
      case failed:
        return LucideIcons.circleAlert;
      case processing:
        return LucideIcons.hourglass;
      default:
        return LucideIcons.banknote;
    }
  }
}

/// Common reasons shown when a technician rejects a job.
const List<String> rejectReasons = [
  'Not available at that time',
  'Location too far',
  'Outside my skills',
  'Already fully booked',
  'Personal / emergency',
  'Other',
];

/// Common reasons shown when a technician reports a delay.
const List<String> delayReasons = [
  'Heavy traffic',
  'Previous job took longer',
  'Waiting for spare parts',
  'Vehicle problem',
  'Bad weather',
  'Other',
];

/// Common reasons shown when a customer cancels.
const List<String> cancelReasons = [
  'Problem fixed itself',
  'Found another service',
  'Booked by mistake',
  'Need a different date',
  'Other',
];

// =====================================================
// TIMELINE ENTRY
// Every important change is also added to the request's
// "timeline" list, so nothing is lost when the status changes
// (e.g. you can still see who rejected a job and why).
// =====================================================

class TimelineEntry {
  TimelineEntry({required this.action, required this.byName, required this.byRole, this.at, this.note = ''});

  final String action;
  final String byName;
  final String byRole;
  final DateTime? at;
  final String note;

  factory TimelineEntry.fromMap(Map<String, dynamic> m) => TimelineEntry(
        action: asText(m['action'], 'Updated'),
        byName: asText(m['byName']),
        byRole: asText(m['byRole']),
        at: asDateTime(m['at']),
        note: asText(m['note']),
      );
}

// =====================================================
// SERVICE REQUEST
// A safe, typed view of one serviceRequests document.
// Missing fields never crash: they just get a default.
// =====================================================

class ServiceRequest {
  ServiceRequest._(this.id, this.ref, Map<String, dynamic> d)
      : requestNo = d['requestNo'] is num ? (d['requestNo'] as num).toInt() : null,
        _requestCode = asText(d['requestCode']),
        customerId = asText(d['customerId']),
        customerName = asText(d['customerName'], 'Customer'),
        phone = asText(d['phone']),
        issue = asText(d['issue'], 'Service'),
        location = asText(d['location']),
        description = asText(d['description']),
        imageBase64 = asText(d['imageBase64']),
        imageUrl = asText(d['imageUrl']),
        status = RequestStatus.normalize(d['status']),
        technicianId = asText(d['technicianId']).isEmpty ? null : asText(d['technicianId']),
        technicianName = asText(d['technicianName']).isEmpty ? null : asText(d['technicianName']),
        technicianResponse = asText(d['technicianResponse']),
        workStage = asText(d['workStage']),
        createdAt = asDateTime(d['createdAt']),
        updatedAt = asDateTime(d['updatedAt']),
        preferredAt = asDateTime(d['preferredAt']),
        preferredNote = asText(d['preferredNote']),
        dateLabel = asText(d['date']),
        timeLabel = asText(d['time']),
        _confirmedAt = asDateTime(d['confirmedAt']),
        confirmedByRole = asText(d['confirmedByRole']),
        delayReason = asText(d['delayReason']),
        delayedUntil = asDateTime(d['delayedUntil']),
        delayCount = d['delayCount'] is num ? (d['delayCount'] as num).toInt() : 0,
        cancelReason = asText(d['cancelReason']),
        cancelledAt = asDateTime(d['cancelledAt']),
        cancelledByRole = asText(d['cancelledByRole']),
        lastRejectionReason = asText((d['lastRejection'] as Map?)?['reason']),
        lastRejectionBy = asText((d['lastRejection'] as Map?)?['technicianName']),
        rejectedTechnicianIds = ((d['rejectedTechnicianIds'] as List?) ?? const []).map((e) => e.toString()).toList(),
        startedAt = asDateTime(d['startedAt']),
        completedAt = asDateTime(d['completedAt']),
        paidAt = asDateTime(d['paidAt']),
        airConditionerId = asText(d['airConditionerId']),
        airConditionerName = asText(d['airConditionerName']),
        holdReason = asText(d['holdReason']),
        holdDetails = asText(d['holdDetails']),
        workProgress = asText(d['workProgress']),
        missingParts = ((d['missingParts'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => MissingPart.fromMap(Map<String, dynamic>.from(m)))
            .where((p) => p.name.isNotEmpty)
            .toList(),
        expectedReturnAt = asDateTime(d['expectedReturnAt']),
        returnVisitAt = asDateTime(d['returnVisitAt']),
        heldAt = asDateTime(d['heldAt']),
        visitCount = d['visitCount'] is num ? (d['visitCount'] as num).toInt() : 1,
        lastVisitId = asText(d['lastVisitId']),
        paymentStatus = asText(d['paymentStatus']),
        quotationTotalSen = d['quotationTotalSen'] is num ? (d['quotationTotalSen'] as num).toInt() : null,
        subscriberPlanId = asText((d['subscriberPlan'] as Map?)?['planId']),
        subscriberPlanName = asText((d['subscriberPlan'] as Map?)?['planName']),
        preferredTechnicianId = asText(d['preferredTechnicianId']),
        preferredTechnicianName = asText(d['preferredTechnicianName']),
        reServiceOf = asText(d['reServiceOf']),
        reServiceOfCode = asText(d['reServiceOfCode']),
        timeline = ((d['timeline'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => TimelineEntry.fromMap(Map<String, dynamic>.from(m)))
            .toList(),
        raw = d;

  factory ServiceRequest.fromDoc(DocumentSnapshot doc) =>
      ServiceRequest._(doc.id, doc.reference, (doc.data() as Map<String, dynamic>?) ?? const {});

  /// Firestore document id. Used internally (links, rules, lookups).
  final String id;
  final DocumentReference ref;
  final Map<String, dynamic> raw;

  final int? requestNo;
  final String _requestCode;

  final String customerId;
  final String customerName;
  final String phone;
  final String issue;
  final String location;
  final String description;
  final String imageBase64;
  final String imageUrl;
  final String status;
  final String? technicianId;
  final String? technicianName;

  /// '' (not answered yet / not assigned), 'Accepted'.
  final String technicianResponse;

  /// Technician-only detail inside "Assigned", e.g. 'On The Way'.
  final String workStage;

  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// What the CUSTOMER asked for when booking.
  final DateTime? preferredAt;
  final String preferredNote;

  /// Old text fields ("14 Oct 2026", "10:00 AM"). Still written for
  /// older screens; they hold the confirmed appointment once there is one.
  final String dateLabel;
  final String timeLabel;

  final DateTime? _confirmedAt;
  final String confirmedByRole;

  final String delayReason;
  final DateTime? delayedUntil;
  final int delayCount;

  final String cancelReason;
  final DateTime? cancelledAt;
  final String cancelledByRole;

  final String lastRejectionReason;
  final String lastRejectionBy;
  final List<String> rejectedTechnicianIds;

  final DateTime? startedAt;
  final DateTime? completedAt;

  /// When the payment server (or the admin) marked the job Paid.
  final DateTime? paidAt;

  final String airConditionerId;
  final String airConditionerName;

  // ---- unfinished visits / return visits ----
  final String holdReason;
  final String holdDetails;
  final String workProgress;
  final List<MissingPart> missingParts;

  /// The return date the technician proposed.
  final DateTime? expectedReturnAt;

  /// The return visit the admin confirmed ("Rescheduled").
  final DateTime? returnVisitAt;
  final DateTime? heldAt;

  /// 1 for the first visit, 2 after the first return visit, ...
  final int visitCount;
  final String lastVisitId;

  // ---- payment of the final quotation ----
  /// '' (no quotation yet) or one of RequestPayment.
  final String paymentStatus;
  final int? quotationTotalSen;

  // ---- AC Care plan ----
  /// The customer's plan when they booked (checked by the rules).
  final String subscriberPlanId;
  final String subscriberPlanName;

  /// "Same technician when available": who serviced this AC last time.
  final String preferredTechnicianId;
  final String preferredTechnicianName;

  /// Workmanship re-service of this earlier request.
  final String reServiceOf;
  final String reServiceOfCode;

  final List<TimelineEntry> timeline;

  // ---------------- friendly ID ----------------

  bool get hasFriendlyCode => requestNo != null || _requestCode.isNotEmpty;

  /// What people see: "SR-1042". Old requests made before request
  /// numbers existed show "#" + the first 6 letters of the document id
  /// until the admin runs "Give old requests a number" in Settings.
  String get code {
    if (_requestCode.isNotEmpty) return _requestCode;
    if (requestNo != null) return 'SR-$requestNo';
    return '#${id.length > 6 ? id.substring(0, 6) : id}'.toUpperCase();
  }

  // ---------------- schedule ----------------

  /// The confirmed appointment. Older requests only had the text
  /// fields, so if a time was filled in we read those as confirmed.
  DateTime? get confirmedAt {
    if (_confirmedAt != null) return _confirmedAt;
    if (timeLabel.isEmpty) return null;
    final day = parseDateLabel(dateLabel);
    return day == null ? null : withTimeLabel(day, timeLabel);
  }

  bool get isConfirmed => confirmedAt != null;

  /// The best time we know about for sorting and "today" checks.
  DateTime? get appointmentOrPreferred => confirmedAt ?? preferredAt ?? parseDateLabel(dateLabel);

  // preferredLabel / confirmedLabel are for SHOWING only (never saved or
  // compared), so they follow the chosen language.
  String get preferredLabel {
    if (preferredAt != null) return formatDateTime(preferredAt!);
    if (dateLabel.isEmpty) return tr('Not given');
    final day = parseDateLabel(dateLabel);
    return tr('{date} (no time given)', {'date': day == null ? dateLabel : formatDate(day)});
  }

  String get confirmedLabel => confirmedAt == null ? tr('Waiting for confirmation') : formatDateTime(confirmedAt!);

  bool get isDelayed => delayedUntil != null && status == RequestStatus.assigned;

  bool get isOnHold => status == RequestStatus.onHold;

  bool get isReService => reServiceOf.isNotEmpty;

  /// On Hold with a confirmed return visit = "Rescheduled".
  bool get isRescheduled => isOnHold && returnVisitAt != null;

  bool get waitingForParts => isOnHold && (partsReasons.contains(holdReason) || missingParts.isNotEmpty);

  bool get hasQuotation => paymentStatus.isNotEmpty;

  bool get needsPayment =>
      status == RequestStatus.completed &&
      (paymentStatus == RequestPayment.pending || paymentStatus == RequestPayment.failed || paymentStatus == RequestPayment.processing);

  // ---------------- what each role may do ----------------

  bool get isActive => RequestStatus.active.contains(status);

  /// Customers can cancel until the technician actually starts work.
  bool get customerCanCancel => status == RequestStatus.pending || status == RequestStatus.assigned;

  bool get waitingForTechnicianAnswer =>
      status == RequestStatus.assigned && technicianId != null && technicianResponse != 'Accepted';

  bool get isAccepted => technicianResponse == 'Accepted';

  /// English value (a status or work stage). StatusBadge translates it
  /// when showing it.
  String get displayStatus {
    if (status == RequestStatus.assigned && workStage.isNotEmpty) return workStage;
    if (isRescheduled) return 'Rescheduled';
    return status;
  }
}

/// Sorts newest first using createdAt (missing dates go last).
List<ServiceRequest> sortNewestFirst(List<ServiceRequest> list) {
  list.sort((a, b) {
    final x = a.createdAt, y = b.createdAt;
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return y.compareTo(x);
  });
  return list;
}
