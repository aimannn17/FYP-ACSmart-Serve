import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'package:ac_smartserve/services/photo_compressor.dart';

// =====================================================
// "INCOMPLETE SERVICE" FORM (technician)
// Used when the job cannot be finished today (spare part missing,
// more diagnosis needed, customer not at home...). Submitting it puts
// the SAME request On Hold (RequestService.markIncomplete):
//   * no final quotation, no payment, no free service used
//   * the customer and the admin are told why
//   * the technician continues later with "Resume work"
// =====================================================

class _MissingPartRow {
  final name = TextEditingController();
  final qty = TextEditingController();

  void dispose() {
    name.dispose();
    qty.dispose();
  }
}

class IncompleteController extends ChangeNotifier {
  IncompleteController() {
    for (final c in [details, progress, notes]) {
      c.addListener(notifyListeners);
    }
  }

  String? _reason;
  String? get reason => _reason;
  set reason(String? v) {
    _reason = v;
    if (v != null && partsReasons.contains(v) && _parts.isEmpty) addPart();
    notifyListeners();
  }

  final details = TextEditingController();
  final progress = TextEditingController();
  final notes = TextEditingController();

  DateTime? _returnAt;
  DateTime? get returnAt => _returnAt;
  set returnAt(DateTime? v) {
    _returnAt = v;
    notifyListeners();
  }

  final List<_MissingPartRow> _parts = [];
  int get partCount => _parts.length;

  void addPart() {
    if (_parts.length >= VisitLimits.maxParts) return;
    final row = _MissingPartRow();
    row.name.addListener(notifyListeners);
    row.qty.addListener(notifyListeners);
    _parts.add(row);
    notifyListeners();
  }

  void removePart(int i) {
    _parts.removeAt(i).dispose();
    notifyListeners();
  }

  /// Supporting photos, already made small (at most 2).
  final List<PreparedPhoto> photos = [];

  void addPhoto(PreparedPhoto p) {
    if (photos.length >= maxVisitPhotos) return;
    photos.add(p);
    notifyListeners();
  }

  void removePhoto(int i) {
    photos.removeAt(i);
    notifyListeners();
  }

  IncompleteReport report() => IncompleteReport(
        reason: _reason ?? '',
        details: details.text.trim(),
        missingParts: [
          for (final p in _parts)
            if (p.name.text.trim().isNotEmpty) MissingPart(name: p.name.text.trim(), qty: int.tryParse(p.qty.text.trim()) ?? 0),
        ],
        progress: progress.text.trim(),
        expectedReturnAt: _returnAt,
        nextVisitNotes: notes.text.trim(),
      );

  @override
  void dispose() {
    for (final c in [details, progress, notes]) {
      c.dispose();
    }
    for (final p in _parts) {
      p.dispose();
    }
    super.dispose();
  }
}

class IncompleteForm extends StatefulWidget {
  const IncompleteForm({super.key, required this.controller, required this.enabled});

  final IncompleteController controller;
  final bool enabled;

  @override
  State<IncompleteForm> createState() => _IncompleteFormState();
}

class _IncompleteFormState extends State<IncompleteForm> {
  final _picker = ImagePicker();
  bool _preparing = false;

  IncompleteController get c => widget.controller;

