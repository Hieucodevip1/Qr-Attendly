import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/models/LegacyAccountAccess.dart';

class LegacyAccountLookup {
  final LegacyAccountAccess? access;
  final bool hasLegacyDocuments;
  const LegacyAccountLookup({this.access, required this.hasLegacyDocuments});
}

class LegacyAccountService {
  /// Only resolves the signed-in user's own documents, from the server.
  /// No public lookup by student/teacher code or email is necessary.
  static Future<LegacyAccountAccess?> resolveCurrentUser() async =>
      (await inspectCurrentUser()).access;

  static Future<LegacyAccountLookup> inspectCurrentUser() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) throw StateError('Sign in first.');
    final db = FirebaseFirestore.instance;
    const server = GetOptions(source: Source.server);
    final results = await Future.wait([
      db.collection('students').doc(user.uid).get(server),
      db.collection('lectures').doc(user.uid).get(server),
      db.collection('admins').doc(user.uid).get(server),
    ]);
    if (FirebaseAuth.instance.currentUser?.uid != user.uid) throw StateError('Account changed.');
    final access = LegacyAccountAccess.resolve(
      email: user.email!, student: results[0].data(),
      lecture: results[1].data(), admin: results[2].data(),
    );
    return LegacyAccountLookup(access: access,
      hasLegacyDocuments: results.any((doc) => doc.exists));
  }
}
