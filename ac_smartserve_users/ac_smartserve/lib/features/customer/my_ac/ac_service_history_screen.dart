import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/customer_navigation.dart';
import 'package:ac_smartserve/features/customer/history/digital_report_history_screen.dart';

// =====================================================
// AC UNIT SERVICE HISTORY
// Part of plans with "detailed service history" (Premium by default,
// the admin can switch it on for any plan). For ONE covered AC unit:
// every completed and on-hold job, newest first, with what the
// technician wrote in the service report (work done, findings,
// recommendation, parts used, gas check), the number of visits, and
// the unit's next maintenance date. Tap a job to open its details.
// Opened from My Subscription -> Covered AC Units -> Service history.
// Only the customer's own requests and reports are read (the security
// rules allow exactly that).
// =====================================================

class AcServiceHistoryScreen extends StatefulWidget {
  const AcServiceHistoryScreen({super.key, required this.unitId, required this.unitName});

  /// airConditioners document id (the covered unit).
  final String unitId;
  final String unitName;

  @override
  State<AcServiceHistoryScreen> createState() => _AcServiceHistoryScreenState();
}

class _AcServiceHistoryScreenState extends State<AcServiceHistoryScreen> {
  late final Stream<CareSettings> _settings = CareService.watchSettings();
  late final Stream<Subscription?> _sub = CareService.watch(currentUid);
  late final Stream<List<ServiceRequest>> _requests = RequestService.forCustomer(currentUid);
  late final Stream<List<ReportDoc>> _reports = CustomerReports.mine(currentUid);

  /// When the job was finished (or put on hold), for sorting and showing.
  static DateTime? _when(ServiceRequest r) =>
      (r.status == RequestStatus.completed ? r.completedAt : r.heldAt) ?? r.updatedAt ?? r.createdAt;

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('AC unit service history'),
      body: StreamBuilder<CareSettings>(
        stream: _settings,
        builder: (context, s) => StreamBuilder<Subscription?>(
          stream: _sub,
          builder: (context, sub) => StreamBuilder<List<ServiceRequest>>(
            stream: _requests,
            builder: (context, reqs) => StreamBuilder<List<ReportDoc>>(
              stream: _reports,
              builder: (context, reps) {
                final error = s.error ?? sub.error ?? reqs.error;
                if (error != null) return ErrorState(error);
                if (!s.hasData || sub.connectionState == ConnectionState.waiting || !reqs.hasData) return const LoadingView();
                return _content(context, s.data!, sub.data, reqs.data!, reps);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(
    BuildContext context,
    CareSettings settings,
    Subscription? sub,
    List<ServiceRequest> requests,
    AsyncSnapshot<List<ReportDoc>> reps,
  ) {
    final g = context.palette;
    final now = DateTime.now();
    final plan = sub == null ? null : settings.plan(sub.planId);
    if (sub == null || plan == null || !sub.isActiveAt(now) || !plan.detailedHistory) {
      return EmptyState(
        icon: LucideIcons.lock,
        title: tr('Detailed service history is not in your plan'),
        message: tr('Plans with detailed service history (such as Premium Care) show every service of each covered AC unit here.'),
      );
    }

    final jobs = requests
        .where((r) =>
            r.airConditionerId == widget.unitId && (r.status == RequestStatus.completed || r.status == RequestStatus.onHold))
        .toList()
      ..sort((a, b) => (_when(b) ?? DateTime(2000)).compareTo(_when(a) ?? DateTime(2000)));
    final reports = {for (final rep in reps.data ?? const <ReportDoc>[]) rep.requestId: rep};
    final covered = sub.covers(widget.unitId);
    final next = covered ? sub.nextServiceFor(widget.unitId, plan) : null;
    final completed = jobs.where((r) => r.status == RequestStatus.completed).length;

    return PageBody(
      maxWidth: 760,
      children: [
        PageHeader(
          title: widget.unitName,
          subtitle: tr('Every completed and on-hold service of this AC unit, newest first.'),
        ),
        AppCard(
          hoverEffect: false,
          child: Column(
            children: [
              if (!covered)
                NoticeBox(icon: LucideIcons.info, color: AppColors.warning, text: tr('This AC unit is no longer covered by your plan.'))
              else
                InfoRow(
                  icon: LucideIcons.calendarSync,
                  label: tr('Next maintenance'),
                  value: next == null
                      ? '—'
                      : sub.lastServiceAt[widget.unitId] == null
                          ? tr('First free service: book it any time')
                          : formatDate(next),
                ),
              InfoRow(icon: LucideIcons.circleCheckBig, label: tr('Services completed'), value: '$completed'),
            ],
          ),
        ),
        if (reps.hasError) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.circleAlert,
            color: AppColors.danger,
            text: tr('Could not load the service reports: {error}', {'error': friendlyError(reps.error!)}),
          ),
        ],
        const SizedBox(height: 16),
        if (jobs.isEmpty)
          EmptyState(
            icon: LucideIcons.history,
            title: tr('No services for this AC unit yet'),
            message: tr('Completed and on-hold services of this AC unit appear here.'),
          )
        else
          for (final r in jobs)
            _HistoryCard(
              request: r,
              when: _when(r),
              report: reports[r.id],
              reportsLoaded: reps.hasData,
              muted: g.muted,
            ),
      ],
    );
  }
}

/// One job of the unit, with the report details.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.request,
    required this.when,
    required this.report,
    required this.reportsLoaded,
    required this.muted,
  });

