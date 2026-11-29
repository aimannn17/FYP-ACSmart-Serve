import 'dart:typed_data';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart' show BuildContext;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

// =====================================================
// RECEIPT AS A PDF ("Download receipt")
// Made on the phone from the payment record the server wrote, so it
// always matches what the app shows. Only paid (or refunded) payments
// have a receipt. The phone's share sheet lets the customer save it to
// Files / Drive, print it or send it.
// =====================================================

/// Builds the receipt. Plain Dart, so it can be tested.
Future<Uint8List> buildReceiptPdf(PaymentRecord p) async {
  final doc = pw.Document(title: 'Receipt ${p.receiptNo}', author: 'AC Smart Serve');
  final what = p.isService
      ? 'Service ${p.requestCode}'
      : '${p.plan.isEmpty ? 'AC Care plan' : p.plan}, ${p.unitCount} AC unit${p.unitCount == 1 ? '' : 's'}, 1 month';
  final rows = <List<String>>[
    ['Receipt no.', p.receiptNo],
    if (p.transactionId.isNotEmpty) ['Transaction ID', p.transactionId],
    ['Payment ID', p.id],
    ['Customer', p.customerName],
    ['For', what],
    ['Payment type', p.isService ? 'Service (Digital Service Report)' : 'Subscription'],
    ['Paid with', p.methodLabel],
    if (p.billCode.isNotEmpty) ['ToyyibPay bill', p.billCode],
    if (p.reference.isNotEmpty) ['Reference', p.reference],
    if (p.paidAt != null) ['Paid on', formatDateTimeEn(p.paidAt!)],
    ['Status', PaymentState.label(p.status)],
    if (p.isRefunded && p.refundedAt != null) ['Refunded on', formatDateTimeEn(p.refundedAt!)],
  ];

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text('AC Smart Serve', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800)),
          pw.Text('Official payment receipt', style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
          pw.SizedBox(height: 24),
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(color: PdfColors.blue50, borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('Amount paid', style: const pw.TextStyle(fontSize: 14)),
                pw.Text(formatRM(p.amountSen), style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold)),
              ],
            ),
          ),
          pw.SizedBox(height: 20),
          pw.Table(
            columnWidths: const {0: pw.FixedColumnWidth(140), 1: pw.FlexColumnWidth()},
            border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
            children: [
              for (final r in rows)
                pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 7),
                      child: pw.Text(r[0], style: const pw.TextStyle(color: PdfColors.grey700)),
                    ),
                    pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 7), child: pw.Text(r[1])),
                  ],
                ),
            ],
          ),
          if (p.sandbox) ...[
            pw.SizedBox(height: 16),
            pw.Text('TEST PAYMENT (ToyyibPay sandbox). No real money was taken.',
                style: pw.TextStyle(color: PdfColors.orange800, fontWeight: pw.FontWeight.bold)),
          ],
          if (p.isRefunded) ...[
            pw.SizedBox(height: 16),
            pw.Text('This payment was refunded to the customer.',
                style: pw.TextStyle(color: PdfColors.purple800, fontWeight: pw.FontWeight.bold)),
          ],
          pw.Spacer(),
          pw.Text(
            'Payment verified with ToyyibPay by the AC Smart Serve payment server. '
            'All amounts in Malaysian Ringgit (RM).',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

/// Opens the phone's share sheet with the receipt PDF.
Future<void> shareReceiptPdf(BuildContext context, PaymentRecord p) async {
  try {
    final bytes = await buildReceiptPdf(p);
    await Printing.sharePdf(bytes: bytes, filename: 'AC-Smart-receipt-${p.receiptNo}.pdf');
  } catch (e) {
    if (context.mounted) showSnack(context, tr('Could not make the receipt PDF: {error}', {'error': friendlyError(e)}), error: true);
  }
}
