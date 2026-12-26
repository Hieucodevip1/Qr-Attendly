import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:qr_attendly/config/timetable.dart';
import 'package:qr_attendly/models/SemesterConfig.dart';

/// One class session (a row in the school timetable).
/// Stored in Firestore collection `schedule_sessions`.
class ScheduleSession {
  final String id;
  final String maLHP;
  final String tenMon;
  final String maLop;
  final String nhom;
  final int thu; // 2 = Monday ... 8 = Sunday
  final int tietBatDau;
  final int tietKetThuc;
  final String phongHoc;
  final String giangVien;
  final String maGV;
  final int stc;
  final int tuanBatDau;
  final int tuanKetThuc;
  final String tuanChanLe; // all | odd | even
  final String hocKy;
  final String namHoc;

  /// School/faculty ownership used to isolate data between schools/faculties.
  /// Legacy sessions without these fields belong to the default school.
  final String schoolId;
  final String facultyId;

  const ScheduleSession({
    required this.id,
    required this.maLHP,
    required this.tenMon,
    required this.maLop,
    this.nhom = '',
    required this.thu,
    required this.tietBatDau,
    required this.tietKetThuc,
    required this.phongHoc,
    required this.giangVien,
    this.maGV = '',
    this.stc = 0,
    this.tuanBatDau = 1,
    this.tuanKetThuc = 19,
    this.tuanChanLe = 'all',
    this.hocKy = 'HK1',
    this.namHoc = '2026-2027',
    this.schoolId = 'qnu',
    this.facultyId = '',
  });

