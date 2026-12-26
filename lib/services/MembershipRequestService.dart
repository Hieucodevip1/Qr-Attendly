import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';

class MembershipRequestService {
  static CollectionReference<Map<String, dynamic>> _requests(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).collection('membership_requests');

  static Future<List<SchoolMembershipRequest>> listMine() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in first.');
    final snap = await _requests(uid).get(const GetOptions(source: Source.server));
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw StateError('Account changed.');
    final result = <SchoolMembershipRequest>[];
    for (final doc in snap.docs) {
      final request = SchoolMembershipRequest.fromMap(doc.data());
      if (SchoolMembershipRequest.validRole(request.requestedRole) &&
          request.schoolId.isNotEmpty && !request.schoolId.contains('/') &&
          doc.id == request.id) result.add(request);
    }
    result.sort((a, b) => a.id.compareTo(b.id));
    return result;
  }

  static Future<void> submit(SchoolMembershipRequest request) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null) throw StateError('Sign in first.');
    await user.reload();
    final current = auth.currentUser;
    if (current?.uid != user.uid || current?.emailVerified != true) {
      throw StateError('Verify your email first.');
    }
    // Refresh the ID token so the email_verified claim is up to date in rules.
    await current!.getIdToken(true);
    if (auth.currentUser?.uid != user.uid) throw StateError('Account changed.');
    final ref = _requests(user.uid).doc(request.id);
    await FirebaseFirestore.instance.runTransaction((tx) async {
      if (auth.currentUser?.uid != user.uid) throw StateError('Account changed.');
      if ((await tx.get(ref)).exists) throw StateError('Request already exists.');
      tx.set(ref, {...request.toPendingMap(), 'createdAt': FieldValue.serverTimestamp()});
    });
  }
}
