import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/history/digital_report_screen.dart';

// =====================================================
// DIGITAL REPORTS of the signed-in customer
//
// The security rules only let a customer read serviceReports with
//   where('customerId', isEqualTo: uid)
// so EVERY read here uses that filter. Very old reports were saved
// without a customerId; the customer cannot see those until the admin
// runs "link old reports" (RequestService.backfillReportOwners).
// =====================================================

/// One serviceReports document, read safely.
class ReportDoc {
  ReportDoc(this.id, this.data)
      : requestId = asText(data['requestId']),
        requestCode = asText(data['requestCode']),
        service = asText(data['service'], 'Service'),
        technicianName = asText(data['technicianName'], 'Technician'),
        dateLabel = asText(data['date']),
        createdAt = asDateTime(data['createdAt']);

  final String id;
  final Map<String, dynamic> data;
  final String requestId;
  final String requestCode;
  final String service;
  final String technicianName;
  final String dateLabel;
  final DateTime? createdAt;

  String get dateText => createdAt != null ? formatDateTime(createdAt!) : (dateLabel.isEmpty ? '' : dateLabel);
}

class CustomerReports {
  CustomerReports._();

  static CollectionReference<Map<String, dynamic>> get _col => FirebaseFirestore.instance.collection('serviceReports');

  /// All my reports, newest first (sorted here, not with orderBy).
  static Stream<List<ReportDoc>> mine(String uid) => _col.where('customerId', isEqualTo: uid).snapshots().map((s) {
        final list = s.docs.map((d) => ReportDoc(d.id, d.data())).toList();
        list.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
        return list;
      });

  /// The report of one request (null when none is linked to me).
  static Stream<ReportDoc?> forRequest(String uid, String requestId) => _col
      .where('customerId', isEqualTo: uid)
      .where('requestId', isEqualTo: requestId)
      .snapshots()
      .map((s) => s.docs.isEmpty ? null : ReportDoc(s.docs.first.id, s.docs.first.data()));
}

/// Text shown when a completed job has no report the customer can read.
/// (English; show it with tr(oldReportMessage).)
const String oldReportMessage =
    'If this job was completed before the latest app update, its report may not be linked to your account yet. Please ask the admin to link old reports (Admin app → Settings).';

/// The list of my digital reports. Returns content only (it is shown
/// inside the History / Reports page).
class DigitalReportHistoryScreen extends StatefulWidget {
  const DigitalReportHistoryScreen({super.key});

  @override
  State<DigitalReportHistoryScreen> createState() => _DigitalReportHistoryScreenState();
}

class _DigitalReportHistoryScreenState extends State<DigitalReportHistoryScreen> {
  late final Stream<List<ReportDoc>> _reports = CustomerReports.mine(currentUid);

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return StreamBuilder<List<ReportDoc>>(
      stream: _reports,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final reports = snap.data!;
        if (reports.isEmpty) {
          return EmptyState(
            icon: LucideIcons.fileText,
            title: tr('No reports yet'),
            message: '${tr('A digital report appears here after a technician completes your service.')}\n\n${tr(oldReportMessage)}',
          );
        }
        return Column(
          children: [
            for (final rep in reports)
              AppCard(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => DigitalReportScreen(requestId: rep.requestId)),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: g.accent.withValues(alpha: 0.14),
                      child: Icon(LucideIcons.fileText, color: g.accent),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(tr(rep.service), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                          const SizedBox(height: 3),
                          Text(
                            [if (rep.requestCode.isNotEmpty) rep.requestCode, if (rep.dateText.isNotEmpty) rep.dateText].join(' • '),
                            style: TextStyle(color: g.muted, fontSize: 13),
                          ),
                          Text(tr(rep.technicianName), style: TextStyle(color: g.muted, fontSize: 13)),
                        ],
                      ),
                    ),
                    Icon(LucideIcons.chevronRight, color: g.muted),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
