import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/i18n/ms_app.dart';
import 'package:ac_smartserve/features/auth/finish_account_screen.dart';
import 'package:ac_smartserve/features/auth/login_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Screen tests that need no Firebase connection.
// Run all tests with:  flutter test

// A signed-in user without a profile (only the parts the screen reads).
class _FakeUser extends Fake implements User {
  @override
  String get uid => 'u1';
  @override
  String? get email => 'aina@example.com';
  @override
  String? get displayName => null;
}

Widget _app(Widget home) => MaterialApp(
      key: ValueKey(LanguageController.instance.code),
      theme: AppTheme.mobileLight,
      home: home,
    );

void main() {
  setUpAll(() {
    LanguageController.useTestStorage();
    Translations.addMalay(malayApp);
  });
  tearDown(() => LanguageController.instance.set(AppLanguage.english));

  testWidgets('login screen shows the form and "Forgot password?"', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(const LoginScreen()));
    expect(find.text('Welcome Back'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
  });

  testWidgets('"Forgot password?" opens the reset dialog with the typed e-mail', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(const LoginScreen()));
    await tester.enterText(find.byType(TextField).first, 'aina@example.com');
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('Reset your password'), findsOneWidget);
    // The e-mail is copied into the dialog.
    expect(find.widgetWithText(TextField, 'aina@example.com'), findsWidgets);
  });

  testWidgets('login screen in Bahasa Melayu', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await LanguageController.instance.set(AppLanguage.malay);
    await tester.pumpWidget(_app(const LoginScreen()));
    expect(find.text('Forgot password?'), findsNothing);
    expect(find.text(Translations.malay['Forgot password?']!), findsOneWidget);
    expect(find.text(Translations.malay['Welcome Back']!), findsOneWidget);
  });

  testWidgets('a cut-off sign-up shows "Finish setting up" instead of loading forever', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(FinishAccountScreen(user: _FakeUser(), wait: const Duration(seconds: 6))));
    // First a short wait, in case the register screen is still saving.
    expect(find.text('Setting up your account...'), findsOneWidget);
    expect(find.text('Finish setting up your account'), findsNothing);

    await tester.pump(const Duration(seconds: 7));
    expect(find.text('Finish setting up your account'), findsOneWidget);
    expect(find.text('Signed in as aina@example.com'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);

    // No name: refused before anything is sent to Firebase.
    await tester.tap(find.text('Save and continue'));
    await tester.pump();
    expect(find.text('Please enter your name.'), findsOneWidget);
  });
}
