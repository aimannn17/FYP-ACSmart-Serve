import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';

// =====================================================
// FEEDBACK (collection: feedback)
// Document id = the serviceRequests document id, so ONE job can only
// ever have ONE rating. The customer may edit it later (editedAt is
// set and "Edited" is shown), but never create a second one.
// =====================================================

class FeedbackEntry {
  FeedbackEntry(this.id, Map<String, dynamic> d)
      : requestId = asText(d['requestId'], id),
        requestCode = asText(d['requestCode']),
        customerId = asText(d['customerId']),
        customerName = asText(d['customerName'], 'Customer'),
        technicianId = asText(d['technicianId']),
        technicianName = asText(d['technicianName'], 'Technician'),
        service = asText(d['service'], 'Service'),
        rating = d['rating'] is num ? (d['rating'] as num).toInt() : 0,
        comment = asText(d['comment']),
        createdAt = asDateTime(d['createdAt']),
        editedAt = asDateTime(d['editedAt']);

  factory FeedbackEntry.fromDoc(DocumentSnapshot doc) =>
      FeedbackEntry(doc.id, (doc.data() as Map<String, dynamic>?) ?? const {});

  final String id;
  final String requestId;
  final String requestCode;
  final String customerId;
  final String customerName;
  final String technicianId;
  final String technicianName;
  final String service;
  final int rating;
  final String comment;
  final DateTime? createdAt;
  final DateTime? editedAt;

  bool get edited => editedAt != null;
}

/// Average + count, used by the technician and admin views.
class RatingSummary {
  RatingSummary(List<FeedbackEntry> list)
      : count = list.length,
        average = list.isEmpty ? 0 : list.map((f) => f.rating).reduce((a, b) => a + b) / list.length,
        perStar = List.generate(5, (i) => list.where((f) => f.rating == i + 1).length);

  final int count;
  final double average;

  /// perStar[0] = number of 1-star ratings ... perStar[4] = 5-star.
  final List<int> perStar;

  String get averageLabel => count == 0 ? '–' : average.toStringAsFixed(1);
}
