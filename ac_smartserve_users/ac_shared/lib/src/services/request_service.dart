import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../i18n/translator.dart';

import '../models/app_notification.dart';
import '../models/care_plan.dart';
import '../models/quotation.dart';
import '../models/service_address.dart';
import '../models/service_photo.dart';
import '../models/service_request.dart';
import '../models/service_visit.dart';
import '../models/subscription.dart';
import '../utils/formatters.dart';
import 'actor.dart';
import 'care_service.dart';
import 'notification_service.dart';
import 'photo_service.dart';

/// Thrown when an action is not allowed right now (for example the
/// technician already started, so the customer can no longer cancel).
/// The message is written for the user, so screens can show it as-is.
class ActionNotAllowed implements Exception {
  ActionNotAllowed(this.message);
  final String message;
  @override
  String toString() => message;
}

// =====================================================
// REQUEST SERVICE
// Every change to a service request goes through here, so the
// customer, technician and admin apps all:
//   * check the current status first (inside a transaction, so two
//     people clicking at the same time cannot both win),
//   * save who/when/why,
//   * add a line to the request's timeline,
//   * create the matching in-app notifications in the SAME write.
// The Firestore security rules check the same things again on the
// server, so the app cannot be bypassed.
// =====================================================

class RequestService {
  RequestService._();

  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get requests => _db.collection('serviceRequests');
  static DocumentReference<Map<String, dynamic>> get _counter => _db.collection('counters').doc('serviceRequests');

  /// First request number ever handed out.
  static const int firstRequestNo = 1001;

  // ---------------------------------------------------------------
  // READING
  // ---------------------------------------------------------------

  static Stream<ServiceRequest?> watch(String id) =>
      requests.doc(id).snapshots().map((d) => d.exists ? ServiceRequest.fromDoc(d) : null);

  static Stream<List<ServiceRequest>> forCustomer(String uid) => requests
      .where('customerId', isEqualTo: uid)
      .snapshots()
      .map((s) => sortNewestFirst(s.docs.map(ServiceRequest.fromDoc).toList()));

  static Stream<List<ServiceRequest>> forTechnician(String uid) => requests
      .where('technicianId', isEqualTo: uid)
      .snapshots()
      .map((s) => sortNewestFirst(s.docs.map(ServiceRequest.fromDoc).toList()));

  /// Admin only (the rules block everyone else).
  static Stream<List<ServiceRequest>> all() =>
      requests.snapshots().map((s) => sortNewestFirst(s.docs.map(ServiceRequest.fromDoc).toList()));

  /// A job the technician ACCEPTED that is not finished yet (Assigned
  /// or In Progress), or null. While there is one, the technician is
  /// Busy. A job On Hold does not count: the technician is waiting
  /// (for parts or a return date) and can take other work meanwhile.
  static bool keepsTechnicianBusy(ServiceRequest r) =>
      r.isAccepted && (r.status == RequestStatus.assigned || r.status == RequestStatus.inProgress);

  static Future<ServiceRequest?> openJobOf(String technicianId, {String? exceptRequestId}) async {
    final snap = await requests.where('technicianId', isEqualTo: technicianId).get();
    for (final d in snap.docs) {
      final r = ServiceRequest.fromDoc(d);
      if (r.id != exceptRequestId && keepsTechnicianBusy(r)) return r;
    }
    return null;
  }

  // ---------------------------------------------------------------
  // HELPERS
  // ---------------------------------------------------------------

  static Map<String, dynamic> _timeline(Actor a, String action, [String note = '']) => {
        'action': action,
        'byUid': a.uid,
        'byName': a.name,
        'byRole': a.role,
        // serverTimestamp() is not allowed inside a list, so we use the
        // device clock here. createdAt/updatedAt still use server time.
        'at': Timestamp.now(),
        'note': note,
      };

  static Future<ServiceRequest> _read(Transaction tx, String id) async {
    final snap = await tx.get(requests.doc(id));
    if (!snap.exists) throw ActionNotAllowed(tr('This request no longer exists.'));
    return ServiceRequest.fromDoc(snap);
  }

  static NotificationDraft _note(String to, ServiceRequest r, String type, String title, String body,
          [String category = NotificationCategory.requests]) =>
      NotificationDraft(
        recipientId: to,
        title: title,
        body: body,
        type: type,
        category: category,
        requestId: r.id,
        requestCode: r.code,
      );

  /// [s] cut to at most [max] characters, ending with '…' when cut.
  static String _clip(String s, int max) {
    if (s.length <= max) return s;
    var end = max - 1;
    // Do not cut an emoji (two UTF-16 units) in half.
    if ((s.codeUnitAt(end - 1) & 0xFC00) == 0xD800) end--;
    return '${s.substring(0, end)}…';
  }

  /// Admin actions do not need to notify the admins again.
  static List<NotificationDraft> _toAdmins(Actor a, ServiceRequest r, String type, String title, String body,
          [String category = NotificationCategory.requests]) =>
      a.isAdmin ? const [] : [_note(adminsRecipient, r, type, title, body, category)];

  // ---------------------------------------------------------------
  // CREATE (customer)
  // The request number comes from ONE counter document. Reading and
  // increasing it inside a transaction means two customers booking at
  // the same second still get different numbers. The number is saved
  // once and never changed.
  // ---------------------------------------------------------------