  Future<void> _pickPhoto(ImageSource source) async {
    XFile? file;
    try {
      file = await _picker.pickImage(source: source, maxWidth: 1920, maxHeight: 1920, imageQuality: 85, requestFullMetadata: false);
    } on PlatformException catch (e) {
      if (mounted) showSnack(context, tr('Could not open the camera or gallery: {error}', {'error': e.message ?? e.code}), error: true);
      return;
    }
    if (file == null || !mounted) return;
    setState(() => _preparing = true);
    try {
      final Uint8List bytes = await file.readAsBytes();
      final prepared = await preparePhoto(bytes);
      c.addPhoto(prepared);
    } on PhotoProblem catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showSnack(context, friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _pickReturnDate() async {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: c.returnAt ?? tomorrow,
      firstDate: tomorrow,
      lastDate: now.add(const Duration(days: 90)),
      helpText: tr('Expected return date'),
    );
    if (picked == null) return;
    // Morning of that day; the admin confirms the real time with the customer.
    c.returnAt = DateTime(picked.year, picked.month, picked.day, 9);
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final enabled = widget.enabled;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final needsParts = c.reason != null && partsReasons.contains(c.reason);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: c.reason,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Why is the service not complete? *')),
              items: [for (final r in incompleteReasons) DropdownMenuItem(value: r, child: Text(tr(r)))],
              onChanged: enabled ? (v) => c.reason = v : null,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: c.details,
              enabled: enabled,
              maxLines: 3,
              maxLength: VisitLimits.maxText,
              decoration: InputDecoration(
                labelText: c.reason == 'Other' ? tr('Explain the reason *') : tr('More details (optional)'),
              ),
            ),
            const SizedBox(height: 8),

            // ---------------- missing parts ----------------
            Text(needsParts ? tr('Missing spare parts *') : tr('Missing spare parts (if any)'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(tr('Leave the quantity empty if you do not know it yet.'), style: TextStyle(color: g.muted, fontSize: 12.5)),
            const SizedBox(height: 8),
            for (var i = 0; i < c.partCount; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: c._parts[i].name,
                        enabled: enabled,
                        maxLength: 100,
                        decoration: InputDecoration(labelText: tr('Spare part name'), counterText: ''),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 64,
                      child: TextField(
                        controller: c._parts[i].qty,
                        enabled: enabled,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(2)],
                        decoration: InputDecoration(labelText: tr('Qty')),
                      ),
                    ),
                    IconButton(
                      tooltip: tr('Remove'),
                      onPressed: enabled ? () => c.removePart(i) : null,
                      icon: const Icon(LucideIcons.trash2, color: AppColors.danger),
                    ),
                  ],
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: enabled && c.partCount < VisitLimits.maxParts ? c.addPart : null,
                icon: const Icon(LucideIcons.plus),
                label: Text(tr('Add a missing spare part')),
              ),
            ),
            const SizedBox(height: 8),

            // ---------------- progress / return / notes ----------------
            TextField(
              controller: c.progress,
              enabled: enabled,
              maxLines: 3,
              maxLength: VisitLimits.maxText,
              decoration: InputDecoration(
                labelText: tr('Work done so far *'),
                hintText: tr('Example: Checked the compressor, found the capacitor faulty, removed the old one.'),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(double.infinity, 48)),
              onPressed: enabled ? _pickReturnDate : null,
              icon: const Icon(LucideIcons.calendar),
              label: Text(c.returnAt == null
                  ? tr('Expected return date (optional)')
                  : tr('Expected return: {date}', {'date': formatDate(c.returnAt!)})),
            ),
            if (c.returnAt != null)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(onPressed: enabled ? () => c.returnAt = null : null, child: Text(tr('Clear date'))),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: c.notes,
              enabled: enabled,
              maxLines: 3,
              maxLength: VisitLimits.maxText,
              decoration: InputDecoration(labelText: tr('Notes for the next visit (optional)')),
            ),
            const SizedBox(height: 8),

            // ---------------- photos ----------------
            Text(tr('Supporting photos (optional, up to 2)'), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < c.photos.length; i++)
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.memory(c.photos[i].jpeg, width: 120, height: 120, fit: BoxFit.cover),
                      ),
                      Positioned(
                        right: 4,
                        top: 4,
                        child: IconButton.filledTonal(
                          tooltip: tr('Remove'),
                          visualDensity: VisualDensity.compact,
                          onPressed: enabled ? () => c.removePhoto(i) : null,
                          icon: const Icon(LucideIcons.x, size: 18),
                        ),
                      ),
                    ],
                  ),
                if (_preparing)
                  const SizedBox(width: 120, height: 120, child: Center(child: CircularProgressIndicator())),
              ],
            ),
            if (c.photos.length < maxVisitPhotos) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: enabled && !_preparing ? () => _pickPhoto(ImageSource.camera) : null,
                    icon: const Icon(LucideIcons.camera),
                    label: Text(tr('Take photo')),
                  ),
                  OutlinedButton.icon(
                    onPressed: enabled && !_preparing ? () => _pickPhoto(ImageSource.gallery) : null,
                    icon: const Icon(LucideIcons.images),
                    label: Text(tr('Upload photo')),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
