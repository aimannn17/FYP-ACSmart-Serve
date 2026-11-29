import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/payments/receipt_pdf.dart';

import 'payment_webview.dart';
import 'toyyib_demo.dart';

// =====================================================
// PAYMENTS (customer)  – ToyyibPay through our Cloud Functions
//
// 1. "Pay" asks the payment server for a bill:
//      createToyyibBill  -> one month of an AC Care plan
//      createServiceBill -> the final quotation of a completed job
//    The AMOUNT is decided on the server (plan price x units, or the
//    saved quotation total), never by this app.
// 2. The ToyyibPay page opens in the browser; the customer pays.
// 3. PaymentStatusScreen watches payments/{id}. Only the SERVER marks it
//    'paid', after asking ToyyibPay itself; this app cannot (security
//    rules). Pressing a button here never makes anything "paid".
// Test payments (ToyyibPay sandbox) are always labelled as tests.
// =====================================================

/// Our Cloud Functions run in Singapore (closest to Malaysia).
FirebaseFunctions get paymentFunctions => FirebaseFunctions.instanceFor(region: 'asia-southeast1');

/// Turns server errors into a short sentence for the customer.
String paymentError(Object e) {
  if (e is FirebaseFunctionsException) {
    if (e.code == 'not-found' && (e.message == null || e.message == 'NOT FOUND')) {
      return tr('The payment server is not set up yet (Cloud Function not deployed).');
    }
    if (e.code == 'internal' && (e.message == null || e.message == 'INTERNAL')) {
      return tr('The payment server is not set up yet (Cloud Function not deployed).');
    }
    return e.message ?? tr('Payment server error ({code}).', {'code': e.code});
  }
  return friendlyError(e);
}

/// Opens ToyyibPay inside the app; the page closes itself after Success/Failed.
Future<bool> openPaymentPage(BuildContext context, String url) => openPaymentInApp(context, url);

/// 'fpx' = online banking, 'card' = debit / credit card.
class PaymentMethodPicker extends StatelessWidget {
  const PaymentMethodPicker({super.key, required this.value, required this.onChanged, this.enabled = true});

  final String value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _option(context, 'fpx', tr('Online Banking (FPX)'), LucideIcons.landmark),
        const SizedBox(height: 10),
        _option(context, 'card', tr('Debit / Credit Card'), LucideIcons.creditCard),
      ],
    );
  }

  Widget _option(BuildContext context, String v, String title, IconData icon) {
    final g = context.palette;
    final selected = value == v;
    return AppCard(
      padding: const EdgeInsets.all(16),
      radius: 16,
      color: selected ? g.accent.withValues(alpha: 0.12) : null,
      onTap: enabled ? () => onChanged(v) : null,
      child: Row(
        children: [
          Icon(icon, color: selected ? g.accent : g.muted),
          const SizedBox(width: 14),
          Expanded(child: Text(title, style: TextStyle(fontWeight: selected ? FontWeight.w600 : FontWeight.w500))),
          Icon(selected ? LucideIcons.circleDot : LucideIcons.circle, color: selected ? g.accent : g.muted),
        ],
      ),
    );
  }
}

/// Asks the server for a bill, opens ToyyibPay and shows the waiting
/// screen. [function] is 'createToyyibBill' or 'createServiceBill'.
/// Returns false (after showing why) when no bill could be made.
Future<bool> startPayment(
  BuildContext context, {
  required String function,
  required Map<String, dynamic> data,
  required String title,
  required String kind,
}) async {
  try {
    // Demo mode (sandbox, no Cloud Functions): see toyyib_demo.dart.
    final Map<String, dynamic> bill = ToyyibDemo.enabled
        ? await ToyyibDemo.createBill(function, data)
        : (await paymentFunctions.httpsCallable(function).call<Map<String, dynamic>>(data)).data;
    final paymentId = bill['paymentId'] as String;
    final paymentUrl = bill['paymentUrl'] as String;
    final opened = await openPaymentPage(context, paymentUrl);
    if (!context.mounted) return true;
    if (!opened) showSnack(context, tr('Could not open the browser. Use "Open payment page" on the next screen.'), error: true);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PaymentStatusScreen(paymentId: paymentId, title: title, paymentUrl: paymentUrl, kind: kind),
      ),
    );
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, tr('Payment could not be started: {error}', {'error': paymentError(e)}), error: true);
    return false;
  }
}

