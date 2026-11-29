import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../i18n/translator.dart';

// =====================================================
// ACTOR = "who is doing this action"
// Every write records who did it (uid, name and role), so the
// timeline and notifications can say "Cancelled by Aina (customer)".
// The role comes from users/{uid}.role, which the security rules
// also check, so a user cannot pretend to be someone else.
// =====================================================

class Actor {
  const Actor({required this.uid, required this.name, required this.role});

  final String uid;
  final String name;
  final String role; // 'customer' | 'technician' | 'admin'

  bool get isAdmin => role == 'admin';
  bool get isTechnician => role == 'technician';
  bool get isCustomer => role == 'customer';

  static Actor? _cached;

  /// Reads the signed-in user's profile once and remembers it.
  static Future<Actor> current() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError(tr('You are not signed in.'));
    if (_cached != null && _cached!.uid == user.uid) return _cached!;
    final doc = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
    final d = doc.data() ?? const {};
    _cached = Actor(
      uid: user.uid,
      name: (d['name'] ?? user.email ?? 'User').toString(),
      role: (d['role'] ?? 'customer').toString().trim().toLowerCase(),
    );
    return _cached!;
  }

  /// Call after the user edits their name, and on sign-out.
  static void clearCache() => _cached = null;
}
