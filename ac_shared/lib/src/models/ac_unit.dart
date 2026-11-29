import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../design/app_colors.dart';

import '../utils/formatters.dart';

// =====================================================
// AIR CONDITIONER (collection: airConditioners)
//
// Two kinds of values live in each document:
//
//  1. CONFIRMED state  (what the AC itself reports)
//       power, setTemperature, fanSpeed, mode, temperature, lastSeen
//     Only the AC (or the simulator) writes these.
//
//  2. DESIRED state    (what the customer asked for)
//       desiredPower, desiredSetTemperature, desiredFanSpeed, desiredMode
//     + commandId, commandStatus ('idle' | 'pending' | 'success' | 'failed'),
//       commandRequestedAt, commandAckAt, commandError
//
// The app writes DESIRED + commandStatus 'pending'. A real device would
// read that, change the AC, then write the CONFIRMED values and set
// commandStatus to 'success' (or 'failed'). Until a device exists every
// unit has  simulated: true  and the app plays the device's part,
// clearly labelled "Simulated" on screen.
// =====================================================

const List<String> acStatuses = ['Operational', 'Needs Maintenance', 'Under Repair', 'Offline'];
const List<String> acFanSpeeds = ['Auto', 'Low', 'Medium', 'High'];
const List<String> acModes = ['Cool', 'Dry', 'Fan', 'Auto'];
const int acMinTemp = 16;
const int acMaxTemp = 30;

Color acStatusColor(String status) {
  switch (status) {
    case 'Operational':
      return AppColors.success;
    case 'Needs Maintenance':
      return AppColors.warning;
    case 'Under Repair':
      return AppColors.primary;
    default:
      return AppColors.danger;
  }
}

class AcCommandStatus {
  AcCommandStatus._();
  static const String idle = 'idle';
  static const String pending = 'pending';
  static const String success = 'success';
  static const String failed = 'failed';
}

class AcUnit {
  AcUnit(this.ref, Map<String, dynamic> d)
      : id = ref.id,
        name = asText(d['name'], 'AC Unit'),
        location = asText(d['location']),
        brand = asText(d['brand']),
        ownerId = asText(d['ownerId']),
        customerName = asText(d['customerName'] ?? d['ownerName']),
        status = _normaliseStatus(d['status']),
        power = d['power'] == true,
        temperature = asDouble(d['temperature']),
        setTemperature = asDouble(d['setTemperature']),
        fanSpeed = asText(d['fanSpeed']),
        mode = asText(d['mode'], 'Cool'),
        lastSeen = asDateTime(d['lastSeen']),
        simulated = d['simulated'] != false,
        desiredPower = d['desiredPower'] is bool ? d['desiredPower'] as bool : null,
        desiredSetTemperature = asDouble(d['desiredSetTemperature']),
        desiredFanSpeed = asText(d['desiredFanSpeed']),
        desiredMode = asText(d['desiredMode']),
        commandId = asText(d['commandId']),
        commandStatus = asText(d['commandStatus'], AcCommandStatus.idle),
        commandRequestedAt = asDateTime(d['commandRequestedAt']),
        commandAckAt = asDateTime(d['commandAckAt']),
        commandError = asText(d['commandError']);

  factory AcUnit.fromDoc(DocumentSnapshot doc) => AcUnit(doc.reference, (doc.data() as Map<String, dynamic>?) ?? const {});

  final DocumentReference ref;
  final String id;
  final String name;
  final String location;
  final String brand;
  final String ownerId;
  final String customerName;
  final String status;

  // confirmed (reported) state
  final bool power;
  final double? temperature;
  final double? setTemperature;
  final String fanSpeed;
  final String mode;
  final DateTime? lastSeen;

  /// true = no real device yet; the app simulates the device's reply.
  final bool simulated;

  // desired state + command tracking
  final bool? desiredPower;
  final double? desiredSetTemperature;
  final String desiredFanSpeed;
  final String desiredMode;
  final String commandId;
  final String commandStatus;
  final DateTime? commandRequestedAt;
  final DateTime? commandAckAt;
  final String commandError;

  bool get online => status != 'Offline';
  bool get needsAttention => status != 'Operational';
  bool get isPending => commandStatus == AcCommandStatus.pending;

  /// A real device that has not sent anything for 5 minutes is
  /// treated as not connected.
  bool get deviceLooksConnected =>
      simulated || (lastSeen != null && DateTime.now().difference(lastSeen!) < const Duration(minutes: 5));

  // Same matching the Air Conditioners pie chart uses.
  static String _normaliseStatus(dynamic raw) {
    final s = (raw ?? 'operational').toString().toLowerCase();
    if (s.contains('maint')) return 'Needs Maintenance';
    if (s.contains('repair')) return 'Under Repair';
    if (s.contains('offline')) return 'Offline';
    return 'Operational';
  }
}
