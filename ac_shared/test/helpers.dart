import 'package:ac_shared/ac_shared.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// Tiny stand-ins for Firestore objects, so the models can be tested
// without a database or internet connection.
// (Firestore marks these classes "sealed"; a fake is fine in tests.)

// ignore: subtype_of_sealed_class
class FakeRef extends Fake implements DocumentReference<Map<String, dynamic>> {
  FakeRef(this.id);
  @override
  final String id;
}

// ignore: subtype_of_sealed_class
class FakeDoc extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  FakeDoc(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic> _data;
  @override
  DocumentReference<Map<String, dynamic>> get reference => FakeRef(id);
  @override
  Map<String, dynamic> data() => _data;
  @override
  bool get exists => true;
}

ServiceRequest request(Map<String, dynamic> data, {String id = 'abcdefghij'}) =>
    ServiceRequest.fromDoc(FakeDoc(id, data));