  final ServiceRequest request;
  final DateTime? when;
  final ReportDoc? report;
  final bool reportsLoaded;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final d = report?.data ?? const <String, dynamic>{};
    final parts = ((d['partsUsed'] as List?) ?? const []).map((p) => asText(p)).where((p) => p.isNotEmpty).toList();
    final gas = d['gasCheck'] is Map ? Map<String, dynamic>.from(d['gasCheck'] as Map) : null;
    final gasText = gas == null
        ? ''
        : [
            tr(asText(gas['result'], 'Could not be checked')),
            if (gas['pressurePsi'] is num) '${gas['pressurePsi']} psi',
          ].join(' • ');
    final technician = r.technicianName ?? report?.technicianName;
    final holdWhy = r.holdDetails.isEmpty ? tr(r.holdReason) : '${tr(r.holdReason)} – ${r.holdDetails}';

    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      onTap: () => openRequestDetails(context, r.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              RequestCodeBadge(r),
              const SizedBox(width: 8),
              StatusBadge.request(r),
              const Spacer(),
              Icon(LucideIcons.chevronRight, color: muted),
            ],
          ),
          const SizedBox(height: 10),
          Text(tr(r.issue), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          const SizedBox(height: 6),
          if (when != null) InfoRow(icon: LucideIcons.calendarCheck, label: tr('Date'), value: formatDate(when!)),
          InfoRow(icon: LucideIcons.hardHat, label: tr('Technician'), value: technician ?? tr('Not assigned yet')),
          InfoRow(icon: LucideIcons.repeat, label: tr('Visits'), value: '${r.visitCount}'),
          if (r.status == RequestStatus.completed) ...[
            if (report != null) ...[
              _line(tr('Work done'), asText(d['workDone'], asText(d['repairWork']))),
              _line(tr('Findings'), asText(d['findings'])),
              _line(tr('Recommendation'), asText(d['recommendation'])),
              _line(tr('Spare parts used'), parts.join(', ')),
              _line(tr('Gas pressure check'), gasText),
            ] else if (reportsLoaded)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  tr('No report linked to your account for this job. If it was completed before the app update, ask the admin to link old reports.'),
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
          ] else ...[
            _line(tr('On hold because'), r.holdReason.isEmpty ? '' : holdWhy),
            _line(tr('Work done so far'), r.workProgress),
            _line(tr('Waiting for parts'), r.missingParts.map((p) => p.label).join(', ')),
          ],
        ],
      ),
    );
  }

  /// "Label: text" under the job, left out when there is no text.
  Widget _line(String label, String value) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(height: 1.4)),
        ],
      ),
    );
  }
}
