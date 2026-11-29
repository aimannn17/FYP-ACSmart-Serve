import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../i18n/translator.dart';
import '../models/customer_account.dart';
import '../models/service_address.dart';
import 'actor.dart';
import 'request_service.dart' show ActionNotAllowed;
import 'technician_service.dart';

// =====================================================
// ACCOUNT + APP SETTINGS
// =====================================================

class AccountService {
  AccountService._();

  static final _db = FirebaseFirestore.instance;

  static Stream<Map<String, dynamic>> watchUser(String uid) =>
      _db.collection('users').doc(uid).snapshots().map((d) => d.data() ?? <String, dynamic>{});

  /// Every customer profile, newest first (admin only: the security rules
  /// let only the admin read other people's profiles).
  static Stream<List<CustomerAccount>> watchCustomers() => _db.collection('users').snapshots().map((s) {
        final list = [for (final d in s.docs) if (CustomerAccount.isCustomer(d.data())) CustomerAccount.fromDoc(d)];
        final old = DateTime(2000);
        list.sort((a, b) => (b.createdAt ?? old).compareTo(a.createdAt ?? old));
        return list;
      });

  /// Saves a new account's profile: users/{uid}, plus a 'pending'
  /// technician card for technicians. Used by the register screen and by
  /// "Finish setting up your account" (when a sign-up was cut off after
  /// the login was made but before the profile was saved).
  ///
  /// Runs in a transaction that first checks the profile is really
  /// missing ON THE SERVER, so it can never overwrite an existing
  /// profile (for example when the phone is offline).
  /// Returns false if the profile already existed.
  static Future<bool> createProfile({
    required String uid,
    required String name,
    required String email,
    required String phone,
    required String role,
    // Customers: where the AC is (required for customers on sign-up).
    ServiceAddress? address,
  }) async {
    final cleanName = name.trim();
    final cleanRole = role.trim().toLowerCase();
    if (cleanName.isEmpty) throw ActionNotAllowed(tr('Name cannot be empty.'));
    if (cleanRole != 'customer' && cleanRole != 'technician') {
      throw ActionNotAllowed(tr('Choose Customer or Technician.'));
    }
    if (address != null && !address.isComplete) {
      throw ActionNotAllowed(tr('Please complete the service address.'));
    }
    final userRef = _db.collection('users').doc(uid);
    final techRef = _db.collection('technicians').doc(uid);

    final created = await _db.runTransaction<bool>((tx) async {
      final existing = await tx.get(userRef);
      if (existing.exists) return false;
      final techCard = cleanRole == 'technician' ? await tx.get(techRef) : null;
      tx.set(userRef, {
        'name': cleanName,
        'email': email.trim(),
        'phone': phone.trim(),
        'role': cleanRole,
        if (address != null && cleanRole == 'customer') ...addressFields(address),
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (techCard != null && !techCard.exists) {
        tx.set(techRef, TechnicianService.newApplication(uid: uid, name: cleanName, email: email.trim(), phone: phone.trim()));
      }
      return true;
    });

    if (created && cleanRole == 'technician') {
      // Let the admins know someone is waiting. If this fails the
      // application still exists; the admin will see it in the list.
      try {
        await TechnicianService.notifyAdminsOfApplication(uid, cleanName);
      } catch (_) {}
    }
    Actor.clearCache();
    return created;
  }

  /// The two address fields of users/{uid}: the one-line text (read by
  /// older screens and used to fill bookings) and the separate parts.
  static Map<String, dynamic> addressFields(ServiceAddress address) => {
        'address': address.formatted,
        'addressDetails': address.toMap(),
      };

  /// Name / phone / address. The role can never be changed here (the
  /// security rules also block it).
  /// [address]: a complete address, or ServiceAddress.empty to remove it.
  static Future<void> updateProfile(String uid, {String? name, String? phone, ServiceAddress? address}) async {
    if (name != null && name.trim().isEmpty) throw ActionNotAllowed(tr('Name cannot be empty.'));
    if (address != null && !address.isEmpty && !address.isComplete) {
      throw ActionNotAllowed(tr('Please complete the service address.'));
    }
    final data = <String, dynamic>{
      if (name != null) 'name': name.trim(),
      if (phone != null) 'phone': phone.trim(),
      if (address != null && address.isEmpty) 'address': '',
      if (address != null && address.isEmpty) 'addressDetails': FieldValue.delete(),
      if (address != null && !address.isEmpty) ...addressFields(address),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    await _db.collection('users').doc(uid).set(data, SetOptions(merge: true));
    // Keep the technician card in step with the user profile.
    final tech = await _db.collection('technicians').doc(uid).get();
    if (tech.exists && (name != null || phone != null)) {
      await tech.reference.update({
        if (name != null) 'name': name.trim(),
        if (phone != null) 'phone': phone.trim(),
      });
    }
    Actor.clearCache();
  }

  /// Change password the secure way: Firebase asks for the CURRENT
  /// password first (re-authentication), then sets the new one.
  /// The password itself is never stored in Firestore.
  static Future<void> changePassword({required String currentPassword, required String newPassword}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) throw ActionNotAllowed(tr('You are not signed in.'));
    if (newPassword.length < 6) throw ActionNotAllowed(tr('The new password must be at least 6 characters.'));
    try {
      final cred = EmailAuthProvider.credential(email: user.email!, password: currentPassword);
      await user.reauthenticateWithCredential(cred);
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'wrong-password':
        case 'invalid-credential':
          throw ActionNotAllowed(tr('Your current password is not correct.'));
        case 'weak-password':
          throw ActionNotAllowed(tr('That password is too weak.'));
        case 'too-many-requests':
          throw ActionNotAllowed(tr('Too many tries. Please wait a few minutes.'));
        default:
          throw ActionNotAllowed(e.message ?? tr('Could not change the password.'));
      }
    }
  }

  /// Sends Firebase's "reset your password" e-mail.
  static Future<void> sendPasswordReset() async {
    final email = FirebaseAuth.instance.currentUser?.email;
    if (email == null) throw ActionNotAllowed(tr('No e-mail on this account.'));
    await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
  }

  /// "Forgot password?" on the login screen (nobody is logged in yet).
  /// An unknown e-mail is treated as success, so the screen never
  /// reveals who has an account.
  static Future<void> sendPasswordResetTo(String email) async {
    final address = email.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address)) {
      throw ActionNotAllowed(tr('Please enter a valid e-mail address.'));
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: address);
    } on FirebaseAuthException catch (e) {
      switch (e.code) {
        case 'user-not-found':
          return;
        case 'invalid-email':
          throw ActionNotAllowed(tr('Please enter a valid e-mail address.'));
        case 'too-many-requests':
          throw ActionNotAllowed(tr('Too many tries. Please wait a few minutes and try again.'));
        case 'network-request-failed':
          throw ActionNotAllowed(tr('No internet connection. Please try again.'));
        default:
          rethrow;
      }
    }
  }

  static Future<void> signOut() async {
    Actor.clearCache();
    await FirebaseAuth.instance.signOut();
  }
}

