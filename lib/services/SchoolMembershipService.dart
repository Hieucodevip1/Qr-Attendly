import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';

class SchoolMembershipService {
  static CollectionReference<Map<String, dynamic>> _memberships(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid).collection('memberships');

  static void _checkIdentity(String uid) {
    final current = FirebaseAuth.instance.currentUser;
    if (current?.uid != uid || current?.emailVerified != true) {
      throw StateError('Verified identity required.');
    }
  }

  static Future<List<SchoolMembership>> listMine(String uid) async {
    _checkIdentity(uid);
    final snapshot = await _memberships(uid).get(const GetOptions(source: Source.server));
    _checkIdentity(uid);
    final result = snapshot.docs
        .map((doc) => SchoolMembership.tryFromMap(doc.id, doc.data()))
        .whereType<SchoolMembership>().toList();
    result.sort((a, b) => a.id.compareTo(b.id));
    return result;
  }

  /// Recheck the trusted grant and school before entering the selected workspace.
  /// This does not grant permissions on any legacy collections.
  static Future<({SchoolMembership grant, String schoolName})> verify(String uid, SchoolMembership selected) async {
    _checkIdentity(uid);
    final doc = await _memberships(uid).doc(selected.id)
        .get(const GetOptions(source: Source.server));
    _checkIdentity(uid);
    final grant = SchoolMembership.tryFromMap(doc.id, doc.data() ?? {});
    if (grant == null || grant.schoolId != selected.schoolId || grant.role != selected.role) {
      throw StateError('Membership unavailable.');
    }
    if(grant.independent){
      final client=attendanceClient(uid);
      try{await client.verifyWorkspace(schoolId:grant.schoolId,role:grant.role);}
      finally{client.close();}
      _checkIdentity(uid);
      return (grant: grant, schoolName: grant.independentTerm!.title);
    }
    final school = await FirebaseFirestore.instance.collection('schools').doc(grant.schoolId)
        .get(const GetOptions(source: Source.server));
    _checkIdentity(uid);
    if (!school.exists || school.data()?['status'] == 'provisioning') {
      throw StateError('School unavailable.');
    }
    final name = (school.data()?['name'] ?? '').toString().trim();
    return (grant: grant, schoolName: name.isEmpty ? grant.schoolId : name);
  }
}
