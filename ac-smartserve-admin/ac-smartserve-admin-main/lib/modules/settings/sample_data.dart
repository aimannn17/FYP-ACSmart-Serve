import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

// =====================================================
// ONE-TIME SAMPLE DATA (Settings → Data tools → Add sample data)
// Each collection is only filled if it is completely empty, so this
// can never overwrite real data. Every sample document has
// sample: true so it is easy to find and delete later.
// =====================================================

/// Returns a short summary like "Added: 4 requests, 4 technicians".
Future<String> seedSampleData() async {
  final added = <String>[];
  final now = DateTime.now();

  // ---------- service requests ----------
  final requests = RequestService.requests;
  if ((await requests.limit(1).get()).docs.isEmpty) {
    final samples = [
      {'issue': 'Aircond not cooling', 'status': RequestStatus.pending, 'days': 2},
      {'issue': 'Water leaking', 'status': RequestStatus.pending, 'days': 3},
      {'issue': 'Unusual noise', 'status': RequestStatus.pending, 'days': 5},
      {'issue': 'AC maintenance', 'status': RequestStatus.completed, 'days': -3},
      {'issue': 'Aircond not turning on', 'status': RequestStatus.pending, 'days': 1},
    ];
    for (final s in samples) {
      final doc = requests.doc();
      final preferred = DateTime(now.year, now.month, now.day, 10).add(Duration(days: s['days'] as int));
      await doc.set({
        // requestId must always be the same as the document id.
        'requestId': doc.id,
        'customerId': '',
        'customerName': 'Sample Customer',
        'phone': '',
        'issue': s['issue'],
        'location': 'Sample address',
        'description': 'Sample request added from Settings. Safe to delete.',
        'status': s['status'],
        'technicianId': null,
        'technicianName': null,
        'technicianResponse': '',
        'preferredAt': Timestamp.fromDate(preferred),
        'scheduleStatus': 'Preferred',
        'date': formatDate(preferred),
        'time': '',
        'timeline': [
          {'action': 'Sample request created', 'byName': 'Admin', 'byRole': 'admin', 'at': Timestamp.now(), 'note': ''},
        ],
        'sample': true,
        // createdAt is needed: lists sort by it.
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    // Give the new samples real request numbers (SR-1001 ...).
    await RequestService.assignMissingNumbers();
    added.add('${samples.length} requests');
  }

  // ---------- technicians ----------
  final techs = TechnicianService.col;
  if ((await techs.limit(1).get()).docs.isEmpty) {
    final samples = [
      {
        'name': 'Ahmad',
        'role': 'AC Technician',
        'status': 'Available',
        'skills': ['Cleaning', 'Maintenance'],
        'serviceAreas': ['Shah Alam'],
      },
      {
        'name': 'Farid',
        'role': 'Senior Technician',
        'status': 'Busy',
        'skills': ['Repair', 'Gas Top-up', 'Inverter AC'],
        'serviceAreas': ['Klang', 'Shah Alam'],
      },
      {
        'name': 'Hakim',
        'role': 'AC Technician',
        'status': 'Available',
        'skills': ['Installation'],
        'serviceAreas': ['Petaling Jaya'],
      },
      {
        'name': 'Amir',
        'role': 'AC Technician',
        'status': 'Available',
        'skills': ['Cleaning'],
        'serviceAreas': ['Subang Jaya'],
      },
    ];
    for (final s in samples) {
      // Sample technicians have no login, so they are added as already
      // approved (real technicians register in the app and wait).
      await techs.add({...s, 'approvalStatus': TechnicianApproval.approved, 'sample': true});
    }
    added.add('${samples.length} technicians');
  }

  // Subscriptions, quotations and payments are NOT added: a fake
  // "Active" plan would give fake plan benefits, and a fake quotation
  // or payment would look like real money. They only come from real
  // payments and completed jobs.

  // ---------- air conditioners ----------
  final acUnits = AcControlService.units;
  if ((await acUnits.limit(1).get()).docs.isEmpty) {
    // Sample units so the IoT pages have something to show. They are
    // SIMULATED (no real device behind them) and have no owner.
    final samples = [
      {
        'name': 'Sample AC 01',
        'location': 'Living room',
        'status': 'Operational',
        'power': true,
        'temperature': 24.5,
        'setTemperature': 24,
        'fanSpeed': 'Medium',
        'mode': 'Cool',
      },
      {
        'name': 'Sample AC 02',
        'location': 'Master bedroom',
        'status': 'Operational',
        'power': false,
        'temperature': 27.0,
        'setTemperature': 25,
        'fanSpeed': 'Low',
        'mode': 'Cool',
      },
      {
        'name': 'Sample AC 03',
        'location': 'Office',
        'status': 'Needs Maintenance',
        'power': true,
        'temperature': 26.8,
        'setTemperature': 23,
        'fanSpeed': 'High',
        'mode': 'Dry',
      },
      {'name': 'Sample AC 04', 'location': 'Shop lot', 'status': 'Offline', 'power': false, 'mode': 'Cool'},
    ];
    for (final s in samples) {
      await acUnits.add({
        ...s,
        'ownerId': '',
        'customerName': '',
        'simulated': true,
        'commandStatus': AcCommandStatus.idle,
        'sample': true,
        'lastSeen': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    added.add('${samples.length} AC units');
  }

  return added.isEmpty
      ? 'Nothing added: every collection already has data.'
      : 'Sample data added: ${added.join(', ')}.';
}
