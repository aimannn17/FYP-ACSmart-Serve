import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:ac_smartserve/features/customer/services/request_details_screen.dart';

/// Page names of the customer app. RoleShell.go() needs the exact text,
/// so they are kept in one place to avoid typing mistakes.
class CustomerMenu {
  CustomerMenu._();

  // Pages
  static const String dashboard = 'Dashboard';
  static const String myAcs = 'My Air Conditioners';
  static const String iot = 'IoT Control';
  static const String book = 'Book Service';
  static const String requests = 'My Requests';
  static const String subscription = 'Subscription';
  static const String payments = 'Payment History';
  static const String history = 'History / Reports';
  static const String notifications = 'Notifications';
  static const String ratings = 'Ratings / Feedback';
  static const String profile = 'Profile';
  static const String settings = 'Settings';
}

/// The 5 tabs of the bottom navigation bar.
class CustomerTab {
  CustomerTab._();

  static const String home = 'Home';
  static const String myAc = 'My AC';
  static const String services = 'Services';
  static const String history = 'History';
  static const String profile = 'Profile';
}

/// uid of the signed-in customer. The customer pages are only shown
/// after login, so this is never empty there.
String get currentUid => FirebaseAuth.instance.currentUser?.uid ?? '';

/// Opens the details page of one request.
void openRequestDetails(BuildContext context, String requestId) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => RequestDetailsScreen(requestId: requestId)));
}
