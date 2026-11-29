import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/formatters.dart';
import 'service_address.dart';

/// A customer's profile (users/{uid} with role "customer", read-only).
/// Profiles without a role are customers too, like in the phone app.
class CustomerAccount {
  CustomerAccount._(this.uid, Map<String, dynamic> d)
      : name = asText(d['name'], 'Customer'),
        email = asText(d['email']),
        phone = asText(d['phone']),
        address = ServiceAddress.fromUser(d),
        createdAt = asDateTime(d['createdAt']);

  factory CustomerAccount.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) => CustomerAccount._(doc.id, doc.data() ?? const {});

  static bool isCustomer(Map<String, dynamic> data) {
    final role = asText(data['role'], 'customer').trim().toLowerCase();
    return role == 'customer';
  }

  final String uid;
  final String name;
  final String email;
  final String phone;
  final ServiceAddress address;
  final DateTime? createdAt;
}
