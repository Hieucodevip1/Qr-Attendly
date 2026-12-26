import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/UserScope.dart';

/// Reads structured class sessions from Firestore collection `schedule_sessions`.
/// The dataset per semester is small, so we load it once and filter locally for
/// the "my schedule / by class / by room" views without extra indexes.
class ScheduleService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Stream<List<ScheduleSession>> watchAll() {
    return _firestore.collection('schedule_sessions').snapshots().map((snap) {
      final list = snap.docs.map(ScheduleSession.fromDoc).toList();
      list.sort(ScheduleSession.compare);
      return list;
    });
  }

  /// Sessions belonging to [semester] (học kỳ + năm học).
  static List<ScheduleSession> inSemester(
    List<ScheduleSession> sessions,
    SemesterConfig semester,
  ) {
    return sessions
        .where((s) => s.hocKy == semester.hocKy && s.namHoc == semester.namHoc)
        .toList();
  }

  /// Keeps only the sessions visible to a school/faculty scope. A staff member
  /// scoped to one faculty also sees sessions that have no faculty assigned
  /// yet (legacy data / school-wide classes).
  static List<ScheduleSession> scopeSessions(
    List<ScheduleSession> sessions, {
    required String schoolId,
    String facultyId = '',
  }) {
    final school = schoolId.trim().isEmpty
        ? UserScope.defaultSchoolId
        : schoolId.trim();
    final faculty = facultyId.trim();
    return sessions.where((s) {
      if (s.schoolId != school) return false;
      if (faculty.isEmpty) return true;
      return s.facultyId.isEmpty || s.facultyId == faculty;
    }).toList();
  }

  static List<String> classesOf(List<ScheduleSession> sessions) {
    final set = <String>{};
    for (final s in sessions) {
      if (s.maLop.trim().isNotEmpty) set.add(s.maLop.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  static List<String> roomsOf(List<ScheduleSession> sessions) {
    final set = <String>{};
    for (final s in sessions) {
      if (s.phongHoc.trim().isNotEmpty) set.add(s.phongHoc.trim());
    }
    final list = set.toList()..sort();
    return list;
  }

  static List<ScheduleSession> filterByClass(
    List<ScheduleSession> sessions,
    String maLop,
  ) {
    if (maLop.isEmpty) return const [];
    return sessions.where((s) => s.maLop == maLop).toList();
  }

  static List<ScheduleSession> filterByRoom(
    List<ScheduleSession> sessions,
    String phong,
  ) {
    if (phong.isEmpty) return const [];
    return sessions.where((s) => s.phongHoc == phong).toList();
  }

  /// Matches sessions taught by the logged-in lecturer.
  ///
  /// When a session carries a lecturer code (`maGV`) the code is the only
  /// stable key (set automatically on import). The normalised lecturer name
  /// (ignoring titles such as ThS., TS.) is only a fallback for sessions that
  /// have no code yet.
  static List<ScheduleSession> filterByLecturer(
    List<ScheduleSession> sessions, {
    required String lectureId,
    required String name,
  }) {
    final normalizedName = normalizeName(name);
    final id = lectureId.trim().toLowerCase();
    return sessions.where((s) {
      final code = s.maGV.trim().toLowerCase();
      if (code.isNotEmpty) {
        return id.isNotEmpty && code == id;
      }
      if (normalizedName.isEmpty || s.normalizedGiangVien.isEmpty) {
        return false;
      }
      return s.normalizedGiangVien.contains(normalizedName) ||
          normalizedName.contains(s.normalizedGiangVien);
    }).toList();
  }

  static String normalizeName(String raw) {
    var name = raw.toLowerCase();
    for (final title in ['pgs.', 'pgs', 'ts.', 'ts', 'ths.', 'ths', 'gs.', 'gs']) {
      name = name.replaceAll(RegExp('^${RegExp.escape(title)}\\s*'), '');
    }
    return name.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
