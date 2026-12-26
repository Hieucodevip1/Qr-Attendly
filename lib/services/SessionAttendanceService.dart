import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SessionAttendance.dart';

/// Error raised when a student cannot be marked on a session attendance sheet.
class SessionAttendanceException implements Exception {
  /// notFound | closed | alreadyMarked
  final String code;

  const SessionAttendanceException(this.code);

  @override
  String toString() => 'SessionAttendanceException($code)';
}

/// Stores attendance sheets linked to timetable sessions.
/// Collection: `session_attendance/{sessionId}_{yyyyMMdd}`.
class SessionAttendanceService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String collection = 'session_attendance';

  static CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection(collection);

  static Stream<List<SessionAttendance>> watchAll() {
    return _col.snapshots().map((snap) {
      return snap.docs.map(SessionAttendance.fromDoc).toList();
    });
  }

  static Stream<SessionAttendance?> watchDoc(String docId) {
    return _col.doc(docId).snapshots().map((snap) {
      if (!snap.exists) return null;
      return SessionAttendance.fromDoc(snap);
    });
  }

  static Future<SessionAttendance?> fetch(String docId) async {
    final snap = await _col.doc(docId).get();
    if (!snap.exists) return null;
    return SessionAttendance.fromDoc(snap);
  }

  /// Creates (or re-opens) the attendance sheet of [session] on [date].
  /// Returns the document id.
  static Future<String> openSession({
    required ScheduleSession session,
    required DateTime date,
    required DateTime expiresAt,
    required String lecturerUid,
    required String qrId,
  }) async {
    final dateStr = SessionAttendance.dateKey(date);
    final docId = SessionAttendance.docId(session.id, dateStr);
    final ref = _col.doc(docId);
    final snap = await ref.get();
    final existing = snap.data();
    final students = existing?['students'];
    await ref.set({
      'sessionId': session.id,
      'date': dateStr,
      'maLop': session.maLop,
      'maLHP': session.maLHP,
      'tenMon': session.tenMon,
      'giangVien': session.giangVien,
      'maGV': session.maGV,
      'lecturerUid': lecturerUid,
      'schoolId': session.schoolId,
      'facultyId': session.facultyId,
      'hocKy': session.hocKy,
      'namHoc': session.namHoc,
      'qrId': qrId,
      'openedAt':
          existing?['openedAt'] ?? FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(expiresAt),
      'closed': false,
      'students': students is Map ? students : <String, dynamic>{},
    }, SetOptions(merge: true));
    return docId;
  }

  /// Closes the attendance sheet so no more students can check in.
  static Future<void> closeSession(String docId) async {
    await _col.doc(docId).set({
      'closed': true,
      'closedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Marks [studentUid] as present on the attendance sheet [docId].
  /// Throws [SessionAttendanceException] when the sheet is missing, closed or
  /// the student already checked in.
  static Future<void> markStudent({
    required String docId,
    required String studentUid,
    required String studentName,
    double? distance,
    String method = 'session_qr',
  }) async {
    final ref = _col.doc(docId);
    await _firestore.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) {
        throw const SessionAttendanceException('notFound');
      }
      final data = snap.data() ?? const {};
      if (data['closed'] == true) {
        throw const SessionAttendanceException('closed');
      }
      final students = data['students'];
      if (students is Map && students.containsKey(studentUid)) {
        throw const SessionAttendanceException('alreadyMarked');
      }
      tx.set(ref, {
        'students': {
          studentUid: {
            'name': studentName,
            'method': method,
            if (distance != null) 'distance': distance,
            'markedAt': FieldValue.serverTimestamp(),
          },
        },
      }, SetOptions(merge: true));
    });
  }
}
