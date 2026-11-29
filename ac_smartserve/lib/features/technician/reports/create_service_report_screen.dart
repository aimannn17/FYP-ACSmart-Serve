import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/technician/reports/charges_form.dart';
import 'package:ac_smartserve/features/technician/reports/incomplete_form.dart';
import 'package:ac_smartserve/features/technician/reports/report_photo_slot.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// FINISH SERVICE (technician)
// Before leaving a job the technician MUST choose one of two:
//
// COMPLETE SERVICE
//   Before + After photos, work performed, AC condition, findings,
//   maintenance recommendation, (Premium) gas pressure and leak check,
//   and the final charges. The plan benefits are worked out from the
//   customer's real subscription and shown live. Submitting saves, in
//   ONE transaction (RequestService.completeService):
//     report + final quotation + Completed + Pending Payment
//     + free service used + last service date + notifications.
//   The security rules repeat the money calculation.
//
// INCOMPLETE SERVICE
//   Reason, missing parts, photos, progress, expected return date and
//   notes. The SAME request goes On Hold (RequestService.markIncomplete):
//   no quotation, no payment, no free service used.
// =====================================================

enum FinishChoice { complete, incomplete }

class CreateServiceReportScreen extends StatefulWidget {
  const CreateServiceReportScreen({super.key, required this.requestId});

  /// serviceRequests document id.
  final String requestId;

  @override
  State<CreateServiceReportScreen> createState() => _CreateServiceReportScreenState();
}

class _CreateServiceReportScreenState extends State<CreateServiceReportScreen> {
  // The four parts that are checked on every service.
  static const _parts = <String, IconData>{
    'Air Filter': LucideIcons.funnel,
    'Cooling Coil': LucideIcons.snowflake,
    'Drainage': LucideIcons.droplet,
    'Fan': LucideIcons.wind,
  };
  static const _conditions = ['Good', 'Needs Monitoring', 'Needs Repair'];
  static const _gasResults = ['No leak found', 'Leak found', 'Could not be checked'];

  FinishChoice? _choice;

  final Map<String, String> _condition = {for (final p in _parts.keys) p: 'Good'};
  final _workDone = TextEditingController();
  final _findings = TextEditingController();
  final _recommendation = TextEditingController();
  final _gasPressure = TextEditingController();
  final _gasNote = TextEditingController();
  String? _gasResult;
  bool _confirmed = false;
  final _charges = ChargesController();
  final _incomplete = IncompleteController();
  bool _isSubmitting = false;

  // Live data (each stream is created once).
  late final Stream<ServiceRequest?> _request = RequestService.watch(widget.requestId);
  late final Stream<ServicePhoto?> _before = PhotoService.watch(widget.requestId, PhotoKind.before);
  late final Stream<ServicePhoto?> _after = PhotoService.watch(widget.requestId, PhotoKind.after);
  late final Stream<CareSettings> _settings = CareService.watchSettings();
  Stream<Subscription?>? _sub;
  String _subFor = '';
  final Set<String> _uploading = {};