// =====================================================
// WAITING FOR THE SERVER TO CONFIRM
// =====================================================

class PaymentStatusScreen extends StatefulWidget {
  const PaymentStatusScreen({
    super.key,
    required this.paymentId,
    required this.title,
    required this.paymentUrl,
    required this.kind,
  });

  final String paymentId;

  /// What is being paid, e.g. "Standard Care" or "SR-1042".
  final String title;
  final String paymentUrl;

  /// PaymentKind.subscription or PaymentKind.service.
  final String kind;

  @override
  State<PaymentStatusScreen> createState() => _PaymentStatusScreenState();
}

class _PaymentStatusScreenState extends State<PaymentStatusScreen> with WidgetsBindingObserver {
  late final Stream<PaymentRecord?> _stream = BillingService.watchPayment(widget.paymentId);
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Back from the in-app payment page: ask ToyyibPay straight away.
    WidgetsBinding.instance.addPostFrameCallback((_) => _check(quiet: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // When the customer comes back from the browser, ask the server to
  // check with ToyyibPay (in case ToyyibPay's own message is slow).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check(quiet: true);
  }

  Future<void> _check({bool quiet = false}) async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final status = ToyyibDemo.enabled
          ? await ToyyibDemo.check(widget.paymentId)
          : (await paymentFunctions.httpsCallable('checkToyyibPayment').call<Map<String, dynamic>>({'paymentId': widget.paymentId}))
              .data['status'];
      if (!quiet && mounted && status == 'pending') {
        showSnack(context, tr('ToyyibPay has not received the payment yet.'));
      }
    } catch (e) {
      if (!quiet && mounted) showSnack(context, paymentError(e), error: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PaymentRecord?>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return AppPage(title: tr('Payment'), body: ErrorState(snap.error));
        if (!snap.hasData) return AppPage(title: tr('Payment'), body: const LoadingView());
        final p = snap.data!;
        if (p.isPaid) return ReceiptScreen(paymentId: p.id, justPaid: true);
        return AppPage(
          title: tr('Payment'),
          body: p.endedUnpaid ? _failed(p) : _waiting(p),
        );
      },
    );
  }

  Widget _waiting(PaymentRecord p) {
    final g = context.palette;
    return PageBody(
      maxWidth: 600,
      children: [
        const SizedBox(height: 30),
        const Center(child: SizedBox(width: 56, height: 56, child: CircularProgressIndicator())),
        const SizedBox(height: 25),
        Text(tr('Processing payment'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Text(
          tr('Finish paying {amount} for {what} on the ToyyibPay page, then come back here. This page updates by itself when ToyyibPay confirms.',
              {'amount': formatRM(p.amountSen), 'what': tr(widget.title)}),
          textAlign: TextAlign.center,
          style: TextStyle(color: g.muted, height: 1.5),
        ),
        if (p.sandbox) ...[
          const SizedBox(height: 16),
          NoticeBox(text: tr('Test mode (ToyyibPay sandbox): no real money is taken.')),
        ],
        const SizedBox(height: 30),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: const Icon(LucideIcons.externalLink),
          label: Text(tr('Open payment page')),
          onPressed: () async {
            await openPaymentPage(context, widget.paymentUrl);
            _check(quiet: true);
          },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: _checking
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(LucideIcons.refreshCw),
          label: Text(tr('Check payment')),
          onPressed: _checking ? null : _check,
        ),
      ],
    );
  }

  Widget _failed(PaymentRecord p) {
    final g = context.palette;
    final what = widget.kind == PaymentKind.service ? tr('The job is still unpaid.') : tr('Your plan was not changed.');
    return PageBody(
      maxWidth: 600,
      children: [
        const SizedBox(height: 30),
        Center(
          child: CircleAvatar(
            radius: 52,
            backgroundColor: AppColors.danger.withValues(alpha: 0.15),
            child: const Icon(LucideIcons.x, color: AppColors.danger, size: 58),
          ),
        ),
        const SizedBox(height: 25),
        Text(tr('Payment not completed'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Text(
          '${p.error.isEmpty ? tr('The payment did not go through.') : tr(p.error)}\n$what',
          textAlign: TextAlign.center,
          style: TextStyle(color: g.muted, height: 1.5),
        ),
        const SizedBox(height: 30),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Try again')),
        ),
      ],
    );
  }
}

// =====================================================
// RECEIPT
// =====================================================

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen({super.key, required this.paymentId, this.justPaid = false});

  final String paymentId;

  /// Opened right after the server confirmed the payment.
  final bool justPaid;

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: tr('Receipt'),
      body: StreamBuilder<PaymentRecord?>(
        stream: BillingService.watchPayment(paymentId),
        builder: (context, snap) {
          if (snap.hasError) return ErrorState(snap.error);
          if (!snap.hasData) {
            return snap.connectionState == ConnectionState.waiting
                ? const LoadingView()
                : EmptyState(icon: LucideIcons.receiptText, title: tr('Receipt not found'));
          }
          return _receipt(context, snap.data!);
        },
      ),
    );
  }

  Widget _receipt(BuildContext context, PaymentRecord p) {
    final g = context.palette;
    final paid = p.isPaid;
    return PageBody(
      maxWidth: 600,
      children: [
        if (justPaid && paid) ...[
          const SizedBox(height: 10),
          Center(
            child: CircleAvatar(
              radius: 44,
              backgroundColor: AppColors.success.withValues(alpha: 0.15),
              child: const Icon(LucideIcons.check, color: AppColors.success, size: 50),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr('Payment Successful!'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
            p.isService
                ? tr('Payment for {code} is confirmed.', {'code': p.requestCode})
                : tr('Your {plan} plan is now active.', {'plan': tr(p.plan)}),
            textAlign: TextAlign.center,
            style: TextStyle(color: g.muted),
          ),
          const SizedBox(height: 18),
        ],
        SectionCard(
          title: p.isService ? tr('Service payment') : tr('Subscription payment'),
          trailing: StatusBadge(PaymentState.label(p.status), color: PaymentState.color(p.status)),
          child: Column(
            children: [
              Text(formatRM(p.amountSen), style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: g.accent)),
              const SizedBox(height: 12),
              InfoRow(icon: LucideIcons.receiptText, label: tr('Receipt no.'), value: p.receiptNo),
              InfoRow(
                icon: p.isService ? LucideIcons.wrench : LucideIcons.crown,
                label: tr('For'),
                value: p.isService
                    ? tr('Service {code}', {'code': p.requestCode})
                    : (p.unitCount > 1
                        ? tr('{plan}, {n} AC units, 1 month', {'plan': tr(p.plan), 'n': p.unitCount})
                        : tr('{plan}, 1 month', {'plan': tr(p.plan)})),
              ),
              InfoRow(icon: LucideIcons.user, label: tr('Customer'), value: p.customerName),
              InfoRow(icon: LucideIcons.banknote, label: tr('Paid with'), value: tr(p.methodLabel)),
              if (p.transactionId.isNotEmpty)
                InfoRow(icon: LucideIcons.ticket, label: tr('Transaction ID'), value: p.transactionId),
              if (p.billCode.isNotEmpty) InfoRow(icon: LucideIcons.tag, label: tr('ToyyibPay bill'), value: p.billCode),
              if (p.reference.isNotEmpty) InfoRow(icon: LucideIcons.tag, label: tr('Reference'), value: p.reference),
              if (p.paidAt != null) InfoRow(icon: LucideIcons.calendarCheck, label: tr('Paid on'), value: formatDateTime(p.paidAt!)),
              if (p.paidAt == null && p.createdAt != null)
                InfoRow(icon: LucideIcons.calendar, label: tr('Started'), value: formatDateTime(p.createdAt!)),
              if (p.isManual && p.recordedByName.isNotEmpty)
                InfoRow(icon: LucideIcons.shieldUser, label: tr('Recorded by'), value: p.recordedByName),
            ],
          ),
        ),
        if (p.sandbox) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.flaskConical,
            color: AppColors.warning,
            text: tr('Test payment (ToyyibPay sandbox). No real money was taken.'),
          ),
        ],
        if (p.endedUnpaid && p.error.isNotEmpty) ...[
          const SizedBox(height: 12),
          NoticeBox(icon: LucideIcons.circleAlert, color: PaymentState.color(p.status), text: tr(p.error)),
        ],
        if (p.isRefunded) ...[
          const SizedBox(height: 12),
          NoticeBox(
            icon: LucideIcons.undo2,
            color: AppColors.statusRefunded,
            text: p.refundedAt == null
                ? tr('This payment was refunded to you.')
                : tr('This payment was refunded to you on {date}.', {'date': formatDateTime(p.refundedAt!)}),
          ),
        ],
        const SizedBox(height: 20),
        if (paid || p.isRefunded) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: () => shareReceiptPdf(context, p),
            icon: const Icon(LucideIcons.download),
            label: Text(tr('Download receipt')),
          ),
          const SizedBox(height: 10),
        ],
        if (justPaid)
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => Navigator.popUntil(context, (route) => route.isFirst),
            child: Text(tr('Done')),
          ),
      ],
    );
  }
}

