import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';


// -----------------------------------------------------
// RATING DIALOG (one rating per job, can be edited later)
// -----------------------------------------------------

const String ratingPolicyText = 'One rating per job. You can edit it later; it will show as edited.';

/// true if this request can be rated by its customer right now.
bool canRate(ServiceRequest r) => r.status == RequestStatus.completed && r.technicianId != null;

Future<void> showRatingDialog(BuildContext context, ServiceRequest r, {FeedbackEntry? existing}) async {
  if (!canRate(r)) {
    showSnack(
      context,
      r.status != RequestStatus.completed ? tr('You can rate a service after it is completed.') : tr('This job has no technician to rate.'),
      error: true,
    );
    return;
  }
  await showDialog<void>(context: context, builder: (_) => _RatingDialog(request: r, existing: existing));
}

class _RatingDialog extends StatefulWidget {
  const _RatingDialog({required this.request, this.existing});
  final ServiceRequest request;
  final FeedbackEntry? existing;

  @override
  State<_RatingDialog> createState() => _RatingDialogState();
}

class _RatingDialogState extends State<_RatingDialog> {
  late int _stars = widget.existing?.rating ?? 0;
  late final _comment = TextEditingController(text: widget.existing?.comment ?? '');
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_stars < 1) {
      setState(() => _error = tr('Please tap 1 to 5 stars.'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final me = await Actor.current();
      await FeedbackService.submit(me, widget.request, rating: _stars, comment: _comment.text.trim());
      if (!mounted) return;
      Navigator.pop(context);
      showSnack(context, widget.existing == null ? tr('Thank you for your rating!') : tr('Your rating was updated.'));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final r = widget.request;
    return AlertDialog(
      title: Text(widget.existing == null ? tr('Rate {code}', {'code': r.code}) : tr('Edit your rating for {code}', {'code': r.code})),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('"{issue}" by {name}', {'issue': tr(r.issue), 'name': r.technicianName ?? tr('your technician')}), style: TextStyle(color: g.muted)),
              const SizedBox(height: 14),
              Center(child: StarRating(value: _stars, size: 38, onChanged: _saving ? null : (v) => setState(() => _stars = v))),
              const SizedBox(height: 14),
              TextField(
                controller: _comment,
                enabled: !_saving,
                maxLines: 4,
                maxLength: 500,
                decoration: InputDecoration(labelText: tr('Comment (optional)')),
              ),
              Text(tr(ratingPolicyText), style: TextStyle(color: g.muted, fontSize: 12)),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: AppColors.danger)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(widget.existing == null ? tr('Submit rating') : tr('Save changes')),
        ),
      ],
    );
  }
}

/// Shows "Rate" or the existing stars for one completed request.
/// Listens to feedback/{requestId}, so it updates by itself.
class RateButton extends StatefulWidget {
  const RateButton({super.key, required this.request});
  final ServiceRequest request;

  @override
  State<RateButton> createState() => _RateButtonState();
}

class _RateButtonState extends State<RateButton> {
  late Stream<FeedbackEntry?> _feedback = FeedbackService.forRequest(widget.request.id);

  @override
  void didUpdateWidget(RateButton old) {
    super.didUpdateWidget(old);
    if (old.request.id != widget.request.id) _feedback = FeedbackService.forRequest(widget.request.id);
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    if (!canRate(request)) return const SizedBox.shrink();
    return StreamBuilder<FeedbackEntry?>(
      stream: _feedback,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) return const SizedBox.shrink();
        final f = snap.data;
        if (f == null) {
          return FilledButton.tonalIcon(
            onPressed: () => showRatingDialog(context, request),
            icon: const Icon(LucideIcons.star),
            label: Text(tr('Rate')),
          );
        }
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => showRatingDialog(context, request, existing: f),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StarRating(value: f.rating, size: 18),
                const SizedBox(width: 4),
                Text(f.edited ? tr('Edited') : tr('Rated'), style: TextStyle(color: context.palette.muted, fontSize: 12)),
              ],
            ),
          ),
        );
      },
    );
  }
}
