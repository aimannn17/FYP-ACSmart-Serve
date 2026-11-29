import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../design/app_colors.dart';

import '../utils/formatters.dart';

// =====================================================
// TECHNICIAN (collection: technicians, document id = the user's uid)
//   name, role ('AC Technician'), status (availability)
//   userId, email, phone
//   approvalStatus  'pending' | 'approved' | 'rejected'
//   approvalReason  (why it was rejected)
//   appliedAt, reviewedAt, reviewedBy
//   skills          ['Cleaning', 'Repair', ...]
//   serviceAreas    ['Shah Alam', 'Klang', ...]
//
// Technicians created BEFORE approval existed have no
// approvalStatus. They are treated as already approved, so nobody
// who was working yesterday gets locked out today.
// =====================================================

class TechnicianApproval {
  TechnicianApproval._();
  static const String pending = 'pending';
  static const String approved = 'approved';
  static const String rejected = 'rejected';
}

const List<String> technicianAvailability = ['Available', 'Busy', 'Off Duty'];

const List<String> technicianSkillOptions = [
  'Cleaning',
  'Maintenance',
  'Repair',
  'Installation',
  'Gas Top-up',
  'Inverter AC',
  'Ceiling Cassette',
  'Commercial Units',
];

Color availabilityColor(String status) {
  switch (status) {
    case 'Available':
      return AppColors.success;
    case 'Busy':
      return AppColors.warning;
    default:
      return Colors.grey;
  }
}

class TechnicianProfile {
  TechnicianProfile(this.id, Map<String, dynamic> d)
      : name = asText(d['name'], 'Technician'),
        role = asText(d['role'], 'AC Technician'),
        availability = asText(d['status'], 'Available'),
        userId = asText(d['userId']),
        email = asText(d['email']),
        phone = asText(d['phone']),
        approvalStatus = asText(d['approvalStatus'], TechnicianApproval.approved).toLowerCase(),
        approvalReason = asText(d['approvalReason']),
        appliedAt = asDateTime(d['appliedAt']),
        reviewedAt = asDateTime(d['reviewedAt']),
        skills = ((d['skills'] as List?) ?? const []).map((e) => e.toString()).toList(),
        serviceAreas = ((d['serviceAreas'] as List?) ?? const []).map((e) => e.toString()).toList();

  factory TechnicianProfile.fromDoc(DocumentSnapshot doc) =>
      TechnicianProfile(doc.id, (doc.data() as Map<String, dynamic>?) ?? const {});

  final String id;
  final String name;
  final String role;
  final String availability;
  final String userId;
  final String email;
  final String phone;
  final String approvalStatus;
  final String approvalReason;
  final DateTime? appliedAt;
  final DateTime? reviewedAt;
  final List<String> skills;
  final List<String> serviceAreas;

  bool get isApproved => approvalStatus == TechnicianApproval.approved;
  bool get isPending => approvalStatus == TechnicianApproval.pending;
  bool get isRejected => approvalStatus == TechnicianApproval.rejected;
}
