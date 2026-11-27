import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/service_requests/widgets/quotation_widgets.dart';

// =====================================================
// DATA MODEL
// Every field except reportId is optional, because the technician
// app does not collect everything (brand, costs, images ...).
// Missing values are shown as "Not recorded" instead of crashing.
// =====================================================

class ReportComponent {
  const ReportComponent(this.name, this.condition, [this.note]);
  final String name;
  final String condition;
  final String? note;
}

class ReportCost {
  const ReportCost(this.label, this.amount);
  final String label;
  final double amount;
}

/// The gas pressure and leak check (plans with gas check, maintenance
/// visits). Saved by the technician app as
/// gasCheck: {pressurePsi, result, leak, note}.
class ReportGasCheck {
  const ReportGasCheck({this.pressurePsi, this.result, this.leak = false, this.note});
  final double? pressurePsi;
  final String? result; // No leak found / Leak found / Could not be checked
  final bool leak;
  final String? note;

  static ReportGasCheck? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final psi = raw['pressurePsi'];
    return ReportGasCheck(
      pressurePsi: psi is num ? psi.toDouble() : null,
      result: _str(raw['result']),
      leak: raw['leak'] == true,
      note: _str(raw['note']),
    );
  }

  /// 120 -> "120 psi", 120.5 -> "120.5 psi".
  String? get pressureText {
    final p = pressurePsi;
    if (p == null) return null;
    return '${p == p.roundToDouble() ? p.toStringAsFixed(0) : p.toStringAsFixed(1)} psi';
  }
}

String? _str(dynamic v) {
  if (v is String && v.trim().isNotEmpty) return v.trim();
  return null;
}

class ServiceReport {
  const ServiceReport({
    required this.reportId,
    this.requestId,
    this.requestCode,
    this.customerName,
    this.customerPhone,
    this.customerEmail,
    this.serviceType,
    this.acBrandModel,
    this.acLocation,
    this.technicianName,
    this.serviceDate,
    this.completionTime,
    this.status = 'Completed',
    this.problem,
    this.diagnosis,
    this.repairWork,
    this.partsUsed = const [],
    this.gasCheck,
    this.components = const [],
    this.iotReadings = const {},
    this.recommendation,
    this.costs = const [],
    this.notes,
    this.beforeImageUrl,
    this.afterImageUrl,
    this.sortTime,
  });

  final String reportId;
  final String? requestId;

  /// "SR-1042" (saved on newer reports, or taken from the request).
  final String? requestCode;
  final String? customerName;
  final String? customerPhone;
  final String? customerEmail;
  final String? serviceType;
  final String? acBrandModel;
  final String? acLocation;
  final String? technicianName;
  final String? serviceDate;
  final String? completionTime;
  final String status; // Completed / In Progress / Pending
  final String? problem;
  final String? diagnosis;
  final String? repairWork;

  /// Spare parts the technician used ("Capacitor × 2").
  final List<String> partsUsed;
  final ReportGasCheck? gasCheck;
  final List<ReportComponent> components;
  final Map<String, String> iotReadings;
  final String? recommendation;
  final List<ReportCost> costs;
  final String? notes;
  final String? beforeImageUrl;
  final String? afterImageUrl;
  final DateTime? sortTime;

