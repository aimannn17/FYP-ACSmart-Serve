import 'dart:convert';
import 'dart:typed_data';

import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

// Service location (address) and Before / After Service photos.

const _home = ServiceAddress(
  unit: 'No. 12',
  street: 'Jalan Mawar 3',
  area: 'Taman Bunga Raya',
  postcode: '43000',
  city: 'Kajang',
  state: 'Selangor',
);

// A real 1x1 PNG, so Image.memory has something to show.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

Widget _app(Widget child) => MaterialApp(theme: AppTheme.mobileLight, home: Scaffold(body: child));

void main() {
  setUpAll(LanguageController.useTestStorage);
  tearDown(() => LanguageController.instance.set(AppLanguage.english));

  group('service address', () {
    test('one-line text for older screens', () {
      expect(_home.formatted, 'No. 12, Jalan Mawar 3, Taman Bunga Raya, 43000 Kajang, Selangor');
      expect(_home.copyWith(area: '').formatted, 'No. 12, Jalan Mawar 3, 43000 Kajang, Selangor');
    });

    test('a full address has no problems; area is optional', () {
      expect(_home.problems(), isEmpty);
      expect(_home.copyWith(area: '').isComplete, isTrue);
    });

    test('required parts are named', () {
      final p = ServiceAddress.empty.problems();
      expect(p.keys, containsAll([ServiceAddress.kUnit, ServiceAddress.kStreet, ServiceAddress.kPostcode, ServiceAddress.kCity, ServiceAddress.kState]));
      expect(p.containsKey(ServiceAddress.kArea), isFalse);
    });

    test('postcode must be 5 numbers and the state from the list', () {
      expect(_home.copyWith(postcode: '4300').problems()[ServiceAddress.kPostcode], 'A Malaysian postcode has 5 numbers.');
      expect(_home.copyWith(postcode: '43OOO').problems()[ServiceAddress.kPostcode], 'A Malaysian postcode has 5 numbers.');
      expect(_home.copyWith(state: 'Bangkok').problems()[ServiceAddress.kState], 'Choose a state from the list.');
    });

    test('very long parts are refused', () {
      expect(_home.copyWith(street: 'x' * 101).problems()[ServiceAddress.kStreet], 'This is too long (max 100 characters).');
    });

    test('saved map keeps the pin as a GeoPoint and reads back the same', () {
      final pinned = _home.copyWith(latitude: 2.9935, longitude: 101.7871);
      final map = pinned.toMap();
      expect(map['pin'], isA<GeoPoint>());
      expect(map.keys.toSet(), {'unit', 'street', 'area', 'postcode', 'city', 'state', 'pin'});
      expect(ServiceAddress.fromMap(map), pinned);
      expect(_home.toMap().containsKey('pin'), isFalse);
    });

    test('old profiles: the one-line address goes into Street', () {
      final a = ServiceAddress.fromUser({'address': 'Lot 5, Kampung Baru, Kajang'});
      expect(a.street, 'Lot 5, Kampung Baru, Kajang');
      expect(a.isOldOneLine, isTrue);
      expect(a.isComplete, isFalse); // the customer is asked to split it
      expect(ServiceAddress.fromUser({'address': 'x', 'addressDetails': _home.toMap()}), _home);
    });

    test('old requests: location text is shown, new ones use the details', () {
      expect(ServiceAddress.fromRequest({'location': 'Kajang'}).formatted, 'Kajang');
      expect(ServiceAddress.fromRequest({'location': 'old', 'locationDetails': _home.toMap()}), _home);
      expect(ServiceAddress.fromRequest(const {}).isEmpty, isTrue);
    });

    test('Google Maps link uses the pin, otherwise the address text', () {
      final pinned = _home.copyWith(latitude: 2.9935, longitude: 101.7871);
      expect(pinned.mapsUri.queryParameters['query'], '2.993500,101.787100');
      expect(_home.mapsUri.queryParameters['query'], _home.formatted);
      expect(_home.mapsUri.host, 'www.google.com');
    });

    test('state names from GPS are matched to the list', () {
      expect(matchMalaysianState('Selangor'), 'Selangor');
      expect(matchMalaysianState('Penang'), 'Pulau Pinang');
      expect(matchMalaysianState('Malacca'), 'Melaka');
      expect(matchMalaysianState('Wilayah Persekutuan Kuala Lumpur'), 'W.P. Kuala Lumpur');
      expect(matchMalaysianState('Kuala Lumpur'), 'W.P. Kuala Lumpur');
      expect(matchMalaysianState('Johor Darul Ta\'zim'), 'Johor');
      expect(matchMalaysianState('Bangkok'), '');
      expect(matchMalaysianState(''), '');
    });
  });

  group('service photos', () {
    test('labels', () {
      expect(PhotoKind.label(PhotoKind.before), 'Before Service');
      expect(PhotoKind.label(PhotoKind.after), 'After Service');
    });

    test('base64 photos are read, broken text gives null', () {
      final b64 = base64Encode(_png);
      expect(decodeBase64Image(b64), _png);
      expect(decodeBase64Image('data:image/png;base64,$b64'), _png);
      expect(decodeBase64Image('%%%not base64'), isNull);
      expect(decodeBase64Image(null), isNull);
      expect(decodeBase64Image(''), isNull);
    });

    test('sizes are shown in KB / MB', () {
      expect(formatBytes(500), '500 B');
      expect(formatBytes(245 * 1024), '245 KB');
      expect(formatBytes(1300000), '1.2 MB');
    });

    test('a saved photo is read with who took it and when', () {
      final at = DateTime(2026, 10, 16, 14, 10);
      final p = ServicePhoto.fromData({
        'requestId': 'r1',
        'technicianId': 't1',
        'technicianName': 'Tariq',
        'imageBase64': base64Encode(_png),
        'sizeBytes': 70,
        'width': 1,
        'height': 1,
        'uploadedAt': Timestamp.fromDate(at),
      }, path: 'serviceRequests/r1/reportPhotos/before', kind: 'before');
      expect(p.kind, 'before');
      expect(p.isSaved, isTrue);
      expect(p.uploadedAt, at);
      expect(photoCaption(p), contains('by Tariq'));
      final waiting = ServicePhoto.fromData({'imageBase64': base64Encode(_png)}, path: 'x', kind: 'after', waitingForServer: true);
      expect(waiting.isSaved, isFalse);
    });

    group('who may upload', () {
      const tech = Actor(uid: 't1', name: 'Tariq', role: 'technician');
      final jpeg = Uint8List.fromList(List.filled(2000, 7));
      ServiceRequest job(String status, [String tech = 't1']) =>
          request({'status': status, 'technicianId': tech, 'customerId': 'c1', 'requestCode': 'SR-2001'}, id: 'r1');
      Matcher refused(String text) => throwsA(isA<ActionNotAllowed>().having((e) => e.message, 'message', text));

      test('the assigned technician, while the job is In Progress', () {
        expect(() => PhotoService.checkCanUpload(tech, job('In Progress'), PhotoKind.before, jpeg), returnsNormally);
      });
      test('not before the service started', () {
        expect(() => PhotoService.checkCanUpload(tech, job('Assigned'), PhotoKind.before, jpeg),
            refused('Start the service first (Job Details → Start service), then add the photos.'));
      });
      test('not after it is completed', () {
        expect(() => PhotoService.checkCanUpload(tech, job('Completed'), PhotoKind.after, jpeg),
            refused('This job is already completed, so its photos can no longer be changed.'));
      });
      test('not on another technician\'s job', () {
        expect(() => PhotoService.checkCanUpload(tech, job('In Progress', 't2'), PhotoKind.after, jpeg),
            refused('This job is no longer assigned to you.'));
      });
      test('not an empty or too large photo, not an unknown type', () {
        expect(() => PhotoService.checkCanUpload(tech, job('In Progress'), PhotoKind.after, Uint8List(0)),
            refused('The photo is empty. Please take it again.'));
        expect(() => PhotoService.checkCanUpload(tech, job('In Progress'), PhotoKind.after, Uint8List(PhotoService.maxBytes + 1)),
            refused('This photo is still too large to save. Please take it again or choose another photo.'));
        expect(() => PhotoService.checkCanUpload(tech, job('In Progress'), 'middle', jpeg), refused('Unknown photo type.'));
      });

      test('saved fields are exactly the ones the security rules allow', () {
        final d = PhotoService.photoData(tech: tech, r: job('In Progress'), kind: PhotoKind.before, jpeg: jpeg, width: 1280, height: 960);
        expect(d.keys.toSet(), {
          'kind', 'requestId', 'requestCode', 'customerId', 'technicianId', 'technicianName',
          'imageBase64', 'contentType', 'sizeBytes', 'width', 'height', 'uploadedAt',
        });
        expect(d['requestId'], 'r1');
        expect(d['technicianId'], 't1');
        expect(d['customerId'], 'c1');
        expect(d['contentType'], 'image/jpeg');
        expect(base64Decode(d['imageBase64'] as String), jpeg);
        // the largest allowed photo still fits the rules' 820000 limit
        expect(base64Encode(Uint8List(PhotoService.maxBytes)).length, lessThanOrEqualTo(820000));
      });

      test('the report keeps only a reference, not the image', () {
        final ref = PhotoService.reportReference('r1', PhotoKind.after, {'technicianId': 't1', 'sizeBytes': 2000, 'imageBase64': 'xx'});
        expect(ref['path'], 'serviceRequests/r1/reportPhotos/after');
        expect(ref.containsKey('imageBase64'), isFalse);
      });
    });
  });

  group('widgets', () {
    testWidgets('Before and After are side by side on a wide screen', (tester) async {
      await tester.pumpWidget(_app(const SizedBox(
        width: 800,
        child: BeforeAfterLayout(before: Text('B'), after: Text('A')),
      )));
      expect(tester.getTopLeft(find.text('B')).dy, tester.getTopLeft(find.text('A')).dy);
      expect(tester.getTopLeft(find.text('B')).dx, lessThan(tester.getTopLeft(find.text('A')).dx));
    });

    testWidgets('and one under the other on a narrow phone', (tester) async {
      await tester.pumpWidget(_app(const Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, child: BeforeAfterLayout(before: Text('B'), after: Text('A'))),
      )));
      expect(tester.getTopLeft(find.text('B')).dy, lessThan(tester.getTopLeft(find.text('A')).dy));
    });

    testWidgets('empty photo box says so', (tester) async {
      await tester.pumpWidget(_app(const SizedBox(width: 300, child: PhotoFrame(label: 'Before Service', emptyText: 'No photo yet'))));
      expect(find.text('Before Service'), findsOneWidget);
      expect(find.text('No photo yet'), findsOneWidget);
    });

    testWidgets('tapping a photo opens it full screen with zoom', (tester) async {
      await tester.pumpWidget(_app(SizedBox(width: 300, child: PhotoFrame(label: 'After Service', bytes: _png))));
      await tester.tap(find.byType(InkWell));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byIcon(LucideIcons.x));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
    });

    testWidgets('address view shows the address and the map buttons', (tester) async {
      await tester.pumpWidget(_app(ServiceAddressView(address: _home.copyWith(latitude: 3, longitude: 101))));
      expect(find.text(_home.formatted), findsOneWidget);
      expect(find.text('Map pin'), findsOneWidget);
      expect(find.text('Open in Google Maps'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
    });

    testWidgets('a request without address shows "Not given"', (tester) async {
      await tester.pumpWidget(_app(const ServiceAddressView(address: ServiceAddress.empty)));
      expect(find.text('Not given'), findsOneWidget);
    });

    testWidgets('address view is translated to Malay', (tester) async {
      await LanguageController.instance.set(AppLanguage.malay);
      await tester.pumpWidget(_app(ServiceAddressView(address: _home.copyWith(latitude: 3, longitude: 101))));
      expect(find.text('Alamat servis'), findsOneWidget);
      expect(find.text('Pin peta'), findsOneWidget);
      expect(find.text('Buka dalam Google Maps'), findsOneWidget);
    });
  });
}