  @override
  void initState() {
    super.initState();
    for (final c in [_workDone, _findings, _recommendation, _gasPressure]) {
      c.addListener(_refresh);
    }
    _charges.addListener(_refresh);
    _incomplete.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_workDone, _findings, _recommendation, _gasPressure, _gasNote]) {
      c.dispose();
    }
    _charges.dispose();
    _incomplete.dispose();
    super.dispose();
  }

  /// The customer's subscription (the technician may read it by id).
  Stream<Subscription?> _subscriptionOf(String customerId) {
    if (_sub == null || _subFor != customerId) {
      _subFor = customerId;
      _sub = CareService.watch(customerId);
    }
    return _sub!;
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Finish Service'),
      body: LiveBuilder<ServiceRequest?>(
        stream: () => _request,
        onError: (context, e) => EmptyState(
          icon: LucideIcons.lock,
          title: tr('This job is no longer yours'),
          message: tr('It may have been reassigned to another technician or cancelled.'),
        ),
        builder: (context, r) {
          if (r == null) {
            return EmptyState(icon: LucideIcons.searchX, title: tr('Request not found'), message: tr('This request no longer exists.'));
          }
          return StreamBuilder<CareSettings>(
            stream: _settings,
            builder: (context, settingsSnap) => StreamBuilder<Subscription?>(
              stream: _subscriptionOf(r.customerId),
              builder: (context, subSnap) => StreamBuilder<ServicePhoto?>(
                stream: _before,
                builder: (context, before) => StreamBuilder<ServicePhoto?>(
                  stream: _after,
                  builder: (context, after) => _form(context, r, settingsSnap, subSnap, before, after),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _form(
    BuildContext context,
    ServiceRequest r,
    AsyncSnapshot<CareSettings> settingsSnap,
    AsyncSnapshot<Subscription?> subSnap,
    AsyncSnapshot<ServicePhoto?> before,
    AsyncSnapshot<ServicePhoto?> after,
  ) {
    final mine = r.technicianId == currentUid;
    final canWork = mine && r.status == RequestStatus.inProgress;

    String? blocker;
    if (!mine) {
      blocker = tr('This job is no longer assigned to you, so you cannot finish it.');
    } else if (r.status == RequestStatus.completed) {
      blocker = tr('This job is already completed and has a report.');
    } else if (r.status == RequestStatus.cancelled) {
      blocker = tr('This job was cancelled.');
    } else if (r.status == RequestStatus.onHold) {
      blocker = tr('This job is on hold. Open Job Details and tap "Resume work" when you are back at the customer.');
    } else if (r.status != RequestStatus.inProgress) {
      blocker = tr('Start the service first (Job Details → Start service), then finish it here.');
    }

    return PageBody(
      maxWidth: 760,
      children: [
        PageHeader(
          title: tr('Finish Service'),
          subtitle: tr('Choose whether the job is complete, then fill in the form.'),
        ),
        AppCard(
          hoverEffect: false,
          child: Column(
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  RequestCodeBadge(r),
                  PlanBadge(planId: r.subscriberPlanId, planName: r.subscriberPlanName),
                  StatusBadge.request(r),
                ],
              ),
              const SizedBox(height: 8),
              InfoRow(icon: LucideIcons.user, label: tr('Customer'), value: r.customerName),
              InfoRow(icon: LucideIcons.wrench, label: tr('Service'), value: tr(r.issue)),
              if (r.airConditionerName.isNotEmpty) InfoRow(icon: LucideIcons.snowflake, label: tr('AC unit'), value: r.airConditionerName),
              InfoRow(icon: LucideIcons.mapPin, label: tr('Location'), value: r.location),
              if (r.visitCount > 1) InfoRow(icon: LucideIcons.repeat, label: tr('Visit'), value: tr('Return visit {n}', {'n': r.visitCount})),
              if (r.isReService)
                InfoRow(icon: LucideIcons.rotateCcw, label: tr('Re-service of'), value: r.reServiceOfCode),
            ],
          ),
        ),
        if (blocker != null) ...[
          const SizedBox(height: 14),
          NoticeBox(text: blocker, icon: LucideIcons.triangleAlert, color: AppColors.warning),
        ],
        if (canWork) ...[
          const SizedBox(height: 20),
          Text(tr('Is the service complete?'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          SegmentedButton<FinishChoice>(
            emptySelectionAllowed: true,
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: FinishChoice.complete, icon: const Icon(LucideIcons.circleCheckBig), label: Text(tr('Complete Service'))),
              ButtonSegment(value: FinishChoice.incomplete, icon: const Icon(LucideIcons.circlePause), label: Text(tr('Incomplete Service'))),
            ],
            selected: {?_choice},
            onSelectionChanged: _isSubmitting ? null : (s) => setState(() => _choice = s.isEmpty ? null : s.first),
          ),
          const SizedBox(height: 8),
          if (_choice == null)
            NoticeBox(text: tr('Choose Complete Service when all the work is done, or Incomplete Service if you must come back (for example a spare part is missing).'))
          else if (_choice == FinishChoice.complete)
            ..._completeForm(context, r, settingsSnap, subSnap, before, after)
          else
            ..._incompleteForm(context, r),
        ],
      ],
    );
  }

  // =================================================================
  // COMPLETE SERVICE
  // =================================================================

  List<Widget> _completeForm(
    BuildContext context,
    ServiceRequest r,
    AsyncSnapshot<CareSettings> settingsSnap,
    AsyncSnapshot<Subscription?> subSnap,
    AsyncSnapshot<ServicePhoto?> before,
    AsyncSnapshot<ServicePhoto?> after,
  ) {
    final g = context.palette;
    if (settingsSnap.hasError) return [const SizedBox(height: 12), ErrorState(settingsSnap.error)];
    if (!settingsSnap.hasData || (!subSnap.hasData && !subSnap.hasError && subSnap.connectionState == ConnectionState.waiting)) {
      return const [SizedBox(height: 40), LoadingView()];
    }
    final settings = settingsSnap.data!;
    if (!settings.exists) {
      return [
        const SizedBox(height: 12),
        NoticeBox(
          icon: LucideIcons.settings,
          color: AppColors.danger,
          text: tr('The AC Care plan settings are not set up yet. Ask the admin to open the admin app once.'),
        ),
      ];
    }

    final quote = QuoteCalculator.compute(
      input: _charges.input(settings.generalServiceFeeSen),
      context: QuoteContext(
        settings: settings,
        subscription: subSnap.data,
        now: DateTime.now(),
        acId: r.airConditionerId,
        serviceState: ServiceAddress.fromRequest(r.raw).state,
        reService: r.isReService,
      ),
    );
    final plan = settings.plan(quote.planId);
    final gasCheckNeeded = plan != null && plan.gasCheck && _charges.generalQty > 0;
    final problems = _completeProblems(before.data, after.data, gasCheckNeeded);

    return [
      const SizedBox(height: 16),
      // ---------------- photos ----------------
      Text(tr('Service Photos'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(tr('Both photos are required. They are saved to this job as soon as you take them.'), style: TextStyle(color: g.muted)),
      const SizedBox(height: 12),
      BeforeAfterLayout(
        minSideBySide: 620,
        before: _photoSlot(r, PhotoKind.before, before),
        after: _photoSlot(r, PhotoKind.after, after),
      ),
      const SizedBox(height: 24),

      // ---------------- work + condition ----------------
      Text(tr('Work Performed'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 10),
      TextField(
        controller: _workDone,
        enabled: !_isSubmitting,
        maxLines: 4,
        maxLength: 1000,
        decoration: InputDecoration(
          labelText: tr('What did you do? *'),
          hintText: tr('Example: Washed the filters, cleaned the coil and blower, flushed the drain pipe.'),
        ),
      ),
      const SizedBox(height: 12),
      Text(tr('AC Condition'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(tr('Select the condition after completing the service.'), style: TextStyle(color: g.muted)),
      const SizedBox(height: 12),
      for (final p in _parts.entries) _conditionField(p.key, p.value),
      const SizedBox(height: 4),
      TextField(
        controller: _findings,
        enabled: !_isSubmitting,
        maxLines: 3,
        maxLength: 1000,
        decoration: InputDecoration(labelText: tr('Findings *'), hintText: tr('Example: Fan motor bearing is noisy.')),
      ),

      // ---------------- gas check (plans with gas check) ----------------
      if (gasCheckNeeded) ...[
        const SizedBox(height: 16),
        Text(tr('Gas Pressure and Leak Check'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(tr('Included in the customer\'s {plan} for maintenance visits.', {'plan': tr(plan.name)}), style: TextStyle(color: g.muted)),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child: TextField(
                controller: _gasPressure,
                enabled: !_isSubmitting,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: moneyInput,
                decoration: InputDecoration(labelText: tr('Pressure (psi)')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _gasResult,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr('Leak check *')),
                items: [for (final x in _gasResults) DropdownMenuItem(value: x, child: Text(tr(x)))],
                onChanged: _isSubmitting ? null : (v) => setState(() => _gasResult = v),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _gasNote,
          enabled: !_isSubmitting,
          maxLength: 200,
          decoration: InputDecoration(labelText: tr('Gas check note (optional)'), counterText: ''),
        ),
      ],
      const SizedBox(height: 16),

      // ---------------- recommendation ----------------
      Text(tr('Maintenance Recommendation'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(tr('This is shown to the customer in their report.'), style: TextStyle(color: g.muted)),
      const SizedBox(height: 12),
      TextField(
        controller: _recommendation,
        enabled: !_isSubmitting,
        maxLines: 4,
        maxLength: 1000,
        decoration: InputDecoration(
          labelText: tr('Recommendation *'),
          hintText: tr('Example: Clean the air filter every month and schedule the next maintenance in 3 months.'),
        ),
      ),
      const SizedBox(height: 16),

      // ---------------- charges ----------------
      SectionCard(
        title: tr('Final Quotation'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr('Enter the normal prices. Plan benefits are added automatically.'), style: TextStyle(color: g.muted)),
            const SizedBox(height: 12),
            ChargesForm(controller: _charges, settings: settings, enabled: !_isSubmitting),
          ],
        ),
      ),
      const SizedBox(height: 14),
      SectionCard(
        title: tr('What the customer will pay'),
        trailing: quote.planId.isNotEmpty ? PlanBadge(planId: quote.planId, planName: quote.planName) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (subSnap.hasError)
              NoticeBox(
                icon: LucideIcons.circleAlert,
                color: AppColors.danger,
                text: tr('Could not read the customer\'s plan: {error}', {'error': friendlyError(subSnap.error!)}),
              ),
            QuoteBreakdown(quote: quote),
            const SizedBox(height: 8),
            Text(tr('The server checks this calculation again when you submit.'), style: TextStyle(color: g.muted, fontSize: 12)),
          ],
        ),
      ),
      const SizedBox(height: 14),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _confirmed,
        onChanged: _isSubmitting ? null : (v) => setState(() => _confirmed = v ?? false),
        title: Text(tr('I confirm the service is completed and the charges are correct.')),
        controlAffinity: ListTileControlAffinity.leading,
      ),
      if (problems.isNotEmpty) ...[
        const SizedBox(height: 6),
        NoticeBox(icon: LucideIcons.listChecks, color: AppColors.warning, text: problems.map((p) => '• $p').join('\n')),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52)),
        onPressed: (_isSubmitting || problems.isNotEmpty) ? null : () => _submitComplete(r, settings, quote, gasCheckNeeded),
        icon: _isSubmitting
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4))
            : const Icon(LucideIcons.circleCheckBig),
        label: Text(_isSubmitting ? tr('Submitting...') : tr('Submit report and final quotation'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      const SizedBox(height: 24),
    ];
  }

  /// What is still missing (already translated). Empty = can submit.
  List<String> _completeProblems(ServicePhoto? before, ServicePhoto? after, bool gasCheckNeeded) {
    final out = <String>[
      if (!photoReady(before)) tr('Add the {photo} photo.', {'photo': tr(PhotoKind.label(PhotoKind.before))}),
      if (!photoReady(after)) tr('Add the {photo} photo.', {'photo': tr(PhotoKind.label(PhotoKind.after))}),
      if (_uploading.isNotEmpty) tr('Wait until the photos are saved.'),
      if (_workDone.text.trim().isEmpty) tr('Describe the work performed.'),
      if (_findings.text.trim().isEmpty) tr('Enter your findings.'),
      if (_recommendation.text.trim().isEmpty) tr('Enter a maintenance recommendation.'),
      if (gasCheckNeeded && _gasResult == null) tr('Record the gas leak check.'),
      if (gasCheckNeeded && _gasPressure.text.trim().isNotEmpty && parseRM(_gasPressure.text) == null)
        tr('Enter the gas pressure as a number.'),
      for (final p in _charges.numberProblems()) tr(p),
      for (final p in _charges.input(0).problems()) tr(p),
      if (!_confirmed) tr('Tick the box to confirm the service is completed.'),
    ];
    return out.toSet().toList();
  }

  Future<void> _submitComplete(ServiceRequest r, CareSettings settings, Quote quote, bool gasCheckNeeded) async {
    final ok = await confirmDialog(
      context,
      title: tr('Submit report and final quotation?'),
      message: quote.totalSen > 0
          ? tr('{code} will be marked as Completed. The customer will see the report and must pay {total}. You cannot change the report or the charges afterwards.',
              {'code': r.code, 'total': formatRM(quote.totalSen)})
          : tr('{code} will be marked as Completed. There is nothing for the customer to pay. You cannot change the report or the charges afterwards.',
              {'code': r.code}),
      confirmText: tr('Submit'),
    );
    if (!ok || !mounted) return;

    final input = _charges.input(settings.generalServiceFeeSen);
    // Same report format as before (plus the new fields), so the
    // customer's report screen and the admin app keep working.
    // requestId, customerId, technicianId, visitCount and createdAt are
    // added by RequestService.completeService.
    final reportData = <String, dynamic>{
      'service': r.issue,
      'date': formatDateEn(DateTime.now()),
      'workDone': _workDone.text.trim(),
      'findings': _findings.text.trim(),
      'componentConditions': [
        for (final p in _parts.keys)
          {
            'title': p,
            'condition': _condition[p],
            'warning': _condition[p] != 'Good',
          },
      ],
      'partsUsed': [for (final p in input.parts) p.qty > 1 ? '${p.description} × ${p.qty}' : p.description],
      if (gasCheckNeeded)
        'gasCheck': {
          'pressurePsi': _gasPressure.text.trim().isEmpty ? null : (parseRM(_gasPressure.text) ?? 0) / 100,
          'result': _gasResult,
          'leak': _gasResult == 'Leak found',
          'note': _gasNote.text.trim(),
        },
      'recommendation': _recommendation.text.trim(),
    };

    setState(() => _isSubmitting = true);
    Quote? saved;
    final done = await runWithFeedback(context, () async {
      saved = await RequestService.completeService(await Actor.current(), r.id, reportData: reportData, charges: input);
    });
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    final result = saved;
    if (done && result != null) {
      _showDoneDialog(
        icon: LucideIcons.check,
        color: AppColors.success,
        title: tr('Service Completed'),
        message: result.totalSen > 0
            ? tr('{code} is completed. {customer} has been asked to pay {total}.',
                {'code': r.code, 'customer': r.customerName, 'total': formatRM(result.totalSen)})
            : tr('{code} is completed. There is nothing for {customer} to pay.', {'code': r.code, 'customer': r.customerName}),
      );
    }
  }

  Widget _photoSlot(ServiceRequest r, String kind, AsyncSnapshot<ServicePhoto?> photo) {
    return ReportPhotoSlot(
      key: ValueKey('photo-$kind'),
      request: r,
      kind: kind,
      photo: photo,
      enabled: !_isSubmitting,
      onBusyChanged: (busy) {
        if (!mounted) return;
        setState(() => busy ? _uploading.add(kind) : _uploading.remove(kind));
      },
    );
  }

  Widget _conditionField(String title, IconData icon) {
    final g = context.palette;
    final value = _condition[title]!;
    final color = value == 'Good' ? AppColors.success : (value == 'Needs Repair' ? AppColors.danger : AppColors.warning);
    return AppCard(
      hoverEffect: false,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          CircleAvatar(radius: 22, backgroundColor: g.accent.withValues(alpha: 0.14), child: Icon(icon, color: g.accent)),
          const SizedBox(width: 14),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: value,
              // Long choices ("Needs Attention") would not fit a phone.
              isExpanded: true,
              decoration: InputDecoration(labelText: tr(title)),
              items: [
                for (final c in _conditions) DropdownMenuItem(value: c, child: Text(tr(c))),
              ],
              onChanged: _isSubmitting ? null : (v) => setState(() => _condition[title] = v ?? 'Good'),
            ),
          ),
          const SizedBox(width: 10),
          Icon(value == 'Good' ? LucideIcons.circleCheck : LucideIcons.triangleAlert, color: color),
        ],
      ),
    );
  }

  // =================================================================
  // INCOMPLETE SERVICE
  // =================================================================

  List<Widget> _incompleteForm(BuildContext context, ServiceRequest r) {
    final report = _incomplete.report();
    final problems = report.problems().map((p) => tr(p)).toList();
    return [
      const SizedBox(height: 16),
      NoticeBox(
        icon: LucideIcons.info,
        color: AppColors.statusOnHold,
        text: tr('The job will be put On Hold. The customer does not pay now and no free service is used. You continue the same job later with "Resume work".'),
      ),
      const SizedBox(height: 16),
      SectionCard(
        title: tr('Incomplete Service Report'),
        child: IncompleteForm(controller: _incomplete, enabled: !_isSubmitting),
      ),
      if (problems.isNotEmpty) ...[
        const SizedBox(height: 12),
        NoticeBox(icon: LucideIcons.listChecks, color: AppColors.warning, text: problems.map((p) => '• $p').join('\n')),
      ],
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(double.infinity, 52), backgroundColor: AppColors.statusOnHold),
        onPressed: (_isSubmitting || problems.isNotEmpty) ? null : () => _submitIncomplete(r, report),
        icon: _isSubmitting
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
            : const Icon(LucideIcons.circlePause),
        label: Text(_isSubmitting ? tr('Submitting...') : tr('Submit incomplete service report'),
            style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
      const SizedBox(height: 24),
    ];
  }

  Future<void> _submitIncomplete(ServiceRequest r, IncompleteReport report) async {
    final ok = await confirmDialog(
      context,
      title: tr('Put {code} on hold?', {'code': r.code}),
      message: tr('The customer and the admin will be told that the job is not finished: {reason}.', {'reason': tr(report.reason)}),
      confirmText: tr('Submit'),
    );
    if (!ok || !mounted) return;
    setState(() => _isSubmitting = true);
    final photos = [for (final p in _incomplete.photos) (jpeg: p.jpeg, width: p.width, height: p.height)];
    final done = await runWithFeedback(
      context,
      () async => RequestService.markIncomplete(await Actor.current(), r.id, report, photos: photos),
    );
    if (!mounted) return;
    setState(() => _isSubmitting = false);
    if (done) {
      _showDoneDialog(
        icon: LucideIcons.pause,
        color: AppColors.statusOnHold,
        title: tr('Job on hold'),
        message: tr('{code} is on hold. The customer and the admin have been told. Tap "Resume work" in Job Details when you come back.',
            {'code': r.code}),
      );
    }
  }

  void _showDoneDialog({required IconData icon, required Color color, required String title, required String message}) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        icon: CircleAvatar(
          radius: 32,
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(icon, color: color, size: 38),
        ),
        title: Text(title, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
        content: Text(message, textAlign: TextAlign.center, style: const TextStyle(height: 1.5)),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton(
            onPressed: () {
              Navigator.pop(dialogContext);
              // Back to the technician home.
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
            child: Text(tr('Back to Home')),
          ),
        ],
      ),
    );
  }
}