  /// Builds a report from a document in the "serviceReports" collection.
  factory ServiceReport.fromFirestore(String docId, Map<String, dynamic> d) {
    DateTime? created;
    final ts = d['createdAt'];
    if (ts is Timestamp) created = ts.toDate();

    final comps = <ReportComponent>[];
    final raw = d['componentConditions'];
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          final warning = item['warning'];
          String? note;
          if (warning is String && warning.trim().isNotEmpty) {
            note = warning.trim();
          } else if (warning == true) {
            note = 'Needs attention';
          }
          comps.add(ReportComponent(
            (item['title'] ?? 'Component').toString(),
            (item['condition'] ?? '-').toString(),
            note,
          ));
        }
      }
    }

    final rawParts = d['partsUsed'];
    final parts = <String>[
      if (rawParts is List)
        for (final p in rawParts)
          if (_str(p) != null) _str(p)!,
    ];

    return ServiceReport(
      reportId: 'RPT-${docId.length > 6 ? docId.substring(0, 6).toUpperCase() : docId.toUpperCase()}',
      requestId: _str(d['requestId']),
      requestCode: _str(d['requestCode']),
      customerName: _str(d['customer']) ?? _str(d['customerName']),
      serviceType: _str(d['service']),
      technicianName: _str(d['technicianName']),
      serviceDate: _str(d['date']),
      completionTime: created == null ? null : formatTime(created), // shared helper
      components: comps,
      recommendation: _str(d['recommendation']),
      // The technician app saves "findings" and "workDone"; older or
      // hand-made reports may use "diagnosis" and "repairWork".
      diagnosis: _str(d['findings']) ?? _str(d['diagnosis']),
      repairWork: _str(d['workDone']) ?? _str(d['repairWork']),
      partsUsed: parts,
      gasCheck: ReportGasCheck.fromMap(d['gasCheck']),
      // Optional fields - used automatically if you add them later.
      acBrandModel: _str(d['acBrandModel']),
      notes: _str(d['notes']),
      beforeImageUrl: _str(d['beforeImageUrl']),
      afterImageUrl: _str(d['afterImageUrl']),
      sortTime: created,
    );
  }

  /// Fills in blanks using the matching service request (and customer profile).
  ServiceReport mergedWith(Map<String, dynamic> req, Map<String, dynamic>? user) {
    final issue = _str(req['issue']);
    final desc = _str(req['description']);
    final reqStatus = _str(req['status']);
    return ServiceReport(
      reportId: reportId,
      requestId: requestId,
      requestCode: requestCode ?? _str(req['requestCode']),
      customerName: customerName ?? _str(req['customerName']) ?? _str(user?['name']),
      customerPhone: customerPhone ?? _str(req['phone']) ?? _str(user?['phone']),
      customerEmail: customerEmail ?? _str(user?['email']),
      serviceType: serviceType,
      acBrandModel: acBrandModel,
      acLocation: acLocation ?? _str(req['location']),
      technicianName: technicianName ?? _str(req['technicianName']),
      serviceDate: serviceDate ?? _str(req['date']),
      completionTime: completionTime,
      status: const ['Completed', 'In Progress', 'Pending'].contains(reqStatus) ? reqStatus! : status,
      problem: problem ?? ([issue, desc].whereType<String>().isEmpty ? null : [issue, desc].whereType<String>().join('\n')),
      diagnosis: diagnosis,
      repairWork: repairWork,
      partsUsed: partsUsed,
      gasCheck: gasCheck,
      components: components,
      iotReadings: iotReadings,
      recommendation: recommendation,
      costs: costs,
      notes: notes,
      beforeImageUrl: beforeImageUrl,
      afterImageUrl: afterImageUrl,
      sortTime: sortTime,
    );
  }
}

Color reportStatusColor(String status) {
  switch (status) {
    case 'Completed':
      return AppColors.success;
    case 'In Progress':
      return AppColors.primary;
    default:
      return AppColors.warning;
  }
}

// =====================================================
// SERVICE REPORTS PAGE (list)
// =====================================================

class ServiceReportsView extends StatelessWidget {
  const ServiceReportsView({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Service Reports', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),
        Expanded(
          child: SectionCard(
            title: 'Service Reports',
            expandChild: true,
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance.collection('serviceReports').snapshots(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text('Could not load service reports.', style: TextStyle(color: context.palette.muted)),
                  );
                }
                if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());

                final real = snapshot.data!.docs
                    .map((d) => ServiceReport.fromFirestore(d.id, d.data() as Map<String, dynamic>))
                    .toList()
                  ..sort((a, b) {
                    final at = a.sortTime ?? DateTime.fromMillisecondsSinceEpoch(0);
                    final bt = b.sortTime ?? DateTime.fromMillisecondsSinceEpoch(0);
                    return bt.compareTo(at); // newest first
                  });

                if (real.isEmpty) {
                  return const EmptyState(
                    icon: LucideIcons.fileText,
                    title: 'No service reports yet',
                    message: 'Reports appear here as soon as a technician completes a job.',
                  );
                }
                return ListView(children: [for (final r in real) _ReportRow(report: r)]);
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Report status pill (named so it does not clash with the shared StatusBadge).
class ReportStatusChip extends StatelessWidget {
  const ReportStatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = reportStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Text(status, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
    );
  }
}

class _ReportRow extends StatelessWidget {
  const _ReportRow({required this.report});
  final ServiceReport report;

  void _open(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.35),
      builder: (_) => ReportDetailsDialog(report: report),
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final subtitle = [
      report.technicianName ?? 'Technician not recorded',
      if (report.serviceType != null) report.serviceType!,
      if (report.serviceDate != null) report.serviceDate!,
    ].join('  •  ');

    return AppCard(
      radius: 14,
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 12),
      onTap: () => _open(context),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: g.accent.withValues(alpha: 0.15),
            child: Icon(LucideIcons.fileText, color: g.accent),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${report.requestCode ?? report.requestId ?? report.reportId}  •  ${report.customerName ?? 'Customer'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 3),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: g.muted)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          ReportStatusChip(report.status),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () => _open(context),
            icon: const Icon(LucideIcons.eye, size: 18),
            label: const Text('View Details'),
          ),
        ],
      ),
    );
  }
}