  static Future<String> create({
    required Actor customer,
    required String phone,
    required String issue,
    required String location,
    required String description,
    required DateTime preferredAt,
    String preferredNote = '',
    String imageBase64 = '',
    String airConditionerId = '',
    String airConditionerName = '',
    // The separate address parts + map pin (saved as locationDetails).
    // [location] stays the one-line text older screens read.
    ServiceAddress? address,
    // A free workmanship re-service of this earlier, completed request.
    ServiceRequest? reServiceOf,
  }) async {
    if (address != null && !address.isComplete) {
      throw ActionNotAllowed(tr('Please complete the service address.'));
    }
    final now = DateTime.now();
    if (!preferredAt.isAfter(now)) {
      throw ActionNotAllowed(tr('Please choose a date and time in the future.'));
    }
    if (preferredAt.isAfter(now.add(const Duration(days: 180)))) {
      throw ActionNotAllowed(tr('Please choose a date within the next 6 months.'));
    }

    final extra = await _planFieldsForBooking(customer, airConditionerId, reServiceOf, now);
    final doc = requests.doc();
    final eventId = NotificationService.newEventId();

    return _db.runTransaction<String>((tx) async {
      final counterSnap = await tx.get(_counter);
      final current = counterSnap.data()?['next'];
      final no = current is num ? current.toInt() : firstRequestNo;
      final code = 'SR-$no';

      tx.set(_counter, {'next': no + 1});
      tx.set(doc, {
        'requestId': doc.id,
        'requestNo': no,
        'requestCode': code,
        'customerId': customer.uid,
        'customerName': customer.name,
        'phone': phone,
        'issue': issue,
        'location': location,
        if (address != null) 'locationDetails': address.toMap(),
        'description': description,
        'imageBase64': imageBase64,
        'airConditionerId': airConditionerId,
        'airConditionerName': airConditionerName,
        ...extra,
        'status': RequestStatus.pending,
        'technicianId': null,
        'technicianName': null,
        'technicianResponse': '',
        // What the customer would like. NOT a confirmed booking.
        'preferredAt': Timestamp.fromDate(preferredAt),
        'preferredNote': preferredNote,
        'scheduleStatus': 'Preferred',
        // Old text fields, kept for older screens. "time" stays empty
        // until someone confirms the appointment.
        'date': formatDateEn(preferredAt),
        'time': '',
        'timeline': [_timeline(customer, 'Request submitted', 'Preferred: ${formatDateTimeEn(preferredAt)}')],
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });

      final plan = extra['subscriberPlan'] is Map ? ' [${(extra['subscriberPlan'] as Map)['planName']}]' : '';
      final again = reServiceOf == null ? '' : ' Workmanship re-service of ${reServiceOf.code}.';
      NotificationService.addToTransaction(tx, eventId, customer.uid, [
        NotificationDraft(
          recipientId: adminsRecipient,
          title: 'New request $code$plan',
          body: '${customer.name} booked "$issue" for ${formatDateTimeEn(preferredAt)}.$again',
          type: 'request_created',
          requestId: doc.id,
          requestCode: code,
        ),
      ]);
      return code;
    });
  }

  /// AC Care plan fields saved with a new booking:
  ///   subscriberPlan          the plan the customer has right now (the
  ///                           admin sorts requests by it; the security
  ///                           rules check it against the subscription)
  ///   preferredTechnician...  "Same technician when available": who
  ///                           last completed a job on this AC unit
  ///   reServiceOf...          free workmanship re-service of an
  ///                           earlier job (checked by the rules too)
  static Future<Map<String, dynamic>> _planFieldsForBooking(
      Actor customer, String acId, ServiceRequest? original, DateTime now) async {
    final out = <String, dynamic>{};
    Subscription? sub;
    try {
      final snap = await CareService.subscriptions.doc(customer.uid).get();
      if (snap.exists) sub = Subscription.fromDoc(snap);
    } catch (_) {
      sub = null;
    }
    final settings = await CareService.loadSettings();
    final plan = (sub != null && sub.benefitsActiveAt(now)) ? settings.plan(sub.planId) : null;
    if (plan != null) {
      out['subscriberPlan'] = {'planId': plan.id, 'planName': plan.name};
      if (plan.sameTechnician && acId.isNotEmpty) {
        final mine = await requests.where('customerId', isEqualTo: customer.uid).get();
        ServiceRequest? last;
        for (final d in mine.docs) {
          final r = ServiceRequest.fromDoc(d);
          if (r.status != RequestStatus.completed || r.airConditionerId != acId || r.technicianId == null) continue;
          if (last == null || (r.completedAt ?? DateTime(2000)).isAfter(last.completedAt ?? DateTime(2000))) last = r;
        }
        if (last != null) {
          out['preferredTechnicianId'] = last.technicianId;
          out['preferredTechnicianName'] = last.technicianName ?? 'Technician';
        }
      }
    }
    if (original != null) {
      if (original.customerId != customer.uid) throw ActionNotAllowed(tr('You can only change your own requests.'));
      final q = await _db.collection('quotations').doc(original.id).get();
      final quotation = q.exists ? Quotation.fromDoc(q) : null;
      if (quotation == null || !quotation.canReServiceAt(now)) {
        throw ActionNotAllowed(tr('The free re-service period for this job has ended.'));
      }
      if (quotation.quote.acId != acId) throw ActionNotAllowed(tr('A re-service must be for the same AC unit.'));
      out['reServiceOf'] = original.id;
      out['reServiceOfCode'] = original.code;
    }
    return out;
  }

  // ---------------------------------------------------------------
  // CANCEL (customer, or admin)
  // ---------------------------------------------------------------

