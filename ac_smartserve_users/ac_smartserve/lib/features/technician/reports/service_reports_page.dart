import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/jobs/completed_jobs_screen.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// SERVICE REPORTS (technician)
// The digital reports I wrote. The rules only allow technicians to
// read  serviceReports where technicianId == my uid, so that is the
// only query used. Sorting is done here in Dart (no orderBy, so no
// extra Firestore index is needed).
// =====================================================

/// My reports, newest first. Each map also has '_id' = the document id.
Stream<List<Map<String, dynamic>>> myReports() => FirebaseFirestore.instance
    .collection('serviceReports')
    .where('technicianId', isEqualTo: currentUid)
    .snapshots()
    .map((s) {
      final list = s.docs.map((d) => <String, dynamic>{...d.data(), '_id': d.id}).toList();
      list.sort((a, b) {
        final x = asDateTime(a['createdAt']) ?? DateTime.now();
        final y = asDateTime(b['createdAt']) ?? DateTime.now();
        return y.compareTo(x);
      });
      return list;
    });

String _reportTitle(Map<String, dynamic> d) => tr(asText(d['service'], 'Service'));

String _reportCode(Map<String, dynamic> d) {
  final code = asText(d['requestCode']);
  if (code.isNotEmpty) return code;
  final id = asText(d['requestId']);
  return id.isEmpty ? tr('Report') : '#${id.length > 6 ? id.substring(0, 6) : id}'.toUpperCase();
}

String _reportDate(Map<String, dynamic> d) {
  final created = asDateTime(d['createdAt']);
  return created != null ? formatDateTime(created) : asText(d['date'], tr('Just now'));
}

List<Map<String, dynamic>> _conditions(Map<String, dynamic> d) =>
    ((d['componentConditions'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();

/// Shell page (content only).
class ServiceReportsPage extends StatelessWidget {
  const ServiceReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LiveBuilder<List<Map<String, dynamic>>>(
      stream: myReports,
      builder: (context, reports) {
        final g = context.palette;
        return PageBody(
          children: [
            PageHeader(
              title: tr('Report History'),
              subtitle: reports.isEmpty ? tr('Reports you submit will appear here.') : tr('{n} report(s) written by you', {'n': reports.length}),
              trailing: OutlinedButton.icon(
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CompletedJobsScreen())),
                icon: const Icon(LucideIcons.circleCheckBig),
                label: Text(tr('Completed jobs')),
              ),
            ),
            if (reports.isEmpty)
              EmptyState(
                icon: LucideIcons.fileText,
                title: tr('No reports yet'),
                message: tr('When you finish a job, create the digital service report from Job Details.'),
              )
            else
              for (final d in reports)
                AppCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ServiceReportViewScreen(data: d))),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: AppColors.success.withValues(alpha: 0.15),
                        child: const Icon(LucideIcons.fileText, color: AppColors.success),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(_reportTitle(d), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                            const SizedBox(height: 3),
                            Text('${_reportCode(d)} • ${asText(d['customer'], tr('Customer'))}',
                                style: TextStyle(color: g.muted, fontSize: 13)),
                            Text(_reportDate(d), style: TextStyle(color: g.muted, fontSize: 12)),
                          ],
                        ),
                      ),
                      if (_conditions(d).any((c) => c['warning'] == true))
                        Tooltip(
                          message: tr('Some parts need attention'),
                          child: const Icon(LucideIcons.triangleAlert, color: AppColors.warning),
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

/// The full report. Pass [data] directly, or a [requestId] to find my
/// report for that request.
class ServiceReportViewScreen extends StatelessWidget {
  const ServiceReportViewScreen({super.key, this.data, this.requestId});

  final Map<String, dynamic>? data;
  final String? requestId;

  @override
  Widget build(BuildContext context) {
    if (data != null) return AppPage(title: tr('Service Report'), body: _ReportBody(data!));
    return AppPage(
      title: tr('Service Report'),
      body: LiveBuilder<List<Map<String, dynamic>>>(
        stream: myReports,
        builder: (context, reports) {
          final match = reports.where((d) => asText(d['requestId']) == requestId).toList();
          if (match.isEmpty) {
            return EmptyState(
              icon: LucideIcons.fileText,
              title: tr('No report found'),
              message: tr('There is no report written by you for this job.'),
            );
          }
          return _ReportBody(match.first);
        },
      ),
    );
  }
}

class _ReportBody extends StatelessWidget {
  const _ReportBody(this.d);
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final conditions = _conditions(d);
    return PageBody(
      maxWidth: 700,
      children: [
        PageHeader(title: _reportTitle(d), subtitle: tr('Digital service report • {code}', {'code': _reportCode(d)})),
        SectionCard(
          title: tr('Job'),
          child: Column(
            children: [
              InfoRow(icon: LucideIcons.user, label: tr('Customer'), value: asText(d['customer'], tr('Customer'))),
              InfoRow(icon: LucideIcons.hardHat, label: tr('Technician'), value: asText(d['technicianName'], tr('Technician'))),
              InfoRow(icon: LucideIcons.calendar, label: tr('Service date'), value: asText(d['date'])),
              InfoRow(icon: LucideIcons.clock, label: tr('Submitted'), value: _reportDate(d)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: tr('AC condition'),
          child: conditions.isEmpty
              ? Text(tr('No component conditions were recorded.'), style: TextStyle(color: g.muted))
              : Column(
                  children: [
                    for (final c in conditions)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          children: [
                            Icon(
                              c['warning'] == true ? LucideIcons.triangleAlert : LucideIcons.circleCheck,
                              color: c['warning'] == true ? AppColors.warning : AppColors.success,
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Text(tr(asText(c['title'], 'Component')), style: const TextStyle(fontWeight: FontWeight.w600))),
                            StatusBadge(tr(asText(c['condition'], 'Good')),
                                color: c['warning'] == true ? AppColors.warning : AppColors.success),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: tr('Recommendation'),
          child: SelectableText(tr(asText(d['recommendation'], 'No recommendation.')), style: const TextStyle(height: 1.5)),
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: tr('Before & After'),
          child: ServicePhotosView(requestId: asText(d['requestId'])),
        ),
      ],
    );
  }
}