// =====================================================
// REPORT DETAILS DIALOG
// =====================================================

class ReportDetailsDialog extends StatefulWidget {
  const ReportDetailsDialog({super.key, required this.report});
  final ServiceReport report;

  @override
  State<ReportDetailsDialog> createState() => _ReportDetailsDialogState();
}

class _ReportDetailsDialogState extends State<ReportDetailsDialog> {
  late final Future<ServiceReport> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  // Looks up the original service request (phone, address, issue...) and the
  // customer's profile so the report shows as much as we really know.
  Future<ServiceReport> _load() async {
    final r = widget.report;
    final id = r.requestId;
    if (id == null || id.isEmpty) return r;
    try {
      final db = FirebaseFirestore.instance;
      // requestId is the request's document id; very old reports may hold
      // the old "requestId" text instead, so we fall back to a search.
      Map<String, dynamic>? req = (await db.collection('serviceRequests').doc(id).get()).data();
      if (req == null) {
        final q = await db.collection('serviceRequests').where('requestId', isEqualTo: id).limit(1).get();
        if (q.docs.isEmpty) return r;
        req = q.docs.first.data();
      }
      Map<String, dynamic>? user;
      final customerId = req['customerId'];
      if (customerId is String && customerId.isNotEmpty) {
        user = (await db.collection('users').doc(customerId).get()).data();
      }
      return r.mergedWith(req, user);
    } catch (_) {
      return r; // If the lookup fails we still show what the report itself contains.
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 30),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 940),
        child: AppCard(
          hoverEffect: false,
          radius: 24,
          padding: EdgeInsets.zero,
          color: g.surface,
          child: FutureBuilder<ServiceReport>(
            future: _future,
            initialData: widget.report,
            builder: (context, snap) {
              final r = snap.data ?? widget.report;
              final loading = snap.connectionState == ConnectionState.waiting;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _header(context, r),
                  if (loading) const LinearProgressIndicator(minHeight: 2) else Divider(height: 1, color: g.border),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(22),
                      child: _body(context, r),
                    ),
                  ),
                  Divider(height: 1, color: g.border),
                  _footer(context),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, ServiceReport r) {
    final g = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back to reports',
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Service Report', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                Text(
                  r.requestCode == null ? r.reportId : '${r.reportId}  •  request ${r.requestCode}',
                  style: TextStyle(color: g.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          ReportStatusChip(r.status),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(LucideIcons.x),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _footer(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(LucideIcons.arrowLeft, size: 18),
            label: const Text('Back'),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, ServiceReport r) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Section(
          title: 'Report Overview',
          icon: LucideIcons.clipboardList,
          child: _FieldGrid([
            _Field('Report ID', r.reportId),
            _Field('Request number', r.requestCode),
            _Field('Service / Booking ID', r.requestId),
            _Field('Service type', r.serviceType),
            _Field('Service date', r.serviceDate),
            _Field('Completion time', r.completionTime),
            _Field('Status', r.status),
          ]),
        ),
        _Section(
          title: 'Customer',
          icon: LucideIcons.user,
          child: _FieldGrid([
            _Field('Name', r.customerName),
            _Field('Phone', r.customerPhone),
            _Field('Email', r.customerEmail),
          ]),
        ),
        _Section(
          title: 'Air Conditioner & Technician',
          icon: LucideIcons.snowflake,
          child: _FieldGrid([
            _Field('Brand / model', r.acBrandModel),
            _Field('Location', r.acLocation),
            _Field('Assigned technician', r.technicianName),
          ]),
        ),
        _Section(title: 'Reported Problem', icon: LucideIcons.triangleAlert, child: _TextBlock(r.problem)),
        _Section(title: 'Diagnosis & Inspection Findings', icon: LucideIcons.search, child: _TextBlock(r.diagnosis)),
        _Section(title: 'Repair Work Performed', icon: LucideIcons.wrench, child: _TextBlock(r.repairWork)),
        _Section(title: 'Spare Parts Used', icon: LucideIcons.package, child: _PartsList(r.partsUsed)),
        _Section(
          title: 'Components Checked / Repaired / Replaced',
          icon: LucideIcons.settings,
          child: _ComponentsTable(r.components),
        ),
        // Only plans with a gas check record one (maintenance visits).
        if (r.gasCheck != null)
          _Section(title: 'Gas Pressure & Leak Check', icon: LucideIcons.gauge, child: _GasCheckView(r.gasCheck!)),
        _Section(title: 'IoT / Temperature Readings', icon: LucideIcons.radioTower, child: _IotReadings(r.iotReadings)),
        _Section(
          title: 'Preventive Maintenance Recommendations',
          icon: LucideIcons.calendarSync,
          child: _TextBlock(r.recommendation),
        ),
        _Section(
          title: r.requestId == null ? 'Parts & Service Costs' : 'Final Quotation',
          icon: LucideIcons.banknote,
          // Real reports: the final quotation saved with the job.
          child: r.requestId == null ? _Costs(r.costs) : _ReportQuotation(requestId: r.requestId!),
        ),
        _Section(
          title: 'Before & After Images',
          icon: LucideIcons.images,
          // Real reports: the photos saved with the job (tap to enlarge).
          child: r.requestId == null
              ? _BeforeAfterImages(before: r.beforeImageUrl, after: r.afterImageUrl)
              : ServicePhotosView(
                  requestId: r.requestId!,
                  legacyBefore: r.beforeImageUrl ?? '',
                  legacyAfter: r.afterImageUrl ?? '',
                ),
        ),
        _Section(title: 'Technician Notes', icon: LucideIcons.stickyNote, child: _TextBlock(r.notes)),
      ],
    );
  }
}

