import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/history/digital_report_history_screen.dart';
import 'package:ac_smartserve/features/customer/history/report_pdf.dart';

/// Shows the digital service report for one service request.
///
/// Reports live in their own `serviceReports` collection (written by the
/// technician when the job is completed). The customer may only read
/// their own, so we always ask with  customerId == my uid  AND
/// requestId == this request.
class DigitalReportScreen extends StatefulWidget {
  final String requestId;

  const DigitalReportScreen({super.key, required this.requestId});

  @override
  State<DigitalReportScreen> createState() => _DigitalReportScreenState();
}

class _DigitalReportScreenState extends State<DigitalReportScreen> {
  late final Stream<ServiceRequest?> _request = RequestService.watch(widget.requestId);
  late final Stream<ReportDoc?> _report = CustomerReports.forRequest(currentUid, widget.requestId);

  String get requestId => widget.requestId;

  @override
  Widget build(BuildContext context) {
    if (requestId.isEmpty) {
      return AppPage(
        title: tr('Service Report'),
        body: EmptyState(icon: LucideIcons.unlink, title: tr('Report not linked'), message: tr(oldReportMessage)),
      );
    }
    return AppPage(
      title: tr('Service Report'),
      body: StreamBuilder<ServiceRequest?>(
        stream: _request,
        builder: (context, reqSnap) {
          // The request is only extra information (code, status), so a
          // failure here must not hide the report.
          final request = reqSnap.data;
          return StreamBuilder<ReportDoc?>(
            stream: _report,
            builder: (context, snap) {
              if (snap.hasError) return ErrorState(snap.error);
              if (!snap.hasData && snap.connectionState == ConnectionState.waiting) return const LoadingView();
              final report = snap.data;
              if (report == null) return _missing(request);
              return _ReportBody(report: report, request: request);
            },
          );
        },
      ),
    );
  }

  Widget _missing(ServiceRequest? r) {
    if (r != null && r.status != RequestStatus.completed) {
      return EmptyState(
        icon: LucideIcons.hourglass,
        title: tr('Report not available yet'),
        message: tr('The technician writes the digital report when the job is completed.'),
      );
    }
    final hasNewReport = asText(r?.raw['reportId']).isNotEmpty;
    return EmptyState(
      icon: LucideIcons.unlink,
      title: hasNewReport ? tr('Report not found') : tr('Report not linked to your account'),
      message: hasNewReport
          ? tr('The report for this job could not be loaded. Please try again later or contact the admin.')
          : tr(oldReportMessage),
    );
  }
}

class _ReportBody extends StatelessWidget {
  const _ReportBody({required this.report, this.request});

  final ReportDoc report;
  final ServiceRequest? request;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final d = report.data;
    final code = request?.code ?? (report.requestCode.isEmpty ? '' : report.requestCode);

    final conditions = ((d['componentConditions'] as List?) ?? const []).whereType<Map>().toList();
    final recommendation = asText(d['recommendation'], tr('No recommendation was provided for this service.'));

    // Optional extra fields (shown only when the technician filled them in).
    final parts = ((d['partsUsed'] as List?) ?? const []).map((p) => asText(p)).where((p) => p.isNotEmpty).toList();
    final extras = <(String, String, IconData)>[
      (tr('AC brand / model'), asText(d['acBrandModel']), LucideIcons.snowflake),
      (tr('Diagnosis'), asText(d['diagnosis']), LucideIcons.search),
      (tr('Work done'), asText(d['workDone'], asText(d['repairWork'])), LucideIcons.wrench),
      (tr('Findings'), asText(d['findings']), LucideIcons.search),
      (tr('Spare parts used'), parts.join('\n'), LucideIcons.package),
      (tr('Notes'), asText(d['notes']), LucideIcons.notepadText),
    ].where((e) => e.$2.isNotEmpty).toList();
    final gas = d['gasCheck'] is Map ? Map<String, dynamic>.from(d['gasCheck'] as Map) : null;

    // Very old reports may hold a photo link / text in the report itself.
    final before = _firstText(d, ['beforeImageUrl', 'beforeImageBase64', 'beforeImage']);
    final after = _firstText(d, ['afterImageUrl', 'afterImageBase64', 'afterImage']);

