import 'package:flutter/foundation.dart';

/// True while RegisterScreen is creating a new account.
///
/// Firebase signs a new user in automatically the moment the account is
/// created. While this is true, AuthGate (main.dart) ignores that login and
/// keeps showing the LoginScreen, so the new user never lands on a home
/// screen. RegisterScreen then signs them out and sends them back to the
/// login page to log in themselves.
final ValueNotifier<bool> registrationInProgress = ValueNotifier<bool>(false);