// ---------- small building blocks used by the dialog ----------

/// The final quotation of the job this report belongs to (live).
class _ReportQuotation extends StatefulWidget {
  const _ReportQuotation({required this.requestId});
  final String requestId;

  @override
  State<_ReportQuotation> createState() => _ReportQuotationState();
}

class _ReportQuotationState extends State<_ReportQuotation> {
  late final Stream<Quotation?> _quote = BillingService.watchQuotation(widget.requestId);

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return StreamBuilder<Quotation?>(
      stream: _quote,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator(minHeight: 2);
        }
        final q = snap.data;
        if (q == null) {
          return Text(
            'No final quotation was saved with this report (older reports have none).',
            style: TextStyle(color: g.muted, fontStyle: FontStyle.italic),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            QuotationBreakdown(quotation: q, showHeader: false),
            if (q.isFinal) ...[
              const SizedBox(height: 14),
              QuotationPaymentPanel(quotation: q),
            ],
          ],
        );
      },
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.icon, required this.child});
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: g.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: g.accent),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Field {
  const _Field(this.label, this.value);
  final String label;
  final String? value;
}

class _FieldGrid extends StatelessWidget {
  const _FieldGrid(this.fields);
  final List<_Field> fields;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final cols = w >= 640 ? 3 : (w >= 400 ? 2 : 1);
        const spacing = 16.0;
        final itemW = (w - spacing * (cols - 1)) / cols;
        return Wrap(
          spacing: spacing,
          runSpacing: 14,
          children: [
            for (final f in fields)
              SizedBox(
                width: itemW,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f.label, style: TextStyle(fontSize: 12, color: g.muted)),
                    const SizedBox(height: 3),
                    if (f.value == null)
                      Text('Not recorded', style: TextStyle(color: g.muted, fontStyle: FontStyle.italic))
                    else
                      Text(f.value!, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TextBlock extends StatelessWidget {
  const _TextBlock(this.text);
  final String? text;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (text == null) {
      return Text('Not recorded in this report.', style: TextStyle(color: g.muted, fontStyle: FontStyle.italic));
    }
    return Text(text!, style: const TextStyle(height: 1.45));
  }
}

class _ComponentsTable extends StatelessWidget {
  const _ComponentsTable(this.components);
  final List<ReportComponent> components;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (components.isEmpty) {
      return Text('No components recorded.', style: TextStyle(color: g.muted, fontStyle: FontStyle.italic));
    }
    TextStyle head = TextStyle(fontSize: 12, color: g.muted, fontWeight: FontWeight.bold);
    return Column(
      children: [
        Row(
          children: [
            Expanded(flex: 3, child: Text('Component', style: head)),
            Expanded(flex: 2, child: Text('Condition', style: head)),
            Expanded(flex: 3, child: Text('Action / note', style: head)),
          ],
        ),
        Divider(color: g.border),
        for (final c in components)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(flex: 3, child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                Expanded(flex: 2, child: Text(c.condition)),
                Expanded(
                  flex: 3,
                  child: Text(c.note ?? '-', style: TextStyle(color: c.note == null ? g.muted : AppColors.warning)),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PartsList extends StatelessWidget {
  const _PartsList(this.parts);
  final List<String> parts;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (parts.isEmpty) {
      return Text('No spare parts recorded.', style: TextStyle(color: g.muted, fontStyle: FontStyle.italic));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final p in parts)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.circle, size: 7, color: g.accent),
                const SizedBox(width: 8),
                Expanded(child: Text(p)),
              ],
            ),
          ),
      ],
    );
  }
}

class _GasCheckView extends StatelessWidget {
  const _GasCheckView(this.gas);
  final ReportGasCheck gas;