  static Future<void> cancel(Actor actor, String requestId, {String reason = ''}) async {
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      if (actor.isTechnician) throw ActionNotAllowed(tr('Technicians cannot cancel a request. Use Reject instead.'));
      if (actor.isCustomer && r.customerId != actor.uid) {
        throw ActionNotAllowed(tr('You can only cancel your own requests.'));
      }
      if (!r.customerCanCancel) {
        throw ActionNotAllowed(r.status == RequestStatus.inProgress
            ? tr('The technician has already started, so this request can no longer be cancelled.')
            : tr('This request is already {status}.', {'status': tr(r.status).toLowerCase()}));
      }
      tx.update(r.ref, {
        'status': RequestStatus.cancelled,
        'cancelledAt': FieldValue.serverTimestamp(),
        'cancelledBy': actor.uid,
        'cancelledByRole': actor.role,
        'cancelReason': reason,
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(actor, 'Cancelled', reason)]),
      });
      final why = reason.isEmpty ? '' : ' Reason: $reason';
      NotificationService.addToTransaction(tx, eventId, actor.uid, [
        if (actor.isAdmin) _note(r.customerId, r, 'request_cancelled', '${r.code} was cancelled', 'The admin cancelled your request.$why'),
        ..._toAdmins(actor, r, 'request_cancelled', '${r.code} cancelled', '${actor.name} cancelled "${r.issue}".$why'),
        if (r.technicianId != null)
          _note(r.technicianId!, r, 'request_cancelled', '${r.code} cancelled', 'This job was cancelled.$why'),
      ]);
    });
  }

  // ---------------------------------------------------------------
  // CHANGE THE SERVICE ADDRESS (customer)
  // Allowed until the technician starts the work. The technician and
  // the admin see the new address straight away (same document) and
  // get a notification.
  // ---------------------------------------------------------------

  static Future<void> updateLocation(Actor customer, String requestId, ServiceAddress address) async {
    if (!address.isComplete) throw ActionNotAllowed(tr('Please complete the service address.'));
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      if (r.customerId != customer.uid) throw ActionNotAllowed(tr('You can only change your own requests.'));
      if (r.status != RequestStatus.pending && r.status != RequestStatus.assigned) {
        throw ActionNotAllowed(r.status == RequestStatus.inProgress
            ? tr('The technician has already started, so the address can no longer be changed.')
            : tr('This request is already {status}.', {'status': tr(r.status).toLowerCase()}));
      }
      final text = address.formatted;
      if (text == r.location && ServiceAddress.fromRequest(r.raw) == address) return;
      tx.update(r.ref, {
        'location': text,
        'locationDetails': address.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(customer, 'Address changed', text)]),
      });
      NotificationService.addToTransaction(tx, eventId, customer.uid, [
        if (r.technicianId != null)
          _note(r.technicianId!, r, 'location_changed', 'New address for ${r.code}', 'The customer changed the service address to: $text'),
        ..._toAdmins(customer, r, 'location_changed', 'New address for ${r.code}', '${customer.name} changed the service address to: $text'),
      ]);
    });
  }

  // ---------------------------------------------------------------
  // ASSIGN / UNASSIGN (admin)
  // ---------------------------------------------------------------

  static Future<void> assign(Actor admin, String requestId, {required String? technicianId, String? technicianName}) async {
    final eventId = NotificationService.newEventId();

    // A technician who already ACCEPTED a job that is not finished yet
    // is busy: no second job until that one is done. The jobs
    // themselves are checked (not only the status field), so a status
    // that was not updated cannot hide a busy technician.
    if (technicianId != null) {
      final open = await openJobOf(technicianId, exceptRequestId: requestId);
      if (open != null) {
        throw ActionNotAllowed(tr('{name} is busy with {code} and cannot get another job until it is finished.',
            {'name': technicianName ?? tr('This technician'), 'code': open.code}));
      }
    }

    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      if (r.status == RequestStatus.completed || r.status == RequestStatus.cancelled) {
        throw ActionNotAllowed(tr('A {status} request cannot be reassigned.', {'status': tr(r.status).toLowerCase()}));
      }
      if (technicianId == r.technicianId) return;

      if (technicianId != null) {
        final tech = await tx.get(_db.collection('technicians').doc(technicianId));
        final availability = (tech.data()?['status'] ?? 'Available').toString();
        if (availability == 'Off Duty') {
          throw ActionNotAllowed(tr('{name} is off duty and cannot be assigned right now.',
              {'name': technicianName ?? tr('This technician')}));
        }
      }

      if (technicianId == null) {
        // An On Hold job stays On Hold (its visits and missing parts are
        // kept); the admin gives it to another technician later.
        final onHold = r.status == RequestStatus.onHold;
        tx.update(r.ref, {
          'technicianId': null,
          'technicianName': null,
          'technicianResponse': '',
          'workStage': '',
          'status': onHold ? RequestStatus.onHold : RequestStatus.pending,
          'updatedAt': FieldValue.serverTimestamp(),
          'timeline': FieldValue.arrayUnion([_timeline(admin, 'Technician removed')]),
        });
        NotificationService.addToTransaction(tx, eventId, admin.uid, [
          if (r.technicianId != null)
            _note(r.technicianId!, r, 'request_unassigned', '${r.code} removed', 'The admin moved this job away from you.'),
        ]);
        return;
      }

      tx.update(r.ref, {
        'technicianId': technicianId,
        'technicianName': technicianName ?? 'Technician',
        'technicianResponse': '',
        'workStage': '',
        'status': r.status == RequestStatus.pending ? RequestStatus.assigned : r.status,
        'assignedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(admin, 'Assigned to ${technicianName ?? 'technician'}')]),
      });
      NotificationService.addToTransaction(tx, eventId, admin.uid, [
        _note(technicianId, r, 'request_assigned', 'New job ${r.code}',
            '"${r.issue}" at ${r.location.isEmpty ? 'the customer location' : r.location}. Please accept or reject it.'),
        _note(r.customerId, r, 'request_assigned', 'Technician assigned to ${r.code}',
            '${technicianName ?? 'A technician'} will handle your "${r.issue}" request.'),
        if (r.technicianId != null)
          _note(r.technicianId!, r, 'request_unassigned', '${r.code} reassigned', 'The admin gave this job to another technician.'),
      ]);
    });
  }

  // ---------------------------------------------------------------
  // ACCEPT / REJECT / DELAY (assigned technician)
  // ---------------------------------------------------------------

  static Future<void> accept(Actor tech, String requestId) async {
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.isAccepted) return;
      // Accepting makes the technician Busy, so the admin cannot give
      // them another job until this one is finished.
      tx.update(_db.collection('technicians').doc(tech.uid), {'status': 'Busy'});
      tx.update(r.ref, {
        'technicianResponse': 'Accepted',
        'acceptedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, 'Job accepted')]),
      });
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(r.customerId, r, 'request_accepted', '${r.code} accepted', '${tech.name} accepted your job.'),
        ..._toAdmins(tech, r, 'request_accepted', '${r.code} accepted', '${tech.name} accepted the job.'),
      ]);
    });
  }

  /// Reject: the job goes back to Pending with no technician, so the
  /// admin can give it to someone else. The reason is kept in
  /// lastRejection and in the timeline.
  static Future<void> reject(Actor tech, String requestId, {required String reason, String details = ''}) async {
    if (reason.trim().isEmpty) throw ActionNotAllowed(tr('Please choose a reason.'));
    if (reason == 'Other' && details.trim().isEmpty) throw ActionNotAllowed(tr('Please describe the reason.'));
    final eventId = NotificationService.newEventId();
    final fullReason = details.trim().isEmpty ? reason : '$reason – ${details.trim()}';
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status != RequestStatus.assigned) {
        throw ActionNotAllowed(tr('You can only reject a job before you start it.'));
      }
      tx.update(r.ref, {
        'status': RequestStatus.pending,
        'technicianId': null,
        'technicianName': null,
        'technicianResponse': '',
        'workStage': '',
        'lastRejection': {
          'technicianId': tech.uid,
          'technicianName': tech.name,
          'reason': fullReason,
          'at': Timestamp.now(),
        },
        'rejectedTechnicianIds': FieldValue.arrayUnion([tech.uid]),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, 'Job rejected', fullReason)]),
      });
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(adminsRecipient, r, 'request_rejected', '${r.code} rejected – needs a new technician',
            '${tech.name}: $fullReason'),
        _note(r.customerId, r, 'request_rejected', '${r.code} is being reassigned',
            'Your technician is not available, so the admin will assign another technician.'),
      ]);
    });
  }

  static Future<void> reportDelay(Actor tech, String requestId, {required String reason, required DateTime newEta, String details = ''}) async {
    if (reason.trim().isEmpty) throw ActionNotAllowed(tr('Please choose a reason.'));
    if (!newEta.isAfter(DateTime.now())) throw ActionNotAllowed(tr('The new arrival time must be in the future.'));
    final eventId = NotificationService.newEventId();
    final fullReason = details.trim().isEmpty ? reason : '$reason – ${details.trim()}';
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status != RequestStatus.assigned) {
        throw ActionNotAllowed(tr('Delays can only be reported before the service starts.'));
      }
      tx.update(r.ref, {
        'delayReason': fullReason,
        'delayedUntil': Timestamp.fromDate(newEta),
        'delayedAt': FieldValue.serverTimestamp(),
        'delayCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, 'Delay reported', '$fullReason. New ETA ${formatDateTimeEn(newEta)}')]),
      });
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(r.customerId, r, 'request_delayed', '${r.code} delayed',
            '${tech.name} is running late ($fullReason). New arrival time: ${formatDateTimeEn(newEta)}.',
            NotificationCategory.schedule),
        _note(adminsRecipient, r, 'request_delayed', '${r.code} delayed', '${tech.name}: $fullReason. New ETA ${formatDateTimeEn(newEta)}.',
            NotificationCategory.schedule),
      ]);
    });
  }

  // ---------------------------------------------------------------
  // CONFIRM APPOINTMENT (admin, or the assigned technician)
  // The customer's preferred time stays saved; the confirmed time is
  // stored separately and shown as "Confirmed".
  // ---------------------------------------------------------------

  static Future<void> confirmAppointment(Actor actor, String requestId, DateTime at) async {
    if (!at.isAfter(DateTime.now())) throw ActionNotAllowed(tr('The appointment must be in the future.'));
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      if (actor.isTechnician) _mustBeAssignedTo(actor, r);
      if (!r.isActive) throw ActionNotAllowed(tr('This request is already {status}.', {'status': tr(r.status).toLowerCase()}));
      tx.update(r.ref, {
        'confirmedAt': Timestamp.fromDate(at),
        'confirmedBy': actor.uid,
        'confirmedByRole': actor.role,
        'scheduleStatus': 'Confirmed',
        'date': formatDateEn(at),
        'time': formatTimeEn(at),
        // A new appointment replaces any earlier delay.
        'delayedUntil': null,
        'delayReason': '',
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(actor, 'Appointment confirmed', formatDateTimeEn(at))]),
      });
      final samePreferred = r.preferredAt != null && r.preferredAt!.isAtSameMomentAs(at);
      NotificationService.addToTransaction(tx, eventId, actor.uid, [
        _note(r.customerId, r, 'schedule_confirmed', 'Appointment confirmed for ${r.code}',
            samePreferred
                ? 'Your preferred time ${formatDateTimeEn(at)} is confirmed.'
                : 'Your service is booked for ${formatDateTimeEn(at)}${r.preferredAt == null ? '' : ' (you asked for ${formatDateTimeEn(r.preferredAt!)})'}.',
            NotificationCategory.schedule),
        if (actor.isAdmin && r.technicianId != null)
          _note(r.technicianId!, r, 'schedule_confirmed', '${r.code} scheduled', 'Appointment set for ${formatDateTimeEn(at)}.',
              NotificationCategory.schedule),
        ..._toAdmins(actor, r, 'schedule_confirmed', '${r.code} scheduled', '${actor.name} confirmed ${formatDateTimeEn(at)}.',
            NotificationCategory.schedule),
      ]);
    });
  }

  // ---------------------------------------------------------------
  // STATUS
  //   technician: Assigned -> In Progress (Start service)
  //   admin: only between Pending, Assigned and In Progress.
  //     Completed comes only from the technician's Complete Service
  //     (report + final quotation), On Hold only from the technician's
  //     Service Incomplete form (and leaves it with Resume work), and
  //     Cancelled only from Cancel (so a reason is saved).
  // ---------------------------------------------------------------

  /// The statuses the admin can move a request between with [setStatus].
  static const List<String> adminStatuses = [RequestStatus.pending, RequestStatus.assigned, RequestStatus.inProgress];

  /// Why the admin cannot move a request from [from] to [to] with
  /// [setStatus] (English, for the admin app), or null when it is allowed.
  static String? adminStatusProblem(String from, String to) {
    if (from == to) return null;
    if (from == RequestStatus.completed || from == RequestStatus.cancelled) {
      return 'A ${from.toLowerCase()} request cannot change its status.';
    }
    if (to == RequestStatus.cancelled) return 'Use Cancel so a reason is saved.';
    if (to == RequestStatus.completed) {
      return 'Only the technician can complete a job, by submitting the service report and final quotation.';
    }
    if (to == RequestStatus.onHold) {
      return 'Only the technician can put a job on hold, with the Service Incomplete form.';
    }
    if (from == RequestStatus.onHold) {
      return 'This job is on hold. The assigned technician continues it with "Resume work".';
    }
    if (!adminStatuses.contains(from) || !adminStatuses.contains(to)) return 'That status change is not allowed.';
    return null;
  }

  static Future<void> setWorkStage(Actor tech, String requestId, String stage) async {
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status != RequestStatus.assigned) return;
      tx.update(r.ref, {
        'workStage': stage,
        'technicianResponse': 'Accepted', // starting the journey means the job was accepted
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, stage)]),
      });
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(r.customerId, r, 'status_changed', '${r.code}: $stage', '${tech.name}: $stage.'),
      ]);
    });
  }

  static Future<void> setStatus(Actor actor, String requestId, String newStatus) async {
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      if (r.status == newStatus) return;
      if (!actor.isAdmin) {
        _mustBeAssignedTo(actor, r);
        final ok = r.status == RequestStatus.assigned && newStatus == RequestStatus.inProgress;
        if (!ok) throw ActionNotAllowed(tr('That status change is not allowed. Submit the service report to complete a job.'));
      } else {
        final problem = adminStatusProblem(r.status, newStatus);
        if (problem != null) throw ActionNotAllowed(problem);
        if (newStatus != RequestStatus.pending && r.technicianId == null) {
          throw ActionNotAllowed('Please assign a technician to ${r.code} first.');
        }
      }
      tx.update(r.ref, {
        'status': newStatus,
        if (newStatus == RequestStatus.inProgress) 'startedAt': FieldValue.serverTimestamp(),
        if (newStatus == RequestStatus.inProgress) 'technicianResponse': 'Accepted',
        if (newStatus == RequestStatus.inProgress) 'delayedUntil': null,
        if (newStatus == RequestStatus.completed) 'completedAt': FieldValue.serverTimestamp(),
        if (newStatus == RequestStatus.pending) 'technicianId': null,
        if (newStatus == RequestStatus.pending) 'technicianName': null,
        'workStage': '',
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(actor, 'Status: $newStatus')]),
      });
      NotificationService.addToTransaction(tx, eventId, actor.uid, [
        _note(r.customerId, r, newStatus == RequestStatus.completed ? 'request_completed' : 'status_changed',
            '${r.code} is now $newStatus', _statusMessage(newStatus, r)),
        if (actor.isAdmin && r.technicianId != null && newStatus != RequestStatus.pending)
          _note(r.technicianId!, r, 'status_changed', '${r.code} is now $newStatus', 'The admin changed the status.'),
        ..._toAdmins(actor, r, 'status_changed', '${r.code} is now $newStatus', 'Updated by ${actor.name}.'),
      ]);
    });
  }

  static String _statusMessage(String s, ServiceRequest r) {
    switch (s) {
      case RequestStatus.inProgress:
        return 'Your technician has started working on "${r.issue}".';
      case RequestStatus.completed:
        return 'Your service is complete. You can now view the report and rate the technician.';
      case RequestStatus.assigned:
        return 'A technician is assigned to your request.';
      default:
        return 'Your request is waiting for a technician.';
    }
  }

  // ---------------------------------------------------------------
  // VISITS: one per time the technician leaves the job
  // ---------------------------------------------------------------

  static CollectionReference<Map<String, dynamic>> visitsOf(String requestId) =>
      requests.doc(requestId).collection('visits');

  static Stream<List<ServiceVisit>> watchVisits(String requestId) => visitsOf(requestId).snapshots().map(
      (s) => s.docs.map(ServiceVisit.fromDoc).toList()..sort((a, b) => a.visitNo.compareTo(b.visitNo)));

  // ---------------------------------------------------------------
  // SERVICE INCOMPLETE (assigned technician): In Progress -> On Hold
  // Saves the visit (reason, missing parts, progress, expected return
  // date, notes, up to 2 photos). NO quotation, NO payment and NO free
  // service is used: the job stays the same request and continues
  // later with "Resume work".
  // ---------------------------------------------------------------

  static Future<void> markIncomplete(Actor tech, String requestId, IncompleteReport report,
      {List<({Uint8List jpeg, int width, int height})> photos = const []}) async {
    final problems = report.problems();
    if (problems.isNotEmpty) throw ActionNotAllowed(tr(problems.first));
    if (photos.length > maxVisitPhotos) throw ActionNotAllowed(tr('Add at most 2 photos.'));
    for (final p in photos) {
      if (p.jpeg.isEmpty || p.jpeg.length > PhotoService.maxBytes) {
        throw ActionNotAllowed(tr('This photo is still too large to save. Please take it again or choose another photo.'));
      }
    }
    final eventId = NotificationService.newEventId();
    final visitRef = visitsOf(requestId).doc();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status != RequestStatus.inProgress) {
        throw ActionNotAllowed(tr('Only a job that is in progress can be marked incomplete.'));
      }
      final details = report.details.trim();
      final why = details.isEmpty ? report.reason : '${report.reason} – $details';
      final parts = report.missingParts.map((p) => p.label).join(', ');
      final back = report.expectedReturnAt;
      tx.set(visitRef, {
        'visitNo': r.visitCount,
        'outcome': VisitOutcome.incomplete,
        'reason': report.reason,
        'details': details,
        'progress': report.progress.trim(),
        'nextVisitNotes': report.nextVisitNotes.trim(),
        'workDone': '',
        'missingParts': [for (final p in report.missingParts) p.toMap()],
        'expectedReturnAt': back == null ? null : Timestamp.fromDate(back),
        'technicianId': tech.uid,
        'technicianName': tech.name,
        'startedAt': r.startedAt == null ? null : Timestamp.fromDate(r.startedAt!),
        'photoCount': photos.length,
        'createdAt': FieldValue.serverTimestamp(),
      });
      for (var i = 0; i < photos.length; i++) {
        tx.set(
          PhotoService.visitPhotos(r.id).doc(PhotoService.visitPhotoId(visitRef.id, i + 1)),
          PhotoService.visitPhotoData(
              tech: tech, r: r, visitId: visitRef.id, jpeg: photos[i].jpeg, width: photos[i].width, height: photos[i].height),
        );
      }
      tx.update(r.ref, {
        'status': RequestStatus.onHold,
        'holdReason': report.reason,
        'holdDetails': details,
        'workProgress': report.progress.trim(),
        'missingParts': [for (final p in report.missingParts) p.toMap()],
        'expectedReturnAt': back == null ? null : Timestamp.fromDate(back),
        'returnVisitAt': null,
        'heldAt': FieldValue.serverTimestamp(),
        'lastVisitId': visitRef.id,
        'workStage': '',
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, 'Service incomplete – on hold', why)]),
      });
      // The notification bodies get a shortened copy (the rules allow at
      // most 1000 characters); the visit and timeline keep the full text.
      final shortWhy = _clip(why, 300);
      final shortParts = _clip(parts, 300);
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(
          r.customerId,
          r,
          'request_on_hold',
          '${r.code} is on hold',
          'The technician could not finish today: $shortWhy.${parts.isEmpty ? '' : ' Waiting for: $shortParts.'} '
              'We will confirm the return visit with you. You pay only when the job is completed.',
        ),
        _note(
          adminsRecipient,
          r,
          'request_on_hold',
          '${r.code} on hold – return visit needed',
          '${tech.name}: $shortWhy.${parts.isEmpty ? '' : ' Missing parts: $shortParts.'}'
              '${back == null ? '' : ' Expected return: ${formatDateEn(back)}.'}',
        ),
      ]);
    });
  }

  /// The technician changes the return date they expect (On Hold only).
  /// The admin still confirms the real appointment.
  static Future<void> updateExpectedReturn(Actor tech, String requestId, DateTime at) async {
    if (!at.isAfter(DateTime.now())) throw ActionNotAllowed(tr('The expected return date must be in the future.'));
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status != RequestStatus.onHold) throw ActionNotAllowed(tr('This job is not on hold.'));
      tx.update(r.ref, {
        'expectedReturnAt': Timestamp.fromDate(at),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, 'Expected return date changed', formatDateEn(at))]),
      });
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(adminsRecipient, r, 'return_expected', '${r.code}: new expected return date',
            '${tech.name} expects to return on ${formatDateEn(at)}. Please confirm the return visit.',
            NotificationCategory.schedule),
      ]);
    });
  }

  /// Admin: confirm the return visit of an On Hold job ("Rescheduled").
  /// The request stays the SAME request; no new booking is made.
  static Future<void> scheduleReturnVisit(Actor admin, String requestId, DateTime at, {String note = ''}) async {
    if (!admin.isAdmin) throw ActionNotAllowed('Only the admin can schedule the return visit.');
    if (!at.isAfter(DateTime.now())) throw ActionNotAllowed('The return visit must be in the future.');
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      if (r.status != RequestStatus.onHold) throw ActionNotAllowed('Only a job that is on hold needs a return visit.');
      if (r.technicianId == null) throw ActionNotAllowed('Assign a technician first.');
      final extra = note.trim().isEmpty ? '' : ' ${note.trim()}';
      tx.update(r.ref, {
        'returnVisitAt': Timestamp.fromDate(at),
        'confirmedAt': Timestamp.fromDate(at),
        'confirmedBy': admin.uid,
        'confirmedByRole': admin.role,
        'scheduleStatus': 'Confirmed',
        'date': formatDateEn(at),
        'time': formatTimeEn(at),
        'returnVisitNote': note.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(admin, 'Return visit scheduled', '${formatDateTimeEn(at)}$extra')]),
      });
      NotificationService.addToTransaction(tx, eventId, admin.uid, [
        _note(r.customerId, r, 'return_scheduled', 'Return visit for ${r.code}',
            'Your technician will come back on ${formatDateTimeEn(at)} to finish the job.$extra', NotificationCategory.schedule),
        _note(r.technicianId!, r, 'return_scheduled', 'Return visit for ${r.code}',
            'Go back to ${r.customerName} on ${formatDateTimeEn(at)} to finish the job.$extra', NotificationCategory.schedule),
      ]);
    });
  }

  /// The technician is back: On Hold -> In Progress, visit number + 1.
  static Future<void> resume(Actor tech, String requestId) async {
    final eventId = NotificationService.newEventId();
    await _db.runTransaction((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status != RequestStatus.onHold) throw ActionNotAllowed(tr('This job is not on hold.'));
      final visit = r.visitCount + 1;
      tx.update(r.ref, {
        'status': RequestStatus.inProgress,
        'technicianResponse': 'Accepted',
        'visitCount': visit,
        'resumedAt': FieldValue.serverTimestamp(),
        'workStage': '',
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([_timeline(tech, 'Work resumed', 'Visit $visit')]),
      });
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(r.customerId, r, 'request_resumed', '${r.code}: work resumed',
            '${tech.name} is back to continue your "${r.issue}" job (visit $visit).'),
        _note(adminsRecipient, r, 'request_resumed', '${r.code}: work resumed', '${tech.name} started visit $visit.'),
      ]);
    });
  }

  // ---------------------------------------------------------------
  // SERVICE COMPLETED (assigned technician): In Progress -> Completed
  // ONE transaction saves:
  //   * the digital service report (Before / After photos required)
  //   * the final quotation quotations/{requestId} with the plan
  //     benefits worked out by QuoteCalculator (the security rules
  //     repeat the same calculation, so nobody can change the amounts)
  //   * the free service used / last service date on the subscription
  //   * paymentStatus: Pending Payment, or No Payment Needed for RM0
  //   * notifications
  // Nothing can be half-saved, and a job can only be completed once.
  // ---------------------------------------------------------------

  static Future<Quote> completeService(
    Actor tech,
    String requestId, {
    required Map<String, dynamic> reportData,
    required QuoteInput charges,
    String note = '',
  }) async {
    final problems = charges.problems();
    if (problems.isNotEmpty) throw ActionNotAllowed(tr(problems.first));
    if (note.length > 500) throw ActionNotAllowed(tr('Keep the note under 500 letters.'));
    final settings = await CareService.loadSettings();
    if (!settings.exists) {
      throw ActionNotAllowed(tr('The AC Care plan settings are not set up yet. Ask the admin to open the admin app once.'));
    }
    final eventId = NotificationService.newEventId();
    final reportRef = _db.collection('serviceReports').doc();
    final quoteRef = _db.collection('quotations').doc(requestId);

    return _db.runTransaction<Quote>((tx) async {
      final r = await _read(tx, requestId);
      _mustBeAssignedTo(tech, r);
      if (r.status == RequestStatus.completed) throw ActionNotAllowed(tr('This job is already completed.'));
      if (r.status == RequestStatus.cancelled) throw ActionNotAllowed(tr('This job was cancelled.'));
      if (r.status != RequestStatus.inProgress) {
        throw ActionNotAllowed(tr('Start the service first (Job Details → Start service), then add the photos.'));
      }
      final photos = <String, Map<String, dynamic>>{};
      for (final kind in PhotoKind.all) {
        final snap = await tx.get(PhotoService.ref(r.id, kind));
        final label = tr(PhotoKind.label(kind));
        if (!snap.exists) throw ActionNotAllowed(tr('Add the {photo} photo before submitting.', {'photo': label}));
        final data = snap.data() ?? const <String, dynamic>{};
        if (!tech.isAdmin && data['technicianId'] != tech.uid) {
          throw ActionNotAllowed(tr('The {photo} photo was taken by another technician. Please take it again.', {'photo': label}));
        }
        photos[kind] = PhotoService.reportReference(r.id, kind, data);
      }
      // No read of quotations/{id} here: it does not exist yet, and the
      // rules refuse reading a missing quotation. A second quotation is
      // still impossible: the job must be In Progress (checked above and
      // by the rules), and only the admin may overwrite a quotation.
      final subSnap = await tx.get(CareService.subscriptions.doc(r.customerId));
      final sub = subSnap.exists ? Subscription.fromDoc(subSnap) : null;

      final state = ServiceAddress.fromRequest(r.raw).state;
      // One clock for the quote and the allowance below, so both count the
      // free service in the same subscription year.
      final now = DateTime.now();
      final quote = QuoteCalculator.compute(
        input: charges,
        context: QuoteContext(
          settings: settings,
          subscription: sub,
          now: now,
          acId: r.airConditionerId,
          serviceState: state,
          reService: r.isReService,
        ),
      );
      final total = quote.totalSen;
      final paid = total > 0 ? RequestPayment.pending : RequestPayment.none;

      tx.set(reportRef, {
        ...reportData,
        'beforePhoto': photos[PhotoKind.before],
        'afterPhoto': photos[PhotoKind.after],
        'requestId': r.id,
        'requestCode': r.code,
        'customerId': r.customerId,
        'customer': r.customerName,
        'technicianId': tech.uid,
        'technicianName': tech.name,
        'acId': r.airConditionerId,
        'acName': r.airConditionerName,
        'visitCount': r.visitCount,
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.set(quoteRef, {
        ...quote.amountsMap(),
        'requestId': r.id,
        'requestCode': r.code,
        'customerId': r.customerId,
        'customerName': r.customerName,
        'technicianId': tech.uid,
        'technicianName': tech.name,
        'acName': r.airConditionerName,
        'serviceState': state,
        'reportId': reportRef.id,
        'status': total > 0 ? QuoteStatus.pendingPayment : QuoteStatus.noPayment,
        'paymentId': '',
        'note': note.trim(),
        'notes': quote.notes.take(10).toList(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      tx.update(r.ref, {
        'status': RequestStatus.completed,
        'completedAt': FieldValue.serverTimestamp(),
        'technicianResponse': 'Accepted',
        'workStage': '',
        'reportId': reportRef.id,
        'paymentStatus': paid,
        'quotationTotalSen': total,
        'updatedAt': FieldValue.serverTimestamp(),
        'timeline': FieldValue.arrayUnion([
          _timeline(tech, 'Completed – report and final quotation submitted', 'Total ${formatRM(total)}'),
        ]),
      });

      // Plan bookkeeping: the free service used (once, now that the job
      // is completed) and the last qualifying service of this AC unit
      // (for the next maintenance date).
      final acId = r.airConditionerId;
      if (sub != null && quote.planId.isNotEmpty && sub.covers(acId) && quote.generalSen > 0) {
        tx.update(subSnap.reference, {
          'unitService.$acId': {'lastServiceAt': FieldValue.serverTimestamp(), 'requestId': r.id},
          if (quote.freeService)
            'allowance.$acId': {'yearKey': sub.effectiveYearKey(now), 'used': sub.usedFor(acId, now: now) + 1},
          'lastServiceRequestId': r.id,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }

      final plan = settings.plan(quote.planId);
      final left = (quote.freeService && plan != null) ? (plan.freeServicesPerYear - sub!.usedFor(acId, now: now) - 1) : 0;
      final freeText = quote.freeService ? ' One free general service from your plan was used ($left left this year).' : '';
      NotificationService.addToTransaction(tx, eventId, tech.uid, [
        _note(
          r.customerId,
          r,
          'request_completed',
          '${r.code} completed',
          total > 0
              ? 'Your service is complete. Final amount: ${formatRM(total)}. Open the request to see the quotation and pay.$freeText'
              : 'Your service is complete and there is nothing to pay.$freeText Please rate your technician.',
        ),
        _note(adminsRecipient, r, 'request_completed', '${r.code} completed',
            '${tech.name} submitted the report and final quotation (${formatRM(total)}).'),
      ]);
      return quote;
    });
  }

  static void _mustBeAssignedTo(Actor tech, ServiceRequest r) {
    if (tech.isAdmin) return;
    if (r.technicianId != tech.uid) {
      throw ActionNotAllowed(tr('This job is no longer assigned to you.'));
    }
    if (r.status == RequestStatus.cancelled) throw ActionNotAllowed(tr('This job was cancelled by the customer.'));
  }

  // ---------------------------------------------------------------
  // MIGRATION (admin): give old requests a number
  // Oldest request gets the lowest number. Each one uses the same
  // counter transaction as new bookings, so numbers never clash.
  // Requests that already have a number are never touched.
  // ---------------------------------------------------------------

  static Future<int> assignMissingNumbers() async {
    final snap = await requests.get();
    final missing = snap.docs.map(ServiceRequest.fromDoc).where((r) => !r.hasFriendlyCode).toList()
      ..sort((a, b) => (a.createdAt ?? DateTime(2000)).compareTo(b.createdAt ?? DateTime(2000)));
    var done = 0;
    for (final r in missing) {
      final changed = await _db.runTransaction<bool>((tx) async {
        final fresh = ServiceRequest.fromDoc(await tx.get(r.ref));
        if (fresh.hasFriendlyCode) return false;
        final counterSnap = await tx.get(_counter);
        final current = counterSnap.data()?['next'];
        final no = current is num ? current.toInt() : firstRequestNo;
        tx.set(_counter, {'next': no + 1});
        tx.update(r.ref, {'requestNo': no, 'requestCode': 'SR-$no', 'requestId': r.id});
        return true;
      });
      if (changed) done++;
    }
    return done;
  }

  /// Older service reports have no customerId, which the new security
  /// rules need so customers can read their own reports. This copies it
  /// from the matching request.
  static Future<int> backfillReportOwners() async {
    final reports = await _db.collection('serviceReports').get();
    var done = 0;
    for (final rep in reports.docs) {
      final d = rep.data();
      if (asText(d['customerId']).isNotEmpty) continue;
      final reqId = asText(d['requestId']);
      if (reqId.isEmpty) continue;
      var req = await requests.doc(reqId).get();
      if (!req.exists) {
        final q = await requests.where('requestId', isEqualTo: reqId).limit(1).get();
        if (q.docs.isEmpty) continue;
        req = q.docs.first;
      }
      final r = ServiceRequest.fromDoc(req);
      await rep.reference.update({'customerId': r.customerId, 'requestId': r.id, 'requestCode': r.code});
      done++;
    }
    return done;
  }
}
