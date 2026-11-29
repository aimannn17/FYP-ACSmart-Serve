import 'package:ac_shared/ac_shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(LanguageController.useTestStorage);
  tearDown(() => LanguageController.instance.set(AppLanguage.english));

  test('English: text comes back as written, placeholders filled', () async {
    await LanguageController.instance.set(AppLanguage.english);
    expect(tr('Book Service'), 'Book Service');
    expect(tr('Cancel {code}?', {'code': 'SR-1042'}), 'Cancel SR-1042?');
  });

  test('Malay: translated, and unknown text stays English', () async {
    Translations.addMalay({'Hello {name}': 'Helo {name}'});
    await LanguageController.instance.set(AppLanguage.malay);
    expect(LanguageController.instance.isMalay, isTrue);
    expect(tr('Hello {name}', {'name': 'Aina'}), 'Helo Aina');
    expect(tr('Some text nobody translated'), 'Some text nobody translated');
  });

  test('only English and Malay are possible', () async {
    await LanguageController.instance.set('fr');
    expect(LanguageController.instance.code, AppLanguage.english);
  });

  test('statuses have Malay names', () {
    for (final s in RequestStatus.all) {
      expect(Translations.malay.containsKey(s), isTrue, reason: '$s has no Malay');
    }
  });
}
