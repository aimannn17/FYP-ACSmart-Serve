import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ac_smartserve/services/photo_compressor.dart';
import 'package:ac_smartserve/features/technician/technician_widgets.dart';

// =====================================================
// ONE PHOTO BOX OF THE SERVICE REPORT ("Before Service" / "After Service")
//   1. the technician takes a photo (camera) or uploads one (gallery),
//   2. it is shown straight away as a preview,
//   3. it is made smaller (photo_compressor.dart) and uploaded,
//   4. "Saved" appears once the SERVER has it. The photo is linked to
//      this job (serviceRequests/{id}/reportPhotos/{before|after}), so
//      it is still there after closing the app or logging in again.
// A new photo replaces the old one until the report is submitted.
// =====================================================

/// Whether a saved photo is good enough for submitting the report.
bool photoReady(ServicePhoto? p) => p != null && p.isSaved && p.technicianId == currentUid;

class ReportPhotoSlot extends StatefulWidget {
  const ReportPhotoSlot({
    super.key,
    required this.request,
    required this.kind,
    required this.photo,
    required this.enabled,
    this.onBusyChanged,
  });

  final ServiceRequest request;

  /// PhotoKind.before or PhotoKind.after.
  final String kind;

  /// The saved photo, live from Firestore (the parent listens).
  final AsyncSnapshot<ServicePhoto?> photo;

  /// False when photos cannot be changed (job not in progress, submitting...).
  final bool enabled;

  /// Tells the report screen while a photo is being prepared / uploaded.
  final ValueChanged<bool>? onBusyChanged;

  @override
  State<ReportPhotoSlot> createState() => _ReportPhotoSlotState();
}

class _ReportPhotoSlotState extends State<ReportPhotoSlot> {
  // Remembers which photo the camera was opened for, in case Android
  // closes the app while the camera is open (low memory).
  static const _pendingKey = 'pending_report_photo';

  final _picker = ImagePicker();

  /// The photo just picked, shown before the server has it.
  Uint8List? _preview;

  /// What is happening now (already translated), '' = nothing.
  String _stage = '';
  String? _error;
  bool _slowInternet = false;
  PreparedPhoto? _lastPrepared;

  String get _pendingValue => '${widget.request.id}|${widget.kind}';
  String get _label => tr(PhotoKind.label(widget.kind));

  @override
  void initState() {
    super.initState();
    _recoverLostPhoto();
  }

  void _setStage(String stage) {
    // Tell the report screen first, even when this slot was removed
    // during an upload, so its "busy" list cannot get stuck.
    widget.onBusyChanged?.call(stage.isNotEmpty);
    if (!mounted) return;
    setState(() => _stage = stage);
  }

