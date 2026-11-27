import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';

import '../models/ac_unit.dart';
import 'actor.dart';
import 'request_service.dart' show ActionNotAllowed;

// =====================================================
// AC CONTROL SERVICE
//
// HOW A COMMAND TRAVELS
//   1. sendCommand() checks the values and saves them as DESIRED,
//      with commandStatus = 'pending' and a new commandId.
//   2. SIMULATED unit (no hardware yet): this app waits ~1.5 s and
//      then copies DESIRED -> CONFIRMED and marks 'success'. The screen
//      says "Simulated" so nobody thinks a real AC changed.
//   3. REAL unit (simulated: false): an ESP32 (or similar) listening
//      to its own document must apply the change and write the
//      confirmed values + 'success' or 'failed'. If nothing answers in
//      [deviceTimeout], the app marks the command 'failed'.
//
// Nothing here talks to real hardware. See IOT_SETUP.md for what is
// still needed for that.
// =====================================================

class AcControlService {
  AcControlService._();

  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get units => _db.collection('airConditioners');

  static const Duration simulatedDelay = Duration(milliseconds: 1500);
  static const Duration deviceTimeout = Duration(seconds: 20);

  static Stream<List<AcUnit>> ownedBy(String uid) => units.where('ownerId', isEqualTo: uid).snapshots().map(_sorted);

  /// Admin only.
  static Stream<List<AcUnit>> all() => units.snapshots().map(_sorted);

  static Stream<AcUnit?> watch(String id) => units.doc(id).snapshots().map((d) => d.exists ? AcUnit.fromDoc(d) : null);

  static List<AcUnit> _sorted(QuerySnapshot<Map<String, dynamic>> snap) =>
      snap.docs.map(AcUnit.fromDoc).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  // ---------------- customer's own list of units ----------------

