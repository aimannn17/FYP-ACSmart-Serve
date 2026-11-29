import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// true only when the app was started with
///   flutter run --dart-define=USE_EMULATOR=true
/// Normal builds never use the emulators.
const bool useLocalEmulators = bool.fromEnvironment('USE_EMULATOR');

/// Points Firestore and Auth at the Firebase emulators on this PC
/// (tools/local_preview). Call right after Firebase.initializeApp().
/// Does nothing in a normal build, so real data is never touched by a
/// test run and test data never reaches the real database.
Future<void> connectToLocalEmulatorsIfAsked() async {
  if (!useLocalEmulators) return;
  FirebaseFirestore.instance.useFirestoreEmulator('127.0.0.1', 8086);
  await FirebaseAuth.instance.useAuthEmulator('127.0.0.1', 9099);
}
