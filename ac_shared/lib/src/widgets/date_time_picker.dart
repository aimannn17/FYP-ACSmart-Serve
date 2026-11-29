import 'package:flutter/material.dart';

import '../design/components/app_dialogs.dart' show showSnack;
import '../i18n/translator.dart';

/// Date picker then time picker. Anything earlier than [minLead] from now
/// is refused with a message, so a booking can never be in the past.
Future<DateTime?> pickFutureDateTime(
  BuildContext context, {
  DateTime? initial,
  String helpText = 'Choose a date',
  Duration minLead = const Duration(minutes: 30),
  int maxDaysAhead = 180,
}) async {
  final now = DateTime.now();
  final earliest = now.add(minLead);
  final last = now.add(Duration(days: maxDaysAhead));
  // initialDate must lie between firstDate and lastDate or the date picker
  // throws (e.g. the 30-day delay picker for a job confirmed 2 months ahead).
  final start = initial != null && initial.isAfter(earliest) && !initial.isAfter(last) ? initial : earliest;
  final date = await showDatePicker(
    context: context,
    initialDate: DateTime(start.year, start.month, start.day),
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: last,
    helpText: helpText == 'Choose a date' ? tr('Choose a date') : helpText,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial ?? start.add(const Duration(minutes: 30))),
    helpText: tr('Choose a time'),
  );
  if (time == null || !context.mounted) return null;
  final picked = DateTime(date.year, date.month, date.day, time.hour, time.minute);
  if (picked.isBefore(earliest)) {
    showSnack(context, tr('Please choose a time at least {n} minutes from now.', {'n': minLead.inMinutes}), error: true);
    return null;
  }
  return picked;
}
