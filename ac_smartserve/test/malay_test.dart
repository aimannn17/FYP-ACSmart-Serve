import 'dart:io';

import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/features/tracking/ms_tracking.dart';
import 'package:ac_smartserve/i18n/ms_app.dart';
import 'package:flutter_test/flutter_test.dart';

// Checks the Bahasa Melayu translation:
//  - every tr('...') text in this app and in ac_shared has a Malay entry,
//  - no tr('...') uses $variables (they must be {placeholders}),
//  - every Malay entry keeps the same {placeholders} as the English.

final _trLiteral = RegExp(r"""\btr\(\s*'((?:[^'\\]|\\.)*)'""");
final _placeholder = RegExp(r'\{(\w+)\}');

String _unescape(String s) => s
    .replaceAll(r'\n', '\n')
    .replaceAll(r"\'", "'")
    .replaceAll(r'\$', r'$')
    .replaceAll(r'\\', r'\');

Iterable<File> _sources(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart') && !f.path.replaceAll('\\', '/').contains('/i18n/'));

Map<String, List<String>> _usedTexts() {
  final used = <String, List<String>>{};
  for (final dir in ['lib', '../ac_shared/lib']) {
    for (final file in _sources(dir)) {
      for (final m in _trLiteral.allMatches(file.readAsStringSync())) {
        used.putIfAbsent(m.group(1)!, () => []).add(file.path);
      }
    }
  }
  return used;
}

void main() {
  setUpAll(LanguageController.useTestStorage);
  // Same tables main.dart loads.
  Translations.addMalay(malayApp);
  Translations.addMalay(malayTracking);
  final malay = Translations.malay;
  final used = _usedTexts();

  test('tr() texts use {placeholders}, not \$variables', () {
    final bad = used.keys.where((k) => RegExp(r'(?<!\\)\$').hasMatch(k)).toList();
    expect(bad, isEmpty, reason: 'Use tr(\'Hello {name}\', {\'name\': x}) instead of \$x:\n${bad.join('\n')}');
  });

  test('every tr() text has a Malay translation', () {
    final missing = [
      for (final e in used.entries)
        if (!malay.containsKey(_unescape(e.key))) '${e.key}   (${e.value.first})',
    ];
    expect(missing, isEmpty, reason: '${missing.length} texts have no Malay yet:\n${missing.join('\n')}');
  });

  // Texts that reach tr() as a value, not as a tr('...') literal, so the
  // scan above cannot see them (address checks, photo labels, chips,
  // saved timeline / notification texts).
  test('texts passed to tr() as values have Malay', () {
    const long = 'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';
    // A quotation with every kind of charge and every plan benefit, so
    // all its line labels are checked.
    const quote = Quote(
      input: QuoteInput(
        generalQty: 1,
        generalUnitSen: 8000,
        labourSen: 5000,
        parts: [QuotePart(description: 'Capacitor', qty: 1, unitSen: 4500)],
        gasSen: 6000,
        otherSen: 1000,
        otherNote: 'Bracket',
        transportApplies: true,
      ),
      generalSen: 8000,
      partsSen: 4500,
      transportSen: 3000,
      planId: PlanIds.premium,
      planName: 'Premium Care',
      discountPercent: 15,
      eligibleSen: 9500,
      discountSen: 1425,
      freeService: true,
      coveredGeneralSen: 8000,
      yearKey: '2026-01-01',
      reService: true,
      coveredWorkmanshipSen: 5000,
      transportWaivedSen: 3000,
      acId: 'ac1',
      reServiceDays: 30,
      notes: [],
    );
    final values = {
      ...ServiceAddress.empty.problems().values,
      ...const ServiceAddress(unit: long, street: 'Jalan 1', postcode: '123', city: 'Kajang', state: 'Nowhere').problems().values,
      PhotoKind.label(PhotoKind.before),
      PhotoKind.label(PhotoKind.after),
      'Map pin', 'Uploading', 'Not saved', 'Required', 'Waiting for internet', 'Take again', 'Saved',
      'No photo', 'No photo yet', 'Service address', 'Location',
      'Address changed', 'New address for {code}',
      // ---- AC Care plans, quotations, return visits (2026 update) ----
      // Statuses: request, payment, quotation, plan.
      ...RequestStatus.all,
      'Rescheduled',
      // (QuoteStatus uses the same texts as RequestPayment.)
      RequestPayment.pending, RequestPayment.processing, RequestPayment.paid, RequestPayment.failed, RequestPayment.none,
      for (final s in PaymentState.all) PaymentState.label(s),
      RequestPayment.refunded,
      SubscriptionStatus.active, SubscriptionStatus.expired, SubscriptionStatus.cancelled,
      // How a payment was made (PaymentRecord.methodLabel).
      ...manualPaymentMethods,
      'Recorded by admin', 'Debit / Credit Card', 'Online Banking (FPX)', 'ToyyibPay',
      // Plans: names, benefit lines, terms (titles and default wording).
      'AC Care', 'AC Care plan', 'Your plan',
      for (final p in CareSettings.defaults.ordered) p.name,
      for (final p in CareSettings.defaults.ordered)
        for (final b in p.benefits(CareSettings.defaults)) b.text,
      for (final s in CareTerms.defaults.sections) ...[s.key, s.value],
      // Quotation lines and the notes about plan benefits.
      for (final l in [...quote.lines, ...quote.benefitLines]) l.label,
      'The plan is waiting for the admin to update it, so no plan benefits were applied.',
      'The customer\'s plan is not active, so no plan benefits were applied.',
      'This job is not linked to an AC unit, so no free service could be used.',
      'This AC unit is not covered by the plan, so the general service is charged.',
      'No free general services are left for this AC unit this year.',
      'One free general service from the plan was used for this AC unit.',
      'Workmanship re-service: labour and service charges are covered.',
      'The address is outside the free transport area, so the transport fee is charged.',
      // Problems in the technician's forms (shown with tr(problem)).
      for (final p in const [
        QuotePart(description: '', qty: 1, unitSen: 0),
        QuotePart(description: long, qty: 1, unitSen: 0),
        QuotePart(description: 'Fan motor', qty: 0, unitSen: 0),
        QuotePart(description: 'Fan motor', qty: 1, unitSen: -1),
      ])
        p.problem()!,
      ...QuoteInput(
        generalQty: 11,
        labourSen: -1,
        labourNote: long,
        otherSen: 100,
        parts: List.filled(9, const QuotePart(description: 'Fan motor', qty: 1, unitSen: 100)),
      ).problems(),
      'Enter amounts like 45 or 45.50.',
      ...const IncompleteReport(reason: '').problems(),
      ...const IncompleteReport(reason: 'Other').problems(),
      ...IncompleteReport(reason: partsReasons.first, progress: 'Checked the compressor').problems(),
      ...IncompleteReport(
        reason: incompleteReasons.last,
        missingParts: List.filled(11, const MissingPart(name: '', qty: 100)),
        progress: 'x' * 1001,
        expectedReturnAt: DateTime(2000),
      ).problems(),
      // Choices: why a visit is not finished, gas leak check results.
      ...incompleteReasons,
      'No leak found', 'Leak found', 'Could not be checked',
      // Timeline actions saved by RequestService / BillingService.
      'Service incomplete – on hold', 'Expected return date changed', 'Return visit scheduled', 'Work resumed',
      'Completed – report and final quotation submitted', 'Payment received',
      // Notification titles ({code} is put back by AppNotification.shownTitle).
      '{code} is on hold', '{code} on hold – return visit needed', '{code}: new expected return date',
      'Return visit for {code}', '{code}: work resumed', '{code} is now On Hold', 'Payment received for {code}',
      'Subscription activated', 'Subscription cancelled', 'Subscription expired', 'Subscription renewal soon',
      // ⋮ menu labels and page names (RoleShell shows them with tr()).
      'My Service Requests', 'My Subscription', 'Payment History', 'Service History', 'Profile and Settings',
      'My Assigned Jobs', 'Service Reports', 'Notifications', 'Logout',
      // Customer bottom tabs, tab sections, AC connection and cooling level labels.
      'Home', 'My AC', 'Services', 'History', 'Profile', 'Payments', 'Ratings',
      'Online', 'Offline', 'Not connected', 'Simulated', 'Strong', 'Medium', 'Comfort', 'Light', 'No plan',
    };
    expect(values.length, greaterThan(20));
    final missing = values.where((v) => !malay.containsKey(v)).toList();
    expect(missing, isEmpty, reason: missing.join('\n'));
  });

  test('Malay keeps the same {placeholders}', () {
    final wrong = <String>[];
    malay.forEach((en, ms) {
      final a = _placeholder.allMatches(en).map((m) => m.group(1)).toSet();
      final b = _placeholder.allMatches(ms).map((m) => m.group(1)).toSet();
      if (a.length != b.length || !a.containsAll(b)) wrong.add('$en  ->  $ms');
    });
    expect(wrong, isEmpty, reason: wrong.join('\n'));
  });

  test('tr() switches language and fills placeholders', () async {
    await LanguageController.instance.set(AppLanguage.english);
    expect(tr('Cancel {code}?', {'code': 'SR-1042'}), 'Cancel SR-1042?');
    await LanguageController.instance.set(AppLanguage.malay);
    expect(tr('A text nobody translated'), 'A text nobody translated');
    await LanguageController.instance.set(AppLanguage.english);
  });
}