    return PageBody(
      children: [
        PageHeader(
          title: tr('Digital Service Report'),
          subtitle: code.isEmpty ? tr('Service report') : tr('Request {code}', {'code': code}),
        ),
        AppCard(
          hoverEffect: false,
          child: Column(
            children: [
              InfoRow(icon: LucideIcons.wrench, label: tr('Service'), value: tr(report.service)),
              InfoRow(icon: LucideIcons.hardHat, label: tr('Technician'), value: tr(report.technicianName)),
              InfoRow(icon: LucideIcons.calendarCheck, label: tr('Date'), value: report.dateText),
              if (request != null && request!.location.isNotEmpty)
                InfoRow(icon: LucideIcons.mapPin, label: tr('Location'), value: request!.location),
              if (request?.airConditionerName.isNotEmpty == true)
                InfoRow(icon: LucideIcons.snowflake, label: tr('AC unit'), value: request!.airConditionerName),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _DownloadReportButton(report: report, request: request),
        SectionTitle(tr('Component Condition')),
        if (conditions.isEmpty)
          Text(tr('No component checklist was recorded for this service.'), style: TextStyle(color: g.muted))
        else
          for (final c in conditions) _conditionCard(context, c),
        if (extras.isNotEmpty) ...[
          SectionTitle(tr('Work Details')),
          AppCard(
            hoverEffect: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final e in extras) ...[
                  Row(
                    children: [
                      Icon(e.$3, size: 18, color: g.accent),
                      const SizedBox(width: 8),
                      Text(e.$1, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(26, 4, 0, 12),
                    child: Text(e.$2, style: TextStyle(color: g.muted)),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (gas != null) ...[
          SectionTitle(tr('Gas pressure check')),
          AppCard(
            hoverEffect: false,
            child: Column(
              children: [
                InfoRow(
                  icon: gas['leak'] == true ? LucideIcons.triangleAlert : LucideIcons.circleCheck,
                  label: tr('Result'),
                  value: tr(asText(gas['result'], 'Could not be checked')),
                  valueColor: gas['leak'] == true ? AppColors.danger : AppColors.success,
                ),
                if (gas['pressurePsi'] is num)
                  InfoRow(icon: LucideIcons.gauge, label: tr('Pressure'), value: '${gas['pressurePsi']} psi'),
                if (asText(gas['note']).isNotEmpty) InfoRow(icon: LucideIcons.notepadText, label: tr('Note'), value: asText(gas['note'])),
              ],
            ),
          ),
        ],
        SectionTitle(tr('Technician Recommendation')),
        NoticeBox(icon: LucideIcons.lightbulb, text: recommendation),
        SectionTitle(tr('Before & After')),
        AppCard(
          hoverEffect: false,
          child: ServicePhotosView(requestId: report.requestId, legacyBefore: before, legacyAfter: after),
        ),
      ],
    );
  }

  static String _firstText(Map<String, dynamic> d, List<String> keys) {
    for (final k in keys) {
      final v = asText(d[k]);
      if (v.isNotEmpty) return v;
    }
    return '';
  }

  Widget _conditionCard(BuildContext context, Map c) {
    final g = context.palette;
    final title = asText(c['title'], 'Component');
    final condition = asText(c['condition'], 'Good');
    final w = c['warning'];
    final warning = w == true || (w is String && w.trim().isNotEmpty);
    final color = warning ? AppColors.warning : AppColors.success;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(_iconFor(title), color: g.accent),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(title), style: const TextStyle(fontWeight: FontWeight.w600)),
                if (w is String && w.trim().isNotEmpty) Text(w.trim(), style: TextStyle(color: g.muted, fontSize: 12)),
              ],
            ),
          ),
          StatusBadge(tr(condition), color: color),
        ],
      ),
    );
  }

  IconData _iconFor(String title) {
    switch (title) {
      case 'Air Filter':
        return LucideIcons.funnel;
      case 'Cooling Coil':
        return LucideIcons.snowflake;
      case 'Drainage':
        return LucideIcons.droplet;
      case 'Fan':
        return LucideIcons.wind;
      default:
        return LucideIcons.wrench;
    }
  }
}

/// "Download report (PDF)": makes the PDF and opens the share sheet
/// (save to Files / Drive, print, send). Disabled while it works.
class _DownloadReportButton extends StatefulWidget {
  const _DownloadReportButton({required this.report, this.request});

  final ReportDoc report;
  final ServiceRequest? request;

  @override
  State<_DownloadReportButton> createState() => _DownloadReportButtonState();
}

class _DownloadReportButtonState extends State<_DownloadReportButton> {
  bool _busy = false;

  Future<void> _download() async {
    setState(() => _busy = true);
    await shareServiceReportPdf(context, widget.report, request: widget.request);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: _busy ? null : _download,
      icon: _busy
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(LucideIcons.download),
      label: Text(_busy ? tr('Preparing PDF...') : tr('Download report (PDF)')),
    );
  }
}
