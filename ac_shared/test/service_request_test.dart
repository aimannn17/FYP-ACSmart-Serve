import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  group('request numbers (SR-xxxx)', () {
    test('uses requestNo', () => expect(request({'requestNo': 1042}).code, 'SR-1042'));
    test('a saved requestCode wins', () => expect(request({'requestNo': 1042, 'requestCode': 'SR-2000'}).code, 'SR-2000'));
    test('old request without a number shows # + id', () => expect(request({}, id: 'xyz123abc').code, '#XYZ123'));
  });

  group('status', () {
    test('old "Approved" is read as Assigned', () => expect(RequestStatus.normalize('Approved'), RequestStatus.assigned));
    test('spellings of in progress / cancelled', () {
      expect(RequestStatus.normalize('in_progress'), RequestStatus.inProgress);
      expect(RequestStatus.normalize('Canceled'), RequestStatus.cancelled);
    });
    test('unknown or missing becomes Pending', () {
      expect(RequestStatus.normalize(null), RequestStatus.pending);
      expect(RequestStatus.normalize('???'), RequestStatus.pending);
    });
  });

  group('who may cancel', () {
    test('customer can cancel Pending and Assigned', () {
      expect(request({'status': 'Pending'}).customerCanCancel, isTrue);
      expect(request({'status': 'Assigned'}).customerCanCancel, isTrue);
    });
    test('customer can NOT cancel once work started or finished', () {
      expect(request({'status': 'In Progress'}).customerCanCancel, isFalse);
      expect(request({'status': 'Completed'}).customerCanCancel, isFalse);
      expect(request({'status': 'Cancelled'}).customerCanCancel, isFalse);
    });
  });

  group('technician answer', () {
    test('assigned but not accepted = waiting for answer', () {
      final r = request({'status': 'Assigned', 'technicianId': 't1'});
      expect(r.waitingForTechnicianAnswer, isTrue);
      expect(r.isAccepted, isFalse);
    });
    test('accepted', () {
      final r = request({'status': 'Assigned', 'technicianId': 't1', 'technicianResponse': 'Accepted'});
      expect(r.waitingForTechnicianAnswer, isFalse);
      expect(r.isAccepted, isTrue);
    });
  });

  group('appointment time', () {
    test('confirmedAt from the Timestamp field', () {
      final at = DateTime(2026, 11, 2, 10);
      expect(request({'confirmedAt': Timestamp.fromDate(at)}).confirmedAt, at);
    });
    test('older requests: date + time text count as confirmed', () {
      final r = request({'date': '2 Nov 2026', 'time': '3:00 PM'});
      expect(r.confirmedAt, DateTime(2026, 11, 2, 15));
      expect(r.isConfirmed, isTrue);
    });
    test('no time = not confirmed yet', () {
      final r = request({'preferredAt': Timestamp.fromDate(DateTime(2026, 11, 2, 9))});
      expect(r.isConfirmed, isFalse);
      expect(r.appointmentOrPreferred, DateTime(2026, 11, 2, 9));
    });
    test('delay only counts while Assigned', () {
      final eta = Timestamp.fromDate(DateTime(2026, 11, 2, 11));
      expect(request({'status': 'Assigned', 'delayedUntil': eta}).isDelayed, isTrue);
      expect(request({'status': 'Completed', 'delayedUntil': eta}).isDelayed, isFalse);
    });
  });

  group('job chat', () {
    test('no technician = no chat', () => expect(ChatService.hasChat(request({'status': 'Pending'})), isFalse));
    test('open while Assigned or In Progress', () {
      expect(ChatService.isOpen(request({'status': 'Assigned', 'technicianId': 't1'})), isTrue);
      expect(ChatService.isOpen(request({'status': 'In Progress', 'technicianId': 't1'})), isTrue);
    });
    test('closed (read only) after Completed or Cancelled', () {
      final done = request({'status': 'Completed', 'technicianId': 't1'});
      expect(ChatService.hasChat(done), isTrue);
      expect(ChatService.isOpen(done), isFalse);
      expect(ChatService.isOpen(request({'status': 'Cancelled', 'technicianId': 't1'})), isFalse);
    });
  });

  test('newest first, missing dates last', () {
    final a = request({'createdAt': Timestamp.fromDate(DateTime(2026, 1, 1))}, id: 'aaaaaaa');
    final b = request({'createdAt': Timestamp.fromDate(DateTime(2026, 3, 1))}, id: 'bbbbbbb');
    final c = request({}, id: 'ccccccc');
    expect(sortNewestFirst([a, c, b]).map((r) => r.id), ['bbbbbbb', 'aaaaaaa', 'ccccccc']);
  });

  group('admin status changes', () {
    const p = RequestStatus.pending, a = RequestStatus.assigned, i = RequestStatus.inProgress;
    test('allowed between Pending, Assigned and In Progress', () {
      for (final from in [p, a, i]) {
        for (final to in [p, a, i]) {
          expect(RequestService.adminStatusProblem(from, to), isNull, reason: '$from -> $to');
        }
      }
    });
    test('Completed, On Hold and Cancelled are refused', () {
      expect(RequestService.adminStatusProblem(i, RequestStatus.completed), isNotNull);
      expect(RequestService.adminStatusProblem(i, RequestStatus.onHold), isNotNull);
      expect(RequestService.adminStatusProblem(RequestStatus.onHold, i), isNotNull);
      expect(RequestService.adminStatusProblem(RequestStatus.onHold, p), isNotNull);
      expect(RequestService.adminStatusProblem(a, RequestStatus.cancelled), isNotNull);
      expect(RequestService.adminStatusProblem(RequestStatus.completed, p), isNotNull);
      expect(RequestService.adminStatusProblem(RequestStatus.cancelled, a), isNotNull);
    });
  });

  test('reason text joins the choice and the details', () {
    expect(const ReasonResult('Too far', '').combined, 'Too far');
    expect(const ReasonResult('Other', 'Sick today').combined, 'Other – Sick today');
    expect(const ReasonResult('', 'Changed my mind').combined, 'Changed my mind');
  });
}
