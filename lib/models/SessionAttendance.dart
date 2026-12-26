import 'package:cloud_firestore/cloud_firestore.dart';

/// One student's check-in on a session attendance sheet.
class SessionAttendanceEntry {
  final String name;
  final DateTime? markedAt;
  final String method; // session_qr
  final double? distance;

  const SessionAttendanceEntry({
    required this.name,
    this.markedAt,
    this.method = 'session_qr',
    this.distance,
  });

  factory SessionAttendanceEntry.fromMap(Map<String, dynamic> map) {
    final raw = map['markedAt'];
    DateTime? at;
    if (raw is Timestamp) at = raw.toDate();
    if (raw is String) at = DateTime.tryParse(raw);
    final d = map['distance'];
    return SessionAttendanceEntry(
      name: (map['name'] ?? '').toString(),
      markedAt: at,
      method: (map['method'] ?? 'session_qr').toString(),
      distance: d is num ? d.toDouble() : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'method': method,
    if (distance != null) 'distance': distance,
    'markedAt': FieldValue.serverTimestamp(),
  };
}

/// Attendance sheet for one timetable session on one date.
/// Stored in Firestore collection `session_attendance`, document id
/// `"<sessionId>_<yyyyMMdd>"` so it is linked to the session code, the date
/// and (through the session) the class code.
class SessionAttendance {
  final String id;
  final String sessionId;
  final String date; // yyyy-MM-dd
  final String maLop;
  final String maLHP;
  final String tenMon;
  final String giangVien;
  final String maGV;
  final String lecturerUid;
  final String schoolId;
  final String facultyId;
  final String hocKy;
  final String namHoc;
  final DateTime? openedAt;
  final DateTime? expiresAt;
  final bool closed;
  final Map<String, SessionAttendanceEntry> students;

  const SessionAttendance({
    required this.id,
    required this.sessionId,
    required this.date,
    this.maLop = '',
    this.maLHP = '',
    this.tenMon = '',
    this.giangVien = '',
    this.maGV = '',
    this.lecturerUid = '',
    this.schoolId = '',
    this.facultyId = '',
    this.hocKy = '',
    this.namHoc = '',
    this.openedAt,
    this.expiresAt,
    this.closed = false,
    this.students = const {},
  });

  int get count => students.length;

  static String dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  /// Firestore document id for a session on a date.
  static String docId(String sessionId, String date) =>
      '${sessionId}_${date.replaceAll('-', '')}';

  /// Map key used to look up the attendance of a session on a date.
  static String keyOf(String sessionId, String date) => '$sessionId|$date';

  static DateTime? _toDate(dynamic raw) {
    if (raw is Timestamp) return raw.toDate();
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  factory SessionAttendance.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return SessionAttendance.fromMap(doc.id, doc.data() ?? const {});
  }

  factory SessionAttendance.fromMap(String id, Map<String, dynamic> map) {
    final rawStudents = map['students'];
    final entries = <String, SessionAttendanceEntry>{};
    if (rawStudents is Map) {
      rawStudents.forEach((key, value) {
        if (value is Map) {
          entries[key.toString()] = SessionAttendanceEntry.fromMap(
            Map<String, dynamic>.from(value),
          );
        }
      });
    }
    return SessionAttendance(
      id: id,
      sessionId: (map['sessionId'] ?? '').toString(),
      date: (map['date'] ?? '').toString(),
      maLop: (map['maLop'] ?? '').toString(),
      maLHP: (map['maLHP'] ?? '').toString(),
      tenMon: (map['tenMon'] ?? '').toString(),
      giangVien: (map['giangVien'] ?? '').toString(),
      maGV: (map['maGV'] ?? '').toString(),
      lecturerUid: (map['lecturerUid'] ?? '').toString(),
      schoolId: (map['schoolId'] ?? '').toString(),
      facultyId: (map['facultyId'] ?? '').toString(),
      hocKy: (map['hocKy'] ?? '').toString(),
      namHoc: (map['namHoc'] ?? '').toString(),
      openedAt: _toDate(map['openedAt']),
      expiresAt: _toDate(map['expiresAt']),
      closed: map['closed'] == true,
      students: entries,
    );
  }
}