// =====================================================
// APP SETTINGS (document settings/app, edited by the admin)
//   serviceCategories: ['Air Conditioner Cleaning', 'Maintenance', 'Repair']
// The customer's booking screen reads this list, so the admin can add
// or remove service types without a new app version.
// =====================================================

const List<String> defaultServiceCategories = ['Air Conditioner Cleaning', 'Maintenance', 'Repair'];

class AppSettingsService {
  AppSettingsService._();

  static DocumentReference<Map<String, dynamic>> get doc => FirebaseFirestore.instance.collection('settings').doc('app');

  static Stream<List<String>> serviceCategories() => doc.snapshots().map((d) {
        final list = ((d.data()?['serviceCategories'] as List?) ?? const []).map((e) => e.toString()).where((s) => s.trim().isNotEmpty).toList();
        return list.isEmpty ? defaultServiceCategories : list;
      });

  static Future<void> saveServiceCategories(List<String> list) {
    final clean = <String>[];
    for (final s in list.map((e) => e.trim())) {
      if (s.isNotEmpty && !clean.any((c) => c.toLowerCase() == s.toLowerCase())) clean.add(s);
    }
    if (clean.isEmpty) throw ActionNotAllowed(tr('Keep at least one service category.'));
    return doc.set({'serviceCategories': clean, 'updatedAt': FieldValue.serverTimestamp()}, SetOptions(merge: true));
  }
}
