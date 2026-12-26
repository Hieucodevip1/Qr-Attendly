import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';
import 'package:qr_attendly/models/UserScope.dart';

/// Reads/writes the active semester and provides session lookups used when
/// reusing a timetable for a new semester.
///
/// The default school keeps the legacy document `app_config/timetable`; every
/// other school has its own `app_config/{schoolId}_timetable` document, so
/// each school can be in a different semester independently.
class SemesterService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const String docPath = 'app_config/timetable';
  static const String defaultSchoolId = UserScope.defaultSchoolId;

  static String docPathFor(String schoolId) {
    final id = schoolId.trim();
    if (id.isEmpty || id == defaultSchoolId) return docPath;
    return 'app_config/${id}_timetable';
  }

  static DocumentReference<Map<String, dynamic>> _docFor(String schoolId) =>
      _firestore.doc(docPathFor(schoolId));

  static Stream<SemesterConfig> watch({
    String schoolId = defaultSchoolId,
  }) {
    return _docFor(schoolId).snapshots().map((snap) {
      if (!snap.exists) return SemesterConfig.fallback;
      return SemesterConfig.fromMap(snap.data() ?? const {});
    });
  }

  static Future<SemesterConfig> fetch({
    String schoolId = defaultSchoolId,
  }) async {
    final snap = await _docFor(schoolId).get();
    if (!snap.exists) return SemesterConfig.fallback;
    return SemesterConfig.fromMap(snap.data() ?? const {});
  }

  static Future<void> save(
    SemesterConfig config, {
    String schoolId = defaultSchoolId,
  }) => _docFor(schoolId).set(config.toMap());

  /// All stored sessions (optionally restricted to one school).
  static Future<List<ScheduleSession>> fetchAllSessions({
    String? schoolId,
  }) async {
    final snap = await _firestore.collection('schedule_sessions').get();
    final list = snap.docs.map(ScheduleSession.fromDoc).toList();
    if (schoolId == null) return list;
    final school = schoolId.trim().isEmpty ? defaultSchoolId : schoolId.trim();
    return list.where((s) => s.schoolId == school).toList();
  }

  /// Distinct semesters that currently have at least one session, ordered
  /// oldest → newest (by school year, then semester code).
  static List<SemesterConfig> semestersOf(List<ScheduleSession> sessions) {
    final map = <String, SemesterConfig>{};
    for (final s in sessions) {
      final key = '${s.namHoc}|${s.hocKy}';
      map.putIfAbsent(
        key,
        () => SemesterConfig(
          hocKy: s.hocKy,
          namHoc: s.namHoc,
          startDate: SemesterConfig.fallback.startDate,
        ),
      );
    }
    final list = map.values.toList();
    list.sort((a, b) {
      final byYear = a.namHoc.compareTo(b.namHoc);
      return byYear != 0 ? byYear : a.hocKy.compareTo(b.hocKy);
    });
    return list;
  }

  static int countSessionsOf(
    List<ScheduleSession> sessions,
    SemesterConfig semester,
  ) {
    return sessions
        .where(
          (s) =>
              s.hocKy == semester.hocKy && s.namHoc == semester.namHoc,
        )
        .length;
  }

  /// Copies every session of [from] into [to], replacing any existing sessions
  /// already stored for [to]. Only sessions of [schoolId] are considered.
  /// Returns the number of copied sessions.
  static Future<int> reuseTimetable({
    required SemesterConfig from,
    required SemesterConfig to,
    List<ScheduleSession>? allSessions,
    String schoolId = defaultSchoolId,
  }) async {
    if (from.hocKy == to.hocKy && from.namHoc == to.namHoc) return 0;
    final school = schoolId.trim().isEmpty ? defaultSchoolId : schoolId.trim();
    final all = (allSessions ?? await fetchAllSessions()).where(
      (s) => s.schoolId == school,
    );
    final source = all
        .where((s) => s.hocKy == from.hocKy && s.namHoc == from.namHoc)
        .toList();
    if (source.isEmpty) return 0;

    final existing = all
        .where((s) => s.hocKy == to.hocKy && s.namHoc == to.namHoc)
        .toList();

    final copies = source.map((s) => s.forSemester(to)).toList();
    const chunkSize = 400;

    // Remove sessions currently stored for the target semester.
    for (var i = 0; i < existing.length; i += chunkSize) {
      final end = (i + chunkSize) > existing.length
          ? existing.length
          : i + chunkSize;
      final batch = _firestore.batch();
      for (final s in existing.sublist(i, end)) {
        batch.delete(_firestore.collection('schedule_sessions').doc(s.id));
      }
      await batch.commit();
    }

    // Write the copies.
    for (var i = 0; i < copies.length; i += chunkSize) {
      final end = (i + chunkSize) > copies.length ? copies.length : i + chunkSize;
      final batch = _firestore.batch();
      for (final s in copies.sublist(i, end)) {
        batch.set(
          _firestore.collection('schedule_sessions').doc(s.id),
          s.toMap(),
        );
      }
      await batch.commit();
    }
    return copies.length;
  }
}
