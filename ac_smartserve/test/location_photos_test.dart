import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:ac_shared/ac_shared.dart';
import 'package:ac_smartserve/i18n/ms_app.dart';
import 'package:ac_smartserve/features/location/address_form.dart';
import 'package:ac_smartserve/features/location/location_lookup.dart';
import 'package:ac_smartserve/services/photo_compressor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;

// Service location (GPS / map lookup, address form) and the photo
// shrinking used for the Before / After Service photos.
// Run with:  flutter test

// What OpenStreetMap (Nominatim) answers for a house in Kajang.
const _kajang = {
  'display_name': '12, Jalan Mawar 3, Taman Bunga Raya, Kajang, Selangor, 43000, Malaysia',
  'address': {
    'house_number': '12',
    'road': 'Jalan Mawar 3',
    'residential': 'Taman Bunga Raya',
    'town': 'Kajang',
    'state': 'Selangor',
    'postcode': '43000',
    'country': 'Malaysia',
    'country_code': 'my',
  },
};

/// A photo-like picture: smooth colours with a little grain, like a
/// camera photo. [noise] = pure random dots (the worst case, it hardly
/// compresses at all).
Uint8List _bigPhoto(int width, int height, {bool jpeg = false, img.ExifData? exif, bool noise = false}) {
  final rnd = Random(1);
  final image = img.Image(width: width, height: height);
  for (final p in image) {
    final grain = rnd.nextInt(24);
    p
      ..r = noise ? rnd.nextInt(256) : (p.x * 200 ~/ width + grain)
      ..g = noise ? rnd.nextInt(256) : (p.y * 200 ~/ height + grain)
      ..b = noise ? rnd.nextInt(256) : (120 + grain);
  }
  if (exif != null) image.exif = exif;
  return jpeg ? img.encodeJpg(image, quality: 95) : img.encodePng(image, level: 1);
}

Widget _app(Widget child) => MaterialApp(
      theme: AppTheme.mobileLight,
      home: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child)),
    );