// =====================================================
// PAYMENT HISTORY (shell page)
// Service payments and subscription payments are kept apart.
// =====================================================

class PaymentHistoryPage extends StatefulWidget {
  const PaymentHistoryPage({super.key, required this.uid, this.initialKind = PaymentKind.service});

  final String uid;
  final String initialKind;

  @override
  State<PaymentHistoryPage> createState() => _PaymentHistoryPageState();
}

class _PaymentHistoryPageState extends State<PaymentHistoryPage> {
  late final Stream<List<PaymentRecord>> _stream = BillingService.paymentsForCustomer(widget.uid);
  late String _kind = widget.initialKind;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PaymentRecord>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error);
        if (!snap.hasData) return const LoadingView();
        final all = snap.data!;
        final service = all.where((p) => p.isService).toList();
        final plans = all.where((p) => !p.isService).toList();
        final shown = _kind == PaymentKind.service ? service : plans;
        return PageBody(
          children: [
            PageHeader(title: tr('Payment History'), subtitle: tr('Your receipts. Service payments and plan payments are kept apart.')),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: PaymentKind.service,
                  icon: const Icon(LucideIcons.wrench),
                  label: Text(tr('Services ({n})', {'n': service.length})),
                ),
                ButtonSegment(
                  value: PaymentKind.subscription,
                  icon: const Icon(LucideIcons.crown),
                  label: Text(tr('Subscription ({n})', {'n': plans.length})),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 14),
            if (shown.isEmpty)
              EmptyState(
                icon: LucideIcons.receiptText,
                title: tr('No payments yet'),
                message: _kind == PaymentKind.service
                    ? tr('When you pay for a completed job, the receipt appears here.')
                    : tr('When you pay for an AC Care plan, the receipt appears here.'),
              )
            else
              for (final p in shown) PaymentTile(payment: p),
          ],
        );
      },
    );
  }
}

class PaymentTile extends StatelessWidget {
  const PaymentTile({super.key, required this.payment});
  final PaymentRecord payment;

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final p = payment;
    final color = PaymentState.color(p.status);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ReceiptScreen(paymentId: p.id))),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: color.withValues(alpha: 0.14),
            child: Icon(p.isService ? LucideIcons.wrench : LucideIcons.crown, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.isService ? tr('Service {code}', {'code': p.requestCode}) : tr(p.plan.isEmpty ? 'AC Care plan' : p.plan),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                Text(
                  [
                    if (p.when != null) formatDateTime(p.when!),
                    tr(p.methodLabel),
                    if (p.sandbox) tr('Test payment'),
                  ].join(' • '),
                  style: TextStyle(color: g.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(formatRM(p.amountSen), style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              StatusBadge(PaymentState.label(p.status), color: color),
            ],
          ),
        ],
      ),
    );
  }
}
