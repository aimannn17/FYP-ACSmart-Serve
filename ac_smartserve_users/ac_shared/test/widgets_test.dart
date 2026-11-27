import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(theme: AppTheme.mobileLight, home: Scaffold(body: child));

void main() {
  setUpAll(LanguageController.useTestStorage);
  tearDown(() => LanguageController.instance.set(AppLanguage.english));

  testWidgets('forgot password: a wrong e-mail is refused before anything is sent', (tester) async {
    await tester.pumpWidget(_app(Builder(
      builder: (context) => TextButton(onPressed: () => showForgotPasswordDialog(context), child: const Text('open')),
    )));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Reset your password'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'not-an-email');
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter a valid e-mail address.'), findsOneWidget);
  });

  testWidgets('empty state shows its title and message', (tester) async {
    await tester.pumpWidget(_app(const EmptyState(icon: Icons.inbox, title: 'Nothing here', message: 'Come back later')));
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.text('Come back later'), findsOneWidget);
  });

  testWidgets('language setting switches to Malay', (tester) async {
    await tester.pumpWidget(_app(const LanguageSetting()));
    await tester.tap(find.text('Bahasa Melayu'));
    await tester.pumpAndSettle();
    expect(LanguageController.instance.isMalay, isTrue);
  });
}
