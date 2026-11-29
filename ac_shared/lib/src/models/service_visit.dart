import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';
import 'care_plan.dart';

// =====================================================
// SERVICE VISITS  (serviceRequests/{id}/visits/{visitId})
//
// Every time the technician has to leave a job before it is finished
// ("Service incomplete"), one visit is saved and the job goes On Hold:
// reason, missing parts, progress, expected return date, notes for
// next time. The last visit, when the job is finished, is the service
// report + final quotation (no visit document).
// The same request id is used for all visits, so a repair that needs
// three visits is still ONE booking with one quotation at the end.
//
// Up to 2 supporting photos of an unfinished visit are saved in
// serviceRequests/{id}/visitPhotos/{visitId}_1 and _2 (same JPEG format
// as the Before / After Service photos).
// =====================================================

class VisitOutcome {
  VisitOutcome._();
  static const String incomplete = 'Incomplete';
  static const String completed = 'Completed';
}

/// The reasons a technician can pick for an unfinished visit.
const List<String> incompleteReasons = [
  'Spare parts unavailable',
  'Additional parts required',
  'Further diagnosis required',
  'Equipment or technical issue',
  'Customer unavailable',
  'Other',
];

/// Reasons that mean parts must be ordered (shown in the admin's
/// "Missing spare parts" list).
const List<String> partsReasons = ['Spare parts unavailable', 'Additional parts required'];

class MissingPart {
  const MissingPart({required this.name, required this.qty});
  final String name;

  /// 0 = quantity not known yet.
  final int qty;

  factory MissingPart.fromMap(Map<String, dynamic> m) => MissingPart(name: asText(m['name']), qty: asInt(m['qty']));

  Map<String, dynamic> toMap() => {'name': name, 'qty': qty};

  String get label => qty > 0 ? '$name × $qty' : name;
}

class VisitLimits {
  VisitLimits._();
  static const int maxParts = 10;
  static const int maxText = 1000;
}

class ServiceVisit {
  ServiceVisit._(this.id, Map<String, dynamic> d)
      : visitNo = asInt(d['visitNo'], 1),
        outcome = asText(d['outcome'], VisitOutcome.incomplete),
        reason = asText(d['reason']),
        details = asText(d['details']),
        progress = asText(d['progress']),
        nextVisitNotes = asText(d['nextVisitNotes']),
        workDone = asText(d['workDone']),
        missingParts = ((d['missingParts'] as List?) ?? const [])
            .whereType<Map>()
            .map((m) => MissingPart.fromMap(Map<String, dynamic>.from(m)))
            .where((p) => p.name.isNotEmpty)
            .toList(),
        expectedReturnAt = asDateTime(d['expectedReturnAt']),
        technicianId = asText(d['technicianId']),
        technicianName = asText(d['technicianName'], 'Technician'),
        startedAt = asDateTime(d['startedAt']),
        createdAt = asDateTime(d['createdAt']),
        photoCount = asInt(d['photoCount']);

  factory ServiceVisit.fromDoc(DocumentSnapshot doc) =>
      ServiceVisit._(doc.id, (doc.data() as Map<String, dynamic>?) ?? const {});

  final String id;
  final int visitNo;
  final String outcome;
  final String reason;
  final String details;
  final String progress;
  final String nextVisitNotes;
  final String workDone;
  final List<MissingPart> missingParts;
  final DateTime? expectedReturnAt;
  final String technicianId;
  final String technicianName;
  final DateTime? startedAt;
  final DateTime? createdAt;
  final int photoCount;

  bool get isIncomplete => outcome == VisitOutcome.incomplete;
}

/// Most supporting photos for one unfinished visit.
const int maxVisitPhotos = 2;

/// What the technician fills in for an unfinished visit.
class IncompleteReport {
  const IncompleteReport({
    required this.reason,
    this.details = '',
    this.missingParts = const [],
    this.progress = '',
    this.expectedReturnAt,
    this.nextVisitNotes = '',
  });

  final String reason;
  final String details;
  final List<MissingPart> missingParts;
  final String progress;
  final DateTime? expectedReturnAt;
  final String nextVisitNotes;

  /// English problems (empty = fine).
  List<String> problems([DateTime? now]) {
    final out = <String>[];
    if (!incompleteReasons.contains(reason)) out.add('Choose why the service is not complete.');
    if (reason == 'Other' && details.trim().isEmpty) out.add('Explain the reason (you chose Other).');
    if (partsReasons.contains(reason) && missingParts.isEmpty) out.add('Add the spare part that is missing.');
    if (progress.trim().isEmpty) out.add('Describe the work done so far.');
    if (missingParts.length > VisitLimits.maxParts) out.add('Add at most 10 spare parts.');
    for (final p in missingParts) {
      if (p.name.trim().isEmpty || p.name.length > 100) out.add('Each spare part needs a name (under 100 letters).');
      if (p.qty < 0 || p.qty > 99) out.add('Spare part quantity must be 0 to 99.');
    }
    for (final t in [details, progress, nextVisitNotes]) {
      if (t.length > VisitLimits.maxText) out.add('Keep each text under 1000 letters.');
    }
    if (expectedReturnAt != null && !expectedReturnAt!.isAfter(now ?? DateTime.now())) {
      out.add('The expected return date must be in the future.');
    }
    return out.toSet().toList();
  }
}
