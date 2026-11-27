import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/modules/service_requests/request_widgets.dart';
import 'package:ac_smartserve/shared/server_call.dart';
import 'package:ac_smartserve/shared/care_helpers.dart';

// Payments: list tile, receipt, recording money received, and refunds.

/// One payment in a list. Tap to see the receipt.
class PaymentTile extends StatelessWidget {
  const PaymentTile({super.key, required this.payment, this.duplicateOf = '', this.dense = false});

  final PaymentRecord payment;

  /// Set when this is a second payment for an already-paid job.
  final String duplicateOf;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = payment;
    final g = context.palette;
    final color = paymentStateColor(p.status);
    final details = [
      p.isManual ? 'Recorded by admin (${p.methodLabel})' : '${p.gateway} • ${p.methodLabel}',
      'Receipt ${p.receiptNo}',
      if (p.reference.isNotEmpty) 'Ref ${p.reference}',
      if (p.billCode.isNotEmpty) 'Bill ${p.billCode}',
      if (p.when != null) formatDateTime(p.when!),
    ].join('  •  ');

    return AppCard(
      radius: 12,
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.all(dense ? 10 : 14),
      onTap: () => showPaymentReceipt(context, p, duplicateOf: duplicateOf),
      child: Row(
        children: [
          CircleAvatar(
            radius: dense ? 16 : 20,
            backgroundColor: color.withValues(alpha: 0.15),
            child: Icon(paymentStateIcon(p.status), color: color, size: dense ? 18 : 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      dense ? formatRM(p.amountSen) : '${p.title}  •  ${p.customerName}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    StatusBadge(PaymentState.label(p.status), color: color),
                    if (p.sandbox) testPaymentChip,
                    if (duplicateOf.isNotEmpty) duplicatePaymentChip,
                  ],
                ),
                const SizedBox(height: 3),
                Text(details, style: TextStyle(color: g.muted, fontSize: 12)),
                if (p.endedUnpaid && p.error.isNotEmpty)
                  Text(p.error, style: TextStyle(color: paymentStateColor(p.status), fontSize: 12)),
              ],
            ),
          ),
          if (!dense) ...[
            const SizedBox(width: 10),
            Text(formatRM(p.amountSen), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ],
        ],
      ),
    );
  }
}

