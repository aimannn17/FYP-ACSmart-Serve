import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';

// =====================================================
// DATE / TIME HELPERS
// Firestore stores a Timestamp in UTC. .toDate() turns it into the
// phone's or PC's LOCAL time (Malaysia = UTC+8), so everything shown
// here is already in the user's own time zone.
//
// The older screens saved dates as text like "14 Oct 2026" and times
// like "10:00 AM". We keep writing those text fields too, so nothing
// that still reads them breaks.
// =====================================================

const List<String> monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const List<String> monthNamesMalay = ['Jan', 'Feb', 'Mac', 'Apr', 'Mei', 'Jun', 'Jul', 'Ogo', 'Sep', 'Okt', 'Nov', 'Dis'];

// ---- For the SCREEN: follow the chosen language ----

/// 14 Oct 2026  (Malay: 14 Okt 2026)
String formatDate(DateTime d) =>
    '${d.day} ${(LanguageController.instance.isMalay ? monthNamesMalay : monthNames)[d.month - 1]} ${d.year}';

/// 10:00 AM
String formatTime(DateTime d) => formatTimeEn(d);

/// 14 Oct 2026, 10:00 AM
String formatDateTime(DateTime d) => '${formatDate(d)}, ${formatTime(d)}';

/// "just now", "5 min ago", "3 hr ago", "2 days ago"
String timeAgo(DateTime? time) {
  if (time == null) return '';
  final diff = DateTime.now().difference(time);
  if (diff.isNegative || diff.inMinutes < 1) return tr('just now');
  if (diff.inMinutes < 60) return tr('{n} min ago', {'n': diff.inMinutes});
  if (diff.inHours < 24) return tr('{n} hr ago', {'n': diff.inHours});
  if (diff.inDays < 30) return tr(diff.inDays == 1 ? '1 day ago' : '{n} days ago', {'n': diff.inDays});
  return formatDate(time);
}

// ---- For SAVING in Firestore: always English ----
// Every app (and parseDateLabel) must be able to read saved text, so
// services use these, never the screen versions above.

String formatDateEn(DateTime d) => '${d.day} ${monthNames[d.month - 1]} ${d.year}';

String formatTimeEn(DateTime d) {
  final hour = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final minute = d.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${d.hour < 12 ? 'AM' : 'PM'}';
}

String formatDateTimeEn(DateTime d) => '${formatDateEn(d)}, ${formatTimeEn(d)}';

bool isSameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Reads a Firestore value that should be a date (Timestamp, DateTime,
/// or milliseconds) and returns local DateTime, or null.
DateTime? asDateTime(dynamic v) {
  if (v is Timestamp) return v.toDate();
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return null;
}

/// Reads "14 Oct 2026" (or the older "14/10/2026") back into a date.
DateTime? parseDateLabel(String? text) {
  if (text == null || text.trim().isEmpty) return null;
  final t = text.trim();
  final words = t.split(RegExp(r'\s+'));
  if (words.length == 3) {
    final day = int.tryParse(words[0]);
    final word = words[1].length > 3 ? words[1].substring(0, 3) : words[1];
    var month = monthNames.indexWhere((m) => m.toLowerCase() == word.toLowerCase());
    if (month < 0) month = monthNamesMalay.indexWhere((m) => m.toLowerCase() == word.toLowerCase());
    final year = int.tryParse(words[2]);
    if (day != null && month >= 0 && year != null) return DateTime(year, month + 1, day);
  }
  final parts = t.split('/');
  if (parts.length == 3) {
    final day = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    final year = int.tryParse(parts[2]);
    if (day != null && month != null && year != null) return DateTime(year, month, day);
  }
  return null;
}

/// Adds a "10:00 AM" time label to a date. Returns the date unchanged
/// if the label cannot be read.
DateTime withTimeLabel(DateTime date, String? label) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})\s*([AaPp][Mm])$').firstMatch((label ?? '').trim());
  if (m == null) return date;
  var hour = int.parse(m.group(1)!) % 12;
  if (m.group(3)!.toUpperCase() == 'PM') hour += 12;
  return DateTime(date.year, date.month, date.day, hour, int.parse(m.group(2)!));
}

double? asDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

String asText(dynamic v, [String fallback = '']) {
  final s = (v ?? '').toString().trim();
  return s.isEmpty ? fallback : s;
}
