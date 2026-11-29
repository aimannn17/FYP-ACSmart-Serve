import 'package:ac_shared/ac_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(LanguageController.useTestStorage);
  setUp(() => LanguageController.instance.set(AppLanguage.english));

  group('saving dates (always English)', () {
    test('date', () => expect(formatDateEn(DateTime(2026, 10, 14)), '14 Oct 2026'));
    test('morning, noon, evening and midnight times', () {
      expect(formatTimeEn(DateTime(2026, 1, 1, 9, 5)), '9:05 AM');
      expect(formatTimeEn(DateTime(2026, 1, 1, 12, 0)), '12:00 PM');
      expect(formatTimeEn(DateTime(2026, 1, 1, 18, 30)), '6:30 PM');
      expect(formatTimeEn(DateTime(2026, 1, 1, 0, 15)), '12:15 AM');
    });
    test('date + time', () => expect(formatDateTimeEn(DateTime(2026, 10, 14, 10)), '14 Oct 2026, 10:00 AM'));
  });

  group('reading old text dates', () {
    test('"14 Oct 2026"', () => expect(parseDateLabel('14 Oct 2026'), DateTime(2026, 10, 14)));
    test('Malay month "14 Ogo 2026"', () => expect(parseDateLabel('14 Ogo 2026'), DateTime(2026, 8, 14)));
    test('full month name "3 October 2026"', () => expect(parseDateLabel('3 October 2026'), DateTime(2026, 10, 3)));
    test('"14/10/2026"', () => expect(parseDateLabel('14/10/2026'), DateTime(2026, 10, 14)));
    test('nonsense gives null', () {
      expect(parseDateLabel('tomorrow'), isNull);
      expect(parseDateLabel(''), isNull);
      expect(parseDateLabel(null), isNull);
    });
    test('adds a "2:30 PM" time label', () {
      expect(withTimeLabel(DateTime(2026, 10, 14), '2:30 PM'), DateTime(2026, 10, 14, 14, 30));
      expect(withTimeLabel(DateTime(2026, 10, 14), '12:00 AM'), DateTime(2026, 10, 14, 0, 0));
      expect(withTimeLabel(DateTime(2026, 10, 14), 'soon'), DateTime(2026, 10, 14));
    });
  });

  group('screen dates follow the language', () {
    test('English month', () => expect(formatDate(DateTime(2026, 8, 1)), '1 Aug 2026'));
    test('Malay month', () async {
      await LanguageController.instance.set(AppLanguage.malay);
      expect(formatDate(DateTime(2026, 8, 1)), '1 Ogo 2026');
      expect(formatDate(DateTime(2026, 12, 25)), '25 Dis 2026');
      // Saving is still English.
      expect(formatDateEn(DateTime(2026, 8, 1)), '1 Aug 2026');
    });
  });

  group('small helpers', () {
    test('asText trims and falls back', () {
      expect(asText('  hi  '), 'hi');
      expect(asText(null, 'none'), 'none');
      expect(asText('   ', 'none'), 'none');
    });
    test('asDouble reads numbers and number text', () {
      expect(asDouble(3), 3.0);
      expect(asDouble('24.5'), 24.5);
      expect(asDouble('abc'), isNull);
    });
    test('timeAgo', () {
      expect(timeAgo(null), '');
      expect(timeAgo(DateTime.now()), 'just now');
      expect(timeAgo(DateTime.now().subtract(const Duration(minutes: 5))), '5 min ago');
      expect(timeAgo(DateTime.now().subtract(const Duration(hours: 3))), '3 hr ago');
      expect(timeAgo(DateTime.now().subtract(const Duration(days: 2))), '2 days ago');
    });
  });
}
