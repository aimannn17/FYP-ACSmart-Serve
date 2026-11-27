import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../i18n/translator.dart';
import '../design/design.dart';

/// "Language: English | Bahasa Melayu" for the Settings pages.
/// Changing it reloads the app in the new language.
class LanguageSetting extends StatelessWidget {
  const LanguageSetting({super.key});

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    final lang = LanguageController.instance;
    return ListenableBuilder(
      listenable: lang,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.languages, color: g.accent),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Language'), style: const TextStyle(fontSize: 16)),
                      Text(tr('Saved on this phone.'), style: TextStyle(color: g.muted, fontSize: 13)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: const [
                  // Each name is written in its own language on purpose.
                  ButtonSegment(value: AppLanguage.english, label: Text('English')),
                  ButtonSegment(value: AppLanguage.malay, label: Text('Bahasa Melayu')),
                ],
                selected: {lang.code},
                showSelectedIcon: false,
                onSelectionChanged: (s) => lang.set(s.first),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
