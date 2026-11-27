import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ms_shared.dart';

// =====================================================
// LANGUAGE (English / Bahasa Melayu)
//
// Every text on screen is written in English inside tr():
//     Text(tr('Book Service'))
//     Text(tr('Cancel {code}?', {'code': r.code}))
// When Malay is chosen, tr() looks the English text up in the Malay
// dictionary (ms_shared.dart here, plus the app's own ms_app.dart).
// Anything missing simply stays in English, so nothing ever breaks.
//
// Values SAVED in Firestore (status, reasons, ...) always stay in
// English, so all apps keep understanding each other. Only what is
// SHOWN is translated.
// =====================================================

class AppLanguage {
  AppLanguage._();
  static const english = 'en';
  static const malay = 'ms';
}

class LanguageController extends ChangeNotifier {
  LanguageController._();
  static final LanguageController instance = LanguageController._();

  String _code = AppLanguage.english;
  String _prefsKey = 'app_language';

  String get code => _code;
  bool get isMalay => _code == AppLanguage.malay;

  /// Reads the saved choice. Call once in main() before runApp().
  Future<void> load({String prefsKey = 'app_language'}) async {
    _prefsKey = prefsKey;
    try {
      final prefs = await SharedPreferences.getInstance();
      _code = prefs.getString(prefsKey) == AppLanguage.malay ? AppLanguage.malay : AppLanguage.english;
    } catch (_) {
      // No saved choice (or storage not available): stay in English.
    }
    notifyListeners();
  }

  /// For tests only: keep the choice in memory instead of on the device.
  @visibleForTesting
  static void useTestStorage() =>
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({});

  Future<void> set(String code) async {
    final next = code == AppLanguage.malay ? AppLanguage.malay : AppLanguage.english;
    if (next == _code) return;
    _code = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, next);
    } catch (_) {}
  }
}

class Translations {
  Translations._();

  static final Map<String, String> _malay = {...malayShared};

  /// Each app adds its own dictionary at start-up.
  static void addMalay(Map<String, String> words) => _malay.addAll(words);

  static Map<String, String> get malay => Map.unmodifiable(_malay);
}

/// Translates [english] into the chosen language.
/// `{name}` placeholders are filled from [args] AFTER translating.
String tr(String english, [Map<String, Object?> args = const {}]) {
  var text = LanguageController.instance.isMalay ? (Translations._malay[english] ?? english) : english;
  args.forEach((key, value) => text = text.replaceAll('{$key}', '${value ?? ''}'));
  return text;
}
