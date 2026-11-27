import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../design/app_colors.dart';
import '../design/app_palette.dart';
import '../design/components/stat_card.dart' show InfoRow;
import '../i18n/translator.dart';
import '../models/service_request.dart';
import '../utils/formatters.dart';

/// "SR-1042" in a small badge.
class RequestCodeBadge extends StatelessWidget {
  const RequestCodeBadge(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Tooltip(
      message: request.hasFriendlyCode ? tr('Request number') : tr('Older request (no number yet)'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(8)),
        child: Text(
          request.code,
          style: TextStyle(color: p.accent, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 0.4),
        ),
      ),
    );
  }
}

/// History of a request (newest first).
class RequestTimeline extends StatelessWidget {
  const RequestTimeline(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = request.timeline.reversed.toList();
    if (items.isEmpty) {
      return Text(tr('No history saved for this request yet.'), style: TextStyle(color: p.muted));
    }
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Column(
                  children: [
                    Container(
                      margin: const EdgeInsets.only(top: 4),
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: i == 0 ? p.accent : p.border, shape: BoxShape.circle),
                    ),
                    if (i < items.length - 1) Expanded(child: Container(width: 2, color: p.border)),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_timelineAction(items[i].action), style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (items[i].note.isNotEmpty) Text(items[i].note, style: TextStyle(color: p.muted, fontSize: 13)),
                        Text(
                          [
                            if (items[i].byName.isNotEmpty)
                              '${items[i].byName}${items[i].byRole.isEmpty ? '' : ' (${tr(items[i].byRole)})'}',
                            if (items[i].at != null) formatDateTime(items[i].at!),
                          ].join(' • '),
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Timeline actions are saved in English. A few contain a name or a
/// status ("Assigned to Ali", "Status: Completed"), so those parts are
/// filled into a translated pattern; everything else is looked up as is.
String _timelineAction(String action) {
  const assignedTo = 'Assigned to ';
  const status = 'Status: ';
  if (action.startsWith(assignedTo)) {
    return tr('Assigned to {name}', {'name': action.substring(assignedTo.length)});
  }
  if (action.startsWith(status)) {
    return tr('Status: {status}', {'status': tr(action.substring(status.length))});
  }
  return tr(action);
}

/// Saved reasons look like "Heavy traffic" or "Heavy traffic – details".
/// Only the fixed reason part is translated; typed details stay as typed.
String _reasonText(String combined) {
  final i = combined.indexOf(' – ');
  if (i < 0) return tr(combined);
  return '${tr(combined.substring(0, i))}${combined.substring(i)}';
}

/// Preferred vs confirmed time, plus any delay, for one request.
class ScheduleSummary extends StatelessWidget {
  const ScheduleSummary(this.request, {super.key});
  final ServiceRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    return Column(
      children: [
        InfoRow(icon: LucideIcons.calendarClock, label: tr('Preferred'), value: r.preferredLabel),
        InfoRow(
          icon: r.isConfirmed ? LucideIcons.calendarCheck : LucideIcons.calendarX,
          label: tr('Confirmed'),
          value: r.confirmedLabel,
          valueColor: r.isConfirmed ? AppColors.success : AppColors.warning,
        ),
        if (r.isDelayed)
          InfoRow(
            icon: LucideIcons.clock,
            label: tr('Delayed'),
            value: '${tr('New ETA {date}', {'date': formatDateTime(r.delayedUntil!)})}\n${_reasonText(r.delayReason)}',
            valueColor: AppColors.warning,
          ),
        if (r.preferredNote.isNotEmpty) InfoRow(icon: LucideIcons.notepadText, label: tr('Time note'), value: r.preferredNote),
      ],
    );
  }
}

/// Tappable 1–5 stars (or read-only when [onChanged] is null).
class StarRating extends StatelessWidget {
  const StarRating({super.key, required this.value, this.onChanged, this.size = 30});

  final int value;
  final ValueChanged<int>? onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          GestureDetector(
            onTap: onChanged == null ? null : () => onChanged!(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              // Filled Material star: Lucide icons are outline only.
              child: Icon(i <= value ? Icons.star_rounded : LucideIcons.star, color: const Color(0xFFF5B301), size: size),
            ),
          ),
      ],
    );
  }
}
