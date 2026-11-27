import 'dart:typed_data';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart' show BuildContext;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'package:ac_smartserve/features/customer/history/digital_report_history_screen.dart';

// =====================================================
// SERVICE REPORT AS A PDF ("Download report")
// Made on the phone from the same report the Service Report screen
// shows, so the PDF always matches the app. The labels follow the app
// language (English / Malay). The phone's share sheet lets the customer
// save it to Files / Drive, print it or send it. On Chrome (web) the
// file is downloaded.
// =====================================================

/// Builds the report PDF. Plain Dart, so it can be tested.
Future<Uint8List> buildServiceReportPdf(
  ReportDoc report, {
  ServiceRequest? request,
  Uint8List? beforePhoto,
  Uint8List? afterPhoto,
}) async {
  final d = report.data;
  final code = request?.code ?? report.requestCode;

  final conditions = ((d['componentConditions'] as List?) ?? const []).whereType<Map>().toList();
  final recommendation = asText(d['recommendation'], tr('No recommendation was provided for this service.'));
  final parts = ((d['partsUsed'] as List?) ?? const []).map((p) => asText(p)).where((p) => p.isNotEmpty).toList();
  final extras = <List<String>>[
    [tr('AC brand / model'), asText(d['acBrandModel'])],
    [tr('Diagnosis'), asText(d['diagnosis'])],
    [tr('Work done'), asText(d['workDone'], asText(d['repairWork']))],
    [tr('Findings'), asText(d['findings'])],
    [tr('Spare parts used'), parts.join('\n')],
    [tr('Notes'), asText(d['notes'])],
  ].where((e) => e[1].isNotEmpty).toList();
  final gas = d['gasCheck'] is Map ? Map<String, dynamic>.from(d['gasCheck'] as Map) : null;

  final info = <List<String>>[
    if (code.isNotEmpty) [tr('Request'), code],
    [tr('Service'), tr(report.service)],
    [tr('Technician'), tr(report.technicianName)],
    if (report.dateText.isNotEmpty) [tr('Date'), report.dateText],
    if (request != null && request.location.isNotEmpty) [tr('Location'), request.location],
    if (request?.airConditionerName.isNotEmpty == true) [tr('AC unit'), request!.airConditionerName],
  ];

  final doc = pw.Document(title: 'Service Report ${code.isEmpty ? report.id : code}', author: 'AC Smart Serve');

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(_safe(tr('Digital Service Report')), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
          pw.Text('${context.pageNumber} / ${context.pagesCount}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey600)),
        ],
      ),
      build: (context) => [
        pw.Text('AC Smart Serve', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800)),
        pw.Text(_safe(tr('Digital Service Report')), style: const pw.TextStyle(fontSize: 13, color: PdfColors.grey700)),
        pw.SizedBox(height: 20),
        _table(info),
        _heading(tr('Component Condition')),
        if (conditions.isEmpty)
          pw.Text(_safe(tr('No component checklist was recorded for this service.')), style: const pw.TextStyle(color: PdfColors.grey700))
        else
          for (final c in conditions) _conditionRow(c),
        if (extras.isNotEmpty) ...[
          _heading(tr('Work Details')),
          _table(extras),
        ],
        if (gas != null) ...[
          _heading(tr('Gas pressure check')),
          _table([
            [tr('Result'), tr(asText(gas['result'], 'Could not be checked'))],
            if (gas['pressurePsi'] is num) [tr('Pressure'), '${gas['pressurePsi']} psi'],
            if (asText(gas['note']).isNotEmpty) [tr('Note'), asText(gas['note'])],
          ]),
        ],
        _heading(tr('Technician Recommendation')),
        pw.Container(
          width: double.infinity,
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(color: PdfColors.blue50, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Text(_safe(recommendation)),
        ),
        if (beforePhoto != null || afterPhoto != null) ...[
          _heading(tr('Before & After')),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(child: _photo(tr(PhotoKind.label(PhotoKind.before)), beforePhoto)),
              pw.SizedBox(width: 12),
              pw.Expanded(child: _photo(tr(PhotoKind.label(PhotoKind.after)), afterPhoto)),
            ],
          ),
        ],
      ],
    ),
  );
  return doc.save();
}