  static Future<void> addUnit(Actor owner, {required String name, String location = '', String brand = ''}) async {
    if (name.trim().isEmpty) throw ActionNotAllowed(tr('Please give the AC a name.'));
    await units.add({
      'name': name.trim(),
      'location': location.trim(),
      'brand': brand.trim(),
      'ownerId': owner.uid,
      'customerName': owner.name,
      'status': 'Operational',
      // Starting values for the simulator. A real device would
      // overwrite these with what it actually reads.
      'simulated': true,
      'power': false,
      'setTemperature': 24,
      'fanSpeed': 'Auto',
      'mode': 'Cool',
      'temperature': 28.0,
      'commandStatus': AcCommandStatus.idle,
      'lastSeen': FieldValue.serverTimestamp(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> updateUnitInfo(String id, {required String name, String location = '', String brand = ''}) {
    if (name.trim().isEmpty) throw ActionNotAllowed(tr('Please give the AC a name.'));
    return units.doc(id).update({'name': name.trim(), 'location': location.trim(), 'brand': brand.trim()});
  }

  static Future<void> removeUnit(String id) => units.doc(id).delete();

  // ---------------- commands ----------------

  /// Sends a change. Only the values you pass are changed; the rest
  /// stay as they are. Returns the new commandId.
  static Future<String> sendCommand(
    AcUnit unit, {
    bool? power,
    int? setTemperature,
    String? fanSpeed,
    String? mode,
    bool simulateFailure = false,
  }) async {
    if (setTemperature != null && (setTemperature < acMinTemp || setTemperature > acMaxTemp)) {
      throw ActionNotAllowed(tr('Temperature must be between {min}°C and {max}°C.', {'min': acMinTemp, 'max': acMaxTemp}));
    }
    if (fanSpeed != null && !acFanSpeeds.contains(fanSpeed)) throw ActionNotAllowed(tr('Unknown fan speed.'));
    if (mode != null && !acModes.contains(mode)) throw ActionNotAllowed(tr('Unknown mode.'));
    if (unit.status == 'Offline' && !unit.simulated) throw ActionNotAllowed(tr('This AC is offline.'));

    final uid = (await Actor.current()).uid;
    final commandId = units.doc().id;

    await _db.runTransaction((tx) async {
      final snap = await tx.get(unit.ref);
      if (!snap.exists) throw ActionNotAllowed(tr('This AC was removed.'));
      final now = AcUnit.fromDoc(snap);
      final busy = now.isPending &&
          now.commandRequestedAt != null &&
          DateTime.now().difference(now.commandRequestedAt!) < deviceTimeout;
      if (busy) throw ActionNotAllowed(tr('Please wait – the last command is still being processed.'));

      // DESIRED = what the AC confirmed last time + the one change asked for.
      // (If the last command failed, its values are NOT carried over.)
      tx.update(unit.ref, {
        'desiredPower': power ?? now.power,
        'desiredSetTemperature': setTemperature ?? (now.setTemperature ?? 24).round(),
        'desiredFanSpeed': fanSpeed ?? _or(now.fanSpeed, 'Auto'),
        'desiredMode': mode ?? _or(now.mode, 'Cool'),
        'commandId': commandId,
        'commandStatus': AcCommandStatus.pending,
        'commandRequestedAt': FieldValue.serverTimestamp(),
        'commandRequestedBy': uid,
        'commandAckAt': null,
        'commandError': '',
      });
    });

    if (unit.simulated) {
      // The "device" answers after a short delay, like a real one would.
      Future.delayed(simulatedDelay, () => _simulateDevice(unit.ref, commandId, fail: simulateFailure));
    } else {
      Future.delayed(deviceTimeout, () => _failIfNoReply(unit.ref, commandId));
    }
    return commandId;
  }

  static String _or(String value, String fallback) => value.isNotEmpty ? value : fallback;

  /// Plays the part of the AC for simulated units.
  static Future<void> _simulateDevice(DocumentReference ref, String commandId, {required bool fail}) async {
    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (!snap.exists) return;
        final u = AcUnit.fromDoc(snap);
        if (u.commandId != commandId || !u.isPending) return; // a newer command replaced it

        if (fail) {
          tx.update(ref, {
            'commandStatus': AcCommandStatus.failed,
            'commandError': 'Simulated failure (test mode). The AC did not change.',
            'commandAckAt': FieldValue.serverTimestamp(),
          });
          return;
        }

        final power = u.desiredPower ?? u.power;
        final target = u.desiredSetTemperature ?? u.setTemperature ?? 24;
        final room = u.temperature ?? 28;
        // Simple fake room temperature: moves 1°C towards the target when on,
        // drifts back up towards 30°C when off.
        final newRoom = power ? (room > target ? room - 1 : room) : (room < 30 ? room + 0.5 : room);

        tx.update(ref, {
          'power': power,
          'setTemperature': target.round(),
          'fanSpeed': u.desiredFanSpeed.isEmpty ? u.fanSpeed : u.desiredFanSpeed,
          'mode': u.desiredMode.isEmpty ? u.mode : u.desiredMode,
          'temperature': double.parse(newRoom.toStringAsFixed(1)),
          'commandStatus': AcCommandStatus.success,
          'commandAckAt': FieldValue.serverTimestamp(),
          'lastSeen': FieldValue.serverTimestamp(),
        });
      });
    } catch (_) {
      // If the app was closed the command stays "pending"; the next
      // command (or the timeout check on screen) will clear it.
    }
  }

  static Future<void> _failIfNoReply(DocumentReference ref, String commandId) async {
    try {
      await _db.runTransaction((tx) async {
        final snap = await tx.get(ref);
        if (!snap.exists) return;
        final u = AcUnit.fromDoc(snap);
        if (u.commandId != commandId || !u.isPending) return;
        tx.update(ref, {
          'commandStatus': AcCommandStatus.failed,
          'commandError': 'No reply from the AC device within ${deviceTimeout.inSeconds} seconds.',
        });
      });
    } catch (_) {}
  }

  /// Called by the screen if it finds a command stuck on "pending"
  /// (for example the app was closed while waiting).
  static Future<void> clearStuck(AcUnit unit) async {
    if (!unit.isPending) return;
    // Right after sending, the server time is not filled in yet (null).
    if (unit.commandRequestedAt == null) return;
    if (DateTime.now().difference(unit.commandRequestedAt!) < deviceTimeout) return;
    await _failIfNoReply(unit.ref, unit.commandId);
  }
}
