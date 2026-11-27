import 'dart:convert';
import 'dart:typed_data';

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';


// =====================================================
// BOOK SERVICE (step 2 of 2): questionnaire + optional photo.
// Saves the request with RequestService.create(), which gives it its
// request number (SR-1042), the timeline entry and the admin
// notification in one go. Pops with the new number.
// =====================================================

class QuestionnaireScreen extends StatefulWidget {
  final String serviceType;
  final DateTime preferredAt;
  final String preferredNote;

  /// Where the service is (checked on the booking page).
  final ServiceAddress address;

  /// Also save [address] as the customer's address after booking.
  final bool saveAddressToProfile;
  final String problemDescription;
  final String airConditionerId;
  final String airConditionerName;

  /// A free workmanship re-service of this completed job (null = normal).
  final ServiceRequest? reServiceOf;

  const QuestionnaireScreen({
    super.key,
    required this.serviceType,
    required this.preferredAt,
    required this.address,
    required this.problemDescription,
    this.preferredNote = '',
    this.saveAddressToProfile = false,
    this.airConditionerId = '',
    this.airConditionerName = '',
    this.reServiceOf,
  });

  @override
  State<QuestionnaireScreen> createState() => _QuestionnaireScreenState();
}

class _QuestionnaireScreenState extends State<QuestionnaireScreen> {
  String coolingProblem = 'No';
  String unusualSound = 'No';
  String waterLeak = 'No';
  String lastService = 'More than 6 months ago';

  bool isSubmitting = false;

  // ---------- IMAGE STATE ----------
  final ImagePicker _picker = ImagePicker();
  Uint8List? _imageBytes;