/// Gets the before / after photos, builds the PDF and opens the phone's
/// share sheet (on web: downloads the file).
Future<void> shareServiceReportPdf(BuildContext context, ReportDoc report, {ServiceRequest? request}) async {
  try {
    final before = await _photoBytes(report.requestId, PhotoKind.before, _legacy(report.data, ['beforeImageBase64', 'beforeImage']));
    final after = await _photoBytes(report.requestId, PhotoKind.after, _legacy(report.data, ['afterImageBase64', 'afterImage']));
    final bytes = await buildServiceReportPdf(report, request: request, beforePhoto: before, afterPhoto: after);
    final code = request?.code ?? report.requestCode;
    final name = (code.isEmpty ? report.id : code).replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    await Printing.sharePdf(bytes: bytes, filename: 'AC-Smart-service-report-$name.pdf');
  } catch (e) {
    if (context.mounted) showSnack(context, tr('Could not make the report PDF: {error}', {'error': friendlyError(e)}), error: true);
  }
}

// ---------- helpers ----------

/// The built-in PDF font only has Latin letters. Anything else (emoji,
/// other scripts) becomes "?" instead of breaking the PDF.
String _safe(String s) => String.fromCharCodes(
      s.runes.map((r) => r == 0x0A || (r >= 0x20 && r <= 0x7E) || (r >= 0xA0 && r <= 0xFF) ? r : 0x3F),
    );

pw.Widget _heading(String text) => pw.Padding(
      padding: const pw.EdgeInsets.only(top: 18, bottom: 8),
      child: pw.Text(_safe(text), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800)),
    );

pw.Widget _table(List<List<String>> rows) => pw.Table(
      columnWidths: const {0: pw.FixedColumnWidth(140), 1: pw.FlexColumnWidth()},
      border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
      children: [
        for (final r in rows)
          pw.TableRow(
            children: [
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(vertical: 6),
                child: pw.Text(_safe(r[0]), style: const pw.TextStyle(color: PdfColors.grey700)),
              ),
              pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 6), child: pw.Text(_safe(r[1]))),
            ],
          ),
      ],
    );

pw.Widget _conditionRow(Map c) {
  final title = asText(c['title'], 'Component');
  final condition = asText(c['condition'], 'Good');
  final w = c['warning'];
  final note = w is String ? w.trim() : '';
  final warning = w == true || note.isNotEmpty;
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 6),
    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
      borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(_safe(tr(title)), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
              if (note.isNotEmpty) pw.Text(_safe(note), style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
            ],
          ),
        ),
        pw.Text(
          _safe(tr(condition)),
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: warning ? PdfColors.orange800 : PdfColors.green800),
        ),
      ],
    ),
  );
}

pw.Widget _photo(String label, Uint8List? bytes) {
  pw.Widget body;
  try {
    body = bytes == null
        ? pw.Text(_safe(tr('No photo')), style: const pw.TextStyle(color: PdfColors.grey600))
        : pw.Image(pw.MemoryImage(bytes), height: 200, fit: pw.BoxFit.contain);
  } catch (_) {
    body = pw.Text(_safe(tr('Could not read this photo.')), style: const pw.TextStyle(color: PdfColors.grey600));
  }
  return pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(_safe(label), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      body,
    ],
  );
}

String _legacy(Map<String, dynamic> d, List<String> keys) {
  for (final k in keys) {
    final v = asText(d[k]);
    if (v.isNotEmpty && !v.startsWith('http')) return v;
  }
  return '';
}

/// Reads one report photo once. A missing / blocked photo just leaves it
/// out of the PDF; it never stops the download.
Future<Uint8List?> _photoBytes(String requestId, String kind, String legacy) async {
  if (requestId.isNotEmpty) {
    try {
      final p = await PhotoService.watch(requestId, kind).first.timeout(const Duration(seconds: 15));
      if (p?.bytes != null) return p!.bytes;
    } catch (_) {}
  }
  if (legacy.isEmpty) return null;
  try {
    return decodeBase64Image(legacy);
  } catch (_) {
    return null;
  }
}
