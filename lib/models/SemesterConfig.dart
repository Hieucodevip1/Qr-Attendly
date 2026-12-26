/// Active semester configuration, stored in Firestore `app_config/timetable`.
///
/// Week numbers, week date ranges and session filtering all derive from this,
/// so moving to the next semester is just updating this document (or using
/// "reuse previous timetable" in the import screen) instead of re-importing.
class SemesterConfig {
  final String hocKy; // 'HK1'
  final String namHoc; // '2026-2027'
  final DateTime startDate; // Monday of teaching week 1
  final int totalWeeks;

  const SemesterConfig({
    required this.hocKy,
    required this.namHoc,
    required this.startDate,
    this.totalWeeks = 19,
  });

  /// Original hard-coded HK1 2026-2027 timetable (week 1 = 24/08/2026).
  static final SemesterConfig fallback = SemesterConfig(
    hocKy: 'HK1',
    namHoc: '2026-2027',
    startDate: DateTime(2026, 8, 24),
  );

  String get label => '$hocKy · $namHoc';

  /// Firestore-safe key used to namespace session document ids per semester.
  String get slug => '${_slug(hocKy)}_${_slug(namHoc)}';

  /// Sessions of the original semester keep their legacy document ids.
  bool get usesLegacyIds => hocKy == 'HK1' && namHoc == '2026-2027';

  static String _slug(String raw) {
    final s = raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    return s.isEmpty ? 'x' : s;
  }

  /// Strips this semester's id namespace from a session document id, so the
  /// same base id can be re-used when copying sessions to another semester.
  String baseIdOf(String id) {
    final prefix = '${slug}_';
    return id.startsWith(prefix) ? id.substring(prefix.length) : id;
  }

  /// Document id for a session of this semester. The original semester keeps
  /// its legacy ids; any other semester namespaces ids to avoid collisions.
  String docIdFor(String baseId) => usesLegacyIds ? baseId : '${slug}_$baseId';

  int get _weeks => totalWeeks < 1 ? 1 : totalWeeks;

  int weekNumberFor(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    final diff = day.difference(startDate).inDays;
    if (diff < 0) return 1;
    return (diff ~/ 7 + 1).clamp(1, _weeks);
  }

  int currentWeekNumber() => weekNumberFor(DateTime.now());

  DateTime weekStartDate(int week) {
    final w = week.clamp(1, _weeks);
    return startDate.add(Duration(days: (w - 1) * 7));
  }

  /// Date of each weekday (2..8) in the given week.
  Map<int, DateTime> datesOfWeek(int week) {
    final start = weekStartDate(week);
    return {
      for (var i = 0; i < 7; i++) i + 2: start.add(Duration(days: i)),
    };
  }

  String get startDateLabel {
    final d = startDate;
    return '${d.day.toString().padLeft(2, '0')}/'
        '${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  SemesterConfig copyWith({
    String? hocKy,
    String? namHoc,
    DateTime? startDate,
    int? totalWeeks,
  }) {
    return SemesterConfig(
      hocKy: hocKy ?? this.hocKy,
      namHoc: namHoc ?? this.namHoc,
      startDate: startDate ?? this.startDate,
      totalWeeks: totalWeeks ?? this.totalWeeks,
    );
  }

  factory SemesterConfig.fromMap(Map<String, dynamic> map) {
    final rawHocKy = (map['hocKy'] ?? '').toString().trim();
    final rawNamHoc = (map['namHoc'] ?? '').toString().trim();
    var start = fallback.startDate;
    final parsed = DateTime.tryParse((map['startDate'] ?? '').toString().trim());
    if (parsed != null) start = DateTime(parsed.year, parsed.month, parsed.day);
    final rawWeeks = map['totalWeeks'];
    final weeks = rawWeeks is num
        ? rawWeeks.toInt()
        : (int.tryParse('${rawWeeks ?? ''}') ?? fallback.totalWeeks);
    return SemesterConfig(
      hocKy: rawHocKy.isEmpty ? fallback.hocKy : rawHocKy,
      namHoc: rawNamHoc.isEmpty ? fallback.namHoc : rawNamHoc,
      startDate: start,
      totalWeeks: weeks.clamp(1, 30),
    );
  }

  Map<String, dynamic> toMap() => {
    'hocKy': hocKy,
    'namHoc': namHoc,
    'startDate':
        '${startDate.year.toString().padLeft(4, '0')}-'
        '${startDate.month.toString().padLeft(2, '0')}-'
        '${startDate.day.toString().padLeft(2, '0')}',
    'totalWeeks': totalWeeks,
  };
}