void main() {
  setUpAll(() {
    LanguageController.useTestStorage();
    Translations.addMalay(malayApp);
  });
  tearDown(() => LanguageController.instance.set(AppLanguage.english));

  group('address from the map (OpenStreetMap)', () {
    test('a Malaysian address is split into our boxes, with the pin', () {
      final a = addressFromNominatim(_kajang, 2.9935, 101.7871);
      expect(a.unit, '12');
      expect(a.street, 'Jalan Mawar 3');
      expect(a.area, 'Taman Bunga Raya');
      expect(a.postcode, '43000');
      expect(a.city, 'Kajang');
      expect(a.state, 'Selangor');
      expect(a.latitude, 2.9935);
      expect(a.longitude, 101.7871);
      expect(a.isComplete, isTrue);
    });

    test('state names are matched (Penang -> Pulau Pinang); unknown parts stay empty', () {
      final a = addressFromNominatim({
        'address': {'road': 'Lebuh Chulia', 'city': 'George Town', 'state': 'Penang', 'postcode': '10200', 'country_code': 'my'},
      }, 5.4, 100.3);
      expect(a.state, 'Pulau Pinang');
      expect(a.unit, ''); // the customer types the house number
      expect(a.isComplete, isFalse);
    });

    test('outside Malaysia no state is guessed, a wrong postcode is dropped', () {
      final a = addressFromNominatim({
        'address': {'road': 'Sukhumvit', 'city': 'Bangkok', 'state': 'Bangkok', 'postcode': '101 10', 'country_code': 'th'},
      }, 13.7, 100.5);
      expect(a.state, '');
      expect(a.postcode, '10110'); // 5 numbers once the space is removed
      final b = addressFromNominatim({'address': {'postcode': '1234'}}, 1, 1);
      expect(b.postcode, '');
    });

    test('found parts replace typed ones, missing parts keep what was typed', () {
      const typed = ServiceAddress(unit: 'B-3-5', street: 'old street', city: 'Kajang');
      final found = addressFromNominatim({'address': {'road': 'Jalan Reko', 'postcode': '43000', 'state': 'Selangor'}}, 2.99, 101.78);
      final merged = mergeLookedUp(typed, found);
      expect(merged.unit, 'B-3-5');
      expect(merged.street, 'Jalan Reko');
      expect(merged.city, 'Kajang');
      expect(merged.postcode, '43000');
      expect(merged.hasPin, isTrue);
    });

    test('lookup sends our app name and reads the answer', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        return http.Response.bytes(utf8.encode(jsonEncode(_kajang)), 200);
      });
      final a = await LocationLookup.addressAt(2.9935, 101.7871, client: client);
      expect(a.formatted, '12, Jalan Mawar 3, Taman Bunga Raya, 43000 Kajang, Selangor');
      expect(sent.url.host, 'nominatim.openstreetmap.org');
      expect(sent.url.queryParameters['lat'], '2.993500');
      expect(sent.headers['User-Agent'], LocationLookup.userAgent);
    });

    test('lookup problems give a clear message (the pin is kept by the form)', () async {
      Future<String> problem(MockClient c) async {
        try {
          await LocationLookup.addressAt(3, 101, client: c);
          return 'no problem';
        } on LocationProblem catch (e) {
          return e.message;
        }
      }

      expect(await problem(MockClient((_) async => throw const SocketLikeException())),
          'Could not look up the address (no internet?). The map pin is saved; please type the address.');
      expect(await problem(MockClient((_) async => http.Response('slow down', 429))),
          'The address lookup is busy right now. The map pin is saved; please type the address.');
      expect(await problem(MockClient((_) async => http.Response('<html>', 200))),
          'Could not read the address for this spot. The map pin is saved; please type the address.');
    });
  });

  group('photo shrinking (Before / After Service)', () {
    test('a big phone photo becomes a small JPEG, long side 1280', () {
      final out = shrinkPhoto(_bigPhoto(3000, 2000));
      expect(out.width, 1280);
      expect(out.height, 853);
      expect(out.jpeg.length, lessThanOrEqualTo(PhotoService.maxBytes));
      expect(out.jpeg.sublist(0, 2), [0xFF, 0xD8]); // JPEG
    });

    test('even a photo that hardly compresses still fits (made smaller)', () {
      final out = shrinkPhoto(_bigPhoto(3000, 2000, noise: true));
      expect(out.jpeg.length, lessThanOrEqualTo(PhotoService.maxBytes));
      expect(out.width, lessThanOrEqualTo(1280));
    });

    test('portrait photos stay portrait', () {
      final out = shrinkPhoto(_bigPhoto(1500, 2000));
      expect(out.height, 1280);
      expect(out.width, 960);
    });

    test('small photos are not made bigger', () {
      final out = shrinkPhoto(_bigPhoto(640, 480));
      expect([out.width, out.height], [640, 480]);
    });

    test('hidden photo details (GPS position, phone model) are removed', () {
      final exif = img.ExifData();
      exif.imageIfd['Make'] = img.IfdValueAscii('TestPhone');
      exif.gpsIfd['GPSLatitude'] = img.IfdValueRational(3, 1);
      final input = _bigPhoto(800, 600, jpeg: true, exif: exif);
      expect(img.decodeJpgExif(input)?.gpsIfd.isEmpty, isFalse, reason: 'the test photo must have GPS');
      final out = shrinkPhoto(input);
      final after = img.decodeJpgExif(out.jpeg);
      expect(after == null || (after.gpsIfd.isEmpty && after.imageIfd['Make'] == null), isTrue);
    });

    test('a file that is not a photo is refused with a clear message', () {
      expect(() => shrinkPhoto(Uint8List.fromList(utf8.encode('hello'))),
          throwsA(isA<PhotoProblem>().having((e) => e.kind, 'kind', PhotoProblemKind.unreadable)));
      expect(() => shrinkPhoto(Uint8List(0)), throwsA(isA<PhotoProblem>()));
      expect(PhotoProblem(PhotoProblemKind.unreadable).message,
          'This file is not a photo we can read. Please choose a JPG or PNG photo.');
    });

    test('photo messages follow the chosen language', () async {
      await LanguageController.instance.set(AppLanguage.malay);
      expect(PhotoProblem(PhotoProblemKind.tooLarge).message, 'Foto ini terlalu besar untuk disimpan. Sila ambil semula.');
    });
  });

  group('address form', () {
    testWidgets('empty boxes are marked after pressing save', (tester) async {
      final c = AddressFormController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(AddressForm(controller: c)));
      expect(find.text('Enter the street name.'), findsNothing); // not before the first try

      expect(c.validate(), isFalse);
      await tester.pump();
      expect(find.text('Enter the house, unit or building number.'), findsOneWidget);
      expect(find.text('Enter the street name.'), findsOneWidget);
      expect(find.text('Enter the postcode.'), findsOneWidget);
      expect(find.text('Enter the city or town.'), findsOneWidget);
      expect(find.text('Choose the state.'), findsOneWidget);
      expect(find.text('Use my current location'), findsOneWidget);
      expect(find.text('Choose on map'), findsOneWidget);
    });

    testWidgets('a typed address is complete and saved as parts', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);
      final c = AddressFormController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(AddressForm(controller: c)));

      await tester.enterText(find.byKey(const ValueKey('address-unit')), 'No. 12');
      await tester.enterText(find.byKey(const ValueKey('address-street')), 'Jalan Mawar 3');
      await tester.enterText(find.byKey(const ValueKey('address-postcode')), '4300');
      await tester.enterText(find.byKey(const ValueKey('address-city')), 'Kajang');
      await tester.tap(find.byKey(const ValueKey('address-state-')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Selangor').last);
      await tester.pumpAndSettle();

      expect(c.validate(), isFalse);
      await tester.pump();
      expect(find.text('A Malaysian postcode has 5 numbers.'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('address-postcode')), '43000');
      await tester.pump();
      expect(c.validate(), isTrue);
      await tester.pump();
      expect(find.text('A Malaysian postcode has 5 numbers.'), findsNothing);
      expect(c.value.formatted, 'No. 12, Jalan Mawar 3, 43000 Kajang, Selangor');
      expect(c.value.toMap()['state'], 'Selangor');
    });

    testWidgets('an old one-line address is kept and the customer is asked to split it', (tester) async {
      final c = AddressFormController(ServiceAddress.fromUser({'address': 'Lot 5, Kampung Baru, Kajang'}));
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(AddressForm(controller: c)));
      expect(find.text('Lot 5, Kampung Baru, Kajang'), findsOneWidget);
      expect(find.text('Your old address is in "Street". Please split it into the boxes below.'), findsOneWidget);
    });

    testWidgets('the form is in Malay when Malay is chosen', (tester) async {
      await LanguageController.instance.set(AppLanguage.malay);
      final c = AddressFormController();
      addTearDown(c.dispose);
      await tester.pumpWidget(_app(AddressForm(controller: c)));
      c.validate();
      await tester.pump();
      expect(find.text('Guna lokasi semasa saya'), findsOneWidget);
      expect(find.text('Masukkan nama jalan.'), findsOneWidget);
    });
  });
}

/// Stands in for "no internet" (a socket error) in the lookup test.
class SocketLikeException implements Exception {
  const SocketLikeException();
}