  Future<void> _recoverLostPhoto() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(_pendingKey) != _pendingValue) return;
      await prefs.remove(_pendingKey);
      final lost = await _picker.retrieveLostData();
      final file = lost.file;
      if (file != null && mounted) await _process(await file.readAsBytes());
    } catch (_) {
      // Nothing to recover.
    }
  }

  Future<void> _pick(ImageSource source) async {
    setState(() {
      _error = null;
      _slowInternet = false;
    });
    XFile? file;
    try {
      if (source == ImageSource.camera) {
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_pendingKey, _pendingValue);
        } catch (_) {}
      }
      // The phone already makes it smaller here; photo_compressor.dart
      // makes sure it really fits.
      file = await _picker.pickImage(source: source, maxWidth: 1920, maxHeight: 1920, imageQuality: 85, requestFullMetadata: false);
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      setState(() => _error = code.contains('camera_access_denied')
          ? tr('AC Smart is not allowed to use the camera. Allow it in the phone settings, or upload a photo from the gallery.')
          : code.contains('photo_access_denied')
              ? tr('AC Smart is not allowed to open your photos. Allow it in the phone settings, or take a photo with the camera.')
              : code.contains('no_available_camera')
                  ? tr('No camera was found on this device. Upload a photo from the gallery instead.')
                  : tr('Could not open the camera or gallery. Please try again.'));
    } catch (_) {
      setState(() => _error = tr('Could not open the camera or gallery. Please try again.'));
    } finally {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_pendingKey);
      } catch (_) {}
    }
    if (file == null || !mounted) return;
    await _process(await file.readAsBytes());
  }

  Future<void> _process(Uint8List picked) async {
    setState(() {
      _preview = picked;
      _error = null;
      _slowInternet = false;
    });
    _setStage(tr('Preparing photo...'));
    PreparedPhoto prepared;
    try {
      prepared = await preparePhoto(picked);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preview = null;
        _error = e is PhotoProblem ? e.message : friendlyError(e);
      });
      _setStage('');
      return;
    }
    if (!mounted) return;
    setState(() {
      _preview = prepared.jpeg;
      _lastPrepared = prepared;
    });
    await _upload(prepared);
  }

  Future<void> _upload(PreparedPhoto prepared) async {
    setState(() {
      _error = null;
      _slowInternet = false;
    });
    _setStage(tr('Uploading {size}...', {'size': formatBytes(prepared.jpeg.length)}));
    try {
      await PhotoService.upload(
        tech: await Actor.current(),
        request: widget.request,
        kind: widget.kind,
        jpeg: prepared.jpeg,
        width: prepared.width,
        height: prepared.height,
      );
      if (!mounted) return;
      setState(() {
        _preview = null; // the saved photo from Firestore is shown now
        _lastPrepared = null;
      });
      showSnack(context, tr('{photo} photo saved.', {'photo': _label}));
    } on PhotoStillUploading {
      // Saved on the phone; Firestore keeps sending it. The status below
      // changes to "Saved" by itself when the server has it.
      if (mounted) setState(() => _slowInternet = true);
    } catch (e) {
      if (mounted) setState(() => _error = tr('Upload failed: {error}', {'error': friendlyError(e)}));
    } finally {
      _setStage('');
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final snap = widget.photo;
    final saved = snap.data;
    final busy = _stage.isNotEmpty;
    final takenByOther = saved != null && saved.technicianId != currentUid;

    // ---------- status chip ----------
    final (String status, Color color, IconData icon) = busy
        ? ('Uploading', AppColors.primary, LucideIcons.cloudUpload)
        : _error != null && saved == null
            ? ('Not saved', AppColors.danger, LucideIcons.circleAlert)
            : saved == null
                ? ('Required', AppColors.warning, LucideIcons.camera)
                : saved.waitingForServer || _slowInternet
                    ? ('Waiting for internet', AppColors.warning, LucideIcons.wifiOff)
                    : takenByOther
                        ? ('Take again', AppColors.warning, LucideIcons.rotateCcw)
                        : ('Saved', AppColors.success, LucideIcons.circleCheck);

    final caption = busy || _preview != null
        ? ''
        : saved == null
            ? ''
            : takenByOther
                ? tr('Taken by {name}. Please take it again yourself.', {'name': saved.technicianName})
                : photoCaption(saved);

    return AppCard(
      hoverEffect: false,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.kind == PhotoKind.before
                      ? tr('Take this before you start working on the AC.')
                      : tr('Take this after you finish, showing the result.'),
                  style: TextStyle(color: g.muted, fontSize: 13),
                ),
              ),
              const SizedBox(width: 8),
              StatusBadge(status, color: color, icon: icon),
            ],
          ),
          const SizedBox(height: 10),
          PhotoFrame(
            label: _label,
            bytes: _preview ?? saved?.bytes,
            caption: caption,
            loading: snap.connectionState == ConnectionState.waiting && _preview == null,
            error: snap.hasError ? friendlyError(snap.error!) : null,
            emptyText: 'No photo yet',
            overlay: busy
                ? Container(
                    color: Colors.black.withValues(alpha: 0.5),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SizedBox(width: 160, child: LinearProgressIndicator()),
                        const SizedBox(height: 10),
                        Text(_stage, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                      ],
                    ),
                  )
                : null,
          ),
          if (_slowInternet) ...[
            const SizedBox(height: 10),
            NoticeBox(
              icon: LucideIcons.wifiOff,
              color: AppColors.warning,
              text: PhotoStillUploading().toString(),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            NoticeBox(icon: LucideIcons.circleAlert, color: AppColors.danger, text: _error!),
            if (_lastPrepared != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: busy || !widget.enabled ? null : () => _upload(_lastPrepared!),
                  icon: const Icon(LucideIcons.refreshCw),
                  label: Text(tr('Try the upload again')),
                ),
              ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: busy || !widget.enabled ? null : () => _pick(ImageSource.camera),
                icon: const Icon(LucideIcons.camera),
                label: Text(saved == null ? tr('Take photo') : tr('Retake')),
              ),
              OutlinedButton.icon(
                onPressed: busy || !widget.enabled ? null : () => _pick(ImageSource.gallery),
                icon: const Icon(LucideIcons.images),
                label: Text(tr('Upload from gallery')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
