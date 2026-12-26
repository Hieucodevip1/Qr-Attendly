import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/services/ScheduleService.dart';

/// A lecturer account found in the `lectures` directory.
class LecturerRef {
  final String uid;
  final String name;
  final String lectureId;
  final String schoolId;
  final String facultyId;

  const LecturerRef({
    required this.uid,
    required this.name,
    required this.lectureId,
    this.schoolId = 'qnu',
    this.facultyId = '',
  });
}

/// Matches lecturer names printed on the school timetable (which has no
/// lecturer-code column) with the lecturer account directory, so imported
/// sessions can store the stable lecturer code (`maGV`).
class LecturerDirectoryService {
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static Future<List<LecturerRef>> fetchAll({String? schoolId}) async {
    final snap = await _firestore.collection('lectures').get();
    final list = <LecturerRef>[];
    for (final doc in snap.docs) {
      final data = doc.data();
      final name = (data['name'] ?? '').toString().trim();
      final code = (data['lectureId'] ?? '').toString().trim();
      if (name.isEmpty || code.isEmpty) continue;
      final school = (data['schoolId'] ?? '').toString().trim();
      list.add(
        LecturerRef(
          uid: doc.id,
          name: name,
          lectureId: code,
          schoolId: school.isEmpty ? 'qnu' : school,
          facultyId: (data['facultyId'] ?? '').toString().trim(),
        ),
      );
    }
    if (schoolId == null || schoolId.trim().isEmpty) return list;
    final scoped = list.where((l) => l.schoolId == schoolId.trim()).toList();
    return scoped;
  }

  /// Returns the unique lecturer code matching [rawName], or an empty string
  /// when there is no match or the name is ambiguous (two lecturers with the
  /// same name and different codes). Name comparison ignores academic titles
  /// (ThS., TS., PGS., GS.) and repeated spaces.
  static String matchLectureId(String rawName, List<LecturerRef> directory) {
    final target = ScheduleService.normalizeName(rawName);
    if (target.isEmpty || directory.isEmpty) return '';

    final exact = directory
        .where((l) => ScheduleService.normalizeName(l.name) == target)
        .toList();
    if (exact.isNotEmpty) return _uniqueCode(exact);

    // Partial match (e.g. timetable prints "Võ Thị Mỹ" while the account is
    // "ThS. Võ Thị Mỹ"): prefer the longest matching name.
    final partial = directory.where((l) {
      final candidate = ScheduleService.normalizeName(l.name);
      if (candidate.length < 4) return false;
      return target.contains(candidate) || candidate.contains(target);
    }).toList();
    if (partial.isEmpty) return '';

    partial.sort(
      (a, b) => ScheduleService.normalizeName(
        b.name,
      ).length.compareTo(ScheduleService.normalizeName(a.name).length),
    );
    final bestLength = ScheduleService.normalizeName(partial.first.name).length;
    final top = partial
        .where(
          (l) => ScheduleService.normalizeName(l.name).length == bestLength,
        )
        .toList();
    return _uniqueCode(top);
  }

  static String _uniqueCode(List<LecturerRef> matches) {
    final codes = matches
        .map((l) => l.lectureId.trim())
        .where((c) => c.isNotEmpty)
        .toSet();
    return codes.length == 1 ? codes.first : '';
  }

  /// Fills `maGV` of sessions that do not have one yet by matching the
  /// printed lecturer name against [directory].
  static List<ScheduleSession> autoFillMaGV(
    List<ScheduleSession> sessions,
    List<LecturerRef> directory,
  ) {
    if (directory.isEmpty) return sessions;
    return sessions.map((s) {
      if (s.maGV.trim().isNotEmpty) return s;
      final code = matchLectureId(s.giangVien, directory);
      if (code.isEmpty) return s;
      return s.copyWith(maGV: code);
    }).toList();
  }
}
