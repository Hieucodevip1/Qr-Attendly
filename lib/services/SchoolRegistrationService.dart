import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/models/SchoolRegistration.dart';

typedef SchoolRegistrationDoc = QueryDocumentSnapshot<Map<String, dynamic>>;

class SchoolRegistrationService {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> _requests(String uid) =>
      _db.collection('users').doc(uid).collection('school_registration_requests');

  static Future<User> _verified(String uid) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null || user.uid != uid) throw StateError('Account changed.');
    await user.reload();
    final current = auth.currentUser;
    if (current == null || current.uid != uid || !current.emailVerified) {
      throw StateError('Verified email required.');
    }
    await current.getIdToken(true);
    if (auth.currentUser?.uid != uid) throw StateError('Account changed.');
    return current;
  }

  static Future<List<SchoolRegistrationDoc>> listMine(String uid) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw StateError('Account changed.');
    final result = await _requests(uid).get(const GetOptions(source: Source.server));
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw StateError('Account changed.');
    return result.docs;
  }

  static Future<void> submit(String uid, SchoolRegistration registration) async {
    final user = await _verified(uid);
    final data = registration.pendingFields(user.email ?? '');
    final ref = _requests(uid).doc(registration.schoolId);
    final school = _db.collection('schools').doc(registration.schoolId);
    await _db.runTransaction((tx) async {
      final existingRequest = await tx.get(ref);
      final existingSchool = await tx.get(school);
      if (FirebaseAuth.instance.currentUser?.uid != uid ||
          existingRequest.exists || existingSchool.exists) {
        throw StateError('School code or request already exists.');
      }
      tx.set(ref, {...data, 'createdAt': FieldValue.serverTimestamp()});
    });
  }

  static Future<List<SchoolRegistrationDoc>> listPending(String reviewer) async {
    await _verified(reviewer);
    final result = await _db.collectionGroup('school_registration_requests')
        .get(const GetOptions(source: Source.server));
    if (FirebaseAuth.instance.currentUser?.uid != reviewer) throw StateError('Account changed.');
    return result.docs.where((doc) {
      final parts = doc.reference.path.split('/');
      return parts.length == 4 && parts[0] == 'users' &&
          doc.data()['schoolId'] == doc.id && doc.data()['status'] == 'pending';
    }).toList();
  }

  /// Rules make approval atomic: decision, public school, and scoped admin
  /// grant must be written together. No legacy profile or global role is created.
  static Future<void> decide(String reviewer, SchoolRegistrationDoc doc, bool approve) async {
    await _verified(reviewer);
    final parts = doc.reference.path.split('/');
    if (parts.length != 4 || parts[0] != 'users' || parts[2] != 'school_registration_requests' ||
        parts[1] == reviewer || doc.data()['schoolId'] != doc.id) {
      throw StateError('Invalid request or self-approval.');
    }
    final owner = _db.collection('users').doc(parts[1]);
    final schoolId = doc.id;
    final data = doc.data();
    final batch = _db.batch();
    batch.update(doc.reference, {
      'status': approve ? 'approved' : 'rejected',
      'reviewedBy': reviewer, 'reviewedAt': FieldValue.serverTimestamp(),
    });
    if (approve) {
      batch.set(_db.collection('schools').doc(schoolId), {
        'code': schoolId, 'name': data['name'], 'countryCode': data['countryCode'],
        'website': data['website'], 'status': 'active', 'createdAt': FieldValue.serverTimestamp(),
      });
      batch.set(owner.collection('school_admins').doc(schoolId), {
        'schoolId': schoolId, 'role': 'school_admin', 'status': 'active',
        'approvedBy': reviewer, 'approvedAt': FieldValue.serverTimestamp(),
      });
    }
    if (FirebaseAuth.instance.currentUser?.uid != reviewer) throw StateError('Account changed.');
    await batch.commit();
  }
}