  @override
  Widget build(BuildContext context) {
    final color = gas.leak ? AppColors.danger : (gas.result == 'No leak found' ? AppColors.success : AppColors.warning);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(gas.leak ? LucideIcons.triangleAlert : LucideIcons.circleCheck, size: 18, color: color),
            const SizedBox(width: 8),
            Text(
              gas.result ?? 'Result not recorded',
              style: TextStyle(fontWeight: FontWeight.bold, color: color),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _FieldGrid([
          _Field('Pressure', gas.pressureText),
          _Field('Note', gas.note),
        ]),
      ],
    );
  }
}

class _IotReadings extends StatelessWidget {
  const _IotReadings(this.readings);
  final Map<String, String> readings;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (readings.isEmpty) {
      return Text(
        'No IoT readings were recorded for this service.',
        style: TextStyle(color: g.muted, fontStyle: FontStyle.italic),
      );
    }
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final e in readings.entries)
          Container(
            width: 190,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: g.accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: g.accent.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(e.key, style: TextStyle(fontSize: 12, color: g.muted)),
                const SizedBox(height: 4),
                Text(e.value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
      ],
    );
  }
}

class _Costs extends StatelessWidget {
  const _Costs(this.costs);
  final List<ReportCost> costs;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    if (costs.isEmpty) {
      return Text('No costs recorded.', style: TextStyle(color: g.muted, fontStyle: FontStyle.italic));
    }
    final total = costs.fold<double>(0, (s, c) => s + c.amount);
    return Column(
      children: [
        for (final c in costs)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(child: Text(c.label)),
                Text('RM ${c.amount.toStringAsFixed(2)}'),
              ],
            ),
          ),
        Divider(color: g.border),
        Row(
          children: [
            const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.bold))),
            Text('RM ${total.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
      ],
    );
  }
}

/// Before/after boxes for very old reports with no request link.
/// Newer reports use the shared ServicePhotosView.
class _BeforeAfterImages extends StatelessWidget {
  const _BeforeAfterImages({this.before, this.after});
  final String? before;
  final String? after;

  Widget _box(BuildContext context, String label, String? url) {
    final g = context.palette;
    Widget message(IconData icon, String text) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 32, color: g.muted),
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: g.muted, fontSize: 12)),
          ],
        );

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: g.muted)),
          const SizedBox(height: 6),
          Container(
            height: 160,
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: g.border),
              color: g.accent.withValues(alpha: 0.05),
            ),
            child: url == null
                ? message(LucideIcons.image, 'No image uploaded')
                : Image.network(
                    url,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) =>
                        progress == null ? child : const Center(child: CircularProgressIndicator()),
                    errorBuilder: (context, error, stack) => message(LucideIcons.imageOff, 'Image could not load'),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _box(context, 'Before', before),
        const SizedBox(width: 12),
        _box(context, 'After', after),
      ],
    );
  }
}