/// The receipt of one payment.
Future<void> showPaymentReceipt(BuildContext context, PaymentRecord p, {String duplicateOf = ''}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text('Receipt ${p.receiptNo}')),
          StatusBadge(PaymentState.label(p.status), color: paymentStateColor(p.status)),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p.sandbox) ...[
                const NoticeBox(
                  icon: LucideIcons.flaskConical,
                  color: AppColors.statusRefunded,
                  text: 'Test payment: this was paid in the ToyyibPay sandbox. No real money was received.',
                ),
                const SizedBox(height: 8),
              ],
              if (duplicateOf.isNotEmpty) ...[
                NoticeBox(
                  icon: LucideIcons.copy,
                  color: AppColors.danger,
                  text:
                      'Duplicate – refund needed: this job was already paid (first payment AC-'
                      '${duplicateOf.length > 8 ? duplicateOf.substring(0, 8).toUpperCase() : duplicateOf.toUpperCase()}). '
                      'Refund this amount to the customer outside the app (for example in ToyyibPay or by bank transfer).',
                ),
                const SizedBox(height: 8),
              ],
              InfoRow(icon: LucideIcons.banknote, label: 'Amount', value: formatRM(p.amountSen)),
              InfoRow(icon: LucideIcons.user, label: 'Customer', value: p.customerName),
              InfoRow(
                icon: p.isService ? LucideIcons.wrench : LucideIcons.crown,
                label: 'For',
                value: p.isService
                    ? 'Service ${p.requestCode}'
                    : '${p.plan.isEmpty ? 'AC Care plan' : p.plan} (${p.unitCount} AC unit${p.unitCount == 1 ? '' : 's'})',
              ),
              InfoRow(icon: LucideIcons.landmark, label: 'Gateway', value: p.gateway),
              InfoRow(icon: LucideIcons.creditCard, label: 'Method', value: p.methodLabel),
              InfoRow(icon: LucideIcons.receiptText, label: 'Receipt no.', value: p.receiptNo),
              if (p.reference.isNotEmpty) InfoRow(icon: LucideIcons.tag, label: 'Reference', value: p.reference),
              if (p.billCode.isNotEmpty) InfoRow(icon: LucideIcons.qrCode, label: 'Bill code', value: p.billCode),
              if (p.invoiceNo.isNotEmpty) InfoRow(icon: LucideIcons.hash, label: 'Invoice no.', value: p.invoiceNo),
              if (p.createdAt != null) InfoRow(icon: LucideIcons.clock, label: 'Started', value: formatDateTime(p.createdAt!)),
              if (p.paidAt != null) InfoRow(icon: LucideIcons.calendarCheck, label: 'Paid', value: formatDateTime(p.paidAt!)),
              if (p.recordedByName.isNotEmpty)
                InfoRow(icon: LucideIcons.shieldUser, label: 'Recorded by', value: p.recordedByName),
              if (p.transactionId.isNotEmpty)
                InfoRow(icon: LucideIcons.ticket, label: 'Transaction ID', value: p.transactionId),
              InfoRow(icon: LucideIcons.fingerprintPattern, label: 'Payment ID', value: p.id),
              if (p.error.isNotEmpty)
                InfoRow(icon: LucideIcons.circleAlert, label: 'Problem', value: p.error, valueColor: paymentStateColor(p.status)),
              if (p.isRefunded) ...[
                const SizedBox(height: 8),
                NoticeBox(
                  icon: LucideIcons.undo2,
                  color: AppColors.statusRefunded,
                  text: [
                    'Refunded${p.refundedAt == null ? '' : ' on ${formatDateTime(p.refundedAt!)}'}'
                        '${p.refundedByName.isEmpty ? '' : ' by ${p.refundedByName}'}.',
                    if (p.refundReference.isNotEmpty) 'Reference: ${p.refundReference}.',
                    if (p.refundNote.isNotEmpty) p.refundNote,
                  ].join(' '),
                ),
              ],
              if (p.isPaid && !p.isManual) ...[
                const SizedBox(height: 8),
                Text(
                  'Verified with ToyyibPay by the payment server. It cannot be changed here.',
                  style: TextStyle(color: ctx.palette.muted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (p.isPaid)
          TextButton.icon(
            onPressed: () async {
              final done = await recordRefund(ctx, p);
              if (done && ctx.mounted) Navigator.pop(ctx);
            },
            icon: const Icon(LucideIcons.undo2, size: 18),
            label: const Text('Record refund'),
          ),
        if (p.isService && p.requestId.isNotEmpty)
          TextButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              showRequestDetails(context, p.requestId);
            },
            icon: const Icon(LucideIcons.externalLink, size: 18),
            label: const Text('Open request'),
          ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
      ],
    ),
  );
}

// ---------------- record money received for a job ----------------

/// Asks how the customer paid, then records it with
/// BillingService.recordServicePayment. Shows the result.
Future<void> recordServicePayment(BuildContext context, Quotation q) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RecordServicePaymentDialog(quotation: q),
  );
  if (ok == true && context.mounted) {
    showSnack(context, 'Payment of ${formatRM(q.totalSen)} recorded for ${q.requestCode}. The customer was notified.');
  }
}

class _RecordServicePaymentDialog extends StatefulWidget {
  const _RecordServicePaymentDialog({required this.quotation});
  final Quotation quotation;

  @override
  State<_RecordServicePaymentDialog> createState() => _RecordServicePaymentDialogState();
}

