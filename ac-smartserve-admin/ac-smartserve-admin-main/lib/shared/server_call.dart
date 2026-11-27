import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;

// =====================================================
// Calls one of our Cloud Functions ("callable" functions) from the
// admin app. Uses plain HTTPS with the admin's sign-in token, which is
// exactly what the cloud_functions plugin does, so it also works on
// Windows. The server checks the token and that the user is an admin.
// =====================================================

/// Same region as functions/index.js.
const String functionsRegion = 'asia-southeast1';

class ServerCallException implements Exception {
  ServerCallException(this.message);
  final String message;
  @override
  String toString() => message;
}

Future<Map<String, dynamic>> callServer(String name, Map<String, dynamic> data) async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) throw ServerCallException('Please log in again.');
  final token = await user.getIdToken();
  final project = Firebase.app().options.projectId;
  final url = Uri.parse('https://$functionsRegion-$project.cloudfunctions.net/$name');
  final http.Response res;
  try {
    res = await http
        .post(
          url,
          headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
          body: jsonEncode({'data': data}),
        )
        .timeout(const Duration(seconds: 30));
  } catch (_) {
    throw ServerCallException('Could not reach the payment server. Check the internet connection.');
  }
  if (res.statusCode == 404) {
    throw ServerCallException('The payment server is not set up yet (Cloud Function "$name" not deployed).');
  }
  Map<String, dynamic> body;
  try {
    body = jsonDecode(res.body) as Map<String, dynamic>;
  } catch (_) {
    throw ServerCallException('The payment server answered ${res.statusCode}.');
  }
  final error = body['error'];
  if (error is Map) throw ServerCallException(error['message']?.toString() ?? 'Server error.');
  final result = body['result'];
  return result is Map<String, dynamic> ? result : <String, dynamic>{};
}