  factory ScheduleSession.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    return ScheduleSession.fromMap(doc.id, doc.data() ?? const {});
  }

  factory ScheduleSession.fromMap(String id, Map<String, dynamic> map) {
    final start = _asInt(map['tietBatDau'], 1);
    final end = _asInt(map['tietKetThuc'], start);
    return ScheduleSession(
      id: id,
      maLHP: (map['maLHP'] ?? '').toString(),
      tenMon: (map['tenMon'] ?? '').toString(),
      maLop: (map['maLop'] ?? '').toString(),
      nhom: (map['nhom'] ?? '').toString(),
      thu: _asInt(map['thu'], 2).clamp(2, 8),
      tietBatDau: start.clamp(1, 12),
      tietKetThuc: end.clamp(start.clamp(1, 12), 12),
      phongHoc: (map['phongHoc'] ?? '').toString(),
      giangVien: (map['giangVien'] ?? '').toString(),
      maGV: (map['maGV'] ?? '').toString(),
      stc: _asInt(map['stc'], 0),
      tuanBatDau: _asInt(map['tuanBatDau'], 1),
      tuanKetThuc: _asInt(map['tuanKetThuc'], 19),
      tuanChanLe: (map['tuanChanLe'] ?? 'all').toString(),
      hocKy: (map['hocKy'] ?? 'HK1').toString(),
      namHoc: (map['namHoc'] ?? '2026-2027').toString(),
      schoolId: _asSchoolId(map['schoolId']),
      facultyId: (map['facultyId'] ?? '').toString().trim(),
    );
  }

  static String _asSchoolId(dynamic value) {
    final raw = (value ?? '').toString().trim();
    return raw.isEmpty ? 'qnu' : raw;
  }

  Map<String, dynamic> toMap() => {
        'maLHP': maLHP,
        'tenMon': tenMon,
        'maLop': maLop,
        'nhom': nhom,
        'thu': thu,
        'tietBatDau': tietBatDau,
        'tietKetThuc': tietKetThuc,
        'phongHoc': phongHoc,
        'giangVien': giangVien,
        'maGV': maGV,
        'stc': stc,
        'tuanBatDau': tuanBatDau,
        'tuanKetThuc': tuanKetThuc,
        'tuanChanLe': tuanChanLe,
        'hocKy': hocKy,
        'namHoc': namHoc,
        'schoolId': schoolId,
        'facultyId': facultyId,
      };

  /// Copy with a few fields overridden (used when auto-filling the lecturer
  /// code or scoping imported sessions).
  ScheduleSession copyWith({
    String? maGV,
    String? schoolId,
    String? facultyId,
    String? hocKy,
    String? namHoc,
  }) {
    return ScheduleSession(
      id: id,
      maLHP: maLHP,
      tenMon: tenMon,
      maLop: maLop,
      nhom: nhom,
      thu: thu,
      tietBatDau: tietBatDau,
      tietKetThuc: tietKetThuc,
      phongHoc: phongHoc,
      giangVien: giangVien,
      maGV: maGV ?? this.maGV,
      stc: stc,
      tuanBatDau: tuanBatDau,
      tuanKetThuc: tuanKetThuc,
      tuanChanLe: tuanChanLe,
      hocKy: hocKy ?? this.hocKy,
      namHoc: namHoc ?? this.namHoc,
      schoolId: schoolId ?? this.schoolId,
      facultyId: facultyId ?? this.facultyId,
    );
  }

  static int _asInt(dynamic value, int fallback) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? fallback;
    return fallback;
  }

  String get gioBatDau => Timetable.startOf(tietBatDau);

  String get gioKetThuc => Timetable.endOf(tietKetThuc);

  /// morning | afternoon | evening
  String get buoi => Timetable.sessionOf(tietBatDau);

  String get thuLabel => Timetable.weekdayLabel(thu);

  String get tietLabel =>
      tietBatDau == tietKetThuc ? 'Tiết $tietBatDau' : 'Tiết $tietBatDau–$tietKetThuc';

  String get thoiGianLabel => '$gioBatDau – $gioKetThuc';

  String get tuanLabel {
    if (tuanBatDau == tuanKetThuc) return 'Tuần $tuanBatDau';
    return 'Tuần $tuanBatDau–$tuanKetThuc';
  }

  /// Normalised lecturer name without academic titles, used for "my schedule".
  String get normalizedGiangVien {
    var name = giangVien.toLowerCase();
    for (final title in ['pgs.', 'pgs', 'ts.', 'ts', 'ths.', 'ths', 'gs.', 'gs']) {
      name = name.replaceAll(RegExp('^${RegExp.escape(title)}\\s*'), '');
    }
    return name.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Whether this session takes place in the given teaching week (1..19),
  /// respecting the week range and odd/even week rule.
  bool isActiveInWeek(int week) {
    if (week < tuanBatDau || week > tuanKetThuc) return false;
    switch (tuanChanLe.toLowerCase()) {
      case 'odd':
      case 'le':
        return week.isOdd;
      case 'even':
      case 'chan':
        return week.isEven;
      default:
        return true;
    }
  }

  /// Copy of this session assigned to [semester] (new hocKy/namHoc and a
  /// semester-scoped document id), used when reusing a timetable next term.
  ScheduleSession forSemester(SemesterConfig semester) {
    // Strip the namespace of the semester this session currently belongs to,
    // then namespace it for the target semester.
    final source = SemesterConfig(
      hocKy: hocKy,
      namHoc: namHoc,
      startDate: SemesterConfig.fallback.startDate,
    );
    final baseId = source.baseIdOf(id);
    return ScheduleSession(
      id: semester.docIdFor(baseId),
      maLHP: maLHP,
      tenMon: tenMon,
      maLop: maLop,
      nhom: nhom,
      thu: thu,
      tietBatDau: tietBatDau,
      tietKetThuc: tietKetThuc,
      phongHoc: phongHoc,
      giangVien: giangVien,
      maGV: maGV,
      stc: stc,
      tuanBatDau: tuanBatDau,
      tuanKetThuc: tuanKetThuc,
      tuanChanLe: tuanChanLe,
      hocKy: semester.hocKy,
      namHoc: semester.namHoc,
      schoolId: schoolId,
      facultyId: facultyId,
    );
  }

  static int compare(ScheduleSession a, ScheduleSession b) {
    final byDay = a.thu.compareTo(b.thu);
    if (byDay != 0) return byDay;
    return a.tietBatDau.compareTo(b.tietBatDau);
  }
}