class _RecordServicePaymentDialogState extends State<_RecordServicePaymentDialog> {
  final _reference = TextEditingController();
  String? _method;
  bool _received = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final q = widget.quotation;
    if (_method == null) {
      setState(() => _error = 'Choose how the customer paid.');
      return;
    }
    if (!_received) {
      setState(() => _error = 'Tick the box to confirm you really received the money.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final admin = await Actor.current();
      await BillingService.recordServicePayment(
        admin,
        requestId: q.requestId.isNotEmpty ? q.requestId : q.id,
        method: _method!,
        reference: _reference.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.quotation;
    final g = context.palette;
    final amount = formatRM(q.totalSen);
    return AlertDialog(
      title: const Text('Record payment received'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${q.requestCode}  •  ${q.customerName}', style: TextStyle(color: g.muted)),
              const SizedBox(height: 6),
              Text(amount, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                'Only use this when the customer paid you directly (not through the app). '
                'Online payments are recorded automatically.',
                style: TextStyle(color: g.muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              const Text('How did the customer pay?', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in manualPaymentMethods)
                    ChoiceChip(
                      label: Text(m),
                      selected: _method == m,
                      onSelected: _busy ? null : (_) => setState(() => _method = m),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reference,
                enabled: !_busy,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Reference (optional)',
                  hintText: 'e.g. bank transfer reference or receipt book number',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _received,
                onChanged: _busy ? null : (v) => setState(() => _received = v == true),
                title: Text('I really received $amount from the customer.'),
              ),
              if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _busy || _method == null || !_received ? null : _submit,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(LucideIcons.check, size: 18),
          label: Text('Record $amount'),
        ),
      ],
    );
  }
}

// ---------------- refund (money returned outside the app) ----------------

/// Asks for the refund reference, then the payment server marks the
/// payment Refunded (and a job payment's request 'Refunded'). The admin
/// can never mark anything paid here. Returns true when it was saved.
Future<bool> recordRefund(BuildContext context, PaymentRecord p) async {
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RefundDialog(payment: p),
  );
  if (ok == true && context.mounted) {
    showSnack(context, 'Refund of ${formatRM(p.amountSen)} recorded. The customer was notified.');
  }
  return ok == true;
}

class _RefundDialog extends StatefulWidget {
  const _RefundDialog({required this.payment});
  final PaymentRecord payment;

  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  final _reference = TextEditingController();
  final _note = TextEditingController();
  bool _returned = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_reference.text.trim().isEmpty) {
      setState(() => _error = 'Enter the refund reference.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await callServer('recordRefund', {
        'paymentId': widget.payment.id,
        'reference': _reference.text.trim(),
        'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.payment;
    final g = context.palette;
    final amount = formatRM(p.amountSen);
    final effect = p.duplicateOf.isNotEmpty
        ? 'This is a duplicate payment: only this record changes.'
        : p.isService
            ? 'The job ${p.requestCode} will show "Refunded" and cannot be paid online again.'
            : 'The plan is NOT changed. If the plan should stop, cancel it in Subscriptions.';
    return AlertDialog(
      title: const Text('Record refund'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${p.title}  •  ${p.customerName}', style: TextStyle(color: g.muted)),
              const SizedBox(height: 6),
              Text(amount, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(
                'ToyyibPay has no refund button in this app. Return the money first '
                '(ToyyibPay dashboard or bank transfer), then record it here. $effect',
                style: TextStyle(color: g.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _reference,
                enabled: !_busy,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Refund reference', hintText: 'bank or ToyyibPay reference'),
              ),
              TextField(
                controller: _note,
                enabled: !_busy,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Note (optional)'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _returned,
                onChanged: _busy ? null : (v) => setState(() => _returned = v == true),
                title: Text('I already returned $amount to the customer.'),
              ),
              if (_error != null) Text(_error!, style: const TextStyle(color: AppColors.danger)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _busy || !_returned ? null : _submit,
          icon: _busy
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(LucideIcons.undo2),
          label: const Text('Record refund'),
        ),
      ],
    );
  }
}