  // =========================================================
  // IMAGE PICKING
  // =========================================================
  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? picked = await _picker.pickImage(
        source: source,
        maxWidth: 800, // small size so it fits in a Firestore document
        imageQuality: 60, // JPEG compression
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      // Firestore documents are limited to 1 MB; base64 adds ~33%.
      if (bytes.length > 600 * 1024) {
        if (mounted) showSnack(context, tr('Image is too large. Please choose a smaller photo.'), error: true);
        return;
      }
      setState(() => _imageBytes = bytes);
    } catch (e) {
      if (mounted) showSnack(context, tr('Could not open the image picker. Please check app permissions.'), error: true);
    }
  }

  void _showPickerSheet() {
    showModalBottomSheet(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(LucideIcons.images),
              title: Text(tr('Choose from gallery')),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickImage(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(LucideIcons.camera),
              title: Text(tr('Take a photo')),
              onTap: () {
                Navigator.pop(sheetContext);
                _pickImage(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // SUBMIT SERVICE REQUEST — through the shared RequestService
  // =========================================================
  Future<void> submitRequest() async {
    if (!widget.preferredAt.isAfter(DateTime.now())) {
      showSnack(context, tr('Your preferred time has already passed. Please go back and choose a new one.'), error: true);
      return;
    }
    setState(() => isSubmitting = true);

    try {
      final me = await Actor.current();
      // The phone number comes from the customer's profile.
      final profile = await AccountService.watchUser(me.uid).first;

      // Combine the free-text problem description with the questionnaire
      // answers into one readable block for the technician/admin to see.
      final fullDescription = StringBuffer();
      if (widget.problemDescription.isNotEmpty) {
        fullDescription.writeln(widget.problemDescription);
        fullDescription.writeln();
      }
      fullDescription.writeln('AC not cooling properly: $coolingProblem');
      fullDescription.writeln('Unusual sounds: $unusualSound');
      fullDescription.writeln('Water leakage: $waterLeak');
      fullDescription.writeln('Last serviced: $lastService');

      // OPTION B: the photo is saved as base64 text inside the request
      // document (free Spark plan, no Storage needed).
      final imageBase64 = _imageBytes == null ? '' : base64Encode(_imageBytes!);

      final code = await RequestService.create(
        customer: me,
        phone: asText(profile['phone']),
        issue: widget.serviceType,
        location: widget.address.formatted,
        address: widget.address,
        description: fullDescription.toString().trim(),
        preferredAt: widget.preferredAt,
        preferredNote: widget.preferredNote,
        imageBase64: imageBase64,
        airConditionerId: widget.airConditionerId,
        airConditionerName: widget.airConditionerName,
        reServiceOf: widget.reServiceOf,
      );

      // The customer ticked "save this as my address". The booking is
      // already saved, so a problem here must not undo it.
      if (widget.saveAddressToProfile) {
        try {
          await AccountService.updateProfile(me.uid, address: widget.address);
        } catch (_) {}
      }

      // Back to the booking page, which shows the new number.
      if (mounted) Navigator.pop(context, code);
    } catch (e) {
      if (mounted) showSnack(context, tr('Could not submit request: {error}', {'error': friendlyError(e)}), error: true);
    } finally {
      if (mounted) setState(() => isSubmitting = false);
    }
  }

  // =========================================================
  // MAIN UI
  // =========================================================
  @override
  Widget build(BuildContext context) {
    final g = context.palette;

    return AppPage(
      title: tr('AC Questionnaire'),
      body: PageBody(
        maxWidth: 720,
        children: [
          PageHeader(
            title: tr('Tell Us About Your AC'),
            subtitle: tr('Step 2 of 2 – this helps the technician understand the problem before the visit.'),
          ),

          // Short summary of step 1, so the customer can check it.
          AppCard(
            hoverEffect: false,
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                InfoRow(icon: LucideIcons.wrench, label: tr('Service'), value: tr(widget.serviceType)),
                InfoRow(icon: LucideIcons.calendarClock, label: tr('Preferred'), value: formatDateTime(widget.preferredAt)),
                if (widget.airConditionerName.isNotEmpty)
                  InfoRow(icon: LucideIcons.snowflake, label: tr('AC'), value: widget.airConditionerName),
                InfoRow(icon: LucideIcons.mapPin, label: tr('Address'), value: widget.address.formatted),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _questionCard(
            title: tr('Is the air conditioner not cooling properly?'),
            value: coolingProblem,
            onChanged: (v) => setState(() => coolingProblem = v),
          ),
          _questionCard(
            title: tr('Does the air conditioner make unusual sounds?'),
            value: unusualSound,
            onChanged: (v) => setState(() => unusualSound = v),
          ),
          _questionCard(
            title: tr('Is there any water leakage?'),
            value: waterLeak,
            onChanged: (v) => setState(() => waterLeak = v),
          ),

          AppCard(
            hoverEffect: false,
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('When was your AC last serviced?'), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: lastService,
                  items: [
                    DropdownMenuItem(value: 'Less than 3 months ago', child: Text(tr('Less than 3 months ago'))),
                    DropdownMenuItem(value: '3 - 6 months ago', child: Text(tr('3 - 6 months ago'))),
                    DropdownMenuItem(value: 'More than 6 months ago', child: Text(tr('More than 6 months ago'))),
                    DropdownMenuItem(value: 'Not sure', child: Text(tr('Not sure'))),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => lastService = value);
                  },
                ),
              ],
            ),
          ),

          // =====================================================
          // IMAGE UPLOAD (optional)
          // =====================================================
          AppCard(
            hoverEffect: false,
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                if (_imageBytes == null)
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: g.accent.withValues(alpha: 0.14),
                    child: Icon(LucideIcons.imagePlus, size: 32, color: g.accent),
                  )
                else
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(_imageBytes!, height: 180, width: double.infinity, fit: BoxFit.cover),
                      ),
                      Positioned(
                        top: 6,
                        right: 6,
                        child: IconButton.filled(
                          tooltip: tr('Remove photo'),
                          icon: const Icon(LucideIcons.x),
                          onPressed: isSubmitting ? null : () => setState(() => _imageBytes = null),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 14),
                Text(
                  _imageBytes == null ? tr('Upload AC Image (optional)') : tr('AC Image Selected'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('Add a photo to help us assess the condition of your AC.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: g.muted, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 15),
                OutlinedButton.icon(
                  onPressed: isSubmitting ? null : _showPickerSheet,
                  icon: const Icon(LucideIcons.image),
                  label: Text(_imageBytes == null ? tr('Choose Image') : tr('Change Image')),
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // =====================================================
          // SUBMIT BUTTON
          // =====================================================
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: isSubmitting ? null : submitRequest,
            icon: isSubmitting
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(LucideIcons.send),
            label: Text(isSubmitting ? tr('Submitting...') : tr('Submit Service Request')),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // QUESTION CARD (Yes / No) – RadioGroup holds the chosen value
  // =========================================================
  Widget _questionCard({
    required String title,
    required String value,
    required ValueChanged<String> onChanged,
  }) {
    return AppCard(
      hoverEffect: false,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4)),
          const SizedBox(height: 6),
          RadioGroup<String>(
            groupValue: value,
            onChanged: (v) {
              if (v != null && !isSubmitting) onChanged(v);
            },
            child: Row(
              children: [
                Expanded(
                  child: RadioListTile<String>(contentPadding: EdgeInsets.zero, dense: true, title: Text(tr('Yes')), value: 'Yes'),
                ),
                Expanded(
                  child: RadioListTile<String>(contentPadding: EdgeInsets.zero, dense: true, title: Text(tr('No')), value: 'No'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
