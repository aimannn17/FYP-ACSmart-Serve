import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/app/admin_login_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Admin login screen tests. They need no Firebase connection, because
// nothing here reaches the "sign in" step.
// Run with:  flutter test
//
// The shared logic (requests, chat, reminders, Malay) is tested in
// ac_shared\test, and the security rules in firestore_rules_test.

Widget _app() => MaterialApp(
      theme: AppTheme.light,
      home: const AdminLoginPage(),
    );

TextField _passwordField(WidgetTester tester) =>
    tester.widget<TextField>(find.widgetWithText(TextField, 'Password'));

void main() {
  testWidgets('login screen shows the admin form', (tester) async {
    await tester.pumpWidget(_app());
    expect(find.text('Sign in to AC Smart Admin'), findsOneWidget);
    expect(find.text('Administrator access only.'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Password'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('empty e-mail or password is refused before signing in', (tester) async {
    await tester.pumpWidget(_app());
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Please enter both email and password'), findsOneWidget);

    // Only the e-mail filled in: still refused.
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'admin@example.com');
    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Please enter both email and password'), findsWidgets);
  });

  testWidgets('the eye button shows and hides the password', (tester) async {
    await tester.pumpWidget(_app());
    expect(_passwordField(tester).obscureText, isTrue);
    await tester.tap(find.byIcon(LucideIcons.eyeOff));
    await tester.pump();
    expect(_passwordField(tester).obscureText, isFalse);
    await tester.tap(find.byIcon(LucideIcons.eye));
    await tester.pump();
    expect(_passwordField(tester).obscureText, isTrue);
  });
}
